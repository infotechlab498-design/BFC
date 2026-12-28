package com.example.presentation.screens.superadmin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ExitToApp
import androidx.compose.material.icons.filled.AdminPanelSettings
import androidx.compose.material.icons.filled.Assessment
import androidx.compose.material.icons.filled.Chat
import androidx.compose.material.icons.filled.Dashboard
import androidx.compose.material.icons.filled.DeliveryDining
import androidx.compose.material.icons.filled.FactCheck
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Inventory2
import androidx.compose.material.icons.filled.LocalOffer
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.MoneyOff
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material.icons.filled.Payments
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.Percent
import androidx.compose.material.icons.filled.PriceChange
import androidx.compose.material.icons.filled.ReceiptLong
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.NavigationDrawerItem
import androidx.compose.material3.NavigationDrawerItemDefaults
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.PermanentDrawerSheet
import androidx.compose.material3.PermanentNavigationDrawer
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminDateFilter
import com.example.data.supabase.AdminSection
import com.example.data.supabase.EdgeCreateMerchantRequest
import com.example.data.supabase.RpcAdminSetAreaOverrideRequest
import com.example.data.supabase.RpcAdminUpdateMerchantRequest
import com.example.data.supabase.RpcAdminUpsertCategoryRequest
import com.example.data.supabase.RpcAdminUpsertProductRequest
import com.example.presentation.screens.EmptyRoleCard
import com.example.presentation.state.SuperAdminOpsUiState
import com.example.presentation.state.SuperAdminOpsViewModel
import com.example.presentation.state.SuperAdminUiState
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcWhite
import com.example.ui.theme.currentResponsive
import kotlinx.coroutines.launch

