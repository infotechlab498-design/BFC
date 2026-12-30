import '../../data/repositories/admin_repository.dart';
import '../../domain/models/bfc_models.dart';
import 'admin_json.dart';

class AdminSectionPayload {
  const AdminSectionPayload({
    this.metrics = const {},
    this.rows = const [],
    this.secondary = const [],
    this.tertiary = const [],
    this.extra = const {},
  });

  final Map<String, dynamic> metrics;
  final List<Map<String, dynamic>> rows;
  final List<Map<String, dynamic>> secondary;
  final List<Map<String, dynamic>> tertiary;
  final Map<String, dynamic> extra;
}

class AdminLoadQuery {
  const AdminLoadQuery({
    required this.startIso,
    required this.endIso,
    this.search = '',
    this.status = 'ALL',
    this.reportType = 'ORDERS',
    this.merchantId = '',
  });

  final String startIso;
  final String endIso;
  final String search;
  final String status;
  final String reportType;
  final String merchantId;
}

Future<AdminSectionPayload> loadAdminSection({
  required AdminRepository repo,
  required AdminSection section,
  required AdminLoadQuery query,
}) async {
  switch (section) {
    case AdminSection.overview:
      return AdminSectionPayload(
        metrics: await repo.dashboardMetrics(
          startIso: query.startIso,
          endIso: query.endIso,
        ),
      );
    case AdminSection.merchants:
      return AdminSectionPayload(
        rows: await repo.listMerchants(
          search: query.search,
          status: query.status,
        ),
        secondary: await repo.merchantsAvailabilityOverview(),
        tertiary: await repo.listDeliveryAreas(),
      );
    case AdminSection.merchantApprovals:
      return AdminSectionPayload(
        rows: await repo.onboardingRequests(status: query.status),
      );
    case AdminSection.products:
      final merchantId = query.merchantId.trim();
      final products = await repo.listProducts(
        search: query.search,
        merchantId: merchantId,
      );
      return AdminSectionPayload(
        rows: merchantId.isEmpty
            ? products
            : [
                for (final row in products)
                  if (productBelongsToMerchant(row, merchantId)) row,
              ],
        secondary: await repo.listCategories(),
        tertiary: await repo.listDeliveryAreas(),
        extra: {
          'relationships': await repo.listCategoryRelationships(),
          'merchants': await repo.listMerchants(limit: 100),
        },
      );
    case AdminSection.priceApprovals:
      return AdminSectionPayload(
        rows: await repo.listPendingSupplyPrices(
          filterStatus: query.status == 'ALL' ? 'PENDING' : query.status,
          merchantId: query.merchantId,
        ),
        secondary: await repo.priceHistory(),
        extra: {
          'merchants': await repo.listMerchants(limit: 100),
          'categories': await repo.listCategories(),
        },
      );
    case AdminSection.dealApprovals:
      return AdminSectionPayload(
        rows: await repo.listDeals(
          status: query.status == 'ALL' ? 'PENDING' : query.status,
        ),
      );
    case AdminSection.platformPricing:
      return AdminSectionPayload(metrics: await repo.platformPricingSettings());
    case AdminSection.merchantCharges:
      return AdminSectionPayload(
        rows: await repo.listMerchantPlatformCharges(),
      );
    case AdminSection.paymentManagement:
      return AdminSectionPayload(
        rows: await repo.listPaymentAccounts(),
        secondary: await repo.listPendingPrepaid(
          status: query.status == 'ALL' ? 'PENDING_VERIFICATION' : query.status,
        ),
        tertiary: await repo.paymentAccountHistory(),
      );
    case AdminSection.deliveryPricing:
      return AdminSectionPayload(
        rows: await repo.listDeliveryPricingRules(),
        secondary: await repo.deliveryPricingHistory(),
      );
    case AdminSection.orders:
      return AdminSectionPayload(
        rows: await repo.listOrders(search: query.search, status: query.status),
        secondary: await repo.listRiders(),
      );
    case AdminSection.riders:
      return AdminSectionPayload(
        rows: await repo.listRiders(search: query.search, status: query.status),
        secondary: await repo.listMerchants(limit: 100),
      );
    case AdminSection.customers:
      return AdminSectionPayload(
        rows: await repo.listCustomers(
          search: query.search,
          status: query.status,
        ),
      );
    case AdminSection.finance:
      return AdminSectionPayload(
        metrics: await repo.financeSummary(
          startIso: query.startIso,
          endIso: query.endIso,
        ),
        extra: await repo.financialBreakdown(
          startIso: query.startIso,
          endIso: query.endIso,
        ),
      );
    case AdminSection.codReconciliation:
      return AdminSectionPayload(
        rows: await repo.listCodPayments(status: query.status),
      );
    case AdminSection.settlements:
      return AdminSectionPayload(
        rows: await repo.listSettlements(status: query.status),
        secondary: await repo.listMerchants(limit: 100),
      );
    case AdminSection.expenses:
      return AdminSectionPayload(rows: await repo.listExpenses());
    case AdminSection.chats:
      return AdminSectionPayload(
        rows: await repo.listSupportThreads(),
        secondary: await repo.listComplaints(status: query.status),
      );
    case AdminSection.customerReviews:
      return AdminSectionPayload(
        rows: await repo.listCustomerReviews(
          status: query.status,
          startIso: query.startIso,
          endIso: query.endIso,
        ),
        secondary: await repo.listMerchants(limit: 100),
      );
    case AdminSection.deliveryAreas:
      return AdminSectionPayload(rows: await repo.listDeliveryAreas());
    case AdminSection.offers:
      return AdminSectionPayload(rows: await repo.listOffers());
    case AdminSection.reports:
      return AdminSectionPayload(
        rows: await repo.reportRows(
          reportType: query.reportType,
          startIso: query.startIso,
          endIso: query.endIso,
        ),
      );
    case AdminSection.auditLogs:
      return AdminSectionPayload(rows: await repo.listAuditLogs());
    case AdminSection.settings:
      return AdminSectionPayload(
        rows: await repo.listAppSettings(),
        extra: await repo.supportContact(),
      );
    case AdminSection.orderAlarms:
      return const AdminSectionPayload();
  }
}

String adminUnavailableMessage(
  AdminSection section, {
  bool supabaseConfigured = false,
}) {
  if (supabaseConfigured) {
    return '${section.title} is ready. Live ${section.title.toLowerCase()} records could not be loaded from Supabase. No demo rows are shown as live data.';
  }
  return '${section.title} is ready. Live ${section.title.toLowerCase()} records will load after the public SUPABASE_ANON_KEY is configured. No demo rows are shown as live data.';
}

bool productBelongsToMerchant(Map<String, dynamic> row, String merchantId) {
  final owner = adminText(row, ['owner_merchant_id']);
  final merchant = adminText(row, ['merchant_id']);
  if (owner == merchantId || merchant == merchantId) return true;
  return owner.isEmpty && merchant.isEmpty;
}

List<Map<String, dynamic>> filterAdminRows(
  List<Map<String, dynamic>> rows,
  String search,
) {
  final needle = search.trim().toLowerCase();
  if (needle.isEmpty) return rows;
  return [
    for (final row in rows)
      if (row.values.any((value) => '$value'.toLowerCase().contains(needle)))
        row,
  ];
}
