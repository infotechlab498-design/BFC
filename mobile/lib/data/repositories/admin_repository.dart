import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';
import '../../core/errors/user_facing_error.dart';
import '../../core/firebase/firebase_admin_store.dart';
import '../../core/network/bfc_api_client.dart';
import '../../features/admin/admin_json.dart';

class AdminRepository {
  AdminRepository({
    this.client,
    this.configuredOverride,
    FirebaseAdminStore? firebaseStore,
  }) : _firebase = firebaseStore ?? FirebaseAdminStore();

  final SupabaseClient? client;
  final bool? configuredOverride;
  final FirebaseAdminStore _firebase;

  bool usedFirebaseFallback = false;

  bool get isConfigured => configuredOverride ?? AppConfig.isSupabaseConfigured;

  bool _isAdminWrite(String name) {
    return name.startsWith('admin_upsert_') ||
        name.startsWith('admin_update_') ||
        name.startsWith('admin_set_') ||
        name.startsWith('admin_review_') ||
        name.startsWith('admin_delete_') ||
        name.startsWith('admin_create_') ||
        name.startsWith('admin_reset_') ||
        name.startsWith('admin_approve_');
  }

  /// Live admin reads can come from Supabase or, when that fails, Firebase.
  bool get canLoadLive {
    if (configuredOverride == false) return false;
    if (configuredOverride == true) return true;
    return isConfigured || _firebase.isAvailable;
  }

  SupabaseClient get _client => client ?? Supabase.instance.client;

  void _ensureConfigured() {
    if (!canLoadLive) {
      throw StateError(
        'SUPABASE_ANON_KEY is not configured. Live Super Admin data is unavailable.',
      );
    }
  }

  Future<dynamic> rpc(String name, [Map<String, dynamic>? params]) async {
    _ensureConfigured();
    final args = params ?? const <String, dynamic>{};
    Object? supabaseError;
    if (BfcApiClient.instance.isEnabled) {
      final api = await BfcApiClient.instance.request(
        'POST',
        '/api/admin/rpc',
        body: {'name': name, 'params': args},
      );
      if (api.ok) {
        usedFirebaseFallback = false;
        return api.data;
      }
      if (api.rateLimited) {
        throw StateError(
          api.message.trim().isEmpty
              ? 'Too many requests. Wait a few seconds and try again.'
              : api.message,
        );
      }
      if (!api.unreachable &&
          (api.statusCode == 401 ||
              api.statusCode == 403 ||
              api.statusCode == 400 ||
              _isAdminWrite(name))) {
        throw StateError(api.message);
      }
    }
    if (isConfigured) {
      try {
        final result = await _client.rpc(name, params: params);
        usedFirebaseFallback = false;
        return result;
      } catch (error) {
        supabaseError = error;
        if (_isAdminWrite(name)) {
          throw StateError(userFacingError(error));
        }
      }
    }
    if (_firebase.isAvailable && !_isAdminWrite(name)) {
      try {
        usedFirebaseFallback = true;
        return await _firebase.handle(name, args);
      } catch (_) {
        usedFirebaseFallback = false;
      }
    }
    if (supabaseError != null) {
      throw StateError(userFacingError(supabaseError));
    }
    return const <Map<String, dynamic>>[];
  }

  Future<List<Map<String, dynamic>>> rpcList(
    String name, [
    Map<String, dynamic>? params,
  ]) async {
    return adminRows(await rpc(name, params));
  }

  Future<Map<String, dynamic>> rpcMap(
    String name, [
    Map<String, dynamic>? params,
  ]) async {
    return adminMap(await rpc(name, params));
  }

  static const _accountRpcByEdge = {
    'create-merchant-account': 'admin_create_merchant_account',
    'create-rider-account': 'admin_create_rider_account',
    'admin-reset-password': 'admin_reset_account_password',
  };