@Composable
fun SuperAdminShellScreen(
  adminEmail: String,
  uiState: SuperAdminUiState,
  opsState: SuperAdminOpsUiState,
  opsViewModel: SuperAdminOpsViewModel,
  onLoadInitial: () -> Unit,
  onSelectSection: (AdminSection) -> Unit,
  onSelectDateFilter: (AdminDateFilter) -> Unit,
  onApplyCustomRange: (Long, Long) -> Unit,
  onRefresh: () -> Unit,
  onAuditSearchChange: (String) -> Unit,
  onLoadMoreAuditLogs: () -> Unit,
  onMerchantSearchChange: (String) -> Unit,
  onApplyMerchantSearch: () -> Unit,
  onMerchantStatusFilterChange: (String) -> Unit,
  onMerchantAreaFilterChange: (String) -> Unit,
  onLoadMoreMerchants: () -> Unit,
  onCreateMerchant: (EdgeCreateMerchantRequest, (Boolean) -> Unit) -> Unit,
  onUpdateMerchant: (RpcAdminUpdateMerchantRequest, (Boolean) -> Unit) -> Unit,
  onSetMerchantStatus: (String, String, String, (Boolean) -> Unit) -> Unit,
  onLoadMerchantDetailStats: (String) -> Unit,
  onClearMerchantDetailStats: () -> Unit,
  onResetUserPassword: (String, String?, String, (Boolean) -> Unit) -> Unit,
  onOnboardingFilterChange: (String) -> Unit,
  onReviewOnboarding: (String, String, String, (Boolean) -> Unit) -> Unit,
  onProductSearchChange: (String) -> Unit,
  onApplyProductSearch: () -> Unit,
  onProductCategoryFilterChange: (String) -> Unit,
  onProductIncludeInactiveChange: (Boolean) -> Unit,
  onLoadMoreProducts: () -> Unit,
  onUpsertCategory: (RpcAdminUpsertCategoryRequest, (Boolean) -> Unit) -> Unit,
  onUpsertProduct: (RpcAdminUpsertProductRequest, (Boolean) -> Unit) -> Unit,
  onSetAreaOverride: (RpcAdminSetAreaOverrideRequest, (Boolean) -> Unit) -> Unit,
  onSupplyPriceFilterChange: (String) -> Unit,
  onReviewSupplyPrice: (String, String, Boolean, String, String?, (Boolean) -> Unit) -> Unit,
  onLoadPriceHistory: (String?, String?) -> Unit,
  onClearPriceHistory: () -> Unit,
  onLogout: () -> Unit,
  onOpenNotifications: () -> Unit = {},
  onLoadMerchantAvailability: (String) -> Unit = {},
  onApplyMerchantOverride: (merchantId: String, overrideType: String, durationMinutes: Int?, reason: String, (Boolean) -> Unit) -> Unit = { _, _, _, _, _ -> },
  modifier: Modifier = Modifier,
) {
  val resp = currentResponsive()
  val isWide = resp.useNavigationRail
  val drawerState = rememberDrawerState(DrawerValue.Closed)
  val scope = rememberCoroutineScope()

  LaunchedEffect(Unit) {
    if (uiState.metrics == null && !uiState.isLoadingMetrics) {
      onLoadInitial()
    }
  }

  val drawerContent: @Composable () -> Unit = {
    AdminSidebarContent(
      adminEmail = adminEmail,
      selected = uiState.selectedSection,
      onSelect = { section ->
        onSelectSection(section)
        if (!isWide) scope.launch { drawerState.close() }
      },
      onLogout = onLogout,
    )
  }

  val mainPane: @Composable () -> Unit = {
    Column(
      modifier = modifier
        .fillMaxSize()
        .background(BfcBackground)
        .navigationBarsPadding(),
    ) {
      // Compact enterprise top bar
      Surface(color = BfcWhite, shadowElevation = 2.dp, modifier = Modifier.fillMaxWidth()) {
        Row(
          modifier = Modifier
            .fillMaxWidth()
            .height(56.dp)
            .padding(horizontal = 8.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
          if (!isWide) {
            IconButton(
              onClick = { scope.launch { drawerState.open() } },
              modifier = Modifier.testTag("admin_drawer_button"),
            ) {
              Icon(Icons.Filled.Menu, contentDescription = "Open menu", tint = BfcCharcoal)
            }
          }
          Column(modifier = Modifier.weight(1f).padding(start = if (isWide) 8.dp else 0.dp)) {
            Text(
              text = uiState.selectedSection.title,
              style = MaterialTheme.typography.titleMedium,
              color = BfcCharcoal,
              fontWeight = FontWeight.Bold,
              maxLines = 1,
            )
            Text(
              text = uiState.lastSyncedLabel ?: "BFC Super Admin • Live Supabase",
              style = MaterialTheme.typography.labelSmall,
              color = BfcMutedText,
              maxLines = 1,
            )
          }
          IconButton(
            onClick = onOpenNotifications,
            modifier = Modifier.testTag("admin_notifications_button"),
          ) {
            BadgedBox(
              badge = {
                if (uiState.notificationCenterUnreadCount > 0) {
                  Badge(containerColor = BfcRed, contentColor = BfcWhite) {
                    Text(uiState.notificationCenterUnreadCount.toString())
                  }
                }
              }
            ) {
              Icon(
                imageVector = if (uiState.urgentNotificationCount > 0 || uiState.unacknowledgedOrdersCount > 0) {
                  Icons.Filled.NotificationsActive
                } else {
                  Icons.Filled.Notifications
                },
                contentDescription = "Super Admin Notifications",
                tint = if (uiState.urgentNotificationCount > 0 || uiState.unacknowledgedOrdersCount > 0) {
                  BfcRed
                } else {
                  BfcCharcoal
                },
              )
            }
          }
          IconButton(
            onClick = onRefresh,
            modifier = Modifier.testTag("admin_refresh_button"),
          ) {
            Icon(Icons.Filled.Refresh, contentDescription = "Refresh", tint = BfcCharcoal)
          }
          IconButton(
            onClick = onLogout,
            modifier = Modifier.testTag("admin_logout_button"),
          ) {
            Icon(Icons.AutoMirrored.Filled.ExitToApp, contentDescription = "Sign Out", tint = BfcRed)
          }
        }
      }

      if (
        uiState.isLoadingMetrics ||
        uiState.isLoadingLogs ||
        uiState.isLoadingMerchants ||
        uiState.isLoadingOnboarding ||
        uiState.isLoadingCatalog ||
        uiState.isLoadingPrices ||
        uiState.isMutating ||
        opsState.isLoading ||
        opsState.isMutating
      ) {
        LinearProgressIndicator(
          modifier = Modifier.fillMaxWidth(),
          color = BfcRed,
          trackColor = BfcRedSoft,
        )
      }

      if (uiState.unacknowledgedOrdersCount > 0 || uiState.availabilityHoldsCount > 0) {
        Surface(
          color = BfcRedSoft,
          border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.4f)),
          modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 6.dp)
            .testTag("admin_urgent_alerts_strip"),
          shape = RoundedCornerShape(12.dp),
        ) {
          Row(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
          ) {
            Text(
              text = buildString {
                if (uiState.unacknowledgedOrdersCount > 0) {
                  append("${uiState.unacknowledgedOrdersCount} unacknowledged kitchen order(s) ")
                }
                if (uiState.availabilityHoldsCount > 0) {
                  if (isNotEmpty()) append("• ")
                  append("${uiState.availabilityHoldsCount} order(s) on availability hold")
                }
              },
              style = MaterialTheme.typography.labelMedium,
              color = BfcRed,
              fontWeight = FontWeight.Bold,
              modifier = Modifier.weight(1f),
            )
            TextButton(onClick = onOpenNotifications) {
              Text("Alerts", color = BfcRed, fontWeight = FontWeight.Bold)
            }
            TextButton(onClick = { onSelectSection(AdminSection.ORDERS) }) {
              Text("Orders", color = BfcCharcoal, fontWeight = FontWeight.Bold)
            }
          }
        }
      }

      when (uiState.selectedSection) {
        AdminSection.OVERVIEW -> SuperAdminOverviewContent(
          uiState = uiState,
          isWideLayout = isWide,
          onSelectFilter = onSelectDateFilter,
          onApplyCustomRange = onApplyCustomRange,
          onRetry = onRefresh,
          onNavigateSection = onSelectSection,
        )
        AdminSection.MERCHANTS -> SuperAdminMerchantsContent(
          uiState = uiState,
          onSearchChange = onMerchantSearchChange,
          onApplySearch = onApplyMerchantSearch,
          onStatusFilterChange = onMerchantStatusFilterChange,
          onAreaFilterChange = onMerchantAreaFilterChange,
          onLoadMore = onLoadMoreMerchants,
          onRefresh = onRefresh,
          onCreateMerchant = onCreateMerchant,
          onUpdateMerchant = onUpdateMerchant,
          onSetMerchantStatus = onSetMerchantStatus,
          onLoadDetailStats = onLoadMerchantDetailStats,
          onClearDetailStats = onClearMerchantDetailStats,
          onResetPassword = onResetUserPassword,
          onLoadMerchantAvailability = onLoadMerchantAvailability,
          onApplyMerchantOverride = onApplyMerchantOverride,
        )
        AdminSection.MERCHANT_APPROVALS -> SuperAdminMerchantApprovalsContent(
          uiState = uiState,
          onFilterChange = onOnboardingFilterChange,
          onRefresh = onRefresh,
          onReview = onReviewOnboarding,
        )
        AdminSection.PRODUCTS -> SuperAdminProductsContent(
          uiState = uiState,
          onSearchChange = onProductSearchChange,
          onApplySearch = onApplyProductSearch,
          onCategoryFilterChange = onProductCategoryFilterChange,
          onIncludeInactiveChange = onProductIncludeInactiveChange,
          onLoadMore = onLoadMoreProducts,
          onRefresh = onRefresh,
          onUpsertCategory = onUpsertCategory,
          onUpsertProduct = onUpsertProduct,
          onSetAreaOverride = onSetAreaOverride,
          onLoadPriceHistory = onLoadPriceHistory,
          onClearPriceHistory = onClearPriceHistory,
        )
        AdminSection.PRICE_APPROVALS -> SuperAdminPriceApprovalsContent(
          uiState = uiState,
          onFilterChange = onSupplyPriceFilterChange,
          onRefresh = onRefresh,
          onReview = onReviewSupplyPrice,
          onLoadPriceHistory = onLoadPriceHistory,
          onClearPriceHistory = onClearPriceHistory,
        )
        AdminSection.DEAL_APPROVALS -> SuperAdminDealApprovalsContent(
          deals = opsState.adminDeals,
          statusFilter = opsState.adminDealsStatusFilter,
          isBusy = opsState.isLoading || opsState.isMutating,
          onSelectFilter = opsViewModel::setAdminDealsStatusFilter,
          onReviewDeal = opsViewModel::reviewDeal,
          onSetPromotion = { id, feat, prio, susp, reason ->
            opsViewModel.setDealPromotion(id, feat, prio, susp, reason)
          },
        )
        AdminSection.PLATFORM_PRICING -> SuperAdminPlatformPricingContent(
          settings = opsState.platformPricing,
          isBusy = opsState.isLoading || opsState.isMutating,
          onUpdateMarkup = opsViewModel::updatePlatformMarkup,
          onRefresh = opsViewModel::refreshPlatformPricing,
        )
        AdminSection.DELIVERY_PRICING -> SuperAdminDeliveryPricingContent(
          rules = opsState.deliveryPricingRules,
          history = opsState.deliveryPricingHistory,
          isBusy = opsState.isLoading || opsState.isMutating,
          onUpsertRule = opsViewModel::upsertDeliveryPricingRule,
        )
        AdminSection.MERCHANT_CHARGES -> SuperAdminMerchantChargesContent(
          charges = opsState.merchantCharges,
          activeHistory = opsState.activeMerchantChargeHistory,
          selectedHistoryMerchantId = opsState.selectedChargeMerchantId,
          isBusy = opsState.isLoading || opsState.isMutating,
          onUpsertCharge = opsViewModel::upsertMerchantPlatformCharge,
          onLoadHistory = opsViewModel::loadMerchantChargeHistory,
          onClearHistory = opsViewModel::clearMerchantChargeHistory,
          onRefresh = opsViewModel::refreshMerchantCharges,
        )
        AdminSection.PAYMENT_MANAGEMENT -> SuperAdminPaymentManagementContent(
          accounts = opsState.paymentAccounts,
          accountHistory = opsState.paymentAccountHistory,
          submissions = opsState.prepaidSubmissions,
          submissionFilter = opsState.prepaidSubmissionFilter,
          isBusy = opsState.isLoading || opsState.isMutating,
          onFilterChange = opsViewModel::setPrepaidSubmissionFilter,
          onUpsertAccount = opsViewModel::upsertPaymentAccount,
          onVerifySubmission = opsViewModel::verifyPrepaidPayment,
          onRejectSubmission = opsViewModel::rejectPrepaidPayment,
          onRefresh = opsViewModel::refreshPaymentManagement,
        )
        AdminSection.ORDERS -> SuperAdminOrdersContent(
          opsState = opsState,
          onSearchChange = { q -> opsViewModel.updateOrderFilters(search = q, auto = false) },
          onApplySearch = opsViewModel::refreshOrders,
          onStatusFilterChange = { st -> opsViewModel.updateOrderFilters(status = st) },
          onRefresh = onRefresh,
          onReassignRider = opsViewModel::reassignOrderRider,
          onUpdateStatus = opsViewModel::updateOrderStatus,
          onVerifyPrepaidPayment = opsViewModel::verifyPrepaidPayment,
          onApproveAndDispatch = opsViewModel::approveAndDispatchOrder,
        )
        AdminSection.RIDERS -> SuperAdminRidersContent(
          opsState = opsState,
          merchants = uiState.merchants,
          onSearchChange = { q -> opsViewModel.updateRiderFilters(search = q, auto = false) },
          onApplySearch = opsViewModel::refreshRiders,
          onStatusFilterChange = { st -> opsViewModel.updateRiderFilters(status = st) },
          onRefresh = onRefresh,
          onSetRiderStatus = opsViewModel::setRiderStatus,
          onCreateRider = opsViewModel::createRider,
        )
        AdminSection.FINANCE -> SuperAdminFinanceContent(
          opsState = opsState,
          onSelectFilter = opsViewModel::selectFinanceDateFilter,
          onRefresh = onRefresh,
        )
        AdminSection.COD_RECONCILIATION -> SuperAdminCodContent(
          opsState = opsState,
          onFilterChange = opsViewModel::setCodFilter,
          onRefresh = onRefresh,
          onReconcile = opsViewModel::reconcileCod,
        )
        AdminSection.SETTLEMENTS -> SuperAdminSettlementsContent(
          opsState = opsState,
          merchants = uiState.merchants,
          onFilterChange = opsViewModel::setSettlementFilter,
          onRefresh = onRefresh,
          onCreateSettlement = opsViewModel::createSettlement,
          onUpdateStatus = opsViewModel::updateSettlementStatus,
          onReverse = opsViewModel::reverseSettlement,
        )
        AdminSection.EXPENSES -> SuperAdminExpensesContent(
          opsState = opsState,
          onRefresh = onRefresh,
          onAddExpense = opsViewModel::addExpense,
        )
        AdminSection.CUSTOMERS -> SuperAdminCustomersContent(
          opsState = opsState,
          onSearchChange = { q -> opsViewModel.updateCustomerFilters(search = q, auto = false) },
          onApplySearch = opsViewModel::refreshCustomers,
          onStatusFilterChange = { st -> opsViewModel.updateCustomerFilters(status = st) },
          onRefresh = onRefresh,
          onSetCustomerStatus = opsViewModel::setCustomerStatus,
          onInspectLoyalty = opsViewModel::inspectCustomerLoyalty,
          onCloseLoyalty = opsViewModel::closeCustomerLoyalty,
        )
        AdminSection.CHATS -> SuperAdminChatsSupportContent(
          opsState = opsState,
          onComplaintFilterChange = opsViewModel::setComplaintFilter,
          onRefresh = onRefresh,
          onOpenThread = opsViewModel::openSupportThread,
          onCloseThread = opsViewModel::closeSupportThread,
          onSendReply = opsViewModel::sendSupportReply,
          onUpdateComplaint = opsViewModel::updateComplaint,
        )
        AdminSection.CUSTOMER_REVIEWS -> SuperAdminCustomerReviewsContent(
          reviews = opsState.customerReviews,
          merchantOptions = uiState.merchants.map { it.id to it.name },
          selectedMerchantId = opsState.reviewMerchantFilter,
          selectedCategory = opsState.reviewCategoryFilter,
          selectedStatus = opsState.reviewStatusFilter,
          selectedDateFilter = opsState.reviewDateFilter,
          activeDetail = opsState.activeReviewDetail,
          isBusy = opsState.isLoading || opsState.isMutating,
          onFilterChange = opsViewModel::updateReviewFilters,
          onOpenDetail = opsViewModel::openCustomerReviewDetail,
          onCloseDetail = opsViewModel::closeCustomerReviewDetail,
          onUpdateStatus = opsViewModel::updateCustomerReviewStatus,
          onAddInternalNote = opsViewModel::addCustomerReviewNote,
          onIssueInstruction = opsViewModel::issueMerchantInstruction,
          onRefresh = opsViewModel::refreshCustomerReviews,
        )
        AdminSection.DELIVERY_AREAS -> SuperAdminDeliveryAreasContent(
          opsState = opsState,
          onRefresh = onRefresh,
          onUpsertArea = opsViewModel::upsertArea,
        )
        AdminSection.OFFERS -> SuperAdminOffersContent(
          opsState = opsState,
          onRefresh = onRefresh,
          onUpsertOffer = opsViewModel::upsertOffer,
        )
        AdminSection.REPORTS -> SuperAdminReportsContent(
          opsState = opsState,
          onSelectReportType = opsViewModel::selectReportType,
          onSelectDateFilter = opsViewModel::selectFinanceDateFilter,
          onRefresh = onRefresh,
        )
        AdminSection.SETTINGS -> SuperAdminSettingsContent(
          opsState = opsState,
          onRefresh = onRefresh,
          onUpsertSetting = opsViewModel::upsertSetting,
          onUpsertSupportContact = opsViewModel::upsertSupportContact,
        )
        AdminSection.AUDIT_LOGS -> SuperAdminAuditLogsContent(
          uiState = uiState,
          onSearchChange = onAuditSearchChange,
          onRefresh = onRefresh,
          onLoadMore = onLoadMoreAuditLogs,
        )
      }
    }
  }

  if (isWide) {
    PermanentNavigationDrawer(
      drawerContent = {
        PermanentDrawerSheet(
          drawerContainerColor = BfcWhite,
          modifier = Modifier.width(248.dp),
        ) { drawerContent() }
      },
    ) { mainPane() }
  } else {
    ModalNavigationDrawer(
      drawerState = drawerState,
      drawerContent = {
        ModalDrawerSheet(
          drawerContainerColor = BfcWhite,
          modifier = Modifier.width(272.dp),
        ) { drawerContent() }
      },
    ) { mainPane() }
  }
}

