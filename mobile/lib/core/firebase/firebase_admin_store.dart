import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_admin_auth.dart';
import 'firebase_bootstrap.dart';

/// Reads marketplace records from Firebase when Supabase cannot supply them.
///
/// Public catalog data lives in the BFC Firebase project. Operational admin
/// collections live in the GFCPak project, where the Super Admin is signed in.
class FirebaseAdminStore {
  FirebaseAdminStore();

  Map<String, dynamic>? _catalog;
  DateTime? _catalogAt;

  bool get isAvailable => FirebaseBootstrap.isReady;

  Future<dynamic> handle(String name, Map<String, dynamic> params) async {
    if (!isAvailable) {
      return const <Map<String, dynamic>>[];
    }
    try {
      return await _handle(name, params);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }

  Future<dynamic> _handle(String name, Map<String, dynamic> params) async {
    switch (name) {
      case 'get_admin_dashboard_metrics':
        return _dashboardMetrics();
      case 'admin_list_merchants':
        final merchants = await _collection('merchants');
        final status = '${params['p_status'] ?? ''}'.trim().toUpperCase();
        final visible = status.isEmpty || status == 'ALL'
            ? merchants
                  .where((row) => _status(row) != 'DEACTIVATED')
                  .toList()
            : merchants.where((row) => _status(row) == status).toList();
        return _filterRows(visible, params, const [
          'name',
          'public_display_label',
          'owner_name',
          'email',
          'phone',
          'contact_phone',
        ]);
      case 'admin_get_merchants_availability_overview':
        return _collection('merchants');
      case 'admin_get_merchant_detail_stats':
        return _merchantStats('${params['p_merchant_id'] ?? ''}');
      case 'admin_list_categories':
        return _catalogRows('categories');
      case 'admin_list_products':
        return _products(params);
      case 'admin_list_category_relationships':
        return _catalogRows('relationships');
      case 'admin_list_pending_supply_prices':
        return _collection('supply_prices');
      case 'admin_get_price_history':
        return _collection('price_history');
      case 'admin_list_product_gallery':
        return _gallery('${params['p_product_id'] ?? ''}');
      case 'admin_list_deals':
        return _deals(params);
      case 'admin_get_platform_pricing_settings':
        return _settingsDoc('platform_pricing', const {
          'markup_percent': 0,
          'version': 1,
          'route_distance_provider': 'FIREBASE',
          'route_distance_configured': false,
          'history': <Map<String, dynamic>>[],
        });
      case 'admin_list_merchant_platform_charges':
        return _collection('merchant_charges');
      case 'admin_list_payment_accounts':
        return _collection('payment_accounts');
      case 'admin_list_pending_prepaid_submissions':
        return _collection('prepaid_submissions');
      case 'admin_get_payment_account_history':
        return _collection('payment_account_history');
      case 'admin_list_delivery_pricing_rules':
        return _deliveryRules();
      case 'admin_get_delivery_pricing_history':
        return _collection('delivery_pricing_history');
      case 'admin_list_orders':
        return _filterRows(await _collection('orders'), params, const [
          'order_code',
          'id',
          'customer_name',
          'merchant_name',
          'merchant_display_label',
        ]);
      case 'admin_list_riders':
        return _filterRows(await _collection('riders'), params, const [
          'full_name',
          'name',
          'rider_code',
          'phone',
        ]);
      case 'admin_list_customers':
        return _filterRows(await _collection('customers'), params, const [
          'full_name',
          'name',
          'email',
          'phone',
        ]);
      case 'admin_get_finance_summary':
        return _financeSummary();
      case 'admin_get_financial_breakdown':
        return _financeBreakdown();
      case 'admin_list_cod_payments':
        return _collection('cod_payments');
      case 'admin_list_settlements':
        return _collection('settlements');
      case 'admin_list_expenses':
        return _collection('expenses');
      case 'admin_list_support_threads':
        return _collection('support_threads');
      case 'admin_get_support_messages':
        return _collection('support_messages');
      case 'admin_list_complaints':
        return _collection('complaints');
      case 'admin_list_customer_reviews':
        return _collection('customer_reviews');
      case 'admin_get_customer_review_detail':
        return _find('customer_reviews', '${params['p_review_id'] ?? ''}');
      case 'admin_list_delivery_areas':
        return _areas();
      case 'admin_list_offers':
        return _offers();
      case 'admin_get_report_rows':
        return _reportRows('${params['p_report_type'] ?? 'ORDERS'}');
      case 'admin_list_app_settings':
        return _collection('app_settings');
      case 'get_public_support_contact':
        return _settingsDoc('support_contact', const {
          'phone': '',
          'email': '',
          'whatsapp': '',
        });
      case 'admin_get_notification_center':
        final items = await _collection('admin_notifications');
        return {
          'unread_count': items
              .where((row) => row['read'] != true && row['is_read'] != true)
              .length,
          'items': items,
        };
      case 'admin_list_audit_logs':
        return _collection('audit_logs');
      case 'admin_list_onboarding_requests':
        return _filterRows(
          await _collection('merchant_onboarding_requests'),
          params,
          const ['business_name', 'owner_name', 'email', 'phone'],
        );
      default:
        return _write(name, params);
    }
  }

  Future<Map<String, dynamic>> _dashboardMetrics() async {
    final merchants = await _collection('merchants');
    final customers = await _collection('customers');
    final riders = await _collection('riders');
    final orders = await _collection('orders');
    final applications = await _collection('merchant_onboarding_requests');
    final prices = await _collection('supply_prices');
    final complaints = await _collection('complaints');
    final products = await _products(const {});
    var gmv = 0;
    var delivery = 0;
    for (final order in orders) {
      gmv += _int(order['total_pkr']);
      delivery += _int(order['delivery_fee_pkr']);
    }
    return {
      'total_merchants': merchants.length,
      'active_merchants': merchants
          .where((row) => _status(row) == 'ACTIVE')
          .length,
      'suspended_merchants': merchants
          .where((row) => _status(row) == 'SUSPENDED')
          .length,
      'total_customers': customers.length,
      'total_riders': riders.length,
      'active_riders': riders.where((row) => _status(row) == 'ACTIVE').length,
      'total_orders': orders.length,
      'total_products': products.length,
      'gross_order_value_pkr': gmv,
      'bfc_commission_revenue_pkr': 0,
      'delivery_revenue_pkr': delivery,
      'net_bfc_profit_pkr': 0,
      'new_orders': _countStatus(orders, const ['PLACED', 'AWAITING_PAYMENT']),
      'processing_orders': _countStatus(orders, const [
        'MERCHANT_ACCEPTED',
        'PREPARING',
        'READY_FOR_PICKUP',
      ]),
      'out_for_delivery_orders': _countStatus(orders, const [
        'PICKED_UP',
        'ON_THE_WAY',
        'RIDER_ASSIGNED',
      ]),
      'delivered_orders': _countStatus(orders, const ['DELIVERED']),
      'cancelled_orders': _countStatus(orders, const ['CANCELLED', 'REJECTED']),
      'pending_applications': applications
          .where((row) => _status(row) == 'PENDING')
          .length,
      'pending_price_approvals': prices
          .where((row) => _status(row) == 'PENDING')
          .length,
      'open_complaints': complaints
          .where((row) => _status(row) != 'RESOLVED')
          .length,
      'outstanding_merchant_settlements_pkr': 0,
      'daily_trends': const <Map<String, dynamic>>[],
      'recent_orders': orders.take(8).toList(),
      'source': 'firebase',
    };
  }

  Future<Map<String, dynamic>> _financeSummary() async {
    final orders = await _collection('orders');
    var gmv = 0;
    for (final order in orders) {
      gmv += _int(order['total_pkr']);
    }
    return {
      'gross_order_value_pkr': gmv,
      'bfc_commission_revenue_pkr': 0,
      'delivery_revenue_pkr': 0,
      'net_bfc_profit_pkr': 0,
      'order_count': orders.length,
      'source': 'firebase',
    };
  }

  Future<Map<String, dynamic>> _financeBreakdown() async {
    return {'rows': await _collection('orders'), 'source': 'firebase'};
  }

  Future<Map<String, dynamic>> _merchantStats(String merchantId) async {
    final orders = (await _collection('orders'))
        .where((row) => '${row['merchant_id']}' == merchantId)
        .toList();
    return {
      'merchant_id': merchantId,
      'order_count': orders.length,
      'source': 'firebase',
    };
  }

  Future<List<Map<String, dynamic>>> _products(
    Map<String, dynamic> params,
  ) async {
    final overrides = await _collection('products');
    final catalog = await _catalogRows('products');
    final merged = <String, Map<String, dynamic>>{
      for (final row in catalog) '${row['id']}': _productRow(row),
      for (final row in overrides) '${row['id']}': _productRow(row),
    };
    var rows = merged.values.toList();
    final search = '${params['p_search'] ?? ''}'.trim().toLowerCase();
    if (search.isNotEmpty) {
      rows = rows
          .where(
            (row) =>
                '${row['name']}'.toLowerCase().contains(search) ||
                '${row['category_id']}'.toLowerCase().contains(search),
          )
          .toList();
    }
    final category = '${params['p_category_id'] ?? ''}'.trim();
    if (category.isNotEmpty && category.toUpperCase() != 'ALL') {
      rows = rows.where((row) => '${row['category_id']}' == category).toList();
    }
    final merchantId = '${params['p_merchant_id'] ?? ''}'.trim();
    if (merchantId.isNotEmpty) {
      rows = rows.where((row) {
        final owner = '${row['owner_merchant_id'] ?? ''}'.trim();
        if (owner.isNotEmpty) return owner == merchantId;
        final merchant = '${row['merchant_id'] ?? ''}'.trim();
        return merchant.isNotEmpty && merchant == merchantId;
      }).toList();
    }
    return _page(rows, params);
  }

  Map<String, dynamic> _productRow(Map<String, dynamic> row) {
    final price =
        row['base_retail_price_pkr'] ??
        row['retail_price_pkr'] ??
        row['base_price_pkr'] ??
        row['full_price_pkr'] ??
        row['half_price_pkr'] ??
        0;
    return {
      ...row,
      'base_retail_price_pkr': price,
      'retail_price_pkr': price,
      'is_active': row['is_active'] ?? row['is_available'] ?? true,
      'category_name': row['category_name'] ?? row['category_id'],
    };
  }

  Future<List<Map<String, dynamic>>> _areas() async {
    final stored = await _collection('delivery_areas');
    if (stored.isNotEmpty) return stored;
    return _catalogRows('delivery_areas');
  }

  Future<List<Map<String, dynamic>>> _offers() async {
    final stored = await _collection('offers');
    final catalog = await _catalogRows('offers');
    if (stored.isEmpty) {
      return [
        for (final row in catalog)
          {
            ...row,
            'status': row['status'] ?? 'ACTIVE',
            'is_active': row['is_active'] ?? true,
          },
      ];
    }
    return stored;
  }

  Future<List<Map<String, dynamic>>> _deals(Map<String, dynamic> params) async {
    final stored = await _collection('deals');
    final source = stored.isNotEmpty ? stored : await _offers();
    final status = '${params['p_status'] ?? ''}'.trim().toUpperCase();
    if (status.isEmpty || status == 'ALL') return source;
    return source.where((row) => _status(row) == status).toList();
  }

  Future<List<Map<String, dynamic>>> _deliveryRules() async {
    final stored = await _collection('delivery_pricing_rules');
    if (stored.isNotEmpty) return stored;
    final areas = await _areas();
    return [
      for (final area in areas)
        {
          'id': area['id'],
          'title': area['display_label'] ?? area['name'],
          'scope_type': 'AREA',
          'free_radius_km': 0,
          'rate_per_extra_km_pkr': 0,
          'delivery_fee_pkr': area['delivery_fee_pkr'] ?? 0,
          'area_id': area['id'],
        },
    ];
  }

  Future<List<Map<String, dynamic>>> _gallery(String productId) async {
    final products = await _products(const {});
    for (final product in products) {
      if ('${product['id']}' != productId) continue;
      final gallery = product['gallery_images'] ?? product['gallery'];
      if (gallery is List) {
        return [
          for (final item in gallery)
            if (item is Map) Map<String, dynamic>.from(item),
        ];
      }
      final image = product['primary_image_url'];
      if (image != null && '$image'.trim().isNotEmpty) {
        return [
          {'id': productId, 'image_url': image, 'is_primary': true},
        ];
      }
    }
    return const [];
  }

  Future<List<Map<String, dynamic>>> _reportRows(String type) async {
    switch (type.toUpperCase()) {
      case 'MERCHANTS':
        return _collection('merchants');
      case 'CUSTOMERS':
        return _collection('customers');
      case 'RIDERS':
        return _collection('riders');
      case 'PRODUCTS':
        return _products(const {});
      default:
        return _collection('orders');
    }
  }

  Future<dynamic> _write(String name, Map<String, dynamic> params) async {
    final db = _adminDb;
    if (db == null) {
      throw StateError('Firebase admin data is unavailable.');
    }
    switch (name) {
      case 'admin_upsert_product':
        final id = '${params['p_id'] ?? params['p_product_id'] ?? ''}'.trim();
        final docId = id.isEmpty ? db.collection('products').doc().id : id;
        await db.collection('products').doc(docId).set({
          ..._stripParams(params),
          'id': docId,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, SetOptions(merge: true));
        return docId;
      case 'admin_upsert_category':
        final id = '${params['p_id'] ?? params['p_category_id'] ?? ''}'.trim();
        final docId = id.isEmpty ? db.collection('categories').doc().id : id;
        await db.collection('categories').doc(docId).set({
          ..._stripParams(params),
          'id': docId,
        }, SetOptions(merge: true));
        return docId;
      case 'admin_upsert_delivery_area':
        final id = '${params['p_id'] ?? params['p_area_id'] ?? ''}'.trim();
        final docId = id.isEmpty
            ? db.collection('delivery_areas').doc().id
            : id;
        await db.collection('delivery_areas').doc(docId).set({
          ..._stripParams(params),
          'id': docId,
        }, SetOptions(merge: true));
        return docId;
      case 'admin_upsert_offer':
        final id = '${params['p_id'] ?? params['p_offer_id'] ?? ''}'.trim();
        final docId = id.isEmpty ? db.collection('offers').doc().id : id;
        await db.collection('offers').doc(docId).set({
          ..._stripParams(params),
          'id': docId,
        }, SetOptions(merge: true));
        return docId;
      case 'admin_delete_onboarding_request':
        final requestId = '${params['p_request_id'] ?? ''}'.trim();
        if (requestId.isEmpty) {
          throw StateError('Application id is required.');
        }
        await db
            .collection('merchant_onboarding_requests')
            .doc(requestId)
            .delete();
        return null;
      case 'admin_set_merchant_status':
        await _patch('merchants', '${params['p_merchant_id']}', {
          'status': params['p_status'],
          'status_reason': params['p_reason'],
        });
        return null;
      case 'admin_delete_product':
      case 'admin_delete_products':
        final ids = name == 'admin_delete_products'
            ? [
                for (final id in (params['p_product_ids'] as List? ?? const []))
                  '$id'.trim(),
              ]
            : ['${params['p_product_id'] ?? ''}'.trim()];
        for (final productId in ids.where((id) => id.isNotEmpty)) {
          await db.collection('products').doc(productId).delete();
        }
        return {'deleted': true};
      case 'admin_set_products_active':
        final active = params['p_active'] != false;
        for (final id in (params['p_product_ids'] as List? ?? const [])) {
          final productId = '$id'.trim();
          if (productId.isEmpty) continue;
          await _patch('products', productId, {
            'is_active': active,
            'is_available': active,
          });
        }
        return {'updated': true};
      case 'admin_set_product_area_availability':
        return {
          'product_id': params['p_product_id'],
          'area_id': params['p_area_id'],
          'is_available': params['p_available'] != false,
        };
      case 'admin_delete_merchant':
        final merchantId = '${params['p_merchant_id'] ?? ''}'.trim();
        if (merchantId.isEmpty) {
          throw StateError('Merchant id is required.');
        }
        await db.collection('merchants').doc(merchantId).delete();
        return {'merchant_id': merchantId, 'deleted': true};
      case 'admin_update_merchant':
        await _patch(
          'merchants',
          '${params['p_merchant_id'] ?? params['p_id']}',
          _stripParams(params),
        );
        return null;
      case 'admin_update_order_status':
        await _patch('orders', '${params['p_order_id']}', {
          'status': params['p_status'],
          'status_reason': params['p_reason'],
        });
        return null;
      case 'admin_upsert_app_setting':
        final id = '${params['p_key'] ?? params['p_id'] ?? 'setting'}';
        await db.collection('app_settings').doc(id).set({
          ..._stripParams(params),
          'id': id,
        }, SetOptions(merge: true));
        return null;
      case 'admin_upsert_support_contact':
        await db
            .collection('settings')
            .doc('support_contact')
            .set(_stripParams(params), SetOptions(merge: true));
        return _stripParams(params);
      default:
        await db.collection('audit_logs').add({
          'action': name,
          'params': _stripParams(params),
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'source': 'firebase',
        });
        return null;
    }
  }

  Future<void> _patch(
    String collection,
    String id,
    Map<String, dynamic> data,
  ) async {
    final db = _adminDb;
    if (db == null || id.trim().isEmpty || id == 'null') {
      throw StateError('Firebase admin data is unavailable.');
    }
    await db.collection(collection).doc(id).set({
      ...data,
      'id': id,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, SetOptions(merge: true));
  }

  Future<List<Map<String, dynamic>>> _catalogRows(String key) async {
    final catalog = await _loadCatalog();
    final raw = catalog[key];
    if (raw is! List) return const [];
    return [
      for (final row in raw)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  Future<Map<String, dynamic>> _loadCatalog() async {
    final cached = _catalog;
    final at = _catalogAt;
    if (cached != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(seconds: 20)) {
      return cached;
    }
    try {
      final snap = await FirebaseFirestore.instance
          .collection('public_catalog')
          .doc('current')
          .get();
      _catalog = snap.data() ?? <String, dynamic>{};
    } catch (_) {
      _catalog = <String, dynamic>{};
    }
    _catalogAt = DateTime.now();
    return _catalog!;
  }

  Future<List<Map<String, dynamic>>> _collection(String name) async {
    final db = _adminDb;
    if (db == null) return const [];
    try {
      final snap = await db.collection(name).limit(300).get();
      return [
        for (final doc in snap.docs) {'id': doc.id, ...doc.data()},
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<Map<String, dynamic>> _settingsDoc(
    String id,
    Map<String, dynamic> fallback,
  ) async {
    final db = _adminDb;
    if (db == null) return fallback;
    try {
      final snap = await db.collection('settings').doc(id).get();
      final data = snap.data();
      if (data == null || data.isEmpty) return fallback;
      return {...fallback, ...data};
    } catch (_) {
      return fallback;
    }
  }

  Future<Map<String, dynamic>> _find(String collection, String id) async {
    final rows = await _collection(collection);
    for (final row in rows) {
      if ('${row['id']}' == id) return row;
    }
    return <String, dynamic>{'id': id};
  }

  FirebaseFirestore? get _adminDb {
    try {
      return FirebaseFirestore.instanceFor(
        app: Firebase.app(FirebaseAdminAuth.appName),
      );
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>> _filterRows(
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> params,
    List<String> fields,
  ) {
    final search = '${params['p_search'] ?? ''}'.trim().toLowerCase();
    final status = '${params['p_status'] ?? ''}'.trim().toUpperCase();
    var next = rows;
    if (search.isNotEmpty) {
      next = next.where((row) {
        return fields.any(
          (field) => '${row[field] ?? ''}'.toLowerCase().contains(search),
        );
      }).toList();
    }
    if (status.isNotEmpty && status != 'ALL') {
      next = next.where((row) => _status(row) == status).toList();
    }
    return _page(next, params);
  }

  List<Map<String, dynamic>> _page(
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> params,
  ) {
    final offset = _int(params['p_offset']);
    final limit = _int(params['p_limit']);
    final start = offset < 0 ? 0 : offset;
    if (start >= rows.length) return const [];
    final end = limit <= 0
        ? rows.length
        : (start + limit).clamp(0, rows.length);
    return rows.sublist(start, end);
  }

  Map<String, dynamic> _stripParams(Map<String, dynamic> params) {
    const secrets = {
      'password',
      'new_password',
      'p_password',
      'p_new_password',
    };
    return {
      for (final entry in params.entries)
        if (!secrets.contains(entry.key))
          entry.key.startsWith('p_') ? entry.key.substring(2) : entry.key:
              entry.value,
    };
  }

  String _status(Map<String, dynamic> row) =>
      '${row['status'] ?? row['approval_status'] ?? ''}'.toUpperCase();

  int _countStatus(List<Map<String, dynamic>> rows, List<String> statuses) {
    return rows.where((row) => statuses.contains(_status(row))).length;
  }

  int _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }
}
