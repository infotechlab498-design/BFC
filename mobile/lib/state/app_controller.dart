import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/alarm/order_alarm_service.dart';
import '../core/auth/demo_admin_auth.dart';
import '../core/config/app_config.dart';
import '../core/errors/user_facing_error.dart';
import '../core/location/area_matcher.dart';
import '../core/payments/checkout_payment_accounts.dart';
import '../core/payments/checkout_whatsapp.dart';
import '../core/location/device_location.dart';
import '../core/firebase/catalog_cache.dart';
import '../core/firebase/catalog_codec.dart';
import '../core/firebase/firebase_admin_auth.dart';
import '../core/firebase/firebase_bootstrap.dart';
import '../core/firebase/firebase_catalog_repository.dart';
import '../core/firebase/firebase_push.dart';
import '../data/demo/demo_catalog.dart';
import '../data/repositories/admin_repository.dart';
import '../data/repositories/bfc_repository.dart';
import '../domain/catalog/product_option_config.dart';
import '../domain/models/bfc_models.dart';
import 'app_state.dart';

final bfcRepositoryProvider = Provider<BfcRepository>((ref) => BfcRepository());
final adminRepositoryProvider = Provider<AdminRepository>(
  (ref) => AdminRepository(),
);
final firebaseCatalogProvider = Provider<FirebaseCatalogRepository>(
  (ref) => FirebaseCatalogRepository(),
);
final firebasePushProvider = Provider<FirebasePush>(
  (ref) => FirebasePush(repository: ref.read(bfcRepositoryProvider)),
);
final firebaseAdminAuthProvider = Provider<FirebaseAdminAuth>(
  (ref) => FirebaseAdminAuth(),
);
final deviceLocationProvider = Provider<DeviceLocationService>(
  (ref) => DeviceLocationService(),
);

final appControllerProvider = NotifierProvider<AppController, AppState>(
  AppController.new,
);

class AppController extends Notifier<AppState> {
  BfcRepository get _repo => ref.read(bfcRepositoryProvider);
  FirebaseCatalogRepository get _firebaseCatalog =>
      ref.read(firebaseCatalogProvider);
  FirebasePush get _push => ref.read(firebasePushProvider);
  FirebaseAdminAuth get _firebaseAdmin => ref.read(firebaseAdminAuthProvider);
  DeviceLocationService get _location => ref.read(deviceLocationProvider);
  StreamSubscription<FastCatalog>? _catalogSub;
  bool _supabaseCatalogApplied = false;
  Future<bool>? _locationCapture;
  Future<void>? _catalogAreaSync;
  String? _catalogAreaId;

  @override
  AppState build() {
    ref.onDispose(() => _catalogSub?.cancel());
    Future.microtask(bootstrap);
    return AppState(orders: DemoCatalog.seedOrders());
  }

  static const _onboardingKey = 'bfc_onboarding_done';
  static const _demoEmailKey = 'bfc_demo_email';
  static const _demoRoleKey = 'bfc_demo_role';
  static const _demoNameKey = 'bfc_demo_name';
  static const _riderUnlockKey = 'bfc_rider_unlock_id';

  Future<void> bootstrap() async {
    var onboardingDone = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      onboardingDone = prefs.getBool(_onboardingKey) ?? false;
    } catch (_) {}
    final live = AppConfig.isSupabaseConfigured;
    final firebaseReady = FirebaseBootstrap.isReady;
    state = state.copyWith(
      isLive: live || firebaseReady,
      onboardingDone: onboardingDone,
      notifications: live || firebaseReady
          ? const []
          : DemoCatalog.notifications,
      backendStatusLabel: firebaseReady && live
          ? 'Live • Firebase + Supabase'
          : firebaseReady
          ? 'Live • Firebase catalog'
          : live
          ? 'Live • Supabase connected'
          : 'Offline demo • Add SUPABASE_ANON_KEY',
    );

    if (!live) {
      await _restoreDemoSession();
    } else {
      try {
        final account = await _repo.restoreSession();
        if (account != null) {
          await _applyAccount(account, welcome: null);
        }
      } catch (_) {}
    }
    if (state.account == null) {
      try {
        final account = await _firebaseAdmin.restore();
        if (account != null) {
          await _applyAccount(account, welcome: null);
        }
      } catch (_) {}
    }
    if (state.isLive && state.account == null) {
      state = state.copyWith(notifications: const []);
    }
    await _restoreRiderUnlock();
    state = state.copyWith(sessionReady: true);

    final cached = await CatalogCache.load();
    if (cached != null) {
      _applyFastCatalog(cached, label: state.backendStatusLabel);
    }

    if (firebaseReady) {
      unawaited(_push.start());
      try {
        final remote = await _firebaseCatalog.fetchCatalog();
        if (remote != null) {
          _applyFastCatalog(
            remote,
            label: live
                ? 'Live • Firebase + Supabase'
                : 'Live • Firebase catalog',
          );
          await CatalogCache.save(remote);
        }
        _catalogSub ??= _firebaseCatalog.watchCatalog().listen((catalog) {
          if (_supabaseCatalogApplied) return;
          _applyFastCatalog(catalog, label: state.backendStatusLabel);
          unawaited(CatalogCache.save(catalog));
        });
      } catch (_) {}
    }

