import '../core/location/area_matcher.dart';
import '../data/demo/demo_catalog.dart';
import '../domain/models/bfc_models.dart';

class AppState {
  const AppState({
    this.splashDone = false,
    this.sessionReady = false,
    this.riderAccessUnlocked = false,
    this.onboardingDone = false,
    this.isLive = false,
    this.backendStatusLabel = 'Offline demo • Add SUPABASE_ANON_KEY',
    this.selectedLocation = 'Satellite Town, Rawalpindi',
    this.categories = DemoCatalog.categories,
    this.products = DemoCatalog.products,
    this.offers = DemoCatalog.offers,
    this.relationships = DemoCatalog.relationships,
    this.deliveryAreas = DemoCatalog.deliveryAreas,
    this.cartItems = const [],
    this.account,
    this.addresses = const [],
    this.selectedAddressId,
    this.orders = const [],
    this.notifications = DemoCatalog.notifications,
    this.snackbarMessage,
    this.authBusy = false,
    this.authError,
    this.authNotice,
    this.pendingCheckoutAfterAuth = false,
    this.placingOrder = false,
    this.checkoutRestriction,
    this.supportWhatsAppNumber,
    this.selectedPaymentMethod = 'PREPAID',
    this.appliedRewardCode,
    this.deliveryInstructions = '',
    this.loyalty,
    this.paymentAccounts = const [],
    this.promotions = const [],
    this.merchantProfile,
    this.merchantOrders = const [],
    this.merchantDeals = const [],
    this.merchantProducts = const [],
    this.merchantCatalog = const [],
    this.merchantRiders = const [],
    this.merchantAreas = const [],
    this.merchantPayouts = const [],
    this.merchantInstructions = const [],
    this.riderProfile,
    this.riderOffers = const [],
    this.riderOrders = const [],
    this.selectedPaymentProvider,
    this.paymentTxnRef = '',
    this.paymentEvidencePath,
    this.gpsPinConfirmed = false,
    this.locationReady = false,
    this.locationBusy = false,
    this.locationError,
    this.locationServiceDisabled = false,
    this.locationPermanentlyDenied = false,
    this.gpsLat,
    this.gpsLng,
    this.gpsAddressLabel = '',
    this.useCustomDelivery = false,
    this.customDeliveryLat,
    this.customDeliveryLng,
    this.customDeliveryLabel = '',
    this.deliveryLandmark = '',
    this.onboardingRequests = const [],
  });

  final bool splashDone;
  final bool sessionReady;
  final bool riderAccessUnlocked;
  final bool onboardingDone;
  final bool isLive;
  final String backendStatusLabel;
  final String selectedLocation;
  final List<FoodCategory> categories;
  final List<Product> products;
  final List<SpecialOffer> offers;
  final List<CategoryRelationshipRule> relationships;
  final List<DeliveryArea> deliveryAreas;
  final List<CartItem> cartItems;
  final CustomerAccount? account;
  final List<SavedAddress> addresses;
  final String? selectedAddressId;
  final List<CustomerOrder> orders;
  final List<AppNotification> notifications;
  final String? snackbarMessage;
  final bool authBusy;
  final String? authError;
  final String? authNotice;
  final bool pendingCheckoutAfterAuth;
  final bool placingOrder;
  final String? checkoutRestriction;
  final String? supportWhatsAppNumber;
  final String selectedPaymentMethod;
  final String? appliedRewardCode;
  final String deliveryInstructions;
  final LoyaltySummary? loyalty;
  final List<PaymentAccount> paymentAccounts;
  final List<LocationPromotionDeal> promotions;
  final MerchantProfile? merchantProfile;
  final List<CustomerOrder> merchantOrders;
  final List<MerchantDeal> merchantDeals;
  final List<MerchantProductPrice> merchantProducts;
  final List<MerchantCatalogProduct> merchantCatalog;
  final List<MerchantRiderAccount> merchantRiders;
  final List<MerchantDeliveryAreaChoice> merchantAreas;
  final List<MerchantPayoutSummary> merchantPayouts;
  final List<MerchantImprovementInstruction> merchantInstructions;
  final RiderProfile? riderProfile;
  final List<RiderDeliveryOffer> riderOffers;
  final List<CustomerOrder> riderOrders;
  final String? selectedPaymentProvider;
  final String paymentTxnRef;
  final String? paymentEvidencePath;
  final bool gpsPinConfirmed;
  final bool locationReady;
  final bool locationBusy;
  final String? locationError;
  final bool locationServiceDisabled;
  final bool locationPermanentlyDenied;
  final double? gpsLat;
  final double? gpsLng;
  final String gpsAddressLabel;
  final bool useCustomDelivery;
  final double? customDeliveryLat;
  final double? customDeliveryLng;
  final String customDeliveryLabel;
  final String deliveryLandmark;
  final List<MerchantOnboardingRequest> onboardingRequests;