@Composable
private fun AdminSidebarContent(
  adminEmail: String,
  selected: AdminSection,
  onSelect: (AdminSection) -> Unit,
  onLogout: () -> Unit,
) {
  Column(modifier = Modifier.fillMaxHeight().navigationBarsPadding()) {
    Column(
      modifier = Modifier
        .fillMaxWidth()
        .background(BfcCharcoal)
        .padding(16.dp),
      verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
      Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Icons.Filled.AdminPanelSettings, contentDescription = null, tint = BfcRed, modifier = Modifier.size(24.dp))
        Text("BFC Command Center", style = MaterialTheme.typography.titleMedium, color = BfcWhite, fontWeight = FontWeight.Bold)
      }
      Text(adminEmail.ifBlank { "SUPER_ADMIN" }, style = MaterialTheme.typography.bodySmall, color = BfcWhite.copy(alpha = 0.78f), maxLines = 1)
    }

    val grouped = AdminSection.entries.groupBy { it.group }
    LazyColumn(
      modifier = Modifier.weight(1f),
      contentPadding = PaddingValues(vertical = 8.dp, horizontal = 8.dp),
    ) {
      grouped.forEach { (groupName, sections) ->
        item {
          Text(
            text = groupName.uppercase(),
            style = MaterialTheme.typography.labelSmall,
            color = BfcMutedText,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
          )
        }
        items(sections, key = { it.name }) { section ->
          NavigationDrawerItem(
            label = { Text(section.title, maxLines = 1, style = MaterialTheme.typography.bodyMedium) },
            icon = { Icon(sectionIcon(section), contentDescription = null, modifier = Modifier.size(20.dp)) },
            selected = section == selected,
            onClick = { onSelect(section) },
            colors = NavigationDrawerItemDefaults.colors(
              selectedContainerColor = BfcRedSoft,
              selectedIconColor = BfcRed,
              selectedTextColor = BfcRed,
              unselectedIconColor = BfcMutedText,
              unselectedTextColor = BfcCharcoal,
            ),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }

    HorizontalDivider(color = BfcBorder)
    OutlinedButton(
      onClick = onLogout,
      border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.4f)),
      modifier = Modifier.fillMaxWidth().padding(12.dp).height(48.dp),
    ) {
      Icon(Icons.AutoMirrored.Filled.ExitToApp, contentDescription = null, tint = BfcRed, modifier = Modifier.size(18.dp))
      Spacer(Modifier.width(8.dp))
      Text("Sign Out", color = BfcRed, fontWeight = FontWeight.Bold)
    }
  }
}