    if (!live) {
      return;
    }
    try {
      final areaAtFetch = state.selectedArea?.id;
      final catalog = await _repo.fetchLiveCatalog(areaId: areaAtFetch);
      final areaNow = state.selectedArea?.id;
      final areaCatalogAlreadyApplied =
          areaNow != null &&
          areaNow == _catalogAreaId &&
          _supabaseCatalogApplied;
      if (!areaCatalogAlreadyApplied &&
          areaNow == areaAtFetch &&
          (catalog.products.isNotEmpty || catalog.categories.isNotEmpty)) {
        final fast = FastCatalog(
          source: 'supabase',
          categories: catalog.categories,
          products: catalog.products,
          offers: areaAtFetch == null
              ? catalog.offers
              : _offersAvailableInArea(catalog.offers, catalog.products),
          deliveryAreas: catalog.deliveryAreas,
          relationships: state.relationships,
        );
        _applyFastCatalog(fast, label: 'Live • Firebase + Supabase');
        _supabaseCatalogApplied = true;
        _catalogAreaId = areaAtFetch;
        if (areaAtFetch == null) {
          await CatalogCache.save(fast);
        }
      }
      final promotions = await _repo.fetchLocationPromotions(
        state.selectedArea?.id,
      );
      state = state.copyWith(
        promotions: _promotionsAvailableInArea(promotions, state.products),
      );
      await _syncCustomerCatalogForArea();
    } catch (error) {
      state = state.copyWith(
        backendStatusLabel: firebaseReady
            ? 'Live • Firebase catalog'
            : 'Live • Catalog tables unavailable',
        snackbarMessage: firebaseReady
            ? null
            : 'Catalog sync failed: ${userFacingError(error)}',
      );
      await _syncCustomerCatalogForArea();
    }
  }

  void _applyFastCatalog(FastCatalog catalog, {required String label}) {
    final keepAreaCatalog =
        _catalogAreaId != null &&
        _supabaseCatalogApplied &&
        state.selectedArea?.id == _catalogAreaId;
    state = state.copyWith(
      categories: catalog.categories.isEmpty
          ? state.categories
          : catalog.categories,
      products: keepAreaCatalog || catalog.products.isEmpty
          ? state.products
          : catalog.products,
      offers: keepAreaCatalog || catalog.offers.isEmpty
          ? state.offers
          : catalog.offers,
      deliveryAreas: catalog.deliveryAreas.isEmpty
          ? state.deliveryAreas
          : catalog.deliveryAreas,
      relationships: catalog.relationships.isEmpty
          ? state.relationships
          : catalog.relationships,
      selectedLocation: _locationLabelAfterCatalog(catalog.deliveryAreas),
      backendStatusLabel: label,
      isLive: true,
    );
    if (state.locationReady) {
      unawaited(_syncCustomerCatalogForArea());
    }
  }

  String _locationLabelAfterCatalog(List<DeliveryArea> areas) {
    final lat = state.deliveryLat;
    final lng = state.deliveryLng;
    if (lat != null && lng != null) {
      final nearest = nearestDeliveryArea(
        areas.isEmpty ? state.deliveryAreas : areas,
        lat,
        lng,
      );
      if (nearest != null) return nearest.displayLabel;
    }
    if (areas.isEmpty) return state.selectedLocation;
    return state.selectedLocation;
  }

  bool get _customerLocationRequired {
    final role = state.account?.role;
    return role == null || role == UserRole.customer;
  }

  Future<bool> ensureCustomerLocation({bool refresh = false}) async {
    if (!_customerLocationRequired) return true;
    if (state.locationReady && !refresh) return true;
    return captureCustomerLocation();
  }

  Future<bool> captureCustomerLocation() {
    final pending = _locationCapture;
    if (pending != null) return pending;
    final future = _captureCustomerLocation();
    _locationCapture = future;
    return future.whenComplete(() {
      if (identical(_locationCapture, future)) _locationCapture = null;
    });
  }

  Future<bool> _captureCustomerLocation() async {
    state = state.copyWith(
      locationBusy: true,
      clearLocationError: true,
      locationServiceDisabled: false,
      locationPermanentlyDenied: false,
    );
    try {
      final fix = await _location.capture();
      final nearest = nearestDeliveryArea(
        state.deliveryAreas,
        fix.latitude,
        fix.longitude,
      );
      state = state.copyWith(
        locationBusy: false,
        locationReady: true,
        gpsPinConfirmed: true,
        gpsLat: fix.latitude,
        gpsLng: fix.longitude,
        gpsAddressLabel: fix.label,
        selectedLocation: state.useCustomDelivery
            ? state.selectedLocation
            : (nearest?.displayLabel ?? state.selectedLocation),
        clearSelectedAddressId: true,
        clearLocationError: true,
      );
      await _syncCustomerCatalogForArea();
      return true;
    } on DeviceLocationException catch (error) {
      state = state.copyWith(
        locationBusy: false,
        locationReady: false,
        gpsPinConfirmed: false,
        locationError: error.message,
        locationServiceDisabled: error.serviceDisabled,
        locationPermanentlyDenied: error.permanentlyDenied,
      );
      return false;
    } catch (error) {
      state = state.copyWith(
        locationBusy: false,
        locationReady: false,
        gpsPinConfirmed: false,
        locationError: 'Could not read your current location. Try again.',
      );
      return false;
    }
  }

  Future<void> openLocationSettings() => _location.openLocationSettings();

  Future<void> openAppSettings() => _location.openAppSettings();

  String orderLocationAddress() {
    final pin = state.deliveryAddressLabel.trim();
    final landmark = state.deliveryLandmark.trim();
    if (pin.isEmpty) {
      return landmark.isEmpty ? state.selectedLocation : landmark;
    }
    if (landmark.isEmpty) return pin;
    return '$landmark • $pin';
  }

  void updateDeliveryLandmark(String value) {
    state = state.copyWith(deliveryLandmark: value);
  }

  Future<void> useCurrentGpsDelivery() async {
    state = state.copyWith(
      clearCustomDelivery: true,
      clearSelectedAddressId: true,
    );
    final located = await captureCustomerLocation();
    if (!located) {
      showMessage(
        state.locationError ?? 'Could not read your current location.',
      );
      return;
    }
    showMessage('Delivering to ${state.gpsAddressLabel}');
  }

  void selectCustomDelivery({
    required String label,
    required double latitude,
    required double longitude,
  }) {
    final nearest = nearestDeliveryArea(
      state.deliveryAreas,
      latitude,
      longitude,
    );
    state = state.copyWith(
      useCustomDelivery: true,
      customDeliveryLat: latitude,
      customDeliveryLng: longitude,
      customDeliveryLabel: label.trim(),
      selectedLocation: nearest?.displayLabel ?? state.selectedLocation,
      clearSelectedAddressId: true,
    );
    unawaited(_syncCustomerCatalogForArea());
  }

  Future<void> _syncCustomerCatalogForArea() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final pending = _catalogAreaSync;
      if (pending != null) {
        await pending;
        if (state.selectedArea?.id == _catalogAreaId) return;
        continue;
      }
      final future = _syncCustomerCatalogForAreaBody();
      _catalogAreaSync = future;
      try {
        await future;
      } finally {
        if (identical(_catalogAreaSync, future)) _catalogAreaSync = null;
      }
      if (state.selectedArea?.id == null ||
          state.selectedArea?.id == _catalogAreaId) {
        return;
      }
    }
  }

  Future<void> _syncCustomerCatalogForAreaBody() async {
    final areaId = state.selectedArea?.id;
    if (areaId == null || areaId.isEmpty) return;
    if (areaId == _catalogAreaId && _supabaseCatalogApplied) {
      final offers = _offersAvailableInArea(state.offers, state.products);
      final promotions = _promotionsAvailableInArea(
        state.promotions,
        state.products,
      );
      if (offers.length != state.offers.length ||
          promotions.length != state.promotions.length) {
        state = state.copyWith(offers: offers, promotions: promotions);
      }
      return;
    }
    if (!AppConfig.isSupabaseConfigured && !_repo.isConfigured) return;
    try {
      final catalog = await _repo.fetchLiveCatalog(areaId: areaId);
      if (state.selectedArea?.id != areaId) return;
      final visibleIds = {for (final product in catalog.products) product.id};
      final offers = _offersAvailableInArea(catalog.offers, catalog.products);
      final nextCart = [
        for (final item in state.cartItems)
          if (item.isOfferBundle ||
              item.isMerchantDeal ||
              visibleIds.contains(item.productId))
            item,
      ];
      final removed = state.cartItems.length - nextCart.length;
      state = state.copyWith(
        products: catalog.products,
        categories: catalog.categories.isEmpty
            ? state.categories
            : catalog.categories,
        offers: offers,
        deliveryAreas: catalog.deliveryAreas.isEmpty
            ? state.deliveryAreas
            : catalog.deliveryAreas,
        cartItems: nextCart,
        backendStatusLabel: 'Live • Firebase + Supabase',
        snackbarMessage: removed > 0
            ? 'Some items are not available in your area and were removed from the cart.'
            : null,
      );
      _supabaseCatalogApplied = true;
      _catalogAreaId = areaId;
      final promotions = await _repo.fetchLocationPromotions(areaId);
      if (state.selectedArea?.id == areaId) {
        state = state.copyWith(
          promotions: _promotionsAvailableInArea(promotions, state.products),
        );
      }
    } catch (_) {
      // Keep the current catalog if the area refresh fails.
    }
  }

  List<SpecialOffer> _offersAvailableInArea(
    List<SpecialOffer> offers,
    List<Product> products,
  ) {
    return [
      for (final offer in offers)
        if (offer.isVisibleFor(products)) offer,
    ];
  }

  List<LocationPromotionDeal> _promotionsAvailableInArea(
    List<LocationPromotionDeal> promotions,
    List<Product> products,
  ) {
    return [
      for (final deal in promotions)
        if (deal.isVisibleFor(products)) deal,
    ];
  }

  void finishSplash() {
    state = state.copyWith(splashDone: true);
  }

  Future<void> completeOnboarding() async {
    state = state.copyWith(onboardingDone: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_onboardingKey, true);
    } catch (_) {}
  }

  void showMessage(String message) {
    state = state.copyWith(snackbarMessage: userFacingError(message));
  }

  void setAuthError(String message) {
    state = state.copyWith(authError: message, snackbarMessage: message);
  }

  void clearSnackbar() {
    state = state.copyWith(clearSnackbar: true);
  }

  void selectLocation(String location) {
    if (state.locationReady) return;
    state = state.copyWith(selectedLocation: location);
  }

  void addProductToCart(
    Product product, {
    ProductSizeOption? size,
    ProductVariantOption? variant,
    int quantity = 1,
    SelectedProductOptions options = const SelectedProductOptions(),
  }) {
    if (!product.isAvailable) {
      state = state.copyWith(
        snackbarMessage: 'This item is not available in your area.',
      );
      return;
    }
    final resolvedSize = size ?? product.defaultSize;
    final extra = options.extraPricePkr(product.optionConfig);
    final unitPrice =
        (variant?.customerPricePkr ?? product.priceForSize(resolvedSize)) +
        extra;
    final optionKey = options.keySuffix;
    final baseKey = variant == null
        ? '${product.id}_${resolvedSize.wire}'
        : '${product.id}_${variant.id}';
    final key = optionKey.isEmpty ? baseKey : '${baseKey}_$optionKey';
    final existingIndex = state.cartItems.indexWhere((item) => item.key == key);
    final next = [...state.cartItems];
    late final CartItem synced;
    if (existingIndex >= 0) {
      synced = next[existingIndex].copyWith(
        quantity: next[existingIndex].quantity + quantity,
      );
      next[existingIndex] = synced;
    } else {
      synced = CartItem(
        key: key,
        productId: product.id,
        name: product.name,
        visualKind: product.visualKind,
        size: resolvedSize,
        unitPricePkr: unitPrice,
        quantity: quantity,
        pricingMode: variant != null
            ? PricingMode.variant
            : (product.supportsHalfAndFull
                  ? PricingMode.halfFull
                  : PricingMode.fixed),
        variantId: variant?.id,
        variantLabel: () {
          final parts = <String>[
            if (variant != null && variant.label.trim().isNotEmpty)
              variant.label.trim(),
            if (options.label(product.optionConfig).isNotEmpty)
              options.label(product.optionConfig),
          ];
          return parts.isEmpty ? null : parts.join(' · ');
        }(),
        sizeMeasurement: variant?.sizeMeasurement,
      );
      next.add(synced);
    }
    state = state.copyWith(
      cartItems: next,
      snackbarMessage: '${product.name} added to cart',
    );
    _repo.syncCartItem(synced);
  }

  void addOfferToCart(SpecialOffer offer) {
    final item = CartItem(
      key: 'offer_${offer.id}',
      productId: offer.linkedProductId ?? offer.id,
      name: offer.title,
      visualKind: offer.visualKind,
      size: ProductSizeOption.standard,
      unitPricePkr: offer.discountedPricePkr,
      quantity: 1,
      isOfferBundle: true,
    );
    final next = [
      ...state.cartItems.where((cart) => cart.key != item.key),
      item,
    ];
    state = state.copyWith(
      cartItems: next,
      snackbarMessage: '${offer.title} added to cart',
    );
    _repo.syncCartItem(item);
  }

  void addDealToCart(LocationPromotionDeal deal) {
    final item = CartItem(
      key: 'deal_${deal.dealId}',
      productId: deal.dealId,
      name: deal.title,
      visualKind: 'DEAL_COMBO',
      size: ProductSizeOption.standard,
      unitPricePkr: deal.customerDealPricePkr,
      quantity: 1,
      isOfferBundle: true,
      dealId: deal.dealId,
      isMerchantDeal: true,
    );
    final next = [
      ...state.cartItems.where((cart) => cart.key != item.key),
      item,
    ];
    state = state.copyWith(
      cartItems: next,
      snackbarMessage: '${deal.title} added to cart',
    );
    _repo.syncCartItem(item);
  }

  void updateCartQuantity(String key, int quantity) {
    if (quantity <= 0) {
      removeCartItem(key);
      return;
    }
    final next = [
      for (final item in state.cartItems)
        if (item.key == key) item.copyWith(quantity: quantity) else item,
    ];
    state = state.copyWith(cartItems: next);
    final updated = next.where((item) => item.key == key);
    if (updated.isNotEmpty) {
      _repo.syncCartItem(updated.first);
    }
  }

  void removeCartItem(String key) {
    state = state.copyWith(
      cartItems: state.cartItems.where((item) => item.key != key).toList(),
    );
    _repo.deleteCartItem(key);
  }

  void clearCart() {
    state = state.copyWith(cartItems: const []);
    _repo.clearCart();
  }

  Future<void> login(String email, String password) async {
    if (state.authBusy) return;
    state = state.copyWith(authBusy: true, clearAuthFeedback: true);
    try {
      if (_repo.isConfigured) {
        Object? supabaseError;
        CustomerAccount? account;
        try {
          account = await _repo.signIn(email, password);
        } catch (error) {
          supabaseError = error;
        }
        if (account == null) {
          try {
            account = await _firebaseAdmin.signIn(email, password);
          } catch (firebaseError) {
            final supabaseMessage = _cleanAuthError(
              supabaseError ?? firebaseError,
            );
            if (_missingSupabaseData(supabaseMessage)) {
              throw StateError(_cleanAuthError(firebaseError));
            }
            throw StateError(supabaseMessage);
          }
        } else if (account.role == UserRole.customer &&
            state.cartItems.isNotEmpty) {
          await _repo.mergeGuestCart(state.cartItems);
        }
        await _clearRiderUnlock();
        state = state.copyWith(riderAccessUnlocked: false);
        await _applyAccount(
          account,
          welcome: 'Welcome back, ${account.fullName}!',
        );
      } else if (DemoAdminAuth.isAdminEmail(email)) {
        if (!DemoAdminAuth.matches(email, password)) {
          throw StateError('Invalid email or password.');
        }
        await _applyAccount(
          const CustomerAccount(
            fullName: 'BFC Super Admin',
            email: DemoAdminAuth.email,
            phone: '',
            role: UserRole.superAdmin,
          ),
          welcome: 'Welcome back, BFC Super Admin!',
        );
        await _persistDemoSession();
      } else {
        final displayName = email.split('@').first.replaceAll('.', ' ');
        await _applyAccount(
          CustomerAccount(
            fullName: displayName.isEmpty ? 'BFC Customer' : displayName,
            email: email.trim(),
            phone: '0300-1234567',
          ),
          welcome: 'Welcome back, $displayName! (demo)',
        );
        await _persistDemoSession();
      }
    } catch (error) {
      final message = _cleanAuthError(error);
      state = state.copyWith(
        authBusy: false,
        authError: message,
        snackbarMessage: message,
      );
    }
  }

  bool _missingSupabaseData(String message) {
    final lower = message.toLowerCase();
    return lower.contains('pgrst') ||
        lower.contains('schema cache') ||
        lower.contains('could not find') ||
        lower.contains('profile data is unavailable') ||
        lower.contains('profiles');
  }

  String _cleanAuthError(Object error) {
    return userFacingError(error).replaceFirst('AuthException: ', '');
  }

  Future<void> signup({
    required String fullName,
    required String email,
    required String phone,
    required String password,
  }) async {
    if (state.authBusy) return;
    state = state.copyWith(authBusy: true, clearAuthFeedback: true);
    try {
      if (_repo.isConfigured) {
        final account = await _repo.signUp(
          fullName: fullName,
          email: email,
          phone: phone,
          password: password,
        );
        if (state.cartItems.isNotEmpty) {
          await _repo.mergeGuestCart(state.cartItems);
        }
        await _applyAccount(
          account,
          welcome: 'Account created! Welcome to BFC.',
        );
      } else {
        await _applyAccount(
          CustomerAccount(fullName: fullName, email: email, phone: phone),
          welcome: 'Account created! Welcome to BFC. (demo)',
        );
      }
    } catch (error) {
      final message = _cleanAuthError(error);
      state = state.copyWith(
        authBusy: false,
        authError: message,
        snackbarMessage: message,
      );
    }
  }

  Future<void> registerMerchant({
    required String ownerName,
    required String email,
    required String phone,
    required String password,
    required String cnic,
    required String businessName,
    required String businessType,
    required String city,
    required String areaName,
    required String address,
    required double lat,
    required double lng,
    required String openingTime,
    required String closingTime,
    required String notes,
  }) async {
    if (state.authBusy) return;
    state = state.copyWith(authBusy: true, clearAuthFeedback: true);
    try {
      if (_repo.isConfigured) {
        if (state.account != null) {
          await _repo.signOut();
          state = state.copyWith(clearAccount: true);
        }
        final account = await _repo.registerMerchantApplication(
          ownerName: ownerName,
          email: email,
          phone: phone,
          password: password,
          cnic: cnic,
          businessName: businessName,
          businessType: businessType,
          city: city,
          areaName: areaName,
          address: address,
          lat: lat,
          lng: lng,
          openingTime: openingTime,
          closingTime: closingTime,
          notes: notes,
        );
        await _applyAccount(
          account,
          welcome: 'Business registration submitted. Super Admin will verify your details before dashboard actions unlock.',
        );
      } else {
        await _applyAccount(
          CustomerAccount(
            fullName: ownerName,
            email: email,
            phone: phone,
            role: UserRole.merchant,
            merchantId: 'demo_pending_merchant',
          ),
          welcome: 'Business registration submitted (demo).',
        );
        state = state.copyWith(
          merchantProfile: const MerchantProfile(
            id: 'demo_pending_merchant',
            name: 'Pending kitchen',
            publicDisplayLabel: 'Pending kitchen',
            address: '',
            avgPrepMinutes: 25,
            isActive: false,
            isOpenNow: false,
            acceptingOrders: false,
            scheduleConfigured: false,
            status: 'PENDING',
          ),
        );
      }
    } catch (error) {
      final message = _cleanAuthError(error);
      state = state.copyWith(
        authBusy: false,
        authError: message,
        snackbarMessage: message,
      );
    }
  }

  bool get merchantActionsLocked {
    final profile = state.merchantProfile;
    if (state.account?.role != UserRole.merchant) return false;
    if (profile == null) return true;
    return !profile.isApproved;
  }

  Future<void> requestPasswordReset(String email) async {
    if (email.trim().isEmpty) {
      showMessage('Please enter your email address first.');
      return;
    }
    try {
      if (_repo.isConfigured) {
        await _repo.requestPasswordReset(email);
        state = state.copyWith(
          authNotice: 'Password reset link sent to ${email.trim()}.',
          snackbarMessage: 'Password reset link sent to ${email.trim()}.',
        );
      } else {
        showMessage(
          'Demo mode: reset instructions would be sent to ${email.trim()}.',
        );
      }
    } catch (error) {
      state = state.copyWith(
        authError: userFacingError(error),
        snackbarMessage: userFacingError(error),
      );
    }
  }

  Future<void> _persistDemoSession() async {
    final account = state.account;
    if (account == null || _repo.isConfigured) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_demoEmailKey, account.email);
      await prefs.setString(_demoRoleKey, account.role.wire);
      await prefs.setString(_demoNameKey, account.fullName);
    } catch (_) {}
  }

  Future<void> _restoreDemoSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final email = prefs.getString(_demoEmailKey);
      final role = prefs.getString(_demoRoleKey);
      final name = prefs.getString(_demoNameKey);
      if (email == null || email.isEmpty || role == null) return;
      await _applyAccount(
        CustomerAccount(
          fullName: (name == null || name.isEmpty) ? email : name,
          email: email,
          phone: '',
          role: UserRoleX.parse(role),
        ),
        welcome: null,
      );
    } catch (_) {}
  }

  Future<void> _restoreRiderUnlock() async {
    final riderId = state.account?.riderId;
    if (state.account?.role != UserRole.rider || riderId == null) {
      state = state.copyWith(riderAccessUnlocked: false);
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final unlockedId = prefs.getString(_riderUnlockKey);
      state = state.copyWith(riderAccessUnlocked: unlockedId == riderId);
    } catch (_) {
      state = state.copyWith(riderAccessUnlocked: false);
    }
  }

  Future<void> _persistRiderUnlock(String riderId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_riderUnlockKey, riderId);
    } catch (_) {}
  }

  Future<void> _clearRiderUnlock() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_riderUnlockKey);
    } catch (_) {}
  }

  Future<void> _clearDemoSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_demoEmailKey);
      await prefs.remove(_demoRoleKey);
      await prefs.remove(_demoNameKey);
    } catch (_) {}
  }

  Future<void> logout() async {
    await _push.unregister();
    await _clearDemoSession();
    await _clearRiderUnlock();
    await _firebaseAdmin.signOut();
    await _repo.signOut();
    state = AppState(
      splashDone: true,
      sessionReady: true,
      onboardingDone: state.onboardingDone,
      isLive: state.isLive,
      backendStatusLabel: state.backendStatusLabel,
      categories: state.categories,
      products: state.products,
      offers: state.offers,
      deliveryAreas: state.deliveryAreas,
      selectedLocation: state.selectedLocation,
      orders: state.isLive ? const [] : DemoCatalog.seedOrders(),
      notifications: state.isLive ? const [] : DemoCatalog.notifications,
      locationReady: state.locationReady,
      gpsPinConfirmed: state.gpsPinConfirmed,
      gpsLat: state.gpsLat,
      gpsLng: state.gpsLng,
      gpsAddressLabel: state.gpsAddressLabel,
    );
  }

  Future<void> _applyAccount(CustomerAccount account, {String? welcome}) async {
    state = state.copyWith(
      account: account,
      authBusy: false,
      snackbarMessage: welcome,
      notifications: state.isLive ? const [] : state.notifications,
    );
    unawaited(_push.registerForAccount());
    if (account.role == UserRole.merchant) {
      unawaited(OrderAlarmService.instance.syncMerchantToken());
    }
    if (!_repo.isConfigured) return;
    try {
      if (account.role == UserRole.customer) {
        final addresses = await _repo.fetchAddresses();
        final orders = await _repo.fetchMyOrders();
        final notifications = await _repo.fetchNotifications();
        LoyaltySummary? loyalty;
        try {
          loyalty = await _repo.fetchLoyaltySummary();
        } catch (_) {}
        List<PaymentAccount> accounts = const [];
        try {
          accounts = await _repo.fetchPaymentAccounts();
        } catch (_) {}
        var supportWhatsApp = '';
        try {
          supportWhatsApp = await _repo.fetchSupportWhatsAppNumber();
        } catch (_) {}
        state = state.copyWith(
          addresses: addresses,
          selectedAddressId: addresses.isEmpty
              ? null
              : addresses
                    .firstWhere(
                      (item) => item.isDefault,
                      orElse: () => addresses.first,
                    )
                    .id,
          clearSelectedAddressId: addresses.isEmpty,
          orders: orders,
          notifications: notifications,
          loyalty: loyalty,
          paymentAccounts: checkoutVisiblePaymentAccounts(accounts),
          supportWhatsAppNumber: supportWhatsApp,
          selectedPaymentProvider:
              state.selectedPaymentProvider ??
              checkoutVisiblePaymentAccounts(accounts).first.providerId,
          selectedPaymentMethod: loyalty?.codEligible == true
              ? state.selectedPaymentMethod
              : 'PREPAID',
        );
      } else if (account.role == UserRole.merchant &&
          account.merchantId != null) {
        await refreshMerchant();
      } else if (account.role == UserRole.rider && account.riderId != null) {
        await refreshRider();
        await refreshNotifications();
      }
    } catch (error) {
      state = state.copyWith(
        snackbarMessage: userFacingError(error),
        notifications: state.isLive ? const [] : state.notifications,
      );
    }
  }

  void markPendingCheckout() {
    state = state.copyWith(pendingCheckoutAfterAuth: true);
  }

  void selectAddress(String id) {
    state = state.copyWith(selectedAddressId: id);
  }

  void selectPaymentMethod(String method) {
    if (method == 'COD' &&
        state.loyalty != null &&
        !state.loyalty!.codEligible) {
      showMessage(
        'Cash on Delivery is available only for verified eligible customers.',
      );
      return;
    }
    state = state.copyWith(selectedPaymentMethod: method);
  }

  void applyRewardCode(String code) {
    state = state.copyWith(appliedRewardCode: code.trim());
  }

  void updateInstructions(String value) {
    state = state.copyWith(deliveryInstructions: value);
  }

  Future<CustomerOrder?> placeOrder() async {
    if (state.account == null) {
      markPendingCheckout();
      showMessage('Please sign in or create an account to place your order');
      return null;
    }
    if (state.cartItems.isEmpty) {
      showMessage('Your cart is empty');
      return null;
    }
    if (!state.useCustomDelivery) {
      final located = await captureCustomerLocation();
      if (!located) {
        _blockCheckoutWithWhatsApp(
          state.locationError ?? 'Turn on location before placing this order.',
        );
        return null;
      }
    }
    final lat = state.deliveryLat;
    final lng = state.deliveryLng;
    if (lat == null || lng == null) {
      _blockCheckoutWithWhatsApp(
        'Set a delivery location before placing this order.',
      );
      return null;
    }
    state = state.copyWith(placingOrder: true, clearCheckoutRestriction: true);
    try {
      if (_repo.isConfigured) {
        final area = state.selectedArea;
        if (area == null) {
          throw StateError('Select a delivery area');
        }
        final validation = await _repo.validateCheckout(
          area: area,
          items: state.cartItems,
          rewardCode: state.appliedRewardCode,
          lat: lat,
          lng: lng,
        );
        if (!validation.eligible) {
          throw StateError(
            checkoutRestrictionMessage(
              validation: CheckoutValidationLike(
                eligible: validation.eligible,
                reason: validation.reason,
                message: validation.message,
              ),
            ),
          );
        }
        final order = await _repo.placeOrder(
          prepaid: state.selectedPaymentMethod != 'COD',
          area: area,
          fullAddress: orderLocationAddress(),
          contactPhone: state.account!.phone,
          instructions: state.deliveryInstructions,
          items: state.cartItems,
          rewardCode: state.appliedRewardCode,
          lat: lat,
          lng: lng,
        );
        state = state.copyWith(
          placingOrder: false,
          cartItems: const [],
          orders: [order, ...state.orders],
        );
        await _repo.clearCart();
        unawaited(refreshNotifications());
        return order;
      }

      throw StateError(
        'The order could not be confirmed. Check My Orders before placing it again.',
      );
    } catch (error) {
      _blockCheckoutWithWhatsApp(checkoutRestrictionMessage(error: error));
      return null;
    }
  }

  void _blockCheckoutWithWhatsApp(String reason) {
    final message = checkoutRestrictionMessage(error: reason);
    if (!checkoutFailureNeedsWhatsApp(message)) {
      state = state.copyWith(placingOrder: false, snackbarMessage: message);
      return;
    }
    state = state.copyWith(placingOrder: false, checkoutRestriction: message);
  }

  void clearCheckoutRestriction() {
    state = state.copyWith(clearCheckoutRestriction: true);
  }

  Future<void> refreshSupportWhatsApp() async {
    if (!_repo.isConfigured) return;
    try {
      final number = await _repo.fetchSupportWhatsAppNumber();
      state = state.copyWith(supportWhatsAppNumber: number);
    } catch (_) {}
  }

  Future<void> refreshPaymentAccounts() async {
    List<PaymentAccount> accounts = const [];
    try {
      accounts = await _repo.fetchPaymentAccounts();
    } catch (_) {}
    final visible = checkoutVisiblePaymentAccounts(accounts);
    final selected = state.selectedPaymentProvider;
    state = state.copyWith(
      paymentAccounts: visible,
      selectedPaymentProvider:
          selected != null &&
              visible.any((account) => account.providerId == selected)
          ? selected
          : visible.first.providerId,
    );
  }

  Future<void> refreshOrders() async {
    if (!_repo.isConfigured || state.account?.role != UserRole.customer) return;
    try {
      state = state.copyWith(orders: await _repo.fetchMyOrders());
      await refreshNotifications();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> refreshNotifications() async {
    final role = state.account?.role;
    if (!_repo.isConfigured || role == null || role == UserRole.superAdmin) {
      return;
    }
    try {
      state = state.copyWith(notifications: await _repo.fetchNotifications());
    } catch (_) {}
  }

  Future<void> refreshMerchantLiveOrders() async {
    final merchantId = state.account?.merchantId;
    if (!_repo.isConfigured || merchantId == null) return;
    try {
      final profile = await _repo.fetchMerchantProfile(merchantId);
      final orders = await _repo.fetchMerchantOrders(merchantId);
      state = state.copyWith(merchantProfile: profile, merchantOrders: orders);
    } catch (_) {}
  }

  Future<void> refreshMerchant() async {
    final merchantId = state.account?.merchantId;
    if (!_repo.isConfigured || merchantId == null) return;
    try {
      final profile = await _repo.fetchMerchantProfile(merchantId);
      final orders = await _repo.fetchMerchantOrders(merchantId);
      List<MerchantDeal> deals = const [];
      List<MerchantProductPrice> products = const [];
      List<MerchantCatalogProduct> catalog = const [];
      List<MerchantRiderAccount> riders = const [];
      List<MerchantDeliveryAreaChoice> areas = const [];
      List<MerchantPayoutSummary> payouts = const [];
      List<MerchantImprovementInstruction> instructions = const [];
      try {
        deals = await _repo.fetchMerchantDeals();
      } catch (_) {}
      try {
        products = await _repo.fetchMerchantProducts(merchantId, {
          for (final product in state.products) product.id: product.name,
        });
      } catch (_) {}
      try {
        catalog = await _repo.fetchMerchantCatalogProducts();
      } catch (_) {}
      try {
        riders = await _repo.fetchMerchantRiders();
      } catch (_) {}
      try {
        areas = await _repo.fetchMerchantDeliveryAreas();
      } catch (_) {}
      try {
        payouts = await _repo.fetchMerchantPayouts();
      } catch (_) {}
      try {
        instructions = await _repo.fetchMerchantInstructions();
      } catch (_) {}
      List<AppNotification> notifications = state.notifications;
      try {
        notifications = await _repo.fetchNotifications();
      } catch (_) {}
      state = state.copyWith(
        merchantProfile: profile,
        merchantOrders: orders,
        merchantDeals: deals,
        merchantProducts: products,
        merchantCatalog: catalog,
        merchantRiders: riders,
        merchantAreas: areas,
        merchantPayouts: payouts,
        merchantInstructions: instructions,
        notifications: notifications,
      );
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> merchantAction(String orderUuid, String action) async {
    if (merchantActionsLocked) {
      showMessage(
        'Your kitchen is awaiting Super Admin approval. Dashboard actions stay locked until verification.',
      );
      return;
    }
    try {
      await OrderAlarmService.instance.stop();
      await _repo.merchantOrderAction(orderUuid, action);
      await refreshMerchant();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<Map<String, dynamic>> loadMerchantAvailability() async {
    if (!_repo.isConfigured) return const {};
    try {
      return await _repo.fetchMerchantAvailabilityState();
    } catch (error) {
      showMessage(userFacingError(error));
      return const {};
    }
  }

  Future<bool> saveMerchantWeeklySchedule(
    List<Map<String, dynamic>> days,
  ) async {
    if (merchantActionsLocked) {
      showMessage(
        'Your kitchen is awaiting Super Admin approval. Dashboard actions stay locked until verification.',
      );
      return false;
    }
    try {
      await _repo.saveMerchantWeeklySchedule(days);
      await refreshMerchant();
      showMessage('Weekly schedule saved');
      return true;
    } catch (error) {
      showMessage(userFacingError(error));
      return false;
    }
  }

  Future<void> setMerchantAccepting(bool accepting) async {
    if (merchantActionsLocked) {
      showMessage(
        'Your kitchen is awaiting Super Admin approval. Dashboard actions stay locked until verification.',
      );
      return;
    }
    try {
      await _repo.setMerchantAcceptingOrders(accepting);
      await refreshMerchant();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> refreshRider() async {
    final riderId = state.account?.riderId;
    if (!_repo.isConfigured || riderId == null) return;
    try {
      final profile = await _repo.fetchRiderProfile(riderId);
      if (!state.riderAccessUnlocked || profile?.hasAllocatedId != true) {
        state = state.copyWith(
          riderProfile: profile,
          riderOffers: const [],
          riderOrders: const [],
        );
        return;
      }
      state = state.copyWith(
        riderProfile: profile,
        riderOffers: await _repo.fetchRiderOffers(),
        riderOrders: await _repo.fetchRiderOrders(riderId),
      );
      await refreshNotifications();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<String?> unlockRiderAccess({
    required String merchantId,
    required String riderCode,
  }) async {
    final riderId = state.account?.riderId;
    if (riderId == null) return 'Sign in as a rider first.';
    final enteredMerchant = merchantId.trim();
    final enteredCode = riderCode.trim();
    if (enteredMerchant.isEmpty || enteredCode.isEmpty) {
      return 'Enter the merchant ID and rider ID provided by your kitchen.';
    }
    try {
      var profile = state.riderProfile;
      profile ??= await _repo.fetchRiderProfile(riderId);
      if (profile != null) {
        state = state.copyWith(riderProfile: profile);
      }
      if (profile == null || !profile.hasAllocatedId) {
        return 'Your kitchen has not allocated a rider ID yet. Ask the merchant to finish your registration.';
      }
      final expectedMerchant =
          (profile.merchantId ?? state.account?.merchantId ?? '').trim();
      if (expectedMerchant.isEmpty ||
          enteredMerchant.toLowerCase() != expectedMerchant.toLowerCase() ||
          enteredCode.toLowerCase() != profile.riderCode.trim().toLowerCase()) {
        return 'Those IDs do not match this rider account.';
      }
      await _repo.confirmRiderAccess(
        merchantId: enteredMerchant,
        riderCode: enteredCode,
      );
      await _persistRiderUnlock(riderId);
      state = state.copyWith(riderAccessUnlocked: true);
      await refreshRider();
      return null;
    } catch (error) {
      return userFacingError(error);
    }
  }

  bool get _riderOrdersAllowed =>
      state.riderAccessUnlocked && state.riderProfile?.hasAllocatedId == true;

  Future<void> toggleRiderOnline(bool online) async {
    if (!_riderOrdersAllowed) {
      showMessage(
        'Enter your merchant ID and rider ID before receiving orders.',
      );
      return;
    }
    try {
      await _repo.toggleRiderOnline(online);
      await refreshRider();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> acceptOffer(String offerId) async {
    if (!_riderOrdersAllowed) {
      showMessage(
        'Enter your merchant ID and rider ID before accepting orders.',
      );
      return;
    }
    try {
      await _repo.acceptRiderOffer(offerId);
      await refreshRider();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> declineOffer(String offerId) async {
    if (!_riderOrdersAllowed) {
      showMessage(
        'Enter your merchant ID and rider ID before receiving orders.',
      );
      return;
    }
    try {
      await _repo.declineRiderOffer(offerId);
      await refreshRider();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> riderAction(String orderUuid, String action) async {
    try {
      await _repo.riderOrderAction(orderUuid, action);
      await refreshRider();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> recordCod(
    String orderUuid,
    int amount, {
    String outcome = 'FULL',
    String notes = '',
  }) async {
    try {
      await _repo.recordCodCollection(
        orderUuid,
        amount,
        outcome: outcome,
        notes: notes,
      );
      await refreshRider();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> confirmGps() => useCurrentGpsDelivery();

  Future<void> addAddress(String label, String fullAddress) async {
    final area = state.selectedArea;
    if (fullAddress.trim().length < 3) {
      showMessage('Enter a complete house, street, and sector.');
      return;
    }
    try {
      if (_repo.isConfigured) {
        if (area == null) throw StateError('Select a delivery area');
        final saved = await _repo.saveAddress(
          label: label,
          fullAddress: fullAddress,
          area: area,
          lat: state.gpsLat,
          lng: state.gpsLng,
        );
        state = state.copyWith(
          addresses: [...state.addresses, saved],
          snackbarMessage: 'Address saved',
        );
      } else {
        final saved = SavedAddress(
          id: 'addr_${state.addresses.length + 1}',
          label: label.trim().isEmpty ? 'Home' : label.trim(),
          fullAddress: fullAddress.trim(),
          area: state.selectedLocation,
          isDefault: state.addresses.isEmpty,
        );
        state = state.copyWith(
          addresses: [...state.addresses, saved],
          snackbarMessage: 'Address saved (demo)',
        );
      }
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> deleteAddress(String addressId) async {
    try {
      if (_repo.isConfigured) {
        await _repo.deleteAddress(addressId);
      }
      final next = state.addresses
          .where((item) => item.id != addressId)
          .toList();
      state = state.copyWith(
        addresses: next,
        selectedAddressId: next.isEmpty
            ? state.selectedAddressId
            : next.first.id,
      );
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> setDefaultAddress(String addressId) async {
    try {
      if (_repo.isConfigured) {
        await _repo.setDefaultAddress(addressId);
      }
      state = state.copyWith(
        selectedAddressId: addressId,
        addresses: [
          for (final address in state.addresses)
            SavedAddress(
              id: address.id,
              label: address.label,
              fullAddress: address.fullAddress,
              area: address.area,
              gpsConfirmed: address.gpsConfirmed,
              isDefault: address.id == addressId,
              areaId: address.areaId,
              lat: address.lat,
              lng: address.lng,
            ),
        ],
      );
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> submitPartnerOnboarding({
    required String kitchenName,
    required String city,
    required String areaName,
    required String address,
    required String contactPhone,
    required String notes,
  }) async {
    try {
      if (_repo.isConfigured) {
        await _repo.submitMerchantOnboarding(
          kitchenName: kitchenName,
          city: city,
          areaName: areaName,
          address: address,
          contactPhone: contactPhone,
          notes: notes,
        );
        state = state.copyWith(
          onboardingRequests: await _repo.fetchMyOnboardingRequests(),
          snackbarMessage: 'Partner kitchen application submitted',
        );
      } else {
        state = state.copyWith(
          onboardingRequests: [
            MerchantOnboardingRequest(
              id: 'demo_onboarding',
              kitchenName: kitchenName,
              status: 'PENDING',
            ),
            ...state.onboardingRequests,
          ],
          snackbarMessage: 'Partner kitchen application submitted (demo)',
        );
      }
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> submitSupplyPrice({
    required String productId,
    int? standardPkr,
    int? halfPkr,
    int? fullPkr,
    bool? outOfStock,
  }) async {
    try {
      if (_repo.isConfigured) {
        await _repo.submitSupplyPrice(
          productId: productId,
          standardPkr: standardPkr,
          halfPkr: halfPkr,
          fullPkr: fullPkr,
          outOfStock: outOfStock,
        );
        await refreshMerchant();
        showMessage('Supply price submitted for Super Admin review.');
      } else {
        showMessage('Supply prices submitted for Super Admin review.');
      }
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> respondToInstruction({
    required String instructionId,
    required String status,
    required String correctiveAction,
  }) async {
    try {
      if (_repo.isConfigured) {
        await _repo.respondToInstruction(
          instructionId: instructionId,
          status: status,
          correctiveAction: correctiveAction,
        );
        await refreshMerchant();
      }
      showMessage('Feedback response saved');
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  void advanceDemoOrder(String orderId) {
    const sequence = [
      OrderStatus.placed,
      OrderStatus.merchantAccepted,
      OrderStatus.preparing,
      OrderStatus.readyForPickup,
      OrderStatus.riderAssigned,
      OrderStatus.pickedUp,
      OrderStatus.onTheWay,
      OrderStatus.delivered,
    ];
    state = state.copyWith(
      orders: [
        for (final order in state.orders)
          if (order.orderId == orderId && order.dbOrderUuid == null)
            CustomerOrder(
              orderId: order.orderId,
              createdAtLabel: order.createdAtLabel,
              items: order.items,
              subtotalPkr: order.subtotalPkr,
              deliveryFeePkr: order.deliveryFeePkr,
              discountPkr: order.discountPkr,
              totalPkr: order.totalPkr,
              deliveryAddress: order.deliveryAddress,
              contactPhone: order.contactPhone,
              paymentMethod: order.paymentMethod,
              status:
                  sequence[(sequence.indexOf(order.status) + 1).clamp(
                    0,
                    sequence.length - 1,
                  )],
              assignedKitchenLabel: order.assignedKitchenLabel,
              estimatedDelivery: order.estimatedDelivery,
              riderName: order.status.index >= OrderStatus.riderAssigned.index
                  ? 'BFC Rider'
                  : order.riderName,
              riderCode: order.riderCode,
              dbOrderUuid: order.dbOrderUuid,
              paymentStatus: order.paymentStatus,
              hasAssignedRider:
                  order.status.index >= OrderStatus.riderAssigned.index,
              unpaidRiskFlag: order.unpaidRiskFlag,
              unpaidRiskLabel: order.unpaidRiskLabel,
              provisionalMerchantWarning: order.provisionalMerchantWarning,
            )
          else
            order,
      ],
    );
  }

  Future<void> markNotificationsRead() async {
    state = state.copyWith(
      notifications: [
        for (final item in state.notifications)
          AppNotification(
            id: item.id,
            title: item.title,
            body: item.body,
            timeAgo: item.timeAgo,
            type: item.type,
            category: item.category,
            priority: item.priority,
            relatedOrderId: item.relatedOrderId,
            actionScreen: item.actionScreen,
            actionOrderCode: item.actionOrderCode,
          ),
      ],
    );
    if (_repo.isConfigured) {
      try {
        await _repo.markAllNotificationsRead();
      } catch (_) {}
    }
  }

  void selectPaymentProvider(String providerId) {
    state = state.copyWith(selectedPaymentProvider: providerId);
  }

  void updateTxnRef(String value) {
    state = state.copyWith(paymentTxnRef: value);
  }

  Future<void> submitPaymentProof(String orderUuid) async {
    if (state.paymentTxnRef.trim().isEmpty) {
      showMessage(
        'Enter the transaction ID, or send the payment screenshot on WhatsApp.',
      );
      return;
    }
    try {
      await _repo.submitPaymentProof(
        orderId: orderUuid,
        providerId: () {
          final selected = (state.selectedPaymentProvider ?? '').trim();
          return selected.isEmpty ? 'JAZZCASH' : selected;
        }(),
        txnRef: state.paymentTxnRef,
        evidencePath: state.paymentEvidencePath,
      );
      showMessage('Payment proof submitted for verification');
      await refreshOrders();
      await refreshNotifications();
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }

  Future<void> updateProfile(String name, String phone) async {
    try {
      if (_repo.isConfigured) {
        final account = await _repo.updateProfile(name, phone);
        state = state.copyWith(
          account: account,
          snackbarMessage: 'Profile updated',
        );
      } else if (state.account != null) {
        state = state.copyWith(
          account: CustomerAccount(
            fullName: name,
            email: state.account!.email,
            phone: phone,
            role: state.account!.role,
          ),
          snackbarMessage: 'Profile updated (demo)',
        );
      }
    } catch (error) {
      showMessage(userFacingError(error));
    }
  }
}
