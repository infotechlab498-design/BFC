package com.example.presentation.state

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.example.data.supabase.AdminAppSettingRowDto
import com.example.data.supabase.AdminCodPaymentRowDto
import com.example.data.supabase.AdminComplaintRowDto
import com.example.data.supabase.AdminCustomerLoyaltyDetailDto
import com.example.data.supabase.AdminCustomerRowDto
import com.example.data.supabase.AdminDateFilter
import com.example.data.supabase.AdminDeliveryAreaRowDto
import com.example.data.supabase.AdminExpenseRowDto
import com.example.data.supabase.AdminFinanceSummaryDto
import com.example.data.supabase.AdminOfferRowDto
import com.example.data.supabase.AdminOrderRowDto
import com.example.data.supabase.AdminRiderRowDto
import com.example.data.supabase.AdminSection
import com.example.data.supabase.AdminSettlementRowDto
import com.example.data.supabase.AdminSupportMessageDto
import com.example.data.supabase.AdminSupportThreadDto
import com.example.data.supabase.EdgeCreateRiderRequest
import com.example.data.supabase.RpcAdminAddExpenseRequest
import com.example.data.supabase.RpcAdminUpsertDeliveryAreaRequest
import com.example.data.supabase.RpcAdminUpsertOfferRequest
import com.example.data.supabase.RpcAdminUpsertSettingRequest
import com.example.data.supabase.SuperAdminRepository
import com.example.data.supabase.buildCsvFromMaps
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

@Immutable
data class SuperAdminOpsUiState(
  // Phase D: Orders & Riders
  val orders: List<AdminOrderRowDto> = emptyList(),
  val orderSearch: String = "",
  val orderStatusFilter: String = "ALL",
  val riders: List<AdminRiderRowDto> = emptyList(),
  val riderSearch: String = "",
  val riderStatusFilter: String = "ALL",
  // Phase E: Finance, COD, Settlements & Expenses
  val financeSummary: AdminFinanceSummaryDto? = null,
  val financeDateFilter: AdminDateFilter = AdminDateFilter.LAST_30_DAYS,
  val codPayments: List<AdminCodPaymentRowDto> = emptyList(),
  val codStatusFilter: String = "ALL",
  val settlements: List<AdminSettlementRowDto> = emptyList(),
  val settlementStatusFilter: String = "ALL",
  val expenses: List<AdminExpenseRowDto> = emptyList(),
  // Phase F: Customers, Complaints & Support Inbox
  val customers: List<AdminCustomerRowDto> = emptyList(),
  val customerSearch: String = "",
  val customerStatusFilter: String = "ALL",
  val complaints: List<AdminComplaintRowDto> = emptyList(),
  val complaintStatusFilter: String = "ALL",
  val supportThreads: List<AdminSupportThreadDto> = emptyList(),
  val activeThreadUid: String? = null,
  val activeThreadMessages: List<AdminSupportMessageDto> = emptyList(),
  // Phase G: Areas, Offers, Reports & Settings
  val adminAreas: List<AdminDeliveryAreaRowDto> = emptyList(),
  val offers: List<AdminOfferRowDto> = emptyList(),
  val reportType: String = "ORDERS",
  val reportRows: List<Map<String, Any?>> = emptyList(),
  val reportCsvPreview: String = "",
  val settings: List<AdminAppSettingRowDto> = emptyList(),
  val activeCustomerLoyalty: AdminCustomerLoyaltyDetailDto? = null,
  // Phase 15: Dynamic Platform Markup, Merchant Deal Approvals, Delivery Pricing & Financial Breakdown
  val platformPricing: com.example.domain.model.PlatformPricingSettings? = null,
  val adminDeals: List<com.example.domain.model.MerchantDeal> = emptyList(),
  val adminDealsStatusFilter: String = "PENDING",
  val deliveryPricingRules: List<com.example.domain.model.DeliveryPricingRule> = emptyList(),
  val deliveryPricingHistory: List<com.example.domain.model.DeliveryPricingHistoryEntry> = emptyList(),
  val financialBreakdown: com.example.domain.model.FinancialBreakdown? = null,
  // Phase 15 Extension: Platform Payment Receiving Accounts & Merchant-Specific Charges
  val paymentAccounts: List<com.example.domain.model.AdminPaymentAccount> = emptyList(),
  val paymentAccountHistory: List<com.example.domain.model.PaymentAccountHistoryEntry> = emptyList(),
  val prepaidSubmissions: List<com.example.domain.model.PrepaidPaymentSubmission> = emptyList(),
  val prepaidSubmissionFilter: String = "PENDING_VERIFICATION",
  val merchantCharges: List<com.example.domain.model.MerchantPlatformChargeRow> = emptyList(),
  val activeMerchantChargeHistory: List<com.example.domain.model.MerchantPlatformChargeHistoryEntry> = emptyList(),
  val selectedChargeMerchantId: String? = null,
  // Private Customer Review & Merchant Improvement Management
  val customerReviews: List<com.example.domain.model.AdminCustomerReviewRow> = emptyList(),
  val reviewMerchantFilter: String = "ALL",
  val reviewCategoryFilter: String = "ALL",
  val reviewStatusFilter: String = "ALL",
  val reviewDateFilter: AdminDateFilter? = null,
  val activeReviewDetail: com.example.domain.model.AdminCustomerReviewDetail? = null,
  // Phase 17: Dynamic WhatsApp payment support contact
  val supportContact: com.example.domain.model.PublicSupportContact? = null,
  // Shared status
  val isLoading: Boolean = false,
  val isMutating: Boolean = false,
  val errorMessage: String? = null,
  val actionMessage: String? = null,
)

