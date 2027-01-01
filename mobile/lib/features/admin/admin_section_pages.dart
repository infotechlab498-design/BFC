import 'package:flutter/material.dart';

import '../../core/errors/user_facing_error.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/payment_provider_logo.dart';
import '../../data/repositories/admin_repository.dart';
import '../../domain/models/bfc_models.dart';
import 'admin_alarm_control_screen.dart';
import 'admin_json.dart';
import 'admin_loader.dart';
import 'admin_widgets.dart';
import 'delivery_area_dialog.dart';

class AdminSectionView extends StatelessWidget {
  const AdminSectionView({
    super.key,
    required this.section,
    required this.payload,
    required this.repo,
    required this.live,
    required this.searchController,
    required this.status,
    required this.reportType,
    required this.merchantId,
    required this.onSearch,
    required this.onStatus,
    required this.onMerchant,
    required this.onReportType,
    required this.onReload,
    required this.onNavigate,
    required this.onDatePreset,
  });

  final AdminSection section;
  final AdminSectionPayload payload;
  final AdminRepository repo;
  final bool live;
  final TextEditingController searchController;
  final String status;
  final String reportType;
  final String merchantId;
  final VoidCallback onSearch;
  final ValueChanged<String> onStatus;
  final ValueChanged<String> onMerchant;
  final ValueChanged<String> onReportType;
  final VoidCallback onReload;
  final ValueChanged<AdminSection> onNavigate;
  final ValueChanged<String> onDatePreset;