@Composable
private fun SuperAdminAuditLogsContent(
  uiState: SuperAdminUiState,
  onSearchChange: (String) -> Unit,
  onRefresh: () -> Unit,
  onLoadMore: () -> Unit,
) {
  val query = uiState.auditSearchQuery.trim()
  val filtered = if (query.isBlank()) {
    uiState.auditLogs
  } else {
    uiState.auditLogs.filter {
      it.action.contains(query, ignoreCase = true) ||
        it.targetTable.contains(query, ignoreCase = true) ||
        it.targetId.contains(query, ignoreCase = true) ||
        (it.reason?.contains(query, ignoreCase = true) == true)
    }
  }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    item {
      OutlinedTextField(
        value = uiState.auditSearchQuery,
        onValueChange = onSearchChange,
        label = { Text("Search action, table, target or reason") },
        singleLine = true,
        modifier = Modifier.fillMaxWidth(),
      )
    }
    if (uiState.errorMessage != null) {
      item {
        Text(uiState.errorMessage, style = MaterialTheme.typography.bodySmall, color = BfcRed)
      }
    }
    if (filtered.isEmpty() && !uiState.isLoadingLogs) {
      item {
        EmptyRoleCard(
          icon = Icons.Filled.History,
          title = "No audit entries",
          body = "Administrative actions are recorded immutably in public.audit_logs.",
        )
      }
    } else {
      items(filtered, key = { it.id }) { log ->
        Surface(
          shape = RoundedCornerShape(14.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
              Text(log.action, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              Text(log.actorRole ?: "SYSTEM", style = MaterialTheme.typography.labelSmall, color = BfcRed, fontWeight = FontWeight.Bold)
            }
            Text("${log.targetTable} • ${log.targetId}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            log.reason?.takeIf { it.isNotBlank() }?.let {
              Text("Reason: $it", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            }
            Text(log.createdAt.take(19).replace("T", " "), style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
          }
        }
      }
    }
    if (uiState.auditHasMore) {
      item {
        OutlinedButton(
          onClick = onLoadMore,
          modifier = Modifier.fillMaxWidth().height(48.dp),
        ) { Text("Load Older Logs", color = BfcCharcoal) }
      }
    }
    item {
      OutlinedButton(
        onClick = onRefresh,
        modifier = Modifier.fillMaxWidth().height(48.dp),
      ) { Text("Refresh Audit Logs", color = BfcRed) }
    }
  }
}

private fun sectionIcon(section: AdminSection): ImageVector = when (section) {
  AdminSection.OVERVIEW -> Icons.Filled.Dashboard
  AdminSection.MERCHANTS -> Icons.Filled.Storefront
  AdminSection.MERCHANT_APPROVALS -> Icons.Filled.FactCheck
  AdminSection.PRODUCTS -> Icons.Filled.Inventory2
  AdminSection.PRICE_APPROVALS -> Icons.Filled.PriceChange
  AdminSection.DEAL_APPROVALS -> Icons.Filled.LocalOffer
  AdminSection.PLATFORM_PRICING -> Icons.Filled.PriceChange
  AdminSection.MERCHANT_CHARGES -> Icons.Filled.Percent
  AdminSection.DELIVERY_PRICING -> Icons.Filled.DeliveryDining
  AdminSection.PAYMENT_MANAGEMENT -> Icons.Filled.AccountBalanceWallet
  AdminSection.ORDERS -> Icons.Filled.ReceiptLong
  AdminSection.RIDERS -> Icons.Filled.DeliveryDining
  AdminSection.CUSTOMERS -> Icons.Filled.People
  AdminSection.FINANCE -> Icons.Filled.AccountBalanceWallet
  AdminSection.COD_RECONCILIATION -> Icons.Filled.Payments
  AdminSection.SETTLEMENTS -> Icons.Filled.Payments
  AdminSection.EXPENSES -> Icons.Filled.MoneyOff
  AdminSection.CHATS -> Icons.Filled.Chat
  AdminSection.CUSTOMER_REVIEWS -> Icons.Filled.Feedback
  AdminSection.DELIVERY_AREAS -> Icons.Filled.LocationOn
  AdminSection.OFFERS -> Icons.Filled.LocalOffer
  AdminSection.REPORTS -> Icons.Filled.Assessment
  AdminSection.AUDIT_LOGS -> Icons.Filled.History
  AdminSection.SETTINGS -> Icons.Filled.Settings
}