  double? get deliveryLat => useCustomDelivery ? customDeliveryLat : gpsLat;

  double? get deliveryLng => useCustomDelivery ? customDeliveryLng : gpsLng;

  String get deliveryAddressLabel {
    if (useCustomDelivery && customDeliveryLabel.trim().isNotEmpty) {
      return customDeliveryLabel.trim();
    }
    if (gpsAddressLabel.trim().isNotEmpty) return gpsAddressLabel.trim();
    return selectedLocation;
  }

  bool get hasDeliveryPin => deliveryLat != null && deliveryLng != null;

  int get cartCount => cartItems.fold(0, (sum, item) => sum + item.quantity);
  int get cartSubtotal =>
      cartItems.fold(0, (sum, item) => sum + item.lineTotalPkr);
  int get deliveryFee {
    final area = selectedArea;
    if (area == null) return cartSubtotal >= 1500 ? 0 : 100;
    return cartSubtotal >= area.freeDeliveryThresholdPkr
        ? 0
        : area.deliveryFeePkr;
  }

  int get cartTotal => cartSubtotal + deliveryFee;
  int get unreadNotifications =>
      notifications.where((item) => item.isUnread).length;
  int get activeOrdersCount => orders.where((item) => item.isActive).length;

  DeliveryArea? get selectedArea {
    final areas = [
      for (final area in deliveryAreas)
        if (area.id != 'area_satellite' || deliveryAreas.length == 1) area,
    ];
    final usable = areas.isEmpty ? deliveryAreas : areas;
    if (usable.length == 1 && usable.first.id == 'area_satellite' && isLive) {
      return null;
    }
    final lat = deliveryLat;
    final lng = deliveryLng;
    if (lat != null && lng != null && usable.isNotEmpty) {
      return nearestDeliveryArea(usable, lat, lng);
    }
    for (final area in usable) {
      if (area.displayLabel == selectedLocation) return area;
    }
    return null;
  }

  SavedAddress? get selectedAddress {
    if (selectedAddressId == null) return null;
    for (final address in addresses) {
      if (address.id == selectedAddressId) return address;
    }
    return null;
  }