  Future<Map<String, dynamic>> invokeEdge(
    String name,
    Map<String, dynamic> body,
  ) async {
    _ensureConfigured();
    final accountRpc = _accountRpcByEdge[name];
    if (!isConfigured) {
      if (accountRpc != null) {
        throw StateError(
          'Creating or resetting accounts requires Supabase. The public project URL is not configured.',
        );
      }
      usedFirebaseFallback = true;
      final created = await _firebase.handle(name, body);
      return adminMap(created);
    }
    if (accountRpc != null) {
      try {
        return await _invokeAccountRpc(accountRpc, body);
      } catch (rpcError) {
        if (!_accountRpcMissing(rpcError)) {
          throw Exception(_accountActionMessage(rpcError, rpcError));
        }
        try {
          return await _invokeEdgeSupabase(name, body);
        } catch (edgeError) {
          throw Exception(_accountActionMessage(edgeError, rpcError));
        }
      }
    }
    try {
      return await _invokeEdgeSupabase(name, body);
    } catch (_) {
      if (!_firebase.isAvailable) rethrow;
      usedFirebaseFallback = true;
      final created = await _firebase.handle(name, body);
      return adminMap(created);
    }
  }

  Future<dynamic> _adminRpcFirst(
    String name, [
    Map<String, dynamic>? params,
  ]) async {
    final args = params ?? const <String, dynamic>{};
    if (BfcApiClient.instance.isEnabled) {
      final api = await BfcApiClient.instance.request(
        'POST',
        '/api/admin/rpc',
        body: {'name': name, 'params': args},
      );
      if (api.ok) {
        usedFirebaseFallback = false;
        return api.data;
      }
      if (!api.unreachable) {
        throw StateError(api.message);
      }
    }
    final result = await _client.rpc(name, params: args);
    usedFirebaseFallback = false;
    return result;
  }

  Future<Map<String, dynamic>> _invokeAccountRpc(
    String accountRpc,
    Map<String, dynamic> body,
  ) async {
    final result = await _adminRpcFirst(accountRpc, {'p_payload': body});
    usedFirebaseFallback = false;
    final data = adminMap(result);
    final error = '${data['error'] ?? ''}'.trim();
    if (error.isNotEmpty && error != 'null') {
      throw Exception(error);
    }
    return data;
  }

  bool _accountRpcMissing(Object error) {
    final text = '$error';
    return text.contains('Could not find the function') ||
        text.contains('PGRST202') ||
        text.contains('404');
  }

  String _accountActionMessage(Object edgeError, Object rpcError) {
    final rpcText = '$rpcError';
    if (rpcText.contains('Could not find the function') ||
        rpcText.contains('PGRST202')) {
      return 'Account setup is unavailable because the Supabase account function is not deployed.';
    }
    final cleaned = rpcText
        .replaceFirst('PostgrestException(message: ', '')
        .replaceFirst('Exception: ', '');
    if (cleaned.isNotEmpty && cleaned != 'null') return cleaned;
    return '$edgeError';
  }

  Future<Map<String, dynamic>> _invokeEdgeSupabase(
    String name,
    Map<String, dynamic> body,
  ) async {
    final response = await _client.functions.invoke(name, body: body);
    final data = adminMap(response.data);
    final error = '${data['error'] ?? ''}'.trim();
    if (error.isNotEmpty && error != 'null') {
      throw Exception(error);
    }
    if (response.status >= 400) {
      throw Exception(
        '${data['message'] ?? 'Edge Function $name failed (HTTP ${response.status}).'}',
      );
    }
    return data;
  }

  Future<Map<String, dynamic>> dashboardMetrics({
    required String startIso,
    required String endIso,
  }) {
    return rpcMap('get_admin_dashboard_metrics', {
      'p_start': startIso,
      'p_end': endIso,
    });
  }

  Future<List<Map<String, dynamic>>> listMerchants({
    String search = '',
    String? status,
    String? areaId,
    int limit = 40,
    int offset = 0,
  }) async {
    final rows = await rpcList('admin_list_merchants', {
      'p_search': search.trim().isEmpty ? null : search.trim(),
      'p_status': _filter(status),
      'p_area_id': _filter(areaId),
      'p_limit': limit,
      'p_offset': offset,
    });
    final wanted = (status ?? '').trim().toUpperCase();
    if (wanted.isEmpty || wanted == 'ALL') {
      return [
        for (final row in rows)
          if ('${row['status'] ?? ''}'.toUpperCase() != 'DEACTIVATED') row,
      ];
    }
    return rows;
  }

  Future<void> updateMerchant(Map<String, dynamic> params) {
    return rpc('admin_update_merchant', params);
  }

  Future<void> setMerchantStatus(
    String merchantId,
    String status, [
    String reason = 'Admin merchant status update',
  ]) {
    return rpc('admin_set_merchant_status', {
      'p_merchant_id': merchantId,
      'p_status': status,
      'p_reason': reason.trim(),
    });
  }