class SuperAdminOpsViewModel(
  private val repository: SuperAdminRepository,
) : ViewModel() {

  private val _uiState = MutableStateFlow(SuperAdminOpsUiState())
  val uiState: StateFlow<SuperAdminOpsUiState> = _uiState.asStateFlow()

  private val pktZone = TimeZone.getTimeZone("Asia/Karachi")
  private val isoUtc = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
    timeZone = TimeZone.getTimeZone("UTC")
  }

  fun onSectionSelected(section: AdminSection) {
    _uiState.update { it.copy(errorMessage = null) }
    val s = _uiState.value
    when (section) {
      AdminSection.ORDERS -> {
        if (s.orders.isEmpty()) refreshOrders()
        if (s.riders.isEmpty()) refreshRiders()
      }
      AdminSection.RIDERS -> if (s.riders.isEmpty()) refreshRiders()
      AdminSection.FINANCE -> {
        if (s.financeSummary == null) refreshFinance()
        if (s.financialBreakdown == null) refreshFinancialBreakdown()
      }
      AdminSection.PLATFORM_PRICING -> if (s.platformPricing == null) refreshPlatformPricing()
      AdminSection.DEAL_APPROVALS -> if (s.adminDeals.isEmpty()) refreshAdminDeals()
      AdminSection.DELIVERY_PRICING -> {
        if (s.deliveryPricingRules.isEmpty()) refreshDeliveryPricing()
      }
      AdminSection.PAYMENT_MANAGEMENT -> {
        if (s.paymentAccounts.isEmpty()) refreshPaymentManagement()
      }
      AdminSection.MERCHANT_CHARGES -> {
        if (s.merchantCharges.isEmpty()) refreshMerchantCharges()
      }
      AdminSection.COD_RECONCILIATION -> if (s.codPayments.isEmpty()) refreshCodPayments()
      AdminSection.SETTLEMENTS -> if (s.settlements.isEmpty()) refreshSettlements()
      AdminSection.EXPENSES -> if (s.expenses.isEmpty()) refreshExpenses()
      AdminSection.CUSTOMERS -> if (s.customers.isEmpty()) refreshCustomers()
      AdminSection.CHATS -> {
        if (s.supportThreads.isEmpty()) refreshSupportThreads()
        if (s.complaints.isEmpty()) refreshComplaints()
      }
      AdminSection.CUSTOMER_REVIEWS -> if (s.customerReviews.isEmpty()) refreshCustomerReviews()
      AdminSection.DELIVERY_AREAS -> if (s.adminAreas.isEmpty()) refreshAreas()
      AdminSection.OFFERS -> if (s.offers.isEmpty()) refreshOffers()
      AdminSection.REPORTS -> if (s.reportRows.isEmpty()) refreshReport()
      AdminSection.SETTINGS -> {
        if (s.settings.isEmpty()) refreshSettings()
        if (s.supportContact == null) refreshSupportContact()
      }
      else -> Unit
    }
  }

  fun refreshSection(section: AdminSection) {
    when (section) {
      AdminSection.ORDERS -> { refreshOrders(); refreshRiders() }
      AdminSection.RIDERS -> refreshRiders()
      AdminSection.FINANCE -> { refreshFinance(); refreshFinancialBreakdown() }
      AdminSection.PLATFORM_PRICING -> refreshPlatformPricing()
      AdminSection.DEAL_APPROVALS -> refreshAdminDeals()
      AdminSection.DELIVERY_PRICING -> refreshDeliveryPricing()
      AdminSection.PAYMENT_MANAGEMENT -> refreshPaymentManagement()
      AdminSection.MERCHANT_CHARGES -> refreshMerchantCharges()
      AdminSection.COD_RECONCILIATION -> refreshCodPayments()
      AdminSection.SETTLEMENTS -> refreshSettlements()
      AdminSection.EXPENSES -> refreshExpenses()
      AdminSection.CUSTOMERS -> refreshCustomers()
      AdminSection.CHATS -> { refreshSupportThreads(); refreshComplaints() }
      AdminSection.CUSTOMER_REVIEWS -> refreshCustomerReviews()
      AdminSection.DELIVERY_AREAS -> refreshAreas()
      AdminSection.OFFERS -> refreshOffers()
      AdminSection.REPORTS -> refreshReport()
      AdminSection.SETTINGS -> { refreshSettings(); refreshSupportContact() }
      else -> Unit
    }
  }

  fun clearActionMessage() { _uiState.update { it.copy(actionMessage = null) } }

  // ---- Phase D: Orders & Riders ----

  fun updateOrderFilters(search: String = _uiState.value.orderSearch, status: String = _uiState.value.orderStatusFilter, auto: Boolean = true) {
    _uiState.update { it.copy(orderSearch = search, orderStatusFilter = status) }
    if (auto) refreshOrders()
  }

  fun refreshOrders() = loadOp {
    val s = _uiState.value
    repository.listOrders(s.orderSearch, s.orderStatusFilter, 40, 0).onSuccess { rows ->
      _uiState.update { it.copy(orders = rows, errorMessage = null) }
    }
  }

  fun reassignOrderRider(orderId: String, riderId: String, reason: String, onDone: (Boolean) -> Unit) =
    mutateOp("Rider reassigned and logged.", onDone) {
      repository.reassignOrderRider(orderId, riderId, reason).also { if (it.isSuccess) { refreshOrders(); refreshRiders() } }
    }

  fun updateOrderStatus(orderId: String, status: String, reason: String, onDone: (Boolean) -> Unit) =
    mutateOp("Order status updated to $status.", onDone) {
      repository.updateOrderStatus(orderId, status, reason).also { if (it.isSuccess) refreshOrders() }
    }

  fun verifyPrepaidPayment(orderId: String, txRef: String, amountPaidPkr: Int, notes: String, onDone: (Boolean) -> Unit) =
    mutateOp("Prepaid payment verified. Ready for approval.", onDone) {
      repository.verifyPrepaidPayment(orderId, txRef, amountPaidPkr, notes).also {
        if (it.isSuccess) {
          refreshOrders()
          if (_uiState.value.prepaidSubmissions.isNotEmpty() || _uiState.value.paymentAccounts.isNotEmpty()) {
            refreshPrepaidSubmissions()
          }
        }
      }
    }

  fun approveAndDispatchOrder(orderId: String, notes: String, onDone: (Boolean) -> Unit) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.approveAndDispatchOrder(orderId, notes)
        .onSuccess { result ->
          refreshOrders()
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = result.message.ifBlank {
                if (result.dispatched) "Order approved and dispatched to merchant."
                else "Order held: no open kitchen available."
              },
            )
          }
          onDone(result.dispatched)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Approval failed.") }
          onDone(false)
        }
    }
  }

  fun inspectCustomerLoyalty(customerUid: String) = loadOp {
    repository.getCustomerLoyaltyDetail(customerUid).onSuccess { detail ->
      _uiState.update { it.copy(activeCustomerLoyalty = detail, errorMessage = null) }
    }
  }

  fun closeCustomerLoyalty() {
    _uiState.update { it.copy(activeCustomerLoyalty = null) }
  }

  fun updateRiderFilters(search: String = _uiState.value.riderSearch, status: String = _uiState.value.riderStatusFilter, auto: Boolean = true) {
    _uiState.update { it.copy(riderSearch = search, riderStatusFilter = status) }
    if (auto) refreshRiders()
  }

  fun refreshRiders() = loadOp {
    val s = _uiState.value
    repository.listRiders(s.riderSearch, s.riderStatusFilter, 50, 0).onSuccess { rows ->
      _uiState.update { it.copy(riders = rows, errorMessage = null) }
    }
  }

  fun setRiderStatus(riderId: String, status: String, reason: String, onDone: (Boolean) -> Unit) =
    mutateOp("Rider status updated to $status.", onDone) {
      repository.setRiderStatus(riderId, status, reason).also { if (it.isSuccess) refreshRiders() }
    }

  fun createRider(req: EdgeCreateRiderRequest, onDone: (Boolean) -> Unit) =
    mutateOp("Rider account created securely.", onDone) {
      repository.createRiderAccount(req).map { }.also { if (it.isSuccess) refreshRiders() }
    }

  // ---- Phase E: Finance, COD, Settlements & Expenses ----

  fun selectFinanceDateFilter(filter: AdminDateFilter) {
    _uiState.update { it.copy(financeDateFilter = filter) }
    refreshFinance()
  }

  fun refreshFinance() = loadOp {
    val (start, end) = computeWindowIso(_uiState.value.financeDateFilter)
    repository.fetchFinanceSummary(start, end).onSuccess { dto ->
      _uiState.update { it.copy(financeSummary = dto, errorMessage = null) }
    }
  }

  fun setCodFilter(status: String) {
    _uiState.update { it.copy(codStatusFilter = status) }
    refreshCodPayments()
  }

  fun refreshCodPayments() = loadOp {
    repository.listCodPayments(_uiState.value.codStatusFilter, 60, 0).onSuccess { rows ->
      _uiState.update { it.copy(codPayments = rows, errorMessage = null) }
    }
  }

  fun reconcileCod(paymentId: String, status: String, collected: Int, reason: String, onDone: (Boolean) -> Unit) =
    mutateOp("COD record reconciled.", onDone) {
      repository.reconcileCodPayment(paymentId, status, collected, reason).also { if (it.isSuccess) refreshCodPayments() }
    }

  fun setSettlementFilter(status: String) {
    _uiState.update { it.copy(settlementStatusFilter = status) }
    refreshSettlements()
  }

  fun refreshSettlements() = loadOp {
    repository.listSettlements(_uiState.value.settlementStatusFilter, 50, 0).onSuccess { rows ->
      _uiState.update { it.copy(settlements = rows, errorMessage = null) }
    }
  }

  fun createSettlement(merchantId: String, periodLabel: String, notes: String, onDone: (Boolean) -> Unit) =
    mutateOp("Settlement batch created from finalized ledger.", onDone) {
      repository.createSettlement(merchantId, periodLabel, notes).map { }.also { if (it.isSuccess) refreshSettlements() }
    }

  fun updateSettlementStatus(id: String, status: String, ref: String, notes: String, onDone: (Boolean) -> Unit) =
    mutateOp("Settlement marked $status.", onDone) {
      repository.updateSettlementStatus(id, status, ref, notes).also { if (it.isSuccess) refreshSettlements() }
    }

  fun reverseSettlement(id: String, reason: String, onDone: (Boolean) -> Unit) =
    mutateOp("Settlement reversed and unsettled balances restored.", onDone) {
      repository.reverseSettlement(id, reason).also {
        if (it.isSuccess) {
          refreshSettlements()
          refreshFinance()
        }
      }
    }

  fun refreshExpenses() = loadOp {
    repository.listExpenses(60, 0).onSuccess { rows ->
      _uiState.update { it.copy(expenses = rows, errorMessage = null) }
    }
  }

  fun addExpense(req: RpcAdminAddExpenseRequest, onDone: (Boolean) -> Unit) =
    mutateOp("Expense recorded and logged.", onDone) {
      repository.addExpense(req).map { }.also { if (it.isSuccess) { refreshExpenses(); refreshFinance() } }
    }

  // ---- Phase F: Customers, Complaints & Support Inbox ----

  fun updateCustomerFilters(search: String = _uiState.value.customerSearch, status: String = _uiState.value.customerStatusFilter, auto: Boolean = true) {
    _uiState.update { it.copy(customerSearch = search, customerStatusFilter = status) }
    if (auto) refreshCustomers()
  }

  fun refreshCustomers() = loadOp {
    val s = _uiState.value
    repository.listCustomers(s.customerSearch, s.customerStatusFilter, 50, 0).onSuccess { rows ->
      _uiState.update { it.copy(customers = rows, errorMessage = null) }
    }
  }

  fun setCustomerStatus(uid: String, status: String, reason: String, onDone: (Boolean) -> Unit) =
    mutateOp("Customer status updated to $status.", onDone) {
      repository.setCustomerStatus(uid, status, reason).also { if (it.isSuccess) refreshCustomers() }
    }

  fun setComplaintFilter(status: String) {
    _uiState.update { it.copy(complaintStatusFilter = status) }
    refreshComplaints()
  }

  fun refreshComplaints() = loadOp {
    repository.listComplaints(_uiState.value.complaintStatusFilter, 50, 0).onSuccess { rows ->
      _uiState.update { it.copy(complaints = rows, errorMessage = null) }
    }
  }

  fun updateComplaint(id: String, status: String, notes: String, onDone: (Boolean) -> Unit) =
    mutateOp("Complaint updated to $status.", onDone) {
      repository.updateComplaint(id, status, notes).also { if (it.isSuccess) refreshComplaints() }
    }

  fun refreshSupportThreads() = loadOp {
    repository.listSupportThreads(40).onSuccess { rows ->
      _uiState.update { it.copy(supportThreads = rows, errorMessage = null) }
    }
  }

  fun openSupportThread(threadUid: String) {
    _uiState.update { it.copy(activeThreadUid = threadUid, isLoading = true) }
    viewModelScope.launch {
      repository.getSupportMessages(threadUid)
        .onSuccess { msgs -> _uiState.update { it.copy(activeThreadMessages = msgs, isLoading = false) } }
        .onFailure { err -> _uiState.update { it.copy(isLoading = false, actionMessage = err.message) } }
      refreshSupportThreads()
    }
  }

  fun closeSupportThread() {
    _uiState.update { it.copy(activeThreadUid = null, activeThreadMessages = emptyList()) }
  }

  fun sendSupportReply(threadUid: String, body: String, orderCode: String?, onDone: (Boolean) -> Unit) =
    mutateOp("Reply sent to user.", onDone) {
      repository.sendSupportReply(threadUid, body, orderCode).also {
        if (it.isSuccess) openSupportThread(threadUid)
      }
    }

  // ---- Phase G: Areas, Offers, Reports & Settings ----

  fun refreshAreas() = loadOp {
    repository.listAdminDeliveryAreas().onSuccess { rows ->
      _uiState.update { it.copy(adminAreas = rows, errorMessage = null) }
    }
  }

  fun upsertArea(req: RpcAdminUpsertDeliveryAreaRequest, onDone: (Boolean) -> Unit) =
    mutateOp("Delivery area saved.", onDone) {
      repository.upsertDeliveryArea(req).map { }.also { if (it.isSuccess) refreshAreas() }
    }

  fun refreshOffers() = loadOp {
    repository.listAdminOffers().onSuccess { rows ->
      _uiState.update { it.copy(offers = rows, errorMessage = null) }
    }
  }

  fun upsertOffer(req: RpcAdminUpsertOfferRequest, onDone: (Boolean) -> Unit) =
    mutateOp("Offer saved and funding split updated.", onDone) {
      repository.upsertOffer(req).map { }.also { if (it.isSuccess) refreshOffers() }
    }

  fun selectReportType(type: String) {
    _uiState.update { it.copy(reportType = type) }
    refreshReport()
  }

  fun refreshReport() = loadOp {
    val (start, end) = computeWindowIso(_uiState.value.financeDateFilter)
    val type = _uiState.value.reportType
    repository.fetchReportRows(type, start, end).onSuccess { rows ->
      _uiState.update {
        it.copy(
          reportRows = rows,
          reportCsvPreview = buildCsvFromMaps(rows),
          errorMessage = null,
        )
      }
    }
  }

  fun refreshSettings() = loadOp {
    repository.listAppSettings().onSuccess { rows ->
      _uiState.update { it.copy(settings = rows, errorMessage = null) }
    }
  }

  fun upsertSetting(req: RpcAdminUpsertSettingRequest, onDone: (Boolean) -> Unit) =
    mutateOp("Platform setting saved and logged.", onDone) {
      repository.upsertAppSetting(req).also { if (it.isSuccess) refreshSettings() }
    }

  fun refreshSupportContact() = loadOp {
    repository.getSupportContact().onSuccess { contact ->
      _uiState.update { it.copy(supportContact = contact, errorMessage = null) }
    }
  }

  fun upsertSupportContact(
    whatsappNumber: String,
    displayLabel: String,
    isEnabled: Boolean,
    reason: String,
    onDone: (Boolean) -> Unit,
  ) = mutateOp("WhatsApp payment support contact saved and logged.", onDone) {
    repository.upsertSupportContact(whatsappNumber, displayLabel, isEnabled, reason).map { saved ->
      _uiState.update { it.copy(supportContact = saved) }
      refreshSettings()
    }
  }

  // ---- Phase 15: Dynamic Platform Markup, Deal Approvals, Delivery Pricing & Financial Breakdown ----

  fun refreshPlatformPricing() = loadOp {
    repository.getPlatformPricingSettings().onSuccess { cfg ->
      _uiState.update { it.copy(platformPricing = cfg, errorMessage = null) }
    }
  }

  fun updatePlatformMarkup(markupPercent: Double, reason: String, onDone: (Boolean) -> Unit) =
    mutateOp("Platform markup updated and logged. Existing orders & approved prices stay immutable.", onDone) {
      repository.updatePlatformMarkup(markupPercent, reason).also {
        if (it.isSuccess) refreshPlatformPricing()
      }
    }

  fun setAdminDealsStatusFilter(status: String) {
    _uiState.update { it.copy(adminDealsStatusFilter = status) }
    refreshAdminDeals()
  }

  fun refreshAdminDeals() = loadOp {
    repository.listAdminDeals(status = _uiState.value.adminDealsStatusFilter).onSuccess { rows ->
      _uiState.update { it.copy(adminDeals = rows, errorMessage = null) }
    }
  }

  fun reviewDeal(dealId: String, approve: Boolean, reason: String, onDone: (Boolean) -> Unit) =
    mutateOp(if (approve) "Deal approved with active markup snapshot." else "Deal rejected.", onDone) {
      repository.reviewDeal(dealId, approve, reason).also {
        if (it.isSuccess) refreshAdminDeals()
      }
    }

  fun setDealPromotion(
    dealId: String,
    isFeatured: Boolean? = null,
    promoPriority: Int? = null,
    isSuspended: Boolean? = null,
    reason: String = "Updated promotion settings",
    onDone: (Boolean) -> Unit = {},
  ) = mutateOp("Deal promotion settings updated.", onDone) {
    repository.setDealPromotion(dealId, isFeatured, promoPriority, isSuspended, reason).also {
      if (it.isSuccess) refreshAdminDeals()
    }
  }

  fun refreshDeliveryPricing() = loadOp {
    val rulesRes = repository.listDeliveryPricingRules()
    val histRes = repository.getDeliveryPricingHistory(30)
    rulesRes.onSuccess { rules ->
      _uiState.update { it.copy(deliveryPricingRules = rules, errorMessage = null) }
    }
    histRes.onSuccess { hist ->
      _uiState.update { it.copy(deliveryPricingHistory = hist) }
    }
    rulesRes
  }

  fun upsertDeliveryPricingRule(
    req: com.example.data.supabase.RpcAdminUpsertDeliveryPricingRuleRequest,
    onDone: (Boolean) -> Unit,
  ) = mutateOp("Delivery pricing rule saved and versioned.", onDone) {
    repository.upsertDeliveryPricingRule(req).also {
      if (it.isSuccess) refreshDeliveryPricing()
    }
  }

  fun refreshFinancialBreakdown() = loadOp {
    val (startIso, endIso) = computeWindowIso(_uiState.value.financeDateFilter)
    repository.getFinancialBreakdown(startIso, endIso).onSuccess { br ->
      _uiState.update { it.copy(financialBreakdown = br, errorMessage = null) }
    }
  }

  // ---- Phase 15 Extension: Payment Receiving Accounts & Merchant-Specific Platform Charges ----

  fun refreshPaymentManagement() = loadOp {
    val accRes = repository.listPaymentAccounts()
    val histRes = repository.getPaymentAccountHistory(30)
    val subRes = repository.listPrepaidSubmissions(_uiState.value.prepaidSubmissionFilter, 50)
    accRes.onSuccess { list -> _uiState.update { it.copy(paymentAccounts = list, errorMessage = null) } }
    histRes.onSuccess { hist -> _uiState.update { it.copy(paymentAccountHistory = hist) } }
    subRes.onSuccess { subs -> _uiState.update { it.copy(prepaidSubmissions = subs) } }
    accRes
  }

  fun refreshPrepaidSubmissions() = loadOp {
    repository.listPrepaidSubmissions(_uiState.value.prepaidSubmissionFilter, 50).onSuccess { subs ->
      _uiState.update { it.copy(prepaidSubmissions = subs, errorMessage = null) }
    }
  }

  fun setPrepaidSubmissionFilter(status: String) {
    _uiState.update { it.copy(prepaidSubmissionFilter = status) }
    refreshPrepaidSubmissions()
  }

  fun upsertPaymentAccount(
    request: com.example.data.supabase.RpcAdminUpsertPaymentAccountRequest,
    onDone: (Boolean) -> Unit,
  ) = mutateOp("Payment receiving account saved and logged.", onDone) {
    repository.upsertPaymentAccount(request).also {
      if (it.isSuccess) refreshPaymentManagement()
    }
  }

  fun rejectPrepaidPayment(
    orderId: String,
    reason: String,
    onDone: (Boolean) -> Unit,
  ) = mutateOp("Payment submission rejected and logged.", onDone) {
    repository.rejectPrepaidPayment(orderId, reason).also {
      if (it.isSuccess) {
        refreshPrepaidSubmissions()
        refreshOrders()
      }
    }
  }

  fun refreshMerchantCharges() = loadOp {
    repository.listMerchantPlatformCharges().onSuccess { rows ->
      _uiState.update { it.copy(merchantCharges = rows, errorMessage = null) }
    }
  }

  fun upsertMerchantPlatformCharge(
    merchantId: String,
    chargePercent: Double,
    reason: String,
    effectiveFromIso: String? = null,
    onDone: (Boolean) -> Unit,
  ) = mutateOp("Merchant platform charge updated. Other merchants & historical orders are unaffected.", onDone) {
    repository.upsertMerchantPlatformCharge(merchantId, chargePercent, reason, effectiveFromIso).also {
      if (it.isSuccess) {
        refreshMerchantCharges()
        if (_uiState.value.selectedChargeMerchantId == merchantId) {
          loadMerchantChargeHistory(merchantId)
        }
      }
    }
  }

  fun loadMerchantChargeHistory(merchantId: String) {
    _uiState.update { it.copy(selectedChargeMerchantId = merchantId, isLoading = true) }
    viewModelScope.launch {
      repository.getMerchantPlatformChargeHistory(merchantId, 30)
        .onSuccess { hist ->
          _uiState.update { it.copy(activeMerchantChargeHistory = hist, isLoading = false, errorMessage = null) }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isLoading = false, actionMessage = err.message ?: "Could not load charge history.") }
        }
    }
  }

  fun clearMerchantChargeHistory() {
    _uiState.update { it.copy(selectedChargeMerchantId = null, activeMerchantChargeHistory = emptyList()) }
  }

  // ---- Private Customer Review & Merchant Improvement Management ----

  fun updateReviewFilters(
    merchantId: String = _uiState.value.reviewMerchantFilter,
    category: String = _uiState.value.reviewCategoryFilter,
    status: String = _uiState.value.reviewStatusFilter,
    dateFilter: AdminDateFilter? = _uiState.value.reviewDateFilter,
  ) {
    _uiState.update {
      it.copy(
        reviewMerchantFilter = merchantId,
        reviewCategoryFilter = category,
        reviewStatusFilter = status,
        reviewDateFilter = dateFilter,
      )
    }
    refreshCustomerReviews()
  }

  fun clearReviewDateFilter() {
    _uiState.update { it.copy(reviewDateFilter = null) }
    refreshCustomerReviews()
  }

  fun refreshCustomerReviews() = loadOp {
    val s = _uiState.value
    val window = s.reviewDateFilter?.let { computeWindowIso(it) }
    repository.listCustomerReviews(
      merchantId = s.reviewMerchantFilter,
      category = s.reviewCategoryFilter,
      status = s.reviewStatusFilter,
      startIso = window?.first,
      endIso = window?.second,
      limit = 80,
      offset = 0,
    ).onSuccess { rows ->
      _uiState.update { it.copy(customerReviews = rows, errorMessage = null) }
    }
  }

  fun openCustomerReviewDetail(reviewId: String) {
    _uiState.update { it.copy(isLoading = true, errorMessage = null) }
    viewModelScope.launch {
      repository.getCustomerReviewDetail(reviewId)
        .onSuccess { detail ->
          _uiState.update { it.copy(activeReviewDetail = detail, isLoading = false) }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isLoading = false, actionMessage = err.message ?: "Could not load review details.") }
        }
    }
  }

  fun closeCustomerReviewDetail() {
    _uiState.update { it.copy(activeReviewDetail = null) }
  }

  fun updateCustomerReviewStatus(reviewId: String, newStatus: String, reason: String, onDone: (Boolean) -> Unit) =
    mutateOp("Review status updated and customer notified safely.", onDone) {
      repository.updateCustomerReviewStatus(reviewId, newStatus, reason).also {
        if (it.isSuccess) {
          refreshCustomerReviews()
          if (_uiState.value.activeReviewDetail?.id == reviewId) openCustomerReviewDetail(reviewId)
        }
      }
    }

  fun addCustomerReviewNote(reviewId: String, noteText: String, onDone: (Boolean) -> Unit) =
    mutateOp("Private internal note added (hidden from customer & merchant).", onDone) {
      repository.addCustomerReviewNote(reviewId, noteText).also {
        if (it.isSuccess) {
          refreshCustomerReviews()
          if (_uiState.value.activeReviewDetail?.id == reviewId) openCustomerReviewDetail(reviewId)
        }
      }
    }

  fun issueMerchantInstruction(
    reviewId: String,
    title: String,
    body: String,
    sharedFeedbackExcerpt: String,
    onDone: (Boolean) -> Unit,
  ) = mutateOp("Improvement instruction issued to merchant.", onDone) {
    repository.issueMerchantInstruction(reviewId, title, body, sharedFeedbackExcerpt).also {
      if (it.isSuccess) {
        refreshCustomerReviews()
        if (_uiState.value.activeReviewDetail?.id == reviewId) openCustomerReviewDetail(reviewId)
      }
    }
  }

  fun reset() {
    _uiState.value = SuperAdminOpsUiState()
  }

  private fun loadOp(block: suspend () -> Result<*>) {
    _uiState.update { it.copy(isLoading = true, errorMessage = null) }
    viewModelScope.launch {
      val result = block()
      _uiState.update { st ->
        st.copy(
          isLoading = false,
          errorMessage = result.exceptionOrNull()?.message ?: st.errorMessage,
        )
      }
    }
  }

  private fun mutateOp(successMsg: String, onDone: (Boolean) -> Unit, block: suspend () -> Result<Unit>) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      block()
        .onSuccess {
          _uiState.update { it.copy(isMutating = false, actionMessage = successMsg) }
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Operation failed.") }
          onDone(false)
        }
    }
  }

  private fun computeWindowIso(filter: AdminDateFilter): Pair<String, String> {
    val startCal = Calendar.getInstance(pktZone)
    val endCal = Calendar.getInstance(pktZone)
    startCal.set(Calendar.HOUR_OF_DAY, 0); startCal.set(Calendar.MINUTE, 0); startCal.set(Calendar.SECOND, 0)
    endCal.set(Calendar.HOUR_OF_DAY, 23); endCal.set(Calendar.MINUTE, 59); endCal.set(Calendar.SECOND, 59)
    when (filter) {
      AdminDateFilter.TODAY -> Unit
      AdminDateFilter.YESTERDAY -> { startCal.add(Calendar.DAY_OF_YEAR, -1); endCal.add(Calendar.DAY_OF_YEAR, -1) }
      AdminDateFilter.LAST_7_DAYS -> startCal.add(Calendar.DAY_OF_YEAR, -6)
      AdminDateFilter.THIS_MONTH -> startCal.set(Calendar.DAY_OF_MONTH, 1)
      AdminDateFilter.PREVIOUS_MONTH -> {
        startCal.add(Calendar.MONTH, -1); startCal.set(Calendar.DAY_OF_MONTH, 1)
        endCal.set(Calendar.DAY_OF_MONTH, 1); endCal.add(Calendar.DAY_OF_YEAR, -1)
      }
      else -> startCal.add(Calendar.DAY_OF_YEAR, -29)
    }
    return isoUtc.format(startCal.time) to isoUtc.format(endCal.time)
  }
}