  @override
  Widget build(BuildContext context) {
    if (!live) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          AdminConfigBanner(supabaseConfigured: repo.canLoadLive),
          AdminEmptyState(
            title: '${section.title} unavailable',
            message: adminUnavailableMessage(
              section,
              supabaseConfigured: repo.canLoadLive,
            ),
            icon: Icons.cloud_off_outlined,
          ),
          const SizedBox(height: 16),
          _offlineCapabilities(),
        ],
      );
    }

    switch (section) {
      case AdminSection.overview:
        return _overview(context);
      case AdminSection.merchants:
        return _merchants(context);
      case AdminSection.merchantApprovals:
        return _approvals(context);
      case AdminSection.products:
        return _AdminProductsSection(page: this);
      case AdminSection.priceApprovals:
        return _priceApprovals(context);
      case AdminSection.dealApprovals:
        return _deals(context);
      case AdminSection.platformPricing:
        return _platformPricing(context);
      case AdminSection.merchantCharges:
        return _charges(context);
      case AdminSection.paymentManagement:
        return _payments(context);
      case AdminSection.deliveryPricing:
        return _deliveryPricing(context);
      case AdminSection.orders:
        return _AdminOrdersSection(page: this);
      case AdminSection.riders:
        return _riders(context);
      case AdminSection.customers:
        return _customers(context);
      case AdminSection.finance:
        return _finance(context);
      case AdminSection.codReconciliation:
        return _cod(context);
      case AdminSection.settlements:
        return _settlements(context);
      case AdminSection.expenses:
        return _expenses(context);
      case AdminSection.chats:
        return AdminChatsPanel(
          payload: payload,
          repo: repo,
          onReload: onReload,
        );
      case AdminSection.customerReviews:
        return _reviews(context);
      case AdminSection.deliveryAreas:
        return _areas(context);
      case AdminSection.offers:
        return _offers(context);
      case AdminSection.reports:
        return _reports(context);
      case AdminSection.auditLogs:
        return _audit(context);
      case AdminSection.settings:
        return _settings(context);
      case AdminSection.orderAlarms:
        return AdminAlarmControlScreen(repo: repo);
    }
  }

  Widget _offlineCapabilities() {
    final items = switch (section) {
      AdminSection.overview => const [
        'KPI cards, order status breakdown, revenue summaries',
        'Pending administrative actions and recent activity',
        'Date filters and trend charts',
      ],
      AdminSection.merchants => const [
        'Search, create, edit, approve, suspend, and reactivate merchants',
        'Availability overrides and secure password reset',
        'Merchant financial detail stats',
      ],
      AdminSection.merchantApprovals => const [
        'Pending onboarding applications',
        'Approve or reject with admin notes',
      ],
      AdminSection.products => const [
        'Catalog listing, create/edit, categories, gallery',
        'Filter by merchant and set a product-wise platform markup',
      ],
      AdminSection.priceApprovals => const [
        'Filter awaiting submissions by merchant',
        'Approve or reject, and edit product markup',
      ],
      AdminSection.dealApprovals => const [
        'Deal details, bundle pricing, schedule, stock',
        'Approve, reject, and promotion status',
      ],
      AdminSection.platformPricing => const [
        'Platform markup defaults and configuration history',
      ],
      AdminSection.merchantCharges => const [
        'Merchant-specific charge percentages and history',
      ],
      AdminSection.paymentManagement => const [
        'Receiving accounts for JazzCash, Easypaisa, NayaPay, UBL, Meezan',
        'Prepaid evidence verification. Customer PINs and OTPs are never requested.',
      ],
      AdminSection.deliveryPricing => const [
        'Free delivery radius, per-kilometre rates, and history',
      ],
      AdminSection.orders => const [
        'Search, details, rider assignment, prepaid verification',
        'Approve and dispatch, cancellation, and status updates',
      ],
      AdminSection.riders => const [
        'Create, edit, assign, activate, and review COD collection',
      ],
      AdminSection.customers => const [
        'Search, loyalty, premium/COD eligibility, suspend or reactivate',
      ],
      AdminSection.finance => const [
        'GMV, BFC markup, delivery margin, merchant payable, net contribution',
      ],
      AdminSection.codReconciliation => const [
        'Rider collections, verification, and reconciliation',
      ],
      AdminSection.settlements => const [
        'Create settlement, mark paid, reverse where authorized',
      ],
      AdminSection.expenses => const [
        'Add expenses, categories, history, and reporting',
      ],
      AdminSection.chats => const [
        'Support threads, complaints, replies, and status management',
      ],
      AdminSection.customerReviews => const [
        'Private feedback, internal notes, and merchant instructions',
      ],
      AdminSection.deliveryAreas => const [
        'View, create, edit, enable, and disable delivery areas',
      ],
      AdminSection.offers => const [
        'Platform offers, validity, eligibility, and funding rules',
      ],
      AdminSection.reports => const [
        'Sales, order, merchant, rider, payment, and finance reports',
      ],
      AdminSection.settings => const [
        'Application settings and payment support contact',
      ],
      AdminSection.auditLogs => const [
        'Administrative activity, timestamps, and entity references',
      ],
      AdminSection.orderAlarms => const [
        'Enable or mute kitchen order bells',
        'Choose bell tone, looping, and ring timeout',
        'Review merchant phone tokens and send a test ring',
      ],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Supported operations on this page',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('• $item'),
          ),
      ],
    );
  }

  Widget _page({
    required List<Widget> children,
    List<String> statuses = const [],
  }) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (statuses.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final value in statuses)
                ChoiceChip(
                  label: Text(value),
                  selected: status == value,
                  onSelected: (_) => onStatus(value),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        ...children,
      ],
    );
  }

  Widget _overview(BuildContext context) {
    final m = payload.metrics;
    return _page(
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final preset in const ['TODAY', '7D', '30D'])
              ActionChip(
                label: Text(preset),
                onPressed: () => onDatePreset(preset),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            AdminKpiCard(
              label: 'Merchants',
              value: '${adminNum(m, ['total_merchants']).toInt()}',
              hint:
                  '${adminNum(m, ['active_merchants']).toInt()} active • ${adminNum(m, ['suspended_merchants']).toInt()} suspended',
            ),
            AdminKpiCard(
              label: 'Customers',
              value: '${adminNum(m, ['total_customers']).toInt()}',
            ),
            AdminKpiCard(
              label: 'Riders',
              value: '${adminNum(m, ['total_riders']).toInt()}',
              hint: '${adminNum(m, ['active_riders']).toInt()} active',
            ),
            AdminKpiCard(
              label: 'Orders',
              value: '${adminNum(m, ['total_orders']).toInt()}',
            ),
            AdminKpiCard(
              label: 'GMV',
              value: formatPkr(adminNum(m, ['gross_order_value_pkr'])),
              hint: 'Customer order value, not BFC profit',
              color: BfcColors.charcoal,
            ),
            AdminKpiCard(
              label: 'BFC commission',
              value: formatPkr(adminNum(m, ['bfc_commission_revenue_pkr'])),
            ),
            AdminKpiCard(
              label: 'Delivery revenue',
              value: formatPkr(adminNum(m, ['delivery_revenue_pkr'])),
            ),
            AdminKpiCard(
              label: 'Net BFC contribution',
              value: formatPkr(adminNum(m, ['net_bfc_profit_pkr'])),
              color: BfcColors.success,
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Order status',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            AdminStatusChip(
              label: 'New ${adminNum(m, ['new_orders']).toInt()}',
            ),
            AdminStatusChip(
              label: 'Processing ${adminNum(m, ['processing_orders']).toInt()}',
            ),
            AdminStatusChip(
              label:
                  'Out for delivery ${adminNum(m, ['out_for_delivery_orders']).toInt()}',
            ),
            AdminStatusChip(
              label: 'Delivered ${adminNum(m, ['delivered_orders']).toInt()}',
            ),
            AdminStatusChip(
              label: 'Cancelled ${adminNum(m, ['cancelled_orders']).toInt()}',
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Pending actions',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              label: Text(
                'Applications ${adminNum(m, ['pending_applications']).toInt()}',
              ),
              onPressed: () => onNavigate(AdminSection.merchantApprovals),
            ),
            ActionChip(
              label: Text(
                'Price approvals ${adminNum(m, ['pending_price_approvals']).toInt()}',
              ),
              onPressed: () => onNavigate(AdminSection.priceApprovals),
            ),
            ActionChip(
              label: Text(
                'Open complaints ${adminNum(m, ['open_complaints']).toInt()}',
              ),
              onPressed: () => onNavigate(AdminSection.chats),
            ),
            ActionChip(
              label: Text(
                'Outstanding settlements ${formatPkr(adminNum(m, ['outstanding_merchant_settlements_pkr']))}',
              ),
              onPressed: () => onNavigate(AdminSection.settlements),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Daily orders',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        AdminBarChart(
          points: adminNestedRows(m, 'daily_trends'),
          valueKey: 'orders',
        ),
        const SizedBox(height: 20),
        const Text(
          'Recent orders',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (adminNestedRows(m, 'recent_orders').isEmpty)
          const AdminEmptyState(
            title: 'No recent orders',
            message: 'Recent marketplace orders will appear here.',
          )
        else
          for (final row in adminNestedRows(m, 'recent_orders'))
            AdminRecordCard(
              title: adminText(row, ['order_code', 'id'], 'Order'),
              subtitle:
                  '${adminText(row, ['merchant_display_label', 'merchant_name'])} • ${adminPkr(row, ['total_pkr'])}',
              status: adminText(row, ['status']),
            ),
      ],
    );
  }

  Widget _merchants(BuildContext context) {
    return _page(
      statuses: const ['ALL', 'ACTIVE', 'SUSPENDED', 'PENDING', 'DEACTIVATED'],
      children: [
        AdminSearchBar(
          controller: searchController,
          hint: 'Search merchants',
          onSubmit: onSearch,
          trailing: FilledButton(
            onPressed: () => _createMerchant(context),
            child: const Text('Create merchant'),
          ),
        ),
        const SizedBox(height: 16),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No merchants found',
            message: 'Create a merchant or clear the current filters.',
          )
        else
          for (final row in payload.rows) _merchantCard(context, row),
      ],
    );
  }

  Widget _merchantCard(BuildContext context, Map<String, dynamic> row) {
    final id = adminText(row, ['id']);
    final statusLabel = adminText(row, ['status'], 'UNKNOWN');
    return AdminRecordCard(
      title: adminText(row, ['name', 'public_display_label'], 'Merchant'),
      subtitle:
          '${adminText(row, ['owner_name'])} • ${adminText(row, ['owner_email', 'email'], 'No login email')} • ${adminText(row, ['contact_phone', 'phone'])} • ${adminText(row, ['address'])}',
      status: statusLabel,
      onTap: () => _merchantDetails(context, row),
      trailing: IconButton(
        tooltip: 'Delete merchant',
        onPressed: () => _deleteMerchant(context, row),
        icon: const Icon(Icons.delete_outline, color: BfcColors.red),
      ),
      actions: [
        TextButton(
          onPressed: () => _editMerchant(context, row),
          child: const Text('Edit'),
        ),
        TextButton(
          onPressed: () => _merchantStatus(
            context,
            id,
            statusLabel == 'SUSPENDED' ? 'ACTIVE' : 'SUSPENDED',
          ),
          child: Text(statusLabel == 'SUSPENDED' ? 'Reactivate' : 'Suspend'),
        ),
        TextButton(
          onPressed: () => _availabilityOverride(context, id),
          child: const Text('Availability'),
        ),
        TextButton(
          onPressed: () =>
              _resetPassword(context, adminText(row, ['owner_email', 'email'])),
          child: const Text('Reset password'),
        ),
      ],
    );
  }

  Widget _approvals(BuildContext context) {
    return _page(
      statuses: const [
        'ALL',
        'PENDING',
        'APPROVED',
        'REJECTED',
        'INFO_REQUESTED',
      ],
      children: [
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No onboarding applications',
            message: 'Pending merchant applications will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, [
                'business_name',
                'kitchen_name',
                'name',
              ], 'Application'),
              subtitle:
                  '${adminText(row, ['owner_name', 'full_name'])} • ${adminText(row, ['email'])} • ${adminText(row, ['contact_phone', 'phone'])}\nCNIC ${adminText(row, ['cnic'], 'not provided')} • ${adminText(row, ['business_type'], 'Kitchen')}\n${adminText(row, ['address'])}, ${adminText(row, ['area_name'])}, ${adminText(row, ['city'])}\nGPS ${adminText(row, ['lat'], '-')} , ${adminText(row, ['lng'], '-')}\n${adminText(row, ['notes'])}',
              status: adminText(row, ['status']),
              trailing: IconButton(
                tooltip: 'Delete request',
                onPressed: () => _deleteOnboarding(context, row),
                icon: const Icon(Icons.delete_outline, color: BfcColors.red),
              ),
              actions: [
                TextButton(
                  onPressed: () => _reviewOnboarding(context, row, 'APPROVED'),
                  child: const Text('Approve'),
                ),
                TextButton(
                  onPressed: () => _reviewOnboarding(context, row, 'REJECTED'),
                  child: const Text('Reject'),
                ),
                TextButton(
                  onPressed: () =>
                      _reviewOnboarding(context, row, 'INFO_REQUESTED'),
                  child: const Text('Request info'),
                ),
              ],
            ),
      ],
    );
  }

  Widget _merchantFilter() {
    final merchants = adminRows(payload.extra['merchants'])
        .where((merchant) => adminText(merchant, ['status']).toUpperCase() != 'DEACTIVATED')
        .toList();
    final ids = {
      for (final merchant in merchants) adminText(merchant, ['id']),
    };
    final selected = merchantId.isNotEmpty && ids.contains(merchantId)
        ? merchantId
        : '';
    return DropdownButtonFormField<String>(
      initialValue: selected,
      decoration: const InputDecoration(
        labelText: 'Merchant',
        border: OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem(value: '', child: Text('All merchants')),
        for (final merchant in merchants)
          DropdownMenuItem(
            value: adminText(merchant, ['id']),
            child: Text(
              adminText(merchant, ['name', 'public_display_label'], 'Merchant'),
            ),
          ),
      ],
      onChanged: (value) => onMerchant(value ?? ''),
    );
  }

  List<Map<String, dynamic>> _editCategories() {
    final extra = payload.extra['categories'];
    if (extra is List && extra.isNotEmpty) return adminRows(extra);
    return payload.secondary;
  }

  String _markupLabel(Map<String, dynamic> row) {
    final productMarkup = row['product_markup_percent'];
    final effective = adminText(row, [
      'effective_markup_percent',
      'current_platform_markup_percent',
      'merchant_markup_percent',
    ]);
    final hasProductMarkup =
        productMarkup != null &&
        '$productMarkup'.trim().isNotEmpty &&
        '$productMarkup' != 'null';
    if (effective.isEmpty) {
      return hasProductMarkup ? 'product markup set' : 'markup not set';
    }
    if (hasProductMarkup) {
      return 'product markup $effective%';
    }
    return 'merchant markup $effective%';
  }

  Widget _priceApprovals(BuildContext context) {
    return _page(
      statuses: const ['PENDING', 'APPROVED', 'REJECTED', 'ALL'],
      children: [
        _merchantFilter(),
        const SizedBox(height: 12),
        if (payload.rows.isEmpty)
          AdminEmptyState(
            title: 'No supply-price submissions',
            message: merchantId.isEmpty
                ? 'Merchant price submissions awaiting review will appear here.'
                : 'This merchant has no product awaiting price approval in this filter.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['product_name', 'name'], 'Product'),
              subtitle:
                  '${adminText(row, ['merchant_name'])} • previous ${_approvalPrice(row, ['approved_supply_standard_pkr', 'approved_base_std_pkr', 'current_supply_price_pkr', 'previous_price_pkr'])} → proposed ${_approvalPrice(row, ['pending_supply_standard_pkr', 'pending_base_std_pkr', 'proposed_supply_price_pkr', 'supply_price_pkr', 'base_retail_price_pkr', 'approved_supply_standard_pkr'])} • ${_markupLabel(row)}${_approvalVariants(row)}',
              status: adminText(row, [
                'approval_status',
                'status',
                'pricing_status',
              ], 'PENDING'),
              trailing: IconButton(
                tooltip: 'Edit product',
                onPressed: () => _editCatalogProduct(context, row),
                icon: const Icon(Icons.edit_outlined),
              ),
              actions: [
                TextButton(
                  onPressed: () => _reviewPrice(context, row, true),
                  child: const Text('Approve'),
                ),
                TextButton(
                  onPressed: () => _reviewPrice(context, row, false),
                  child: const Text('Reject'),
                ),
              ],
            ),
        const SizedBox(height: 16),
        const Text(
          'Approval history',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (payload.secondary.isEmpty)
          const Text('No price history rows yet.')
        else
          for (final row in payload.secondary.take(20))
            AdminRecordCard(
              title: adminText(row, ['product_name', 'product_id'], 'History'),
              subtitle:
                  '${adminText(row, ['merchant_name', 'merchant_id'])} • ${adminText(row, ['reason', 'status'])}',
              status: adminText(row, ['status']),
            ),
      ],
    );
  }

  Widget _deals(BuildContext context) {
    return _page(
      statuses: const ['PENDING', 'APPROVED', 'REJECTED', 'ALL'],
      children: [
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No deals in this filter',
            message: 'Merchant deal submissions will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['title'], 'Deal'),
              subtitle:
                  '${adminText(row, ['merchant_name', 'public_display_label'])} • merchant ${adminPkr(row, ['merchant_deal_price_pkr'])} • customer ${adminPkr(row, ['customer_deal_price_pkr', 'preview_customer_price_pkr'])} • ${adminText(row, ['starts_at', 'schedule_label'])} → ${adminText(row, ['ends_at', 'expiry_label'])}',
              status: adminText(row, ['status', 'approval_status'], 'PENDING'),
              actions: [
                TextButton(
                  onPressed: () => _reviewDeal(context, row, true),
                  child: const Text('Approve'),
                ),
                TextButton(
                  onPressed: () => _reviewDeal(context, row, false),
                  child: const Text('Reject'),
                ),
                TextButton(
                  onPressed: () => _dealPromotion(context, row),
                  child: const Text('Promotion'),
                ),
              ],
            ),
      ],
    );
  }

  Widget _platformPricing(BuildContext context) {
    final m = payload.metrics;
    final history = adminNestedRows(m, 'history');
    return _page(
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            AdminKpiCard(
              label: 'Platform markup',
              value: '${adminNum(m, ['markup_percent'])}%',
            ),
            AdminKpiCard(
              label: 'Version',
              value: '${adminNum(m, ['version']).toInt()}',
              color: BfcColors.charcoal,
            ),
            AdminKpiCard(
              label: 'Route distance',
              value: adminText(m, ['route_distance_provider'], 'UNCONFIGURED'),
              hint: adminBool(m, 'route_distance_configured')
                  ? 'Configured'
                  : 'Not configured',
              color: BfcColors.infoBlue,
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () => _updateMarkup(context, m),
          child: const Text('Update platform markup'),
        ),
        const SizedBox(height: 16),
        const Text(
          'Configuration history',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (history.isEmpty)
          const AdminEmptyState(
            title: 'No markup history',
            message: 'Previous platform default changes will appear here.',
          )
        else
          for (final row in history)
            AdminRecordCard(
              title:
                  '${adminNum(row, ['markup_percent', 'new_markup_percent'])}%',
              subtitle:
                  '${adminText(row, ['updated_by_email', 'changed_by_email'])} • ${adminText(row, ['reason'])} • ${adminText(row, ['effective_from', 'created_label'])}',
            ),
      ],
    );
  }

  Widget _charges(BuildContext context) {
    return _page(
      children: [
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No merchant charges',
            message: 'Merchant-specific platform charges will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['merchant_name'], 'Merchant'),
              subtitle:
                  'Effective ${adminNum(row, ['effective_charge_percent'])}% • version ${adminNum(row, ['version']).toInt()} • ${adminText(row, ['effective_from_label'])}',
              status: adminText(row, ['merchant_status']),
              actions: [
                TextButton(
                  onPressed: () => _updateCharge(context, row),
                  child: const Text('Update charge'),
                ),
                TextButton(
                  onPressed: () => _chargeHistory(context, row),
                  child: const Text('History'),
                ),
              ],
            ),
      ],
    );
  }

  Widget _payments(BuildContext context) {
    return _page(
      statuses: const ['PENDING_VERIFICATION', 'VERIFIED', 'REJECTED', 'ALL'],
      children: [
        const Text(
          'Receiving accounts',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text(
          'Only public receiving details are shown. Customer PINs and OTPs are never requested.',
          style: TextStyle(color: BfcColors.mutedText),
        ),
        const SizedBox(height: 8),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No payment accounts',
            message: 'BFC receiving accounts will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['display_name', 'id'], 'Account'),
              subtitle:
                  '${adminText(row, ['account_title'])} • ${adminText(row, ['account_number'])} • ${adminText(row, ['iban'])}\n${adminText(row, ['instructions'])}',
              status: adminBool(row, 'is_enabled') ? 'ENABLED' : 'DISABLED',
              trailing: PaymentProviderLogo(
                providerId: adminText(row, ['id', 'provider_id', 'provider']),
                height: 28,
              ),
              actions: [
                TextButton(
                  onPressed: () => _editPaymentAccount(context, row),
                  child: const Text('Edit'),
                ),
                TextButton(
                  onPressed: () => _togglePaymentAccount(context, row),
                  child: Text(
                    adminBool(row, 'is_enabled') ? 'Disable' : 'Enable',
                  ),
                ),
              ],
            ),
        const SizedBox(height: 20),
        const Text(
          'Prepaid payment evidence',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (payload.secondary.isEmpty)
          const AdminEmptyState(
            title: 'No prepaid submissions',
            message:
                'Customer prepaid evidence awaiting review will appear here.',
          )
        else
          for (final row in payload.secondary)
            AdminRecordCard(
              title: adminText(row, [
                'order_code',
                'order_id',
              ], 'Prepaid order'),
              subtitle:
                  '${adminText(row, ['customer_name'])} • ${adminText(row, ['provider'])} • ${adminText(row, ['transaction_reference'])} • expected ${adminPkr(row, ['amount_expected_pkr'])}',
              status: adminText(row, ['status']),
              actions: [
                TextButton(
                  onPressed: () => _verifyPrepaid(context, row),
                  child: const Text('Verify'),
                ),
                TextButton(
                  onPressed: () => _rejectPrepaid(context, row),
                  child: const Text('Reject'),
                ),
              ],
            ),
      ],
    );
  }

  Widget _deliveryPricing(BuildContext context) {
    return _page(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: () => _upsertDeliveryRule(context),
            child: const Text('Add pricing rule'),
          ),
        ),
        const SizedBox(height: 12),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No delivery pricing rules',
            message: 'Create a global or area rule with free radius and per-km rate.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['title', 'scope_type'], 'Rule'),
              subtitle:
                  'Free radius ${adminNum(row, ['free_radius_km'])} km • extra ${adminPkr(row, ['rate_per_extra_km_pkr'])}/km • ${adminText(row, ['effective_from', 'effective_from_label'])}',
              status: adminBool(row, 'is_active', true) ? 'ACTIVE' : 'INACTIVE',
              actions: [
                TextButton(
                  onPressed: () => _upsertDeliveryRule(context, row),
                  child: const Text('Edit'),
                ),
              ],
            ),
        const SizedBox(height: 16),
        const Text(
          'Pricing history',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        for (final row in payload.secondary)
          AdminRecordCard(
            title: adminText(row, ['scope_type', 'rule_id'], 'History'),
            subtitle:
                '${adminText(row, ['changed_by_email'])} • ${adminText(row, ['reason'])} • ${adminText(row, ['created_label'])}',
          ),
      ],
    );
  }

  Widget _riders(BuildContext context) {
    return _page(
      statuses: const ['ALL', 'ACTIVE', 'SUSPENDED', 'OFFLINE'],
      children: [
        AdminSearchBar(
          controller: searchController,
          hint: 'Search riders',
          onSubmit: onSearch,
          trailing: FilledButton(
            onPressed: () => _createRider(context),
            child: const Text('Create rider'),
          ),
        ),
        const SizedBox(height: 16),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No riders found',
            message: 'Create a rider and assign them to a merchant.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['full_name', 'name'], 'Rider'),
              subtitle:
                  '${adminText(row, ['rider_code'])} • ${adminText(row, ['merchant_name', 'merchant_id'])} • ${adminText(row, ['phone'])} • COD ${adminPkr(row, ['cod_held_pkr', 'cod_collected_pkr'])}',
              status: adminText(row, ['status', 'availability'], 'ACTIVE'),
              actions: [
                TextButton(
                  onPressed: () => _riderStatus(
                    context,
                    row,
                    adminText(row, ['status']) == 'SUSPENDED'
                        ? 'ACTIVE'
                        : 'SUSPENDED',
                  ),
                  child: Text(
                    adminText(row, ['status']) == 'SUSPENDED'
                        ? 'Activate'
                        : 'Deactivate',
                  ),
                ),
              ],
            ),
      ],
    );
  }

  Widget _customers(BuildContext context) {
    return _page(
      statuses: const ['ALL', 'ACTIVE', 'SUSPENDED'],
      children: [
        AdminSearchBar(
          controller: searchController,
          hint: 'Search customers',
          onSubmit: onSearch,
        ),
        const SizedBox(height: 16),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No customers found',
            message: 'Customer accounts matching this filter will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['full_name'], 'Customer'),
              subtitle:
                  '${adminText(row, ['email'])} • ${adminText(row, ['phone'])} • ${adminNum(row, ['orders_count']).toInt()} orders • ${adminPkr(row, ['total_spend_pkr'])}',
              status: adminText(row, ['status'], 'ACTIVE'),
              actions: [
                TextButton(
                  onPressed: () => _customerDetail(context, row),
                  child: const Text('Loyalty / COD'),
                ),
                TextButton(
                  onPressed: () => _customerStatus(
                    context,
                    row,
                    adminText(row, ['status']) == 'SUSPENDED'
                        ? 'ACTIVE'
                        : 'SUSPENDED',
                  ),
                  child: Text(
                    adminText(row, ['status']) == 'SUSPENDED'
                        ? 'Reactivate'
                        : 'Suspend',
                  ),
                ),
              ],
            ),
      ],
    );
  }

  Widget _finance(BuildContext context) {
    final m = payload.metrics;
    return _page(
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final preset in const ['TODAY', '7D', '30D'])
              ActionChip(
                label: Text(preset),
                onPressed: () => onDatePreset(preset),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            AdminKpiCard(
              label: 'GMV',
              value: formatPkr(adminNum(m, ['gmv_pkr'])),
              hint: 'Customer order value, not BFC profit',
              color: BfcColors.charcoal,
            ),
            AdminKpiCard(
              label: 'Supply cost',
              value: formatPkr(adminNum(m, ['total_supply_cost_pkr'])),
            ),
            AdminKpiCard(
              label: 'BFC product contribution',
              value: formatPkr(adminNum(m, ['gross_product_contribution_pkr'])),
            ),
            AdminKpiCard(
              label: 'Delivery revenue',
              value: formatPkr(adminNum(m, ['delivery_revenue_pkr'])),
            ),
            AdminKpiCard(
              label: 'Delivery expense',
              value: formatPkr(adminNum(m, ['delivery_expense_pkr'])),
            ),
            AdminKpiCard(
              label: 'Merchant payable / outstanding',
              value: formatPkr(adminNum(m, ['outstanding_settlements_pkr'])),
            ),
            AdminKpiCard(
              label: 'Expenses',
              value: formatPkr(adminNum(m, ['operational_expenses_pkr'])),
            ),
            AdminKpiCard(
              label: 'Net BFC contribution',
              value: formatPkr(adminNum(m, ['net_bfc_profit_pkr'])),
              color: BfcColors.success,
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'GMV is the customer order total. BFC contribution is markup, delivery margin, and related ledger amounts after merchant payable, refunds, and expenses.',
          style: TextStyle(color: BfcColors.mutedText, height: 1.4),
        ),
      ],
    );
  }

  Widget _cod(BuildContext context) {
    return _page(
      statuses: const ['ALL', 'PENDING', 'COLLECTED', 'SETTLED', 'DISPUTED'],
      children: [
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No COD records',
            message: 'Rider cash collections will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['order_code', 'id'], 'COD'),
              subtitle:
                  '${adminText(row, ['merchant_name'])} • rider ${adminText(row, ['rider_name'])} • expected ${adminPkr(row, ['amount_expected_pkr'])} • collected ${adminPkr(row, ['amount_collected_pkr'])}',
              status: adminText(row, ['status']),
              actions: [
                TextButton(
                  onPressed: () => _reconcileCod(context, row),
                  child: const Text('Reconcile'),
                ),
              ],
            ),
      ],
    );
  }

  Widget _settlements(BuildContext context) {
    return _page(
      statuses: const ['ALL', 'PENDING', 'APPROVED', 'PAID', 'REVERSED'],
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: () => _createSettlement(context),
            child: const Text('Create settlement'),
          ),
        ),
        const SizedBox(height: 12),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No settlements',
            message: 'Merchant payable batches will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['merchant_name'], 'Settlement'),
              subtitle:
                  '${adminText(row, ['period_label'])} • net ${adminPkr(row, ['net_payout_pkr'])} • ${adminText(row, ['payment_reference'])}',
              status: adminText(row, ['status']),
              actions: [
                TextButton(
                  onPressed: () => _settlementStatus(context, row, 'APPROVED'),
                  child: const Text('Approve'),
                ),
                TextButton(
                  onPressed: () => _settlementStatus(context, row, 'PAID'),
                  child: const Text('Mark paid'),
                ),
                TextButton(
                  onPressed: () => _reverseSettlement(context, row),
                  child: const Text('Reverse'),
                ),
              ],
            ),
      ],
    );
  }

  Widget _expenses(BuildContext context) {
    return _page(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: () => _addExpense(context),
            child: const Text('Add expense'),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'The existing backend supports adding and listing expenses. There is no admin_update_expense RPC, so existing rows stay read-only.',
          style: TextStyle(color: BfcColors.mutedText),
        ),
        const SizedBox(height: 12),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No expenses',
            message: 'Operational expenses will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['title'], 'Expense'),
              subtitle:
                  '${adminText(row, ['category'])} • ${adminPkr(row, ['amount_pkr'])} • ${adminText(row, ['expense_date'])} • ${adminText(row, ['notes'])}',
            ),
      ],
    );
  }

  Widget _reviews(BuildContext context) {
    return _page(
      statuses: const ['ALL', 'NEW', 'IN_REVIEW', 'RESOLVED', 'DISMISSED'],
      children: [
        const Text(
          'Customer reviews stay private to Super Admin. They are not public ratings and are not shown to other merchants.',
          style: TextStyle(color: BfcColors.mutedText),
        ),
        const SizedBox(height: 12),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No private reviews',
            message: 'Customer feedback submitted to BFC will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, [
                'merchant_name',
                'merchant_display_label',
              ]),
              subtitle:
                  '${adminText(row, ['customer_name'])} • ${adminText(row, ['category'])}\n${adminText(row, ['description'])}',
              status: adminText(row, ['status']),
              actions: [
                TextButton(
                  onPressed: () => _reviewDetail(context, row),
                  child: const Text('Open'),
                ),
                TextButton(
                  onPressed: () => _reviewStatus(context, row),
                  child: const Text('Update status'),
                ),
                TextButton(
                  onPressed: () => _reviewNote(context, row),
                  child: const Text('Internal note'),
                ),
                TextButton(
                  onPressed: () => _instruction(context, row),
                  child: const Text('Merchant instruction'),
                ),
              ],
            ),
      ],
    );
  }

  Widget _areas(BuildContext context) {
    return _page(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: () => _upsertArea(context),
            child: const Text('Add area'),
          ),
        ),
        const SizedBox(height: 12),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No delivery areas',
            message: 'Create a delivery area to enable coverage.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['display_label', 'name'], 'Area'),
              subtitle:
                  '${adminText(row, ['city'])} • ${adminNum(row, ['center_lat']).toStringAsFixed(5)}, ${adminNum(row, ['center_lng']).toStringAsFixed(5)} • radius ${adminNum(row, ['radius_km'])} km • fee ${adminPkr(row, ['delivery_fee_pkr'])}',
              status: adminBool(row, 'is_active', true) ? 'ACTIVE' : 'DISABLED',
              actions: [
                TextButton(
                  onPressed: () => _upsertArea(context, row),
                  child: const Text('Edit'),
                ),
                TextButton(
                  onPressed: () => _toggleArea(context, row),
                  child: Text(
                    adminBool(row, 'is_active', true) ? 'Disable' : 'Enable',
                  ),
                ),
              ],
            ),
      ],
    );
  }

  Widget _offers(BuildContext context) {
    return _page(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: () => _upsertOffer(context),
            child: const Text('Add offer'),
          ),
        ),
        const SizedBox(height: 12),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No offers',
            message: 'Platform offers will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['title'], 'Offer'),
              subtitle:
                  '${adminText(row, ['promo_code'])} • ${adminPkr(row, ['discounted_price_pkr'])} • ${adminText(row, ['expiry_label'])} • BFC funding ${adminNum(row, ['bfc_funding_percent'])}%',
              status: adminBool(row, 'is_active', true) ? 'ACTIVE' : 'INACTIVE',
              actions: [
                TextButton(
                  onPressed: () => _upsertOffer(context, row),
                  child: const Text('Edit'),
                ),
              ],
            ),
      ],
    );
  }

  Widget _reports(BuildContext context) {
    return _page(
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final type in const [
              'ORDERS',
              'MERCHANTS',
              'PAYMENTS',
              'EXPENSES',
              'RIDERS',
            ])
              ChoiceChip(
                label: Text(type),
                selected: reportType == type,
                onSelected: (_) => onReportType(type),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final preset in const ['TODAY', '7D', '30D'])
              ActionChip(
                label: Text(preset),
                onPressed: () => onDatePreset(preset),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No report rows',
            message: 'Choose a report type and date range to load live rows.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, [
                'order_code',
                'name',
                'title',
                'merchant_name',
              ], 'Report row'),
              subtitle: row.entries
                  .take(6)
                  .map((entry) => '${entry.key}: ${entry.value}')
                  .join(' • '),
            ),
      ],
    );
  }

  Widget _audit(BuildContext context) {
    final rows = filterAdminRows(payload.rows, searchController.text);
    return _page(
      children: [
        AdminSearchBar(
          controller: searchController,
          hint: 'Search audit logs',
          onSubmit: onSearch,
        ),
        const SizedBox(height: 16),
        if (rows.isEmpty)
          const AdminEmptyState(
            title: 'No audit logs',
            message: 'Administrative activity will appear here.',
          )
        else
          for (final row in rows)
            AdminRecordCard(
              title: adminText(row, ['action'], 'Action'),
              subtitle:
                  '${adminText(row, ['actor_role'])} • ${adminText(row, ['target_table'])} ${adminText(row, ['target_id'])} • ${adminText(row, ['reason'])} • ${adminText(row, ['created_at'])}',
            ),
      ],
    );
  }

  Widget _settings(BuildContext context) {
    return _page(
      children: [
        AdminRecordCard(
          title: 'Payment support contact',
          subtitle:
              '${adminText(payload.extra, ['display_label'], 'BFC Payment Support')} • ${adminText(payload.extra, ['whatsapp_number'], 'Not set')}',
          status: adminBool(payload.extra, 'is_enabled')
              ? 'ENABLED'
              : 'DISABLED',
          actions: [
            TextButton(
              onPressed: () => _editSupportContact(context),
              child: const Text('Edit contact'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No app settings',
            message: 'Platform configuration keys will appear here.',
          )
        else
          for (final row in payload.rows)
            AdminRecordCard(
              title: adminText(row, ['key'], 'Setting'),
              subtitle: adminText(row, ['value_json', 'value']),
              status: adminBool(row, 'is_public') ? 'PUBLIC' : 'PRIVATE',
              actions: [
                TextButton(
                  onPressed: () => _editSetting(context, row),
                  child: const Text('Edit'),
                ),
              ],
            ),
      ],
    );
  }

  Future<void> _createMerchant(BuildContext context) async {
    final form = await promptAdminForm(
      context,
      title: 'Create merchant',
      fields: const [
        AdminFormField(key: 'business_name', label: 'Business name'),
        AdminFormField(key: 'owner_name', label: 'Owner name'),
        AdminFormField(key: 'email', label: 'Email'),
        AdminFormField(key: 'phone', label: 'Phone'),
        AdminFormField(
          key: 'password',
          label: 'Temporary password',
          obscure: true,
          passwordRules: true,
        ),
        AdminFormField(key: 'address', label: 'Address'),
      ],
    );
    if (form == null || !context.mounted) return;
    final formError = adminAccountFormError(
      name: form['business_name'] ?? '',
      email: form['email'] ?? '',
      password: form['password'] ?? '',
      minNameLength: 3,
    );
    if (formError != null || (form['owner_name'] ?? '').trim().length < 2) {
      showAdminSnack(context, formError ?? 'Enter the owner name.');
      return;
    }
    var created = false;
    await runAdminAction(
      context,
      () async {
        await repo.createMerchantAccount({
          'business_name': form['business_name'],
          'owner_name': form['owner_name'],
          'email': form['email'],
          'phone': form['phone'],
          'password': form['password'],
          'address': form['address'],
          'description': '',
          'lat': 33.6261,
          'lng': 73.0714,
          'max_radius_km': 8.0,
          'avg_prep_minutes': 25,
          'default_delivery_fee_pkr': 100,
          'commission_rate_bps': 1500,
          'commission_notes': '',
          'opening_time_label': '11:00 AM',
          'closing_time_label': '01:00 AM',
          'area_ids': <String>[],
          'enable_initial_catalog': true,
        });
        created = true;
      },
      onSuccess: onReload,
      successMessage: 'Merchant account created.',
    );
    if (!created || !context.mounted) return;
    await showAdminCredentials(
      context,
      email: form['email'] ?? '',
      password: form['password'] ?? '',
    );
  }

  Future<void> _editMerchant(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final form = await promptAdminForm(
      context,
      title: 'Edit merchant',
      fields: [
        AdminFormField(
          key: 'name',
          label: 'Name',
          initial: adminText(row, ['name']),
        ),
        AdminFormField(
          key: 'public_display_label',
          label: 'Public label',
          initial: adminText(row, ['public_display_label']),
        ),
        AdminFormField(
          key: 'owner_name',
          label: 'Owner',
          initial: adminText(row, ['owner_name']),
        ),
        AdminFormField(
          key: 'address',
          label: 'Address',
          initial: adminText(row, ['address']),
        ),
        AdminFormField(
          key: 'contact_phone',
          label: 'Phone',
          initial: adminText(row, ['contact_phone', 'phone']),
        ),
        AdminFormField(
          key: 'email',
          label: 'Login email',
          initial: adminText(row, ['owner_email', 'email']),
        ),
        const AdminFormField(
          key: 'password_status',
          label: 'Current password',
          initial: 'Stored securely and cannot be shown again',
          readOnly: true,
        ),
        const AdminFormField(
          key: 'password',
          label: 'New temporary password',
          obscure: true,
          passwordRules: true,
          passwordOptional: true,
        ),
        const AdminFormField(
          key: 'reason',
          label: 'Reason',
          initial: 'Admin merchant profile update',
        ),
      ],
    );
    if (form == null || !context.mounted) return;
    final email = (form['email'] ?? '').trim();
    final password = (form['password'] ?? '').trim();
    if (email.isNotEmpty && !email.contains('@')) {
      showAdminSnack(context, 'Enter a valid login email.');
      return;
    }
    if (email.isEmpty && password.isNotEmpty) {
      showAdminSnack(
        context,
        'Enter the login email before setting a password.',
      );
      return;
    }
    final hadLogin = adminText(row, ['owner_email', 'email']).isNotEmpty;
    if (!hadLogin && email.isNotEmpty && password.isEmpty) {
      showAdminSnack(
        context,
        'Enter a temporary password to create this merchant login.',
      );
      return;
    }
    var updated = false;
    await runAdminAction(
      context,
      () async {
        await repo.updateMerchant({
          'p_merchant_id': adminText(row, ['id']),
          'p_name': form['name'],
          'p_public_display_label': form['public_display_label'],
          'p_owner_name': form['owner_name'],
          'p_description': adminText(row, ['description']),
          'p_address': form['address'],
          'p_lat': adminNum(row, ['lat'], 33.6261),
          'p_lng': adminNum(row, ['lng'], 73.0714),
          'p_max_radius_km': adminNum(row, [
            'max_delivery_radius_km',
            'max_radius_km',
          ], 8),
          'p_avg_prep_minutes': adminNum(row, ['avg_prep_minutes'], 25).toInt(),
          'p_contact_phone': form['contact_phone'],
          'p_default_delivery_fee_pkr': adminNum(row, [
            'default_delivery_fee_pkr',
          ], 100).toInt(),
          'p_commission_rate_bps': adminNum(row, [
            'commission_rate_bps',
          ], 1500).toInt(),
          'p_commission_notes': adminText(row, ['commission_notes']),
          'p_opening_time_label': adminText(row, [
            'opening_time_label',
          ], '11:00 AM'),
          'p_closing_time_label': adminText(row, [
            'closing_time_label',
          ], '01:00 AM'),
          'p_area_ids': row['area_ids'] ?? <String>[],
          'p_reason': form['reason'],
        });
        final previousEmail = adminText(row, ['owner_email', 'email']);
        if (email.isNotEmpty && previousEmail.isEmpty) {
          await repo.updateMerchantLogin({
            'merchant_id': adminText(row, ['id']),
            'email': email,
            'password': password,
            'owner_name': form['owner_name'],
            'phone': form['contact_phone'],
          });
        } else if (email.isNotEmpty &&
            email.toLowerCase() != previousEmail.toLowerCase()) {
          await repo.updateMerchantLogin({
            'merchant_id': adminText(row, ['id']),
            'email': email,
            'owner_name': form['owner_name'],
            'phone': form['contact_phone'],
          });
        }
        if (password.isNotEmpty && previousEmail.isNotEmpty) {
          await repo.resetUserPassword(email: email, newPassword: password);
        }
        updated = true;
      },
      onSuccess: onReload,
      successMessage: password.isEmpty
          ? 'Merchant updated.'
          : 'Merchant updated. Share the new temporary password securely.',
    );
    if (updated && password.isNotEmpty && context.mounted) {
      await showAdminCredentials(context, email: email, password: password);
    }
  }

  Future<void> _merchantDetails(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    try {
      final stats = await repo.merchantDetailStats(adminText(row, ['id']));
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(adminText(row, ['name'], 'Merchant')),
          content: Text(
            stats.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (context.mounted) showAdminSnack(context, userFacingError(error));
    }
  }

  Future<void> _deleteMerchant(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final name = adminText(row, ['name', 'public_display_label'], 'this merchant');
    final ok = await confirmAdminAction(
      context,
      title: 'Delete this merchant?',
      message:
          'Delete $name and remove it from the marketplace. Active orders or unpaid merchant balances block this. Order history is kept when the kitchen has already traded.',
      confirmLabel: 'Delete',
    );
    if (!ok || !context.mounted) return;
    final reason = await promptAdminText(
      context,
      title: 'Delete reason',
      hint: 'Reason (at least 3 characters)',
    );
    if (reason == null || reason.trim().length < 3 || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.deleteMerchant(adminText(row, ['id']), reason),
      onSuccess: onReload,
      successMessage: 'Merchant deleted.',
    );
  }

  Future<void> _merchantStatus(
    BuildContext context,
    String merchantId,
    String status,
  ) async {
    final reason = await promptAdminText(
      context,
      title: '$status merchant',
      hint: 'Reason (at least 3 characters)',
    );
    if (reason == null || reason.length < 3 || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.setMerchantStatus(merchantId, status, reason),
      onSuccess: onReload,
    );
  }

  Future<void> _availabilityOverride(
    BuildContext context,
    String merchantId,
  ) async {
    final type = await promptAdminText(
      context,
      title: 'Availability override',
      hint: 'FORCE_OPEN, FORCE_CLOSED, PAUSE, or CLEAR',
      initial: 'FORCE_OPEN',
    );
    if (type == null || !context.mounted) return;
    final reason = await promptAdminText(
      context,
      title: 'Override reason',
      hint: 'Reason',
    );
    if (reason == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.setMerchantAvailabilityOverride(
        merchantId: merchantId,
        overrideType: type,
        reason: reason,
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _resetPassword(BuildContext context, String email) async {
    if (email.isEmpty) {
      showAdminSnack(context, 'This merchant has no email on the current row.');
      return;
    }
    final password = await promptAdminText(
      context,
      title: 'Reset password',
      hint: 'New temporary password',
      obscure: true,
      passwordRules: true,
    );
    if (password == null || !context.mounted) return;
    await runAdminAction(
      context,
      () async {
        await repo.resetUserPassword(email: email, newPassword: password);
      },
      onSuccess: onReload,
      successMessage: 'Password reset requested.',
    );
  }

  Future<void> _reviewOnboarding(
    BuildContext context,
    Map<String, dynamic> row,
    String decision,
  ) async {
    final notes = await promptAdminText(
      context,
      title: '$decision application',
      hint: 'Admin notes',
    );
    if (notes == null || !context.mounted) return;
    if (decision != 'APPROVED' && notes.length < 3) {
      showAdminSnack(context, 'Enter review notes of at least 3 characters.');
      return;
    }
    final ok = await confirmAdminAction(
      context,
      title: '$decision application?',
      message: decision == 'APPROVED'
          ? 'This verifies the kitchen details and unlocks the merchant dashboard.'
          : 'This updates the merchant application after review.',
    );
    if (!ok || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.reviewOnboarding(adminText(row, ['id']), decision, notes),
      onSuccess: onReload,
    );
  }

  Future<void> _deleteOnboarding(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final kitchen = adminText(row, [
      'business_name',
      'kitchen_name',
      'name',
    ], 'this application');
    final ok = await confirmAdminAction(
      context,
      title: 'Delete this request?',
      message:
          'Delete $kitchen and remove it from Merchant Approvals. A kitchen that is still waiting for approval will be closed.',
      confirmLabel: 'Delete',
    );
    if (!ok || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.deleteOnboardingRequest(adminText(row, ['id'])),
      onSuccess: onReload,
      successMessage: 'Application deleted.',
    );
  }

  Future<void> _upsertCategory(BuildContext context) async {
    final form = await promptAdminForm(
      context,
      title: 'Add category',
      fields: const [
        AdminFormField(key: 'id', label: 'Category id'),
        AdminFormField(key: 'name', label: 'Name'),
        AdminFormField(key: 'subtitle', label: 'Subtitle'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.upsertCategory({
        'p_id': form['id'],
        'p_name': form['name'],
        'p_subtitle': form['subtitle'],
        'p_image_key': 'PIZZA_TIKKA',
        'p_sort_order': 0,
        'p_is_active': true,
        'p_reason': 'Admin category update',
      }),
      onSuccess: onReload,
    );
  }

  Future<void> _editCatalogProduct(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final rowMerchant = adminText(row, ['merchant_id', 'owner_merchant_id']);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _AdminProductEditDialog(
        row: row,
        categories: _editCategories(),
        repo: repo,
        merchantId: rowMerchant.isNotEmpty ? rowMerchant : merchantId,
      ),
    );
    if (saved == true) onReload();
  }

  Future<void> _upsertProduct(
    BuildContext context, [
    Map<String, dynamic>? row,
  ]) async {
    final form = await promptAdminForm(
      context,
      title: row == null ? 'Add product' : 'Edit product',
      fields: [
        AdminFormField(
          key: 'id',
          label: 'Product id',
          initial: adminText(row ?? {}, ['id']),
        ),
        AdminFormField(
          key: 'category_id',
          label: 'Category id',
          initial: adminText(row ?? {}, ['category_id']),
        ),
        AdminFormField(
          key: 'name',
          label: 'Name',
          initial: adminText(row ?? {}, ['name']),
        ),
        AdminFormField(
          key: 'price',
          label: 'Retail price PKR',
          initial: '${adminNum(row ?? {}, ['base_retail_price_pkr']).toInt()}',
        ),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.upsertProduct(
        adminProductUpsertParams(
          row: row,
          id: form['id'] ?? '',
          categoryId: form['category_id'] ?? '',
          name: form['name'] ?? '',
          description: adminText(row ?? {}, ['description']),
          pricePkr: int.tryParse(form['price'] ?? '') ?? 0,
          isActive: true,
        ),
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _toggleProduct(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    await runAdminAction(context, () {
      final nextActive = !adminBool(row, 'is_active', true);
      return repo.setProductActive(
        productId: adminText(row, ['id']),
        active: nextActive,
        upsertParams: adminProductUpsertParams(
          row: row,
          id: adminText(row, ['id']),
          categoryId: adminText(row, ['category_id']),
          name: adminText(row, ['name']),
          description: adminText(row, ['description']),
          pricePkr: adminNum(row, ['base_retail_price_pkr']).toInt(),
          isActive: nextActive,
          reason: 'Admin product activation change',
        ),
      );
    }, onSuccess: onReload);
  }

  Future<void> _gallery(BuildContext context, Map<String, dynamic> row) async {
    try {
      final images = await repo.listProductGallery(adminText(row, ['id']));
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Product gallery'),
          content: Text(
            images.isEmpty
                ? 'No gallery images yet.'
                : images
                      .map((image) => adminText(image, ['image_url', 'label']))
                      .join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (context.mounted) showAdminSnack(context, userFacingError(error));
    }
  }

  Future<void> _deleteProducts(
    BuildContext context,
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return;
    final names = [
      for (final row in rows) adminText(row, ['name', 'id'], 'product'),
    ];
    final ok = await confirmAdminAction(
      context,
      title: rows.length == 1 ? 'Delete this product?' : 'Delete selected products?',
      message: rows.length == 1
          ? 'Delete ${names.first}. Products that already appear on orders stay hidden instead of being removed.'
          : 'Delete ${rows.length} selected products. Products that already appear on orders stay hidden instead of being removed.',
      confirmLabel: 'Delete',
    );
    if (!ok || !context.mounted) return;
    final reason = await promptAdminText(
      context,
      title: 'Delete reason',
      hint: 'Reason (at least 3 characters)',
    );
    if (reason == null || reason.trim().length < 3 || !context.mounted) return;
    final ids = [
      for (final row in rows) adminText(row, ['id']),
    ].where((id) => id.isNotEmpty).toList();
    await runAdminAction(
      context,
      () => ids.length == 1
          ? repo.deleteProduct(ids.first, reason)
          : repo.deleteProducts(ids, reason),
      onSuccess: onReload,
      successMessage: rows.length == 1 ? 'Product deleted.' : 'Selected products deleted.',
    );
  }

  Future<void> _bulkInactive(
    BuildContext context,
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return;
    final ok = await confirmAdminAction(
      context,
      title: 'Deactivate selected products?',
      message: 'Deactivate ${rows.length} selected product(s). Customers will stop seeing them.',
      confirmLabel: 'Deactivate',
    );
    if (!ok || !context.mounted) return;
    final ids = [
      for (final row in rows) adminText(row, ['id']),
    ].where((id) => id.isNotEmpty).toList();
    await runAdminAction(
      context,
      () => repo.setProductsActive(productIds: ids, active: false),
      onSuccess: onReload,
      successMessage: 'Selected products deactivated.',
    );
  }

  Future<void> _areaOverride(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final areas = payload.tertiary;
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => _AreaAvailabilityDialog(
        productName: adminText(row, ['name'], 'Product'),
        areas: areas,
      ),
    );
    if (result == null || !context.mounted) return;
    final areaId = (result['area_id'] ?? '').trim();
    final available = result['available'] != 'false';
    final price = int.tryParse(result['price'] ?? '');
    if (areaId.isEmpty) {
      showAdminSnack(context, 'Choose a delivery area.');
      return;
    }
    await runAdminAction(
      context,
      () async {
        await repo.setProductAreaAvailability(
          productId: adminText(row, ['id']),
          areaId: areaId,
          available: available,
          reason: available
              ? 'Product available in area'
              : 'Product hidden from customers in this area',
        );
        if (available && price != null) {
          await repo.setAreaRetailOverride({
            'p_area_id': areaId,
            'p_product_id': adminText(row, ['id']),
            'p_standard_price_pkr': price,
            'p_is_active': true,
            'p_reason': 'Area retail price override',
          });
        }
      },
      onSuccess: onReload,
      successMessage: available
          ? 'Product is available in that area.'
          : 'Product is hidden from customers in that area.',
    );
  }

  Future<void> _reviewPrice(
    BuildContext context,
    Map<String, dynamic> row,
    bool approve,
  ) async {
    final reason = await promptAdminText(
      context,
      title: approve ? 'Approve price' : 'Reject price',
      hint: 'Reason',
    );
    if (reason == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.reviewSupplyPrice(
        merchantId: adminText(row, ['merchant_id']),
        productId: adminText(row, ['product_id', 'id']),
        approve: approve,
        reason: reason,
        variantId: adminText(row, ['variant_id']).isEmpty
            ? null
            : adminText(row, ['variant_id']),
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _reviewDeal(
    BuildContext context,
    Map<String, dynamic> row,
    bool approve,
  ) async {
    final reason = await promptAdminText(
      context,
      title: approve ? 'Approve deal' : 'Reject deal',
      hint: 'Reason',
    );
    if (reason == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.reviewDeal(
        dealId: adminText(row, ['id']),
        approve: approve,
        reason: reason,
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _dealPromotion(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    await runAdminAction(
      context,
      () => repo.setDealPromotion(
        dealId: adminText(row, ['id']),
        isFeatured: !adminBool(row, 'is_featured'),
        reason: 'Admin deal promotion update',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _updateMarkup(
    BuildContext context,
    Map<String, dynamic> metrics,
  ) async {
    final form = await promptAdminForm(
      context,
      title: 'Update platform markup',
      fields: [
        AdminFormField(
          key: 'markup',
          label: 'Markup percent',
          initial: '${adminNum(metrics, ['markup_percent'])}',
        ),
        const AdminFormField(key: 'reason', label: 'Reason'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.updatePlatformMarkup(
        markupPercent: double.tryParse(form['markup'] ?? '') ?? 0,
        reason: form['reason'] ?? '',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _updateCharge(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final form = await promptAdminForm(
      context,
      title: 'Update merchant charge',
      fields: [
        AdminFormField(
          key: 'percent',
          label: 'Charge percent',
          initial: '${adminNum(row, ['effective_charge_percent'])}',
        ),
        const AdminFormField(key: 'reason', label: 'Reason'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.upsertMerchantPlatformCharge(
        merchantId: adminText(row, ['merchant_id']),
        chargePercent: double.tryParse(form['percent'] ?? '') ?? 0,
        reason: form['reason'] ?? '',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _chargeHistory(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    try {
      final history = await repo.merchantPlatformChargeHistory(
        merchantId: adminText(row, ['merchant_id']),
      );
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Charge history'),
          content: Text(
            history.isEmpty
                ? 'No history yet.'
                : history
                      .map(
                        (item) =>
                            '${adminNum(item, ['old_charge_percent'])}% → ${adminNum(item, ['new_charge_percent'])}% • ${adminText(item, ['reason'])}',
                      )
                      .join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (context.mounted) showAdminSnack(context, userFacingError(error));
    }
  }

  Future<void> _editPaymentAccount(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final form = await promptAdminForm(
      context,
      title: 'Edit receiving account',
      fields: [
        AdminFormField(
          key: 'account_title',
          label: 'Account title',
          initial: adminText(row, ['account_title']),
        ),
        AdminFormField(
          key: 'account_number',
          label: 'Receiving number',
          initial: adminText(row, ['account_number']),
        ),
        AdminFormField(
          key: 'iban',
          label: 'IBAN',
          initial: adminText(row, ['iban']),
        ),
        AdminFormField(
          key: 'instructions',
          label: 'Instructions',
          initial: adminText(row, ['instructions']),
        ),
        const AdminFormField(key: 'reason', label: 'Reason'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.upsertPaymentAccount({
        'p_id': adminText(row, ['id']),
        'p_account_title': form['account_title'],
        'p_account_number': form['account_number'],
        'p_iban': form['iban'],
        'p_instructions': form['instructions'],
        'p_is_enabled': adminBool(row, 'is_enabled'),
        'p_reason': form['reason'],
      }),
      onSuccess: onReload,
    );
  }

  Future<void> _togglePaymentAccount(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    await runAdminAction(
      context,
      () => repo.upsertPaymentAccount({
        'p_id': adminText(row, ['id']),
        'p_account_title': adminText(row, ['account_title']),
        'p_account_number': adminText(row, ['account_number']),
        'p_iban': adminText(row, ['iban']),
        'p_instructions': adminText(row, ['instructions']),
        'p_is_enabled': !adminBool(row, 'is_enabled'),
        'p_reason': 'Admin payment account availability update',
      }),
      onSuccess: onReload,
    );
  }

  Future<void> _verifyPrepaid(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final ok = await confirmAdminAction(
      context,
      title: 'Verify prepaid payment?',
      message: 'Confirm the transaction reference and exact payable amount. Do not ask the customer for a PIN or OTP.',
    );
    if (!ok || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.verifyPrepaid(
        orderId: adminText(row, ['order_id']),
        transactionReference: adminText(row, ['transaction_reference']),
        amountPaidPkr: adminNum(row, [
          'amount_expected_pkr',
          'amount_collected_pkr',
        ]).toInt(),
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _rejectPrepaid(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final reason = await promptAdminText(
      context,
      title: 'Reject prepaid payment',
      hint: 'Reason',
    );
    if (reason == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.rejectPrepaid(adminText(row, ['order_id']), reason),
      onSuccess: onReload,
    );
  }

  Future<void> _upsertDeliveryRule(
    BuildContext context, [
    Map<String, dynamic>? row,
  ]) async {
    final form = await promptAdminForm(
      context,
      title: row == null
          ? 'Add delivery pricing rule'
          : 'Edit delivery pricing rule',
      fields: [
        AdminFormField(
          key: 'id',
          label: 'Rule id',
          initial: adminText(row ?? {}, ['id']),
        ),
        AdminFormField(
          key: 'title',
          label: 'Title',
          initial: adminText(row ?? {}, ['title'], 'Global delivery pricing'),
        ),
        AdminFormField(
          key: 'free_radius',
          label: 'Free radius km',
          initial: '${adminNum(row ?? {}, ['free_radius_km'], 2)}',
        ),
        AdminFormField(
          key: 'rate',
          label: 'Rate per extra km PKR',
          initial: '${adminNum(row ?? {}, ['rate_per_extra_km_pkr'], 20)}',
        ),
        const AdminFormField(key: 'reason', label: 'Reason'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.upsertDeliveryPricingRule({
        'p_id': form['id'],
        'p_scope_type': adminText(row ?? {}, ['scope_type'], 'GLOBAL'),
        'p_title': form['title'],
        'p_free_radius_km': double.tryParse(form['free_radius'] ?? '') ?? 0,
        'p_rate_per_extra_km_pkr': double.tryParse(form['rate'] ?? '') ?? 0,
        'p_is_active': true,
        'p_reason': form['reason'],
      }),
      onSuccess: onReload,
    );
  }

  Future<void> _orderDetails(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(adminText(row, ['order_code', 'id'], 'Order')),
        content: Text(
          row.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _dispatch(BuildContext context, Map<String, dynamic> row) async {
    final orderId = adminOrderId(row);
    if (orderId.isEmpty) {
      showAdminSnack(context, 'This order is missing its id.');
      return;
    }
    final ok = await confirmAdminAction(
      context,
      title: 'Approve and dispatch?',
      message:
          'Approving marks this payment as received and sends the order to the kitchen. Extra payment checks can be handled manually.',
    );
    if (!ok || !context.mounted) return;
    await runAdminAction(
      context,
      () async {
        // Additional prepaid verification stays available on Payments.
        // Approve & dispatch currently marks the payment as received in SQL.
        // admin_verify_prepaid_payment still requires a submitted proof, so it
        // cannot be used as the dispatch gate for AWAITING_PAYMENT orders.
        // final paymentMethod = adminText(row, ['payment_method']).toUpperCase();
        // final paymentStatus = adminText(row, ['payment_status']).toUpperCase();
        // if (paymentMethod == 'PREPAID' &&
        //     paymentStatus != 'PAYMENT_VERIFIED' &&
        //     paymentStatus != 'SETTLED') {
        //   final existingRef = adminText(row, [
        //     'payment_reference',
        //     'transaction_reference',
        //   ]);
        //   final orderCode = adminText(row, ['order_code'], orderId);
        //   await repo.verifyPrepaid(
        //     orderId: orderId,
        //     transactionReference: existingRef.length >= 3
        //         ? existingRef
        //         : 'ADMIN-$orderCode',
        //     amountPaidPkr: adminNum(row, ['total_pkr']).toInt(),
        //     notes: 'Admin approved dispatch and marked payment received',
        //   );
        // }
        await repo.approveAndDispatch(orderId);
      },
      onSuccess: onReload,
      successMessage: 'Order approved and dispatched.',
    );
  }

  Future<void> _reassign(BuildContext context, Map<String, dynamic> row) async {
    final form = await promptAdminForm(
      context,
      title: 'Reassign rider',
      fields: const [
        AdminFormField(key: 'rider_id', label: 'Rider id'),
        AdminFormField(key: 'reason', label: 'Reason'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.reassignOrderRider(
        orderId: adminOrderId(row),
        riderId: form['rider_id'] ?? '',
        reason: form['reason'] ?? '',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _closeOrders(
    BuildContext context,
    List<Map<String, dynamic>> rows, {
    required String status,
  }) async {
    final ids = [
      for (final row in rows)
        if (adminOrderId(row).isNotEmpty) adminOrderId(row),
    ];
    if (ids.isEmpty) {
      showAdminSnack(context, 'Select at least one order.');
      return;
    }
    final verb = status == 'REJECTED' ? 'Reject' : 'Cancel';
    final form = await promptAdminForm(
      context,
      title: '$verb ${ids.length} order${ids.length == 1 ? '' : 's'}',
      fields: const [AdminFormField(key: 'reason', label: 'Reason')],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.updateOrdersStatus(
        orderIds: ids,
        status: status,
        reason: form['reason'] ?? '',
      ),
      onSuccess: onReload,
      successMessage: status == 'REJECTED'
          ? 'Selected orders rejected.'
          : 'Selected orders cancelled.',
    );
  }

  Future<void> _deleteOrders(
    BuildContext context,
    List<Map<String, dynamic>> rows,
  ) async {
    final ids = [
      for (final row in rows)
        if (adminOrderId(row).isNotEmpty) adminOrderId(row),
    ];
    if (ids.isEmpty) {
      showAdminSnack(context, 'Select at least one order.');
      return;
    }
    final blocked = [
      for (final row in rows)
        if (!const {'CANCELLED', 'REJECTED'}.contains(
          adminText(row, ['status']).toUpperCase(),
        ))
          adminText(row, ['order_code', 'id'], 'Order'),
    ];
    if (blocked.isNotEmpty) {
      showAdminSnack(
        context,
        'Cancel or reject ${blocked.join(', ')} before deleting.',
      );
      return;
    }
    final form = await promptAdminForm(
      context,
      title: 'Delete ${ids.length} order${ids.length == 1 ? '' : 's'}',
      fields: const [AdminFormField(key: 'reason', label: 'Reason')],
    );
    if (form == null || !context.mounted) return;
    final ok = await confirmAdminAction(
      context,
      title: 'Delete selected orders?',
      message:
          'This permanently removes cancelled or rejected orders from the live list.',
      confirmLabel: 'Delete',
    );
    if (!ok || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.deleteOrders(orderIds: ids, reason: form['reason'] ?? ''),
      onSuccess: onReload,
      successMessage: 'Selected orders deleted.',
    );
  }

  Future<void> _updateOrder(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final form = await promptAdminForm(
      context,
      title: 'Update order status',
      fields: const [
        AdminFormField(key: 'status', label: 'Status'),
        AdminFormField(key: 'reason', label: 'Reason'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.updateOrderStatus(
        orderId: adminOrderId(row),
        status: form['status'] ?? '',
        reason: form['reason'] ?? '',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _createRider(BuildContext context) async {
    final form = await promptAdminForm(
      context,
      title: 'Create rider',
      fields: const [
        AdminFormField(key: 'full_name', label: 'Full name'),
        AdminFormField(key: 'email', label: 'Email'),
        AdminFormField(key: 'phone', label: 'Phone'),
        AdminFormField(
          key: 'password',
          label: 'Temporary password',
          obscure: true,
          passwordRules: true,
        ),
        AdminFormField(key: 'merchant_id', label: 'Merchant id'),
      ],
    );
    if (form == null || !context.mounted) return;
    final formError = adminAccountFormError(
      name: form['full_name'] ?? '',
      email: form['email'] ?? '',
      password: form['password'] ?? '',
    );
    if (formError != null || (form['merchant_id'] ?? '').trim().isEmpty) {
      showAdminSnack(
        context,
        formError ?? 'Enter the merchant id for this rider.',
      );
      return;
    }
    await runAdminAction(
      context,
      () => repo.createRiderAccount({
        'full_name': form['full_name'],
        'email': form['email'],
        'phone': form['phone'],
        'password': form['password'],
        'merchant_id': form['merchant_id'],
        'vehicle_type': 'BIKE',
        'rider_code': '',
      }),
      onSuccess: onReload,
      successMessage: 'Rider account created.',
    );
  }

  Future<void> _riderStatus(
    BuildContext context,
    Map<String, dynamic> row,
    String status,
  ) async {
    final reason = await promptAdminText(
      context,
      title: '$status rider',
      hint: 'Reason',
    );
    if (reason == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.setRiderStatus(
        riderId: adminText(row, ['id']),
        status: status,
        reason: reason,
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _customerDetail(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    try {
      final detail = await repo.customerLoyaltyDetail(
        adminText(row, ['uid', 'id']),
      );
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(adminText(row, ['full_name'], 'Customer')),
          content: Text(
            'Coins: ${adminNum(detail, ['coin_balance', 'coins'])}\nPremium: ${adminText(detail, ['is_premium', 'premium_status'])}\nCOD eligible: ${adminText(detail, ['is_cod_verified', 'cod_eligible'])}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (context.mounted) showAdminSnack(context, userFacingError(error));
    }
  }

  Future<void> _customerStatus(
    BuildContext context,
    Map<String, dynamic> row,
    String status,
  ) async {
    final reason = await promptAdminText(
      context,
      title: '$status customer',
      hint: 'Reason',
    );
    if (reason == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.setCustomerStatus(
        customerUid: adminText(row, ['uid', 'id']),
        status: status,
        reason: reason,
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _reconcileCod(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final form = await promptAdminForm(
      context,
      title: 'Reconcile COD',
      fields: [
        const AdminFormField(
          key: 'status',
          label: 'Status',
          initial: 'COLLECTED',
        ),
        AdminFormField(
          key: 'amount',
          label: 'Amount collected PKR',
          initial: '${adminNum(row, ['amount_expected_pkr']).toInt()}',
        ),
        const AdminFormField(key: 'reason', label: 'Reason'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.reconcileCodPayment(
        paymentId: adminText(row, ['id']),
        status: form['status'] ?? 'COLLECTED',
        amountCollectedPkr: int.tryParse(form['amount'] ?? '') ?? 0,
        reason: form['reason'] ?? '',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _createSettlement(BuildContext context) async {
    final form = await promptAdminForm(
      context,
      title: 'Create settlement',
      fields: const [
        AdminFormField(key: 'merchant_id', label: 'Merchant id'),
        AdminFormField(key: 'period', label: 'Period label'),
        AdminFormField(key: 'notes', label: 'Notes'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.createSettlement(
        merchantId: form['merchant_id'] ?? '',
        periodLabel: form['period'] ?? '',
        notes: form['notes'] ?? '',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _settlementStatus(
    BuildContext context,
    Map<String, dynamic> row,
    String status,
  ) async {
    final reference = status == 'PAID'
        ? await promptAdminText(context, title: 'Payment reference')
        : '';
    if (status == 'PAID' && (reference == null || reference.isEmpty)) return;
    if (!context.mounted) return;
    await runAdminAction(
      context,
      () => repo.updateSettlementStatus(
        settlementId: adminText(row, ['id']),
        status: status,
        paymentReference: reference ?? '',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _reverseSettlement(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final reason = await promptAdminText(
      context,
      title: 'Reverse settlement',
      hint: 'Reason',
    );
    if (reason == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.reverseSettlement(
        settlementId: adminText(row, ['id']),
        reason: reason,
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _addExpense(BuildContext context) async {
    final form = await promptAdminForm(
      context,
      title: 'Add expense',
      fields: const [
        AdminFormField(key: 'category', label: 'Category', initial: 'OPS'),
        AdminFormField(key: 'title', label: 'Title'),
        AdminFormField(key: 'amount', label: 'Amount PKR'),
        AdminFormField(key: 'notes', label: 'Notes'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.addExpense({
        'p_category': form['category'],
        'p_title': form['title'],
        'p_amount_pkr': int.tryParse(form['amount'] ?? '') ?? 0,
        'p_notes': form['notes'],
      }),
      onSuccess: onReload,
    );
  }

  Future<void> _reviewDetail(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    try {
      final detail = await repo.customerReviewDetail(adminText(row, ['id']));
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Private review'),
          content: Text(
            detail.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (context.mounted) showAdminSnack(context, userFacingError(error));
    }
  }

  Future<void> _reviewStatus(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final form = await promptAdminForm(
      context,
      title: 'Update review status',
      fields: const [
        AdminFormField(key: 'status', label: 'Status', initial: 'IN_REVIEW'),
        AdminFormField(key: 'reason', label: 'Reason'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.updateCustomerReviewStatus(
        reviewId: adminText(row, ['id']),
        newStatus: form['status'] ?? 'IN_REVIEW',
        reason: form['reason'] ?? '',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _reviewNote(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final note = await promptAdminText(context, title: 'Internal admin note');
    if (note == null || note.isEmpty || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.addCustomerReviewNote(
        reviewId: adminText(row, ['id']),
        noteText: note,
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _instruction(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final form = await promptAdminForm(
      context,
      title: 'Merchant improvement instruction',
      fields: const [
        AdminFormField(key: 'title', label: 'Title'),
        AdminFormField(key: 'body', label: 'Instruction'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.issueMerchantInstruction(
        reviewId: adminText(row, ['id']),
        title: form['title'] ?? '',
        body: form['body'] ?? '',
      ),
      onSuccess: onReload,
    );
  }

  Future<void> _upsertArea(
    BuildContext context, [
    Map<String, dynamic>? row,
  ]) async {
    final form = await promptDeliveryAreaForm(context, row: row);
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.upsertDeliveryArea({
        'p_id': form.id,
        'p_city': form.city,
        'p_name': form.name,
        'p_display_label': form.displayLabel,
        'p_center_lat': form.latitude,
        'p_center_lng': form.longitude,
        'p_radius_km': adminNum(row ?? {}, ['radius_km'], 7),
        'p_delivery_fee_pkr': adminNum(row ?? {}, [
          'delivery_fee_pkr',
        ], 100).toInt(),
        'p_free_threshold_pkr': adminNum(row ?? {}, [
          'free_delivery_threshold_pkr',
        ], 1500).toInt(),
        'p_min_order_pkr': adminNum(row ?? {}, ['min_order_pkr']).toInt(),
        'p_is_active': adminBool(row ?? {}, 'is_active', true),
        'p_sort_order': adminNum(row ?? {}, ['sort_order']).toInt(),
      }),
      onSuccess: onReload,
    );
  }

  Future<void> _toggleArea(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    await runAdminAction(
      context,
      () => repo.upsertDeliveryArea({
        'p_id': adminText(row, ['id']),
        'p_city': adminText(row, ['city']),
        'p_name': adminText(row, ['name']),
        'p_display_label': adminText(row, ['display_label']),
        'p_center_lat': adminNum(row, ['center_lat'], 33.6261),
        'p_center_lng': adminNum(row, ['center_lng'], 73.0714),
        'p_radius_km': adminNum(row, ['radius_km'], 7),
        'p_delivery_fee_pkr': adminNum(row, ['delivery_fee_pkr'], 100).toInt(),
        'p_free_threshold_pkr': adminNum(row, [
          'free_delivery_threshold_pkr',
        ], 1500).toInt(),
        'p_min_order_pkr': adminNum(row, ['min_order_pkr']).toInt(),
        'p_is_active': !adminBool(row, 'is_active', true),
        'p_sort_order': adminNum(row, ['sort_order']).toInt(),
      }),
      onSuccess: onReload,
    );
  }

  Future<void> _upsertOffer(
    BuildContext context, [
    Map<String, dynamic>? row,
  ]) async {
    final form = await promptAdminForm(
      context,
      title: row == null ? 'Add offer' : 'Edit offer',
      fields: [
        AdminFormField(
          key: 'id',
          label: 'Offer id',
          initial: adminText(row ?? {}, ['id']),
        ),
        AdminFormField(
          key: 'title',
          label: 'Title',
          initial: adminText(row ?? {}, ['title']),
        ),
        AdminFormField(
          key: 'promo_code',
          label: 'Promo code',
          initial: adminText(row ?? {}, ['promo_code']),
        ),
        AdminFormField(
          key: 'price',
          label: 'Discounted price PKR',
          initial: '${adminNum(row ?? {}, ['discounted_price_pkr']).toInt()}',
        ),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.upsertOffer({
        'p_id': form['id'],
        'p_title': form['title'],
        'p_highlight_badge': adminText(row ?? {}, ['highlight_badge'], 'DEAL'),
        'p_subtitle': adminText(row ?? {}, ['subtitle']),
        'p_description': adminText(row ?? {}, ['description']),
        'p_promo_code': form['promo_code'],
        'p_original_price_pkr': adminNum(row ?? {}, [
          'original_price_pkr',
        ]).toInt(),
        'p_discounted_price_pkr': int.tryParse(form['price'] ?? '') ?? 0,
        'p_min_order_pkr': adminNum(row ?? {}, ['min_order_pkr']).toInt(),
        'p_expiry_label': adminText(row ?? {}, [
          'expiry_label',
        ], 'Limited time'),
        'p_bfc_funding_percent': adminNum(row ?? {}, [
          'bfc_funding_percent',
        ], 100),
        'p_is_active': adminBool(row ?? {}, 'is_active', true),
      }),
      onSuccess: onReload,
    );
  }

  Future<void> _editSupportContact(BuildContext context) async {
    final form = await promptAdminForm(
      context,
      title: 'Support contact',
      fields: [
        AdminFormField(
          key: 'whatsapp',
          label: 'WhatsApp number',
          initial: adminText(payload.extra, ['whatsapp_number']),
        ),
        AdminFormField(
          key: 'label',
          label: 'Display label',
          initial: adminText(payload.extra, [
            'display_label',
          ], 'BFC Payment Support'),
        ),
        const AdminFormField(key: 'reason', label: 'Reason'),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.upsertSupportContact({
        'p_whatsapp_number': form['whatsapp'],
        'p_display_label': form['label'],
        'p_is_enabled': true,
        'p_reason': form['reason'],
      }),
      onSuccess: onReload,
    );
  }

  Future<void> _editSetting(
    BuildContext context,
    Map<String, dynamic> row,
  ) async {
    final form = await promptAdminForm(
      context,
      title: 'Edit setting',
      fields: [
        AdminFormField(
          key: 'value',
          label: 'Value JSON',
          initial: adminText(row, ['value_json', 'value']),
        ),
        const AdminFormField(
          key: 'reason',
          label: 'Reason',
          initial: 'Admin platform setting update',
        ),
      ],
    );
    if (form == null || !context.mounted) return;
    await runAdminAction(
      context,
      () => repo.upsertAppSetting({
        'p_key': adminText(row, ['key']),
        'p_value_json': form['value'],
        'p_is_public': adminBool(row, 'is_public'),
        'p_reason': form['reason'],
      }),
      onSuccess: onReload,
    );
  }
}

class AdminChatsPanel extends StatefulWidget {
  const AdminChatsPanel({
    super.key,
    required this.payload,
    required this.repo,
    required this.onReload,
  });

  final AdminSectionPayload payload;
  final AdminRepository repo;
  final VoidCallback onReload;

  @override
  State<AdminChatsPanel> createState() => _AdminChatsPanelState();
}

class _AdminChatsPanelState extends State<AdminChatsPanel> {
  String? _threadUid;
  List<Map<String, dynamic>> _messages = const [];
  final _reply = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _openThread(Map<String, dynamic> row) async {
    final uid = adminText(row, ['thread_uid', 'customer_uid', 'uid', 'id']);
    setState(() {
      _threadUid = uid;
      _loading = true;
    });
    try {
      final messages = await widget.repo.supportMessages(uid);
      if (mounted) setState(() => _messages = messages);
    } catch (error) {
      if (mounted) showAdminSnack(context, userFacingError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final uid = _threadUid;
    if (uid == null || _reply.text.trim().isEmpty) return;
    await runAdminAction(
      context,
      () => widget.repo.sendSupportReply(threadUid: uid, body: _reply.text),
      onSuccess: () {
        _reply.clear();
        _openThread({'thread_uid': uid});
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Support threads',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (widget.payload.rows.isEmpty)
          const AdminEmptyState(
            title: 'No support threads',
            message: 'Customer and rider conversations will appear here.',
          )
        else
          for (final row in widget.payload.rows)
            AdminRecordCard(
              title: adminText(row, [
                'customer_name',
                'full_name',
                'thread_uid',
              ], 'Thread'),
              subtitle: adminText(row, ['last_message', 'preview', 'subject']),
              status: adminText(row, ['status']),
              onTap: () => _openThread(row),
            ),
        if (_threadUid != null) ...[
          const SizedBox(height: 16),
          const Text(
            'Conversation',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (_loading) const LinearProgressIndicator(),
          for (final message in _messages)
            AdminRecordCard(
              title: adminText(message, ['sender_role', 'sender'], 'Message'),
              subtitle: adminText(message, ['body', 'message']),
            ),
          TextField(
            controller: _reply,
            decoration: const InputDecoration(labelText: 'Reply'),
          ),
          const SizedBox(height: 8),
          FilledButton(onPressed: _send, child: const Text('Send reply')),
        ],
        const SizedBox(height: 20),
        const Text('Complaints', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (widget.payload.secondary.isEmpty)
          const Text('No complaints in this filter.')
        else
          for (final row in widget.payload.secondary)
            AdminRecordCard(
              title: adminText(row, ['subject', 'order_code'], 'Complaint'),
              subtitle: adminText(row, [
                'details',
                'description',
                'resolution_notes',
              ]),
              status: adminText(row, ['status']),
              actions: [
                TextButton(
                  onPressed: () async {
                    final notes = await promptAdminText(
                      context,
                      title: 'Resolve complaint',
                    );
                    if (notes == null || !context.mounted) return;
                    await runAdminAction(
                      context,
                      () => widget.repo.updateComplaint(
                        complaintId: adminText(row, ['id']),
                        status: 'RESOLVED',
                        notes: notes,
                      ),
                      onSuccess: widget.onReload,
                    );
                  },
                  child: const Text('Resolve'),
                ),
              ],
            ),
      ],
    );
  }
}

String _approvalPrice(Map<String, dynamic> row, List<String> keys) {
  for (final key in keys) {
    final value = adminNum(row, [key], -1);
    if (value > 0) return formatPkr(value);
  }
  return formatPkr(0);
}

String _approvalVariants(Map<String, dynamic> row) {
  final raw = row['variants'];
  if (raw is! List || raw.isEmpty) return '';
  final parts = <String>[];
  for (final item in raw) {
    if (item is! Map) continue;
    if (item['is_active'] == false) continue;
    final name = adminText(Map<String, dynamic>.from(item), [
      'pending_display_name',
      'display_name',
    ], 'Size');
    final price = _approvalPrice(Map<String, dynamic>.from(item), [
      'pending_base_price_pkr',
      'merchant_base_price_pkr',
      'approved_customer_price_pkr',
    ]);
    parts.add('$name $price');
  }
  if (parts.isEmpty) return '';
  return ' • ${parts.join(', ')}';
}

class _AdminProductEditDialog extends StatefulWidget {
  const _AdminProductEditDialog({
    required this.row,
    required this.categories,
    required this.repo,
    required this.merchantId,
  });

  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> categories;
  final AdminRepository repo;
  final String merchantId;

  @override
  State<_AdminProductEditDialog> createState() =>
      _AdminProductEditDialogState();
}

class _AdminProductEditDialogState extends State<_AdminProductEditDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _markup;
  late String _category;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final row = widget.row;
    _name = TextEditingController(
      text: adminText(row, ['name', 'product_name']),
    );
    _description = TextEditingController(text: adminText(row, ['description']));
    final productMarkup = row['product_markup_percent'];
    _markup = TextEditingController(
      text: productMarkup == null || '$productMarkup' == 'null'
          ? ''
          : '$productMarkup',
    );
    _category = adminText(row, ['category_id'], 'PIZZA').toUpperCase();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _markup.dispose();
    super.dispose();
  }

  List<String> get _categoryIds {
    final ids = <String>{
      for (final category in widget.categories)
        adminText(category, ['id']).toUpperCase(),
      _category,
    }..removeWhere((id) => id.isEmpty);
    return ids.toList();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final markupText = _markup.text.trim();
    final markup = markupText.isEmpty ? null : double.tryParse(markupText);
    if (name.length < 2) {
      setState(() => _error = 'Enter a product name.');
      return;
    }
    if (markupText.isNotEmpty &&
        (markup == null || markup < 0 || markup > 100)) {
      setState(() => _error = 'Product markup must be between 0 and 100.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repo.updateCatalogProduct(
        productId: adminText(widget.row, ['id', 'product_id']),
        name: name,
        description: _description.text.trim(),
        categoryId: _category,
        platformMarkupPercent: markup,
        clearProductMarkup: markupText.isEmpty,
        merchantId: widget.merchantId,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = userFacingError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final merchantMarkup = adminText(widget.row, [
      'merchant_markup_percent',
      'current_platform_markup_percent',
    ]);
    final merchantPrice = adminNum(widget.row, [
      'merchant_price_pkr',
      'pending_supply_standard_pkr',
      'approved_supply_standard_pkr',
      'pending_base_std_pkr',
    ], -1);
    return AlertDialog(
      title: const Text('Edit product'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                adminText(widget.row, ['merchant_name'], 'Platform catalog'),
                style: const TextStyle(color: BfcColors.mutedText),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Product name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _description,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _categoryIds.contains(_category)
                    ? _category
                    : _categoryIds.first,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final category in _categoryIds)
                    DropdownMenuItem(value: category, child: Text(category)),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _category = value);
                },
              ),
              if (merchantPrice > 0) ...[
                const SizedBox(height: 10),
                Text('Merchant price ${formatPkr(merchantPrice)}'),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _markup,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Product platform markup %',
                  hintText: 'Leave blank to use the merchant markup',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                merchantMarkup.isEmpty
                    ? 'This product has no merchant markup. A product markup applies only to this product.'
                    : 'Merchant markup is $merchantMarkup%. A product markup applies only to this product. Other products keep the merchant markup.',
                style: const TextStyle(
                  color: BfcColors.mutedText,
                  fontSize: 12,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: BfcColors.red)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving' : 'Save'),
        ),
      ],
    );
  }
}

class _AdminOrdersSection extends StatefulWidget {
  const _AdminOrdersSection({required this.page});

  final AdminSectionView page;

  @override
  State<_AdminOrdersSection> createState() => _AdminOrdersSectionState();
}

class _AdminOrdersSectionState extends State<_AdminOrdersSection> {
  final Set<String> _selected = <String>{};

  AdminSectionView get page => widget.page;

  List<Map<String, dynamic>> get _selectedRows => [
    for (final row in page.payload.rows)
      if (_selected.contains(adminOrderId(row))) row,
  ];

  void _toggle(String id, bool selected) {
    setState(() {
      if (selected) {
        _selected.add(id);
      } else {
        _selected.remove(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = page.payload.rows;
    final allSelected =
        rows.isNotEmpty &&
        rows.every((row) => _selected.contains(adminOrderId(row)));
    return page._page(
      statuses: const [
        'ALL',
        'AWAITING_PAYMENT',
        'AWAITING_ADMIN_APPROVAL',
        'PLACED',
        'PREPARING',
        'OUT_FOR_DELIVERY',
        'DELIVERED',
        'CANCELLED',
        'REJECTED',
      ],
      children: [
        AdminSearchBar(
          controller: page.searchController,
          hint: 'Search orders',
          onSubmit: page.onSearch,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: Text(allSelected ? 'Clear selection' : 'Select all'),
              selected: allSelected,
              onSelected: (_) {
                setState(() {
                  if (allSelected) {
                    _selected.clear();
                  } else {
                    _selected
                      ..clear()
                      ..addAll([
                        for (final row in rows) adminOrderId(row),
                      ]..removeWhere((id) => id.isEmpty));
                  }
                });
              },
            ),
            OutlinedButton(
              onPressed: _selectedRows.isEmpty
                  ? null
                  : () => page._closeOrders(
                      context,
                      _selectedRows,
                      status: 'CANCELLED',
                    ),
              child: const Text('Cancel selected'),
            ),
            OutlinedButton(
              onPressed: _selectedRows.isEmpty
                  ? null
                  : () => page._closeOrders(
                      context,
                      _selectedRows,
                      status: 'REJECTED',
                    ),
              child: const Text('Reject selected'),
            ),
            FilledButton(
              onPressed: _selectedRows.isEmpty
                  ? null
                  : () => page._deleteOrders(context, _selectedRows),
              child: const Text('Delete selected'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (rows.isEmpty)
          const AdminEmptyState(
            title: 'No orders found',
            message:
                'Marketplace orders matching this filter will appear here.',
          )
        else
          for (final row in rows)
            AdminRecordCard(
              title: adminText(row, ['order_code', 'id'], 'Order'),
              subtitle:
                  '${adminText(row, ['customer_name'])} • ${adminText(row, ['merchant_display_label', 'merchant_name'])} • ${adminPkr(row, ['total_pkr'])} • rider ${adminText(row, ['rider_name', 'rider_id'], 'unassigned')}',
              status: adminText(row, ['status']),
              leading: Checkbox(
                value: _selected.contains(adminOrderId(row)),
                onChanged: (value) =>
                    _toggle(adminOrderId(row), value ?? false),
              ),
              actions: [
                TextButton(
                  onPressed: () => page._orderDetails(context, row),
                  child: const Text('Details'),
                ),
                TextButton(
                  onPressed: () => page._dispatch(context, row),
                  child: const Text('Approve & dispatch'),
                ),
                TextButton(
                  onPressed: () => page._reassign(context, row),
                  child: const Text('Reassign rider'),
                ),
                TextButton(
                  onPressed: () => page._updateOrder(context, row),
                  child: const Text('Update status'),
                ),
                TextButton(
                  onPressed: () => page._closeOrders(
                    context,
                    [row],
                    status: 'CANCELLED',
                  ),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => page._closeOrders(
                    context,
                    [row],
                    status: 'REJECTED',
                  ),
                  child: const Text('Reject'),
                ),
                TextButton(
                  onPressed: () => page._deleteOrders(context, [row]),
                  child: const Text('Delete'),
                ),
              ],
            ),
      ],
    );
  }
}

class _AdminProductsSection extends StatefulWidget {
  const _AdminProductsSection({required this.page});

  final AdminSectionView page;

  @override
  State<_AdminProductsSection> createState() => _AdminProductsSectionState();
}

class _AdminProductsSectionState extends State<_AdminProductsSection> {
  final Set<String> _selected = <String>{};

  AdminSectionView get page => widget.page;

  List<Map<String, dynamic>> get _selectedRows => [
    for (final row in page.payload.rows)
      if (_selected.contains(adminText(row, ['id']))) row,
  ];

  void _toggle(String id, bool selected) {
    setState(() {
      if (selected) {
        _selected.add(id);
      } else {
        _selected.remove(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final rows = page.payload.rows;
    final allSelected =
        rows.isNotEmpty &&
        rows.every((row) => _selected.contains(adminText(row, ['id'])));
    return page._page(
      children: [
        AdminSearchBar(
          controller: page.searchController,
          hint: 'Search products',
          onSubmit: page.onSearch,
          trailing: FilledButton(
            onPressed: () => page._upsertProduct(context),
            child: const Text('Add product'),
          ),
        ),
        const SizedBox(height: 12),
        page._merchantFilter(),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton(
              onPressed: () => page._upsertCategory(context),
              child: const Text('Add category'),
            ),
            FilterChip(
              label: Text(allSelected ? 'Clear selection' : 'Select all'),
              selected: allSelected,
              onSelected: (_) {
                setState(() {
                  if (allSelected) {
                    _selected.clear();
                  } else {
                    _selected
                      ..clear()
                      ..addAll([
                        for (final row in rows) adminText(row, ['id']),
                      ]);
                  }
                });
              },
            ),
            OutlinedButton(
              onPressed: _selectedRows.isEmpty
                  ? null
                  : () => page._bulkInactive(context, _selectedRows),
              child: const Text('Deactivate selected'),
            ),
            FilledButton(
              onPressed: _selectedRows.isEmpty
                  ? null
                  : () => page._deleteProducts(context, _selectedRows),
              child: const Text('Delete selected'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (page.payload.secondary.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in page.payload.secondary)
                Chip(label: Text(adminText(category, ['name', 'id']))),
            ],
          ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          AdminEmptyState(
            title: 'No products found',
            message: page.merchantId.isEmpty
                ? 'Create a catalog product to get started.'
                : page.searchController.text.trim().isEmpty
                ? 'This merchant has no products in the catalog.'
                : 'This merchant has no products matching the current search.',
          )
        else
          for (final row in rows)
            AdminRecordCard(
              title: adminText(row, ['name'], 'Product'),
              subtitle:
                  '${adminText(row, ['merchant_name'], 'Platform catalog')} • ${adminText(row, ['category_id', 'category_name'])} • ${adminPkr(row, ['merchant_price_pkr', 'base_retail_price_pkr', 'retail_price_pkr'])} • ${page._markupLabel(row)}',
              status: adminBool(row, 'is_active', true) ? 'ACTIVE' : 'INACTIVE',
              leading: Checkbox(
                value: _selected.contains(adminText(row, ['id'])),
                onChanged: (value) =>
                    _toggle(adminText(row, ['id']), value ?? false),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Edit product',
                    onPressed: () => page._editCatalogProduct(context, row),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Delete product',
                    onPressed: () => page._deleteProducts(context, [row]),
                    icon: const Icon(Icons.delete_outline, color: BfcColors.red),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => page._editCatalogProduct(context, row),
                  child: const Text('Edit'),
                ),
                TextButton(
                  onPressed: () => page._toggleProduct(context, row),
                  child: Text(
                    adminBool(row, 'is_active', true)
                        ? 'Deactivate'
                        : 'Activate',
                  ),
                ),
                TextButton(
                  onPressed: () => page._gallery(context, row),
                  child: const Text('Gallery'),
                ),
                TextButton(
                  onPressed: () => page._areaOverride(context, row),
                  child: const Text('Area availability'),
                ),
              ],
            ),
      ],
    );
  }
}

class _AreaAvailabilityDialog extends StatefulWidget {
  const _AreaAvailabilityDialog({
    required this.productName,
    required this.areas,
  });

  final String productName;
  final List<Map<String, dynamic>> areas;

  @override
  State<_AreaAvailabilityDialog> createState() => _AreaAvailabilityDialogState();
}

class _AreaAvailabilityDialogState extends State<_AreaAvailabilityDialog> {
  late String _areaId;
  bool _available = true;
  final _price = TextEditingController();

  @override
  void initState() {
    super.initState();
    _areaId = widget.areas.isEmpty
        ? ''
        : adminText(widget.areas.first, ['id']);
  }

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Area availability · ${widget.productName}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.areas.isEmpty)
              const Text('No delivery areas are loaded.')
            else
              DropdownButtonFormField<String>(
                initialValue: _areaId.isEmpty ? null : _areaId,
                decoration: const InputDecoration(
                  labelText: 'Delivery area',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final area in widget.areas)
                    DropdownMenuItem(
                      value: adminText(area, ['id']),
                      child: Text(
                        adminText(area, ['display_label', 'name', 'id']),
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _areaId = value);
                },
              ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Available to customers in this area'),
              subtitle: const Text(
                'Turn this off to hide the product from the customer app in the selected area.',
              ),
              value: _available,
              onChanged: (value) => setState(() => _available = value),
            ),
            if (_available) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _price,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Optional area price PKR',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _areaId.isEmpty
              ? null
              : () => Navigator.pop(context, {
                  'area_id': _areaId,
                  'available': _available ? 'true' : 'false',
                  'price': _price.text.trim(),
                }),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