  AppState copyWith({
    bool? splashDone,
    bool? sessionReady,
    bool? riderAccessUnlocked,
    bool? onboardingDone,
    bool? isLive,
    String? backendStatusLabel,
    String? selectedLocation,
    List<FoodCategory>? categories,
    List<Product>? products,
    List<SpecialOffer>? offers,
    List<CategoryRelationshipRule>? relationships,
    List<DeliveryArea>? deliveryAreas,
    List<CartItem>? cartItems,
    CustomerAccount? account,
    bool clearAccount = false,
    List<SavedAddress>? addresses,
    String? selectedAddressId,
    bool clearSelectedAddressId = false,
    List<CustomerOrder>? orders,
    List<AppNotification>? notifications,
    String? snackbarMessage,
    bool clearSnackbar = false,
    bool? authBusy,
    String? authError,
    String? authNotice,
    bool clearAuthFeedback = false,
    bool? pendingCheckoutAfterAuth,
    bool? placingOrder,
    String? checkoutRestriction,
    bool clearCheckoutRestriction = false,
    String? supportWhatsAppNumber,
    String? selectedPaymentMethod,
    String? appliedRewardCode,
    String? deliveryInstructions,
    LoyaltySummary? loyalty,
    List<PaymentAccount>? paymentAccounts,
    List<LocationPromotionDeal>? promotions,
    MerchantProfile? merchantProfile,
    List<CustomerOrder>? merchantOrders,
    List<MerchantDeal>? merchantDeals,
    List<MerchantProductPrice>? merchantProducts,
    List<MerchantCatalogProduct>? merchantCatalog,
    List<MerchantRiderAccount>? merchantRiders,
    List<MerchantDeliveryAreaChoice>? merchantAreas,
    List<MerchantPayoutSummary>? merchantPayouts,
    List<MerchantImprovementInstruction>? merchantInstructions,
    RiderProfile? riderProfile,
    List<RiderDeliveryOffer>? riderOffers,
    List<CustomerOrder>? riderOrders,
    String? selectedPaymentProvider,
    String? paymentTxnRef,
    String? paymentEvidencePath,
    bool? gpsPinConfirmed,
    bool? locationReady,
    bool? locationBusy,
    String? locationError,
    bool clearLocationError = false,
    bool? locationServiceDisabled,
    bool? locationPermanentlyDenied,
    double? gpsLat,
    double? gpsLng,
    String? gpsAddressLabel,
    bool? useCustomDelivery,
    double? customDeliveryLat,
    double? customDeliveryLng,
    String? customDeliveryLabel,
    bool clearCustomDelivery = false,
    String? deliveryLandmark,
    List<MerchantOnboardingRequest>? onboardingRequests,
  }) {
    return AppState(
      splashDone: splashDone ?? this.splashDone,
      sessionReady: sessionReady ?? this.sessionReady,
      riderAccessUnlocked: riderAccessUnlocked ?? this.riderAccessUnlocked,
      onboardingDone: onboardingDone ?? this.onboardingDone,
      isLive: isLive ?? this.isLive,
      backendStatusLabel: backendStatusLabel ?? this.backendStatusLabel,
      selectedLocation: selectedLocation ?? this.selectedLocation,
      categories: categories ?? this.categories,
      products: products ?? this.products,
      offers: offers ?? this.offers,
      relationships: relationships ?? this.relationships,
      deliveryAreas: deliveryAreas ?? this.deliveryAreas,
      cartItems: cartItems ?? this.cartItems,
      account: clearAccount ? null : (account ?? this.account),
      addresses: addresses ?? this.addresses,
      selectedAddressId: clearSelectedAddressId
          ? null
          : (selectedAddressId ?? this.selectedAddressId),
      orders: orders ?? this.orders,
      notifications: notifications ?? this.notifications,
      snackbarMessage: clearSnackbar
          ? null
          : (snackbarMessage ?? this.snackbarMessage),
      authBusy: authBusy ?? this.authBusy,
      authError: clearAuthFeedback ? null : (authError ?? this.authError),
      authNotice: clearAuthFeedback ? null : (authNotice ?? this.authNotice),
      pendingCheckoutAfterAuth:
          pendingCheckoutAfterAuth ?? this.pendingCheckoutAfterAuth,
      placingOrder: placingOrder ?? this.placingOrder,
      checkoutRestriction: clearCheckoutRestriction
          ? null
          : (checkoutRestriction ?? this.checkoutRestriction),
      supportWhatsAppNumber:
          supportWhatsAppNumber ?? this.supportWhatsAppNumber,
      selectedPaymentMethod:
          selectedPaymentMethod ?? this.selectedPaymentMethod,
      appliedRewardCode: appliedRewardCode ?? this.appliedRewardCode,
      deliveryInstructions: deliveryInstructions ?? this.deliveryInstructions,
      loyalty: loyalty ?? this.loyalty,
      paymentAccounts: paymentAccounts ?? this.paymentAccounts,
      promotions: promotions ?? this.promotions,
      merchantProfile: merchantProfile ?? this.merchantProfile,
      merchantOrders: merchantOrders ?? this.merchantOrders,
      merchantDeals: merchantDeals ?? this.merchantDeals,
      merchantProducts: merchantProducts ?? this.merchantProducts,
      merchantCatalog: merchantCatalog ?? this.merchantCatalog,
      merchantRiders: merchantRiders ?? this.merchantRiders,
      merchantAreas: merchantAreas ?? this.merchantAreas,
      merchantPayouts: merchantPayouts ?? this.merchantPayouts,
      merchantInstructions: merchantInstructions ?? this.merchantInstructions,
      riderProfile: riderProfile ?? this.riderProfile,
      riderOffers: riderOffers ?? this.riderOffers,
      riderOrders: riderOrders ?? this.riderOrders,
      selectedPaymentProvider:
          selectedPaymentProvider ?? this.selectedPaymentProvider,
      paymentTxnRef: paymentTxnRef ?? this.paymentTxnRef,
      paymentEvidencePath: paymentEvidencePath ?? this.paymentEvidencePath,
      gpsPinConfirmed: gpsPinConfirmed ?? this.gpsPinConfirmed,
      locationReady: locationReady ?? this.locationReady,
      locationBusy: locationBusy ?? this.locationBusy,
      locationError: clearLocationError
          ? null
          : (locationError ?? this.locationError),
      locationServiceDisabled:
          locationServiceDisabled ?? this.locationServiceDisabled,
      locationPermanentlyDenied:
          locationPermanentlyDenied ?? this.locationPermanentlyDenied,
      gpsLat: gpsLat ?? this.gpsLat,
      gpsLng: gpsLng ?? this.gpsLng,
      gpsAddressLabel: gpsAddressLabel ?? this.gpsAddressLabel,
      useCustomDelivery: clearCustomDelivery
          ? false
          : (useCustomDelivery ?? this.useCustomDelivery),
      customDeliveryLat: clearCustomDelivery
          ? null
          : (customDeliveryLat ?? this.customDeliveryLat),
      customDeliveryLng: clearCustomDelivery
          ? null
          : (customDeliveryLng ?? this.customDeliveryLng),
      customDeliveryLabel: clearCustomDelivery
          ? ''
          : (customDeliveryLabel ?? this.customDeliveryLabel),
      deliveryLandmark: deliveryLandmark ?? this.deliveryLandmark,
      onboardingRequests: onboardingRequests ?? this.onboardingRequests,
    );
  }
}
