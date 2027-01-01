import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/network/bfc_api_client.dart';
import '../../domain/models/deal_models.dart';
import 'bfc_repository.dart';

class DealRepository {
  DealRepository({BfcRepository? catalog, this._client})
    : _catalog = catalog ?? BfcRepository();

  final BfcRepository _catalog;
  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<List<DealMenuProduct>> listMenuProducts() async {
    final products = await _catalog.fetchMerchantCatalogProducts();
    return [
      for (final product in products)
        if (product.isActive)
          DealMenuProduct(
            id: product.id,
            title: product.title,
            pricePkr: product.pricePkr,
            imageUrl: product.imageUrl,
            variants: [
              for (final variant in product.variants)
                if (variant.pricePkr > 0)
                  DealMenuVariant(
                    id: variant.id,
                    label: variant.name,
                    pricePkr: variant.pricePkr,
                  ),
            ],
          ),
    ];
  }

  Future<List<DealAreaChoice>> listDeliveryAreas() async {
    final areas = await _catalog.fetchMerchantDeliveryAreas();
    return [
      for (final area in areas)
        DealAreaChoice(id: area.id, label: area.label, covered: area.selected),
    ];
  }

  Future<Map<String, dynamic>> createDeal({
    required String title,
    required String description,
    required String? imageUrl,
    required num dealPrice,
    required List<DealItemModel> items,
    required List<String> areaIds,
  }) async {
    final session = _supabase.auth.currentSession;
    if (session == null) {
      throw StateError('AUTH_REQUIRED');
    }
    dynamic raw;
    final params = {
      'p_title': title.trim(),
      'p_description': description.trim(),
      'p_image_url': imageUrl,
      'p_deal_price': dealPrice,
      'p_items': [for (final item in items) item.toRpcJson()],
      'p_area_ids': areaIds,
    };
    if (BfcApiClient.instance.isEnabled) {
      final api = await BfcApiClient.instance.request(
        'POST',
        '/api/rpc',
        body: {'name': 'merchant_create_deal', 'params': params},
      );
      if (api.ok) {
        raw = api.data;
      } else if (!api.unreachable) {
        throw StateError(api.message);
      }
    }
    raw ??= await _supabase.rpc('merchant_create_deal', params: params);
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return {'ok': true};
  }

  String friendlyError(Object error) {
    final text = error.toString();
    if (text.contains('AUTH_REQUIRED')) {
      return 'Please sign in again to publish this deal.';
    }
    if (text.contains('MERCHANT_ONLY')) {
      return 'Only an active merchant kitchen can publish a deal.';
    }
    if (text.contains('This kitchen is not active.')) {
      return 'This kitchen is not active.';
    }
    if (text.contains('DEAL_PRICE_EXCEEDS_ORIGINAL')) {
      return 'Deal price cannot be higher than the original item total.';
    }
    if (text.contains('DEAL_ITEMS_REQUIRED')) {
      return 'Add at least one menu item to this deal.';
    }
    if (text.contains('DEAL_AREAS_REQUIRED')) {
      return 'Select at least one delivery area.';
    }
    if (text.contains('DEAL_AREA_NOT_COVERED')) {
      return 'One of the selected areas is not enabled for this kitchen.';
    }
    if (text.contains('DEAL_PRODUCT_NOT_OWNED')) {
      return 'A selected product does not belong to this kitchen.';
    }
    if (text.contains('DEAL_TITLE_REQUIRED')) {
      return 'Enter a deal title with at least 3 characters.';
    }
    if (text.contains('Cloudinary')) {
      return text
          .replaceFirst('Exception: ', '')
          .replaceFirst('Bad state: ', '');
    }
    return text.replaceFirst('Exception: ', '').replaceFirst('Bad state: ', '');
  }
}