  Future<void> deleteMerchant(
    String merchantId, [
    String reason = 'Deleted from Super Admin merchants screen',
  ]) {
    return rpc('admin_delete_merchant', {
      'p_merchant_id': merchantId,
      'p_reason': reason.trim(),
    });
  }

  Future<Map<String, dynamic>> merchantDetailStats(String merchantId) {
    return rpcMap('admin_get_merchant_detail_stats', {
      'p_merchant_id': merchantId,
    });
  }

  Future<Map<String, dynamic>> createMerchantAccount(
    Map<String, dynamic> body,
  ) {
    return invokeEdge('create-merchant-account', body);
  }

  Future<Map<String, dynamic>> merchantLogin(String merchantId) {
    return _accountRpc('admin_get_merchant_login', {
      'p_merchant_id': merchantId,
    });
  }

  Future<Map<String, dynamic>> updateMerchantLogin(Map<String, dynamic> body) {
    return _accountRpc('admin_update_merchant_login', {'p_payload': body});
  }

  Future<Map<String, dynamic>> _accountRpc(
    String name,
    Map<String, dynamic> params,
  ) async {
    _ensureConfigured();
    if (!isConfigured) {
      throw StateError('Merchant login changes require Supabase.');
    }
    final result = await _adminRpcFirst(name, params);
    usedFirebaseFallback = false;
    final data = adminMap(result);
    final error = '${data['error'] ?? ''}'.trim();
    if (error.isNotEmpty && error != 'null') {
      throw Exception(error);
    }
    return data;
  }

  Future<String> resetUserPassword({
    required String email,
    String? newPassword,
    String reason = 'Admin password reset',
  }) async {
    final data = await invokeEdge('admin-reset-password', {
      'email': email.trim(),
      if (newPassword != null && newPassword.trim().isNotEmpty)
        'new_password': newPassword.trim(),
      'reason': reason.trim().isEmpty ? 'Admin password reset' : reason.trim(),
    });
    return '${data['message'] ?? 'Password reset request processed.'}';
  }

  Future<List<Map<String, dynamic>>> onboardingRequests({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    _ensureConfigured();
    if (!isConfigured) {
      usedFirebaseFallback = true;
      return adminRows(
        await _firebase.handle('admin_list_onboarding_requests', {
          'p_status': status,
          'p_limit': limit,
          'p_offset': offset,
        }),
      );
    }
    try {
      return await _onboardingFromSupabase(
        status: status,
        limit: limit,
        offset: offset,
      );
    } catch (_) {
      if (!_firebase.isAvailable) rethrow;
      usedFirebaseFallback = true;
      return adminRows(
        await _firebase.handle('admin_list_onboarding_requests', {
          'p_status': status,
          'p_limit': limit,
          'p_offset': offset,
        }),
      );
    }
  }

  Future<List<Map<String, dynamic>>> _onboardingFromSupabase({
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    var query = _client.from('merchant_onboarding_requests').select();
    final filter = _filter(status);
    if (filter != null) {
      query = query.eq('status', filter);
    }
    final rows = await query
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1);
    return [for (final row in rows) adminMap(row)];
  }

  Future<void> reviewOnboarding(
    String requestId,
    String decision,
    String notes,
  ) {
    return rpc('admin_review_onboarding_request', {
      'p_request_id': requestId,
      'p_decision': decision,
      'p_admin_notes': notes.trim(),
    });
  }

  Future<void> deleteOnboardingRequest(String requestId) {
    return rpc('admin_delete_onboarding_request', {'p_request_id': requestId});
  }

  Future<List<Map<String, dynamic>>> listCategories() =>
      rpcList('admin_list_categories');

  Future<String> upsertCategory(Map<String, dynamic> params) async {
    return '${await rpc('admin_upsert_category', params)}';
  }

  Future<List<Map<String, dynamic>>> listProducts({
    String search = '',
    String? categoryId,
    String? merchantId,
    bool includeInactive = true,
    int limit = 200,
    int offset = 0,
  }) {
    return rpcList('admin_list_products', {
      'p_search': search.trim().isEmpty ? null : search.trim(),
      'p_category_id': _filter(categoryId),
      'p_merchant_id': _filter(merchantId),
      'p_include_inactive': includeInactive,
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<void> updateCatalogProduct({
    required String productId,
    required String name,
    required String description,
    required String categoryId,
    double? platformMarkupPercent,
    bool clearProductMarkup = false,
    String? merchantId,
  }) async {
    _ensureConfigured();
    if (!isConfigured) {
      throw StateError('Product updates require the live catalog.');
    }
    final params = <String, dynamic>{
      'p_product_id': productId,
      'p_name': name.trim(),
      'p_description': description.trim(),
      'p_category_id': categoryId.trim(),
      'p_platform_markup_percent': platformMarkupPercent,
      'p_clear_product_markup': clearProductMarkup,
      'p_reason': 'Admin product and markup update',
      'p_merchant_id': _filter(merchantId),
    };
    try {
      await _adminRpcFirst('admin_update_catalog_product', params);
    } catch (error) {
      final text = '$error';
      if (!text.contains('PGRST202') && !text.contains('p_merchant_id')) {
        rethrow;
      }
      params.remove('p_merchant_id');
      await _adminRpcFirst('admin_update_catalog_product', params);
    }
  }

  Future<String> upsertProduct(Map<String, dynamic> params) async {
    return '${await rpc('admin_upsert_product', params)}';
  }

  Future<void> setProductActive({
    required String productId,
    required bool active,
    required Map<String, dynamic> upsertParams,
  }) async {
    _ensureConfigured();
    if (isConfigured) {
      try {
        await _adminRpcFirst('admin_set_product_active', {
          'p_product_id': productId,
          'p_active': active,
          'p_reason': 'Admin product activation change',
        });
        return;
      } catch (error) {
        final text = '$error';
        if (!text.contains('PGRST202') &&
            !text.contains('Could not find the function') &&
            !text.contains('404')) {
          throw StateError(userFacingError(error));
        }
      }
    }
    await upsertProduct(
      await _activationUpsertParams(productId, active, upsertParams),
    );
  }

  /// `admin_list_products` omits half/full/spice fields, so Activate must
  /// reload the live product row before falling back to `admin_upsert_product`.
  Future<Map<String, dynamic>> _activationUpsertParams(
    String productId,
    bool active,
    Map<String, dynamic> fallback,
  ) async {
    if (!isConfigured || productId.trim().isEmpty) return fallback;
    try {
      final row = await _client
          .from('products')
          .select()
          .eq('id', productId)
          .maybeSingle();
      if (row == null) return fallback;
      final live = Map<String, dynamic>.from(row);
      return adminProductUpsertParams(
        row: live,
        id: productId,
        categoryId: adminText(live, [
          'category_id',
        ], '${fallback['p_category_id'] ?? ''}'),
        name: adminText(live, ['name'], '${fallback['p_name'] ?? ''}'),
        description: adminText(live, [
          'description',
        ], '${fallback['p_description'] ?? ''}'),
        pricePkr: adminNum(live, [
          'base_retail_price_pkr',
        ], fallback['p_base_retail_price_pkr'] as num? ?? 0).toInt(),
        isActive: active,
        reason: 'Admin product activation change',
      );
    } catch (_) {
      return fallback;
    }
  }

  Future<void> setAreaRetailOverride(Map<String, dynamic> params) {
    return rpc('admin_set_area_retail_override', params);
  }

  Future<void> deleteProduct(String productId, [String reason = 'Deleted from Super Admin products screen']) {
    return rpc('admin_delete_product', {
      'p_product_id': productId,
      'p_reason': reason.trim(),
    });
  }

  Future<void> deleteProducts(List<String> productIds, String reason) {
    return rpc('admin_delete_products', {
      'p_product_ids': productIds,
      'p_reason': reason.trim(),
    });
  }

  Future<void> setProductsActive({
    required List<String> productIds,
    required bool active,
    String reason = 'Admin bulk product activation change',
  }) {
    return rpc('admin_set_products_active', {
      'p_product_ids': productIds,
      'p_active': active,
      'p_reason': reason.trim(),
    });
  }

  Future<void> setProductAreaAvailability({
    required String productId,
    required String areaId,
    required bool available,
    String reason = 'Area product availability',
  }) {
    return rpc('admin_set_product_area_availability', {
      'p_product_id': productId,
      'p_area_id': areaId,
      'p_available': available,
      'p_reason': reason.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> listPendingSupplyPrices({
    String filterStatus = 'PENDING',
    String? merchantId,
    int limit = 100,
    int offset = 0,
  }) {
    return rpcList('admin_list_pending_supply_prices', {
      'p_filter_status': filterStatus,
      'p_merchant_id': _filter(merchantId),
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<void> reviewSupplyPrice({
    required String merchantId,
    required String productId,
    required bool approve,
    required String reason,
    String? variantId,
  }) {
    return rpc('admin_review_product_pricing', {
      'p_merchant_id': merchantId,
      'p_product_id': productId,
      'p_approve': approve,
      'p_reason': reason.trim(),
      'p_variant_id': variantId,
    });
  }

  Future<List<Map<String, dynamic>>> priceHistory({
    String? productId,
    String? merchantId,
    int limit = 40,
  }) {
    return rpcList('admin_get_price_history', {
      'p_product_id': productId,
      'p_merchant_id': merchantId,
      'p_limit': limit,
    });
  }

  Future<List<Map<String, dynamic>>> listProductGallery(String productId) {
    return rpcList('admin_list_product_gallery', {'p_product_id': productId});
  }

  Future<List<Map<String, dynamic>>> saveProductGallery({
    required String productId,
    required List<Map<String, dynamic>> images,
    String reason = 'Admin product gallery update',
  }) {
    return rpcList('admin_save_product_gallery', {
      'p_product_id': productId,
      'p_images': images,
      'p_reason': reason,
    });
  }

  Future<List<Map<String, dynamic>>> listCategoryRelationships() =>
      rpcList('admin_list_category_relationships');

  Future<List<Map<String, dynamic>>> listOrders({
    String search = '',
    String? status,
    String? merchantId,
    String? areaId,
    int limit = 40,
    int offset = 0,
  }) {
    return rpcList('admin_list_orders', {
      'p_search': search.trim().isEmpty ? null : search.trim(),
      'p_status': _filter(status),
      'p_merchant_id': _filter(merchantId),
      'p_area_id': _filter(areaId),
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<void> reassignOrderRider({
    required String orderId,
    required String riderId,
    required String reason,
  }) {
    return rpc('admin_reassign_order_rider', {
      'p_order_id': orderId,
      'p_rider_id': riderId,
      'p_reason': reason.trim(),
    });
  }

  Future<void> updateOrderStatus({
    required String orderId,
    required String status,
    required String reason,
  }) {
    return rpc('admin_update_order_status', {
      'p_order_id': orderId,
      'p_status': status,
      'p_reason': reason.trim(),
    });
  }

  Future<void> updateOrdersStatus({
    required List<String> orderIds,
    required String status,
    required String reason,
  }) async {
    try {
      await rpc('admin_update_orders_status', {
        'p_order_ids': orderIds,
        'p_status': status,
        'p_reason': reason.trim(),
      });
    } catch (_) {
      for (final orderId in orderIds) {
        await updateOrderStatus(
          orderId: orderId,
          status: status,
          reason: reason,
        );
      }
    }
  }

  Future<void> deleteOrders({
    required List<String> orderIds,
    required String reason,
  }) {
    return rpc('admin_delete_orders', {
      'p_order_ids': orderIds,
      'p_reason': reason.trim(),
    });
  }

  Future<void> verifyPrepaid({
    required String orderId,
    required String transactionReference,
    required int amountPaidPkr,
    String notes = '',
  }) {
    return rpc('admin_verify_prepaid_payment', {
      'p_order_id': orderId,
      'p_transaction_reference': transactionReference,
      'p_amount_paid_pkr': amountPaidPkr,
      'p_notes': notes,
    });
  }

  Future<void> rejectPrepaid(String orderId, String reason) {
    return rpc('admin_reject_prepaid_payment', {
      'p_order_id': orderId,
      'p_reason': reason.trim(),
    });
  }

  Future<Map<String, dynamic>> approveAndDispatch(
    String orderId, [
    String notes = 'Approved for merchant dispatch',
  ]) {
    return rpcMap('admin_approve_and_dispatch_order', {
      'p_order_id': orderId,
      'p_notes': notes.trim(),
    });
  }

  Future<Map<String, dynamic>> notificationCenter({
    String? category,
    bool unreadOnly = false,
    int limit = 50,
  }) {
    return rpcMap('admin_get_notification_center', {
      'p_category': _filter(category),
      'p_unread_only': unreadOnly,
      'p_limit': limit,
    });
  }

  Future<void> markNotificationRead(String notificationId) {
    return rpc('mark_notification_read', {'p_notification_id': notificationId});
  }

  Future<void> markAllNotificationsRead({String? category}) {
    return rpc('mark_all_notifications_read', {
      'p_category': _filter(category),
    });
  }

  Future<List<Map<String, dynamic>>> merchantsAvailabilityOverview() =>
      rpcList('admin_get_merchants_availability_overview');

  Future<Map<String, dynamic>> merchantAvailabilityState(String merchantId) {
    return rpcMap('get_merchant_availability_state', {
      'p_merchant_id': merchantId,
    });
  }

  Future<Map<String, dynamic>> setMerchantAvailabilityOverride({
    required String merchantId,
    required String overrideType,
    int? durationMinutes,
    String reason = '',
  }) {
    return rpcMap('set_merchant_availability_override', {
      'p_merchant_id': merchantId,
      'p_override_type': overrideType,
      'p_duration_minutes': durationMinutes,
      'p_reason': reason.trim(),
    });
  }

  Future<Map<String, dynamic>> customerLoyaltyDetail(String customerUid) {
    return rpcMap('admin_get_customer_loyalty_detail', {
      'p_customer_uid': customerUid,
    });
  }

  Future<List<Map<String, dynamic>>> listRiders({
    String search = '',
    String? status,
    String? merchantId,
    int limit = 40,
    int offset = 0,
  }) {
    return rpcList('admin_list_riders', {
      'p_search': search.trim().isEmpty ? null : search.trim(),
      'p_status': _filter(status),
      'p_merchant_id': _filter(merchantId),
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<void> setRiderStatus({
    required String riderId,
    required String status,
    required String reason,
  }) {
    return rpc('admin_set_rider_status', {
      'p_rider_id': riderId,
      'p_status': status,
      'p_reason': reason.trim(),
    });
  }

  Future<Map<String, dynamic>> createRiderAccount(Map<String, dynamic> body) {
    return invokeEdge('create-rider-account', body);
  }

  Future<Map<String, dynamic>> financeSummary({
    required String startIso,
    required String endIso,
  }) {
    return rpcMap('admin_get_finance_summary', {
      'p_start': startIso,
      'p_end': endIso,
    });
  }

  Future<Map<String, dynamic>> financialBreakdown({
    required String startIso,
    required String endIso,
  }) {
    return rpcMap('admin_get_financial_breakdown', {
      'p_start': startIso,
      'p_end': endIso,
    });
  }

  Future<List<Map<String, dynamic>>> listCodPayments({
    String? status,
    int limit = 50,
    int offset = 0,
  }) {
    return rpcList('admin_list_cod_payments', {
      'p_status': _filter(status),
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<void> reconcileCodPayment({
    required String paymentId,
    required String status,
    required int amountCollectedPkr,
    required String reason,
  }) {
    return rpc('admin_reconcile_cod_payment', {
      'p_payment_id': paymentId,
      'p_status': status,
      'p_amount_collected_pkr': amountCollectedPkr,
      'p_reason': reason.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> listSettlements({
    String? status,
    int limit = 40,
    int offset = 0,
  }) {
    return rpcList('admin_list_settlements', {
      'p_status': _filter(status),
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<String> createSettlement({
    required String merchantId,
    required String periodLabel,
    String notes = '',
  }) async {
    return '${await rpc('admin_create_merchant_settlement', {'p_merchant_id': merchantId, 'p_period_label': periodLabel.trim(), 'p_notes': notes.trim()})}';
  }

  Future<void> updateSettlementStatus({
    required String settlementId,
    required String status,
    String paymentReference = '',
    String notes = '',
  }) {
    return rpc('admin_update_settlement_status', {
      'p_settlement_id': settlementId,
      'p_status': status,
      'p_payment_reference': paymentReference.trim(),
      'p_notes': notes.trim(),
    });
  }

  Future<void> reverseSettlement({
    required String settlementId,
    required String reason,
  }) {
    return rpc('admin_reverse_settlement', {
      'p_settlement_id': settlementId,
      'p_reason': reason.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> listExpenses({
    int limit = 50,
    int offset = 0,
  }) {
    return rpcList('admin_list_expenses', {
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<String> addExpense(Map<String, dynamic> params) async {
    return '${await rpc('admin_add_expense', params)}';
  }

  Future<List<Map<String, dynamic>>> listCustomers({
    String search = '',
    String? status,
    int limit = 40,
    int offset = 0,
  }) {
    return rpcList('admin_list_customers', {
      'p_search': search.trim().isEmpty ? null : search.trim(),
      'p_status': _filter(status),
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<void> setCustomerStatus({
    required String customerUid,
    required String status,
    required String reason,
  }) {
    return rpc('admin_set_customer_status', {
      'p_customer_uid': customerUid,
      'p_status': status,
      'p_reason': reason.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> listComplaints({
    String? status,
    int limit = 40,
    int offset = 0,
  }) {
    return rpcList('admin_list_complaints', {
      'p_status': _filter(status),
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<void> updateComplaint({
    required String complaintId,
    required String status,
    required String notes,
  }) {
    return rpc('admin_update_complaint', {
      'p_complaint_id': complaintId,
      'p_status': status,
      'p_resolution_notes': notes.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> listSupportThreads({int limit = 40}) {
    return rpcList('admin_list_support_threads', {'p_limit': limit});
  }

  Future<List<Map<String, dynamic>>> supportMessages(String threadUid) {
    return rpcList('admin_get_support_messages', {'p_thread_uid': threadUid});
  }

  Future<void> sendSupportReply({
    required String threadUid,
    required String body,
    String? orderCode,
  }) {
    return rpc('admin_send_support_reply', {
      'p_thread_uid': threadUid,
      'p_body': body.trim(),
      'p_order_code': orderCode?.trim().isEmpty ?? true
          ? null
          : orderCode!.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> listDeliveryAreas() =>
      rpcList('admin_list_delivery_areas');

  Future<String> upsertDeliveryArea(Map<String, dynamic> params) async {
    return '${await rpc('admin_upsert_delivery_area', params)}';
  }

  Future<List<Map<String, dynamic>>> listOffers() =>
      rpcList('admin_list_offers');

  Future<String> upsertOffer(Map<String, dynamic> params) async {
    return '${await rpc('admin_upsert_offer', params)}';
  }

  Future<List<Map<String, dynamic>>> reportRows({
    required String reportType,
    required String startIso,
    required String endIso,
  }) {
    return rpcList('admin_get_report_rows', {
      'p_report_type': reportType,
      'p_start': startIso,
      'p_end': endIso,
    });
  }

  Future<List<Map<String, dynamic>>> listAppSettings() =>
      rpcList('admin_list_app_settings');

  Future<void> upsertAppSetting(Map<String, dynamic> params) {
    return rpc('admin_upsert_app_setting', params);
  }

  Future<Map<String, dynamic>> supportContact() =>
      rpcMap('get_public_support_contact');

  Future<Map<String, dynamic>> upsertSupportContact(
    Map<String, dynamic> params,
  ) {
    return rpcMap('admin_upsert_support_contact', params);
  }

  Future<Map<String, dynamic>> platformPricingSettings() =>
      rpcMap('admin_get_platform_pricing_settings');

  Future<void> updatePlatformMarkup({
    required double markupPercent,
    required String reason,
    String? effectiveFromIso,
  }) {
    return rpc('admin_update_platform_markup', {
      'p_markup_percent': markupPercent,
      'p_reason': reason.trim(),
      'p_effective_from': effectiveFromIso,
    });
  }

  Future<List<Map<String, dynamic>>> listDeals({
    String status = 'PENDING',
    int limit = 60,
    int offset = 0,
  }) {
    return rpcList('admin_list_deals', {
      'p_status': status,
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<void> reviewDeal({
    required String dealId,
    required bool approve,
    String reason = '',
  }) {
    return rpc('admin_review_deal', {
      'p_deal_id': dealId,
      'p_approve': approve,
      'p_reason': reason.trim(),
    });
  }

  Future<void> setDealPromotion({
    required String dealId,
    bool? isFeatured,
    int? promoPriority,
    bool? isSuspended,
    String reason = '',
  }) {
    return rpc('admin_set_deal_promotion', {
      'p_deal_id': dealId,
      'p_is_featured': isFeatured,
      'p_promo_priority': promoPriority,
      'p_is_suspended': isSuspended,
      'p_reason': reason.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> listDeliveryPricingRules() =>
      rpcList('admin_list_delivery_pricing_rules');

  Future<void> upsertDeliveryPricingRule(Map<String, dynamic> params) {
    return rpc('admin_upsert_delivery_pricing_rule', params);
  }

  Future<List<Map<String, dynamic>>> deliveryPricingHistory({int limit = 30}) {
    return rpcList('admin_get_delivery_pricing_history', {'p_limit': limit});
  }

  Future<List<Map<String, dynamic>>> listPaymentAccounts() =>
      rpcList('admin_list_payment_accounts');

  Future<void> upsertPaymentAccount(Map<String, dynamic> params) {
    return rpc('admin_upsert_payment_account', params);
  }

  Future<List<Map<String, dynamic>>> paymentAccountHistory({int limit = 30}) {
    return rpcList('admin_get_payment_account_history', {'p_limit': limit});
  }

  Future<List<Map<String, dynamic>>> listPendingPrepaid({
    String status = 'PENDING_VERIFICATION',
    int limit = 50,
  }) {
    return rpcList('admin_list_pending_prepaid_submissions', {
      'p_status': status,
      'p_limit': limit,
    });
  }

  Future<List<Map<String, dynamic>>> listMerchantPlatformCharges() =>
      rpcList('admin_list_merchant_platform_charges');

  Future<void> upsertMerchantPlatformCharge({
    required String merchantId,
    required double chargePercent,
    required String reason,
    String? effectiveFromIso,
  }) {
    return rpc('admin_upsert_merchant_platform_charge', {
      'p_merchant_id': merchantId,
      'p_charge_percent': chargePercent,
      'p_reason': reason.trim(),
      'p_effective_from': effectiveFromIso,
    });
  }

  Future<List<Map<String, dynamic>>> merchantPlatformChargeHistory({
    required String merchantId,
    int limit = 30,
  }) {
    return rpcList('admin_get_merchant_platform_charge_history', {
      'p_merchant_id': merchantId,
      'p_limit': limit,
    });
  }

  Future<List<Map<String, dynamic>>> listCustomerReviews({
    String? merchantId,
    String? category,
    String? status,
    String? startIso,
    String? endIso,
    int limit = 60,
    int offset = 0,
  }) {
    return rpcList('admin_list_customer_reviews', {
      'p_merchant_id': _filter(merchantId),
      'p_category': _filter(category),
      'p_status': _filter(status),
      'p_start': startIso,
      'p_end': endIso,
      'p_limit': limit,
      'p_offset': offset,
    });
  }

  Future<Map<String, dynamic>> customerReviewDetail(String reviewId) {
    return rpcMap('admin_get_customer_review_detail', {
      'p_review_id': reviewId,
    });
  }

  Future<void> updateCustomerReviewStatus({
    required String reviewId,
    required String newStatus,
    required String reason,
  }) {
    return rpc('admin_update_customer_review_status', {
      'p_review_id': reviewId,
      'p_new_status': newStatus.toUpperCase(),
      'p_reason': reason.trim(),
    });
  }

  Future<void> addCustomerReviewNote({
    required String reviewId,
    required String noteText,
  }) {
    return rpc('admin_add_customer_review_note', {
      'p_review_id': reviewId,
      'p_note_text': noteText.trim(),
    });
  }

  Future<void> issueMerchantInstruction({
    required String reviewId,
    required String title,
    required String body,
    String sharedFeedbackExcerpt = '',
  }) {
    return rpc('admin_issue_merchant_instruction', {
      'p_review_id': reviewId,
      'p_title': title.trim(),
      'p_body': body.trim(),
      'p_shared_feedback_excerpt': sharedFeedbackExcerpt.trim(),
    });
  }

  Future<List<Map<String, dynamic>>> listAuditLogs({
    int limit = 50,
    int offset = 0,
  }) async {
    _ensureConfigured();
    if (isConfigured) {
      try {
        final rows = await _client
            .from('audit_logs')
            .select(
              'id,actor_uid,actor_role,action,target_table,target_id,reason,reference_id,created_at',
            )
            .order('created_at', ascending: false)
            .range(offset, offset + limit - 1);
        usedFirebaseFallback = false;
        return [for (final row in rows) adminMap(row)];
      } catch (_) {
        if (!_firebase.isAvailable) rethrow;
      }
    }
    usedFirebaseFallback = true;
    return adminRows(
      await _firebase.handle('admin_list_audit_logs', {
        'p_limit': limit,
        'p_offset': offset,
      }),
    );
  }

  String? _filter(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.toUpperCase() == 'ALL') return null;
    return trimmed;
  }
}
