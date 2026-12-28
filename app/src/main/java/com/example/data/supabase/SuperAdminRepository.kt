package com.example.data.supabase

import kotlinx.coroutines.CancellationException
import retrofit2.HttpException

/**
 * Super Admin repository backed exclusively by live Supabase RPCs & RLS-protected reads.
 * NEVER returns hardcoded or demo financial data.
 */
class SuperAdminRepository(
  private val baseRepository: SupabaseBfcRepository,
) {
  suspend fun fetchDashboardMetrics(
    startIso: String,
    endIso: String,
  ): Result<AdminDashboardMetricsDto> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.getAdminDashboardMetrics(
      RpcAdminMetricsRequest(startIso = startIso, endIso = endIso)
    )
  }

  suspend fun fetchAuditLogs(
    limit: Int = 50,
    offset: Int = 0,
  ): Result<List<AdminAuditLogDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.getAdminAuditLogs(limit = limit, offset = offset)
  }

  // ---- Phase B: Merchants & Onboarding ----

  suspend fun fetchDeliveryAreas(): Result<List<SupabaseDeliveryAreaDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.getDeliveryAreas()
  }

  suspend fun listMerchants(
    search: String? = null,
    status: String? = null,
    areaId: String? = null,
    limit: Int = 25,
    offset: Int = 0,
  ): Result<List<AdminMerchantRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListMerchants(
      RpcAdminListMerchantsRequest(
        search = search?.trim()?.ifBlank { null },
        status = status?.takeIf { it.isNotBlank() && it != "ALL" },
        areaId = areaId?.takeIf { it.isNotBlank() && it != "ALL" },
        limit = limit,
        offset = offset,
      )
    )
  }

  suspend fun createMerchantAccount(
    request: EdgeCreateMerchantRequest,
  ): Result<EdgeCreateMerchantResponse> = runAdminSafe(edgeFunctionHint = "create-merchant-account") {
    ensureAuthorizedSuperAdmin()
    val resp = baseRepository.api.edgeCreateMerchantAccount(request)
    if (!resp.error.isNullOrBlank()) {
      error(resp.error)
    }
    resp
  }

  suspend fun updateMerchant(
    request: RpcAdminUpdateMerchantRequest,
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpdateMerchant(request)
  }

  suspend fun setMerchantStatus(
    merchantId: String,
    status: String,
    reason: String,
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminSetMerchantStatus(
      RpcAdminSetMerchantStatusRequest(
        merchantId = merchantId,
        status = status,
        reason = reason.trim(),
      )
    )
  }

  suspend fun fetchMerchantDetailStats(
    merchantId: String,
  ): Result<AdminMerchantDetailStatsDto> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetMerchantDetailStats(
      RpcAdminMerchantDetailRequest(merchantId = merchantId)
    )
  }

  suspend fun resetUserPassword(
    email: String,
    newPassword: String? = null,
    reason: String = "Admin password reset",
  ): Result<String> = runAdminSafe(edgeFunctionHint = "admin-reset-password") {
    ensureAuthorizedSuperAdmin()
    val resp = baseRepository.api.edgeAdminResetPassword(
      EdgeAdminResetPasswordRequest(
        email = email.trim(),
        newPassword = newPassword?.takeIf { it.isNotBlank() },
        reason = reason.trim().ifBlank { "Admin password reset" },
      )
    )
    if (!resp.error.isNullOrBlank()) {
      error(resp.error)
    }
    resp.message ?: "Password reset request processed."
  }

  suspend fun fetchOnboardingRequests(
    status: String? = null,
    limit: Int = 50,
    offset: Int = 0,
  ): Result<List<AdminOnboardingAppDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    val statusQuery = status
      ?.takeIf { it.isNotBlank() && it != "ALL" }
      ?.let { "eq.$it" }
    baseRepository.api.adminGetOnboardingRequests(
      statusFilter = statusQuery,
      limit = limit,
      offset = offset,
    )
  }

  suspend fun reviewOnboardingRequest(
    requestId: String,
    decision: String,
    adminNotes: String,
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminReviewOnboardingRequest(
      RpcAdminReviewOnboardingRequest(
        requestId = requestId,
        decision = decision,
        adminNotes = adminNotes.trim(),
      )
    )
  }

  // ---- Phase C: Products, Categories & Supply Price Approvals ----

  suspend fun listCategories(): Result<List<AdminCategoryRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListCategories()
  }

  suspend fun upsertCategory(
    request: RpcAdminUpsertCategoryRequest,
  ): Result<String> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertCategory(request)
  }

  suspend fun listProducts(
    search: String? = null,
    categoryId: String? = null,
    includeInactive: Boolean = true,
    limit: Int = 40,
    offset: Int = 0,
  ): Result<List<AdminProductRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListProducts(
      RpcAdminListProductsRequest(
        search = search?.trim()?.ifBlank { null },
        categoryId = categoryId?.takeIf { it.isNotBlank() && it != "ALL" },
        includeInactive = includeInactive,
        limit = limit,
        offset = offset,
      )
    )
  }

  suspend fun upsertProduct(
    request: RpcAdminUpsertProductRequest,
  ): Result<String> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertProduct(request)
  }

  suspend fun setAreaRetailOverride(
    request: RpcAdminSetAreaOverrideRequest,
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminSetAreaRetailOverride(request)
  }

  suspend fun listSupplyPrices(
    filterStatus: String = "PENDING",
    limit: Int = 50,
    offset: Int = 0,
  ): Result<List<AdminSupplyPriceRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListPendingSupplyPrices(
      RpcAdminListSupplyPricesRequest(
        filterStatus = filterStatus,
        limit = limit,
        offset = offset,
      )
    )
  }

  suspend fun reviewSupplyPrice(
    merchantId: String,
    productId: String,
    approve: Boolean,
    reason: String,
    variantId: String? = null,
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    if (variantId != null) {
      baseRepository.api.adminReviewProductPricing(
        RpcAdminReviewProductPricingRequest(
          merchantId = merchantId,
          productId = productId,
          approve = approve,
          reason = reason.trim(),
          variantId = variantId,
        )
      )
    } else {
      baseRepository.api.adminReviewProductPricing(
        RpcAdminReviewProductPricingRequest(
          merchantId = merchantId,
          productId = productId,
          approve = approve,
          reason = reason.trim(),
          variantId = null,
        )
      )
    }
  }

  suspend fun fetchPriceHistory(
    productId: String? = null,
    merchantId: String? = null,
    limit: Int = 40,
  ): Result<List<AdminPriceHistoryRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetPriceHistory(
      RpcAdminPriceHistoryRequest(
        productId = productId,
        merchantId = merchantId,
        limit = limit,
      )
    )
  }

  // ---- Phase 18: Product Gallery & Category Relationships ----

  suspend fun listProductGallery(productId: String): Result<List<ProductGalleryImageDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListProductGallery(RpcProductIdRequest(productId))
  }

  suspend fun saveProductGallery(
    productId: String,
    images: List<GalleryImageWriteEntryDto>,
    reason: String = "Admin product gallery update",
  ): Result<List<ProductGalleryImageDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminSaveProductGallery(
      RpcAdminSaveProductGalleryRequest(
        productId = productId,
        images = images,
        reason = reason.trim().ifBlank { "Admin product gallery update" },
      ),
    )
  }

  suspend fun uploadProductGalleryPhoto(
    productIdOrSlug: String,
    bytes: ByteArray,
    mimeType: String,
  ): Result<Pair<String, String>> {
    val authErr = runCatching { ensureAuthorizedSuperAdmin() }.exceptionOrNull()
    if (authErr != null) return Result.failure(authErr)
    return baseRepository.uploadPublicProductImage(
      folderSegment = "products/${productIdOrSlug.ifBlank { "draft" }}",
      bytes = bytes,
      mimeType = mimeType,
    )
  }

  suspend fun listCategoryRelationships(): Result<List<CategoryRelationshipDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListCategoryRelationships()
  }

  suspend fun upsertCategoryRelationship(
    request: RpcAdminUpsertCategoryRelationshipRequest,
  ): Result<CategoryRelationshipDto> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertCategoryRelationship(request)
  }

  suspend fun deleteCategoryRelationship(
    id: String,
    reason: String = "Removed category relationship",
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminDeleteCategoryRelationship(
      RpcAdminDeleteCategoryRelationshipRequest(id = id, reason = reason.trim()),
    )
  }

  suspend fun reorderCategoryRelationships(
    sourceCategoryId: String,
    orderedIds: List<String>,
    reason: String = "Reordered related categories",
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminReorderCategoryRelationships(
      RpcAdminReorderCategoryRelationshipsRequest(
        sourceCategoryId = sourceCategoryId,
        orderedIds = orderedIds,
        reason = reason.trim(),
      ),
    )
  }

  // ---- Phase D: Orders & Riders ----

  suspend fun listOrders(
    search: String? = null,
    status: String? = null,
    limit: Int = 30,
    offset: Int = 0,
  ): Result<List<AdminOrderRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListOrders(
      RpcAdminListOrdersRequest(
        search = search?.trim()?.ifBlank { null },
        status = status?.takeIf { it.isNotBlank() && it != "ALL" },
        limit = limit,
        offset = offset,
      )
    )
  }

  suspend fun reassignOrderRider(orderId: String, riderId: String, reason: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminReassignOrderRider(RpcAdminReassignRiderRequest(orderId, riderId, reason.trim()))
  }

  suspend fun updateOrderStatus(orderId: String, status: String, reason: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpdateOrderStatus(RpcAdminUpdateOrderStatusRequest(orderId, status, reason.trim()))
  }

  suspend fun verifyPrepaidPayment(
    orderId: String,
    transactionRef: String,
    amountPaidPkr: Int,
    notes: String = "",
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminVerifyPrepaidPayment(
      RpcAdminVerifyPrepaidRequest(orderId, transactionRef.trim(), amountPaidPkr, notes.trim())
    )
  }

  suspend fun approveAndDispatchOrder(
    orderId: String,
    notes: String = "Approved for merchant dispatch",
  ): Result<AdminDispatchResultDto> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminApproveAndDispatchOrder(RpcAdminApproveOrderRequest(orderId, notes.trim()))
  }

  // ---- Prompt 12: Super Admin Notification Center, Escalations & Merchant Availability ----

  suspend fun fetchAdminNotificationCenter(
    category: String? = null,
    unreadOnly: Boolean = false,
    limit: Int = 50,
  ): Result<NotificationCenterResult> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    val resp = baseRepository.api.adminGetNotificationCenter(
      RpcAdminNotificationCenterRequest(
        category = category?.takeIf { it.isNotBlank() && !it.equals("ALL", ignoreCase = true) },
        unreadOnly = unreadOnly,
        limit = limit,
      )
    )
    NotificationCenterResult(
      unreadCount = resp.unreadCount,
      urgentUnreadCount = resp.urgentUnreadCount,
      notifications = resp.items.map(baseRepository::mapNotificationDto),
      unacknowledgedOrdersCount = resp.unacknowledgedOrdersCount,
      availabilityHoldsCount = resp.availabilityHoldsCount,
      awaitingPaymentCount = resp.awaitingPaymentCount,
      awaitingApprovalCount = resp.awaitingApprovalCount,
    )
  }

  suspend fun checkUnacknowledgedMerchantOrders(
    timeoutMinutes: Int = 5,
  ): Result<UnacknowledgedOrdersCheckDto> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.checkUnacknowledgedMerchantOrders(
      RpcCheckUnacknowledgedOrdersRequest(timeoutMinutes)
    )
  }

  suspend fun markAdminNotificationRead(notificationId: String): Result<Boolean> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.markNotificationRead(RpcMarkNotificationReadRequest(notificationId))
  }

  suspend fun markAllAdminNotificationsRead(category: String? = null): Result<Int> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.markAllNotificationsReadRpc(
      RpcMarkAllNotificationsReadRequest(
        category = category?.takeIf { it.isNotBlank() && !it.equals("ALL", ignoreCase = true) },
      )
    )
  }

  suspend fun fetchMerchantsAvailabilityOverview(): Result<List<AdminMerchantAvailabilityOverviewDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetMerchantsAvailabilityOverview()
  }

  suspend fun fetchMerchantAvailabilityState(merchantId: String): Result<MerchantAvailabilityStateDto> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.getMerchantAvailabilityState(RpcGetMerchantAvailabilityRequest(merchantId))
  }

  suspend fun setMerchantAvailabilityOverride(
    merchantId: String,
    overrideType: String,
    durationMinutes: Int? = null,
    reason: String = "",
  ): Result<MerchantAvailabilityStateDto> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.setMerchantAvailabilityOverride(
      RpcSetMerchantAvailabilityOverrideRequest(
        merchantId = merchantId,
        overrideType = overrideType,
        durationMinutes = durationMinutes,
        reason = reason.trim(),
      )
    )
  }

  suspend fun getCustomerLoyaltyDetail(customerUid: String): Result<AdminCustomerLoyaltyDetailDto> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetCustomerLoyaltyDetail(RpcAdminCustomerUidRequest(customerUid))
  }

  suspend fun listRiders(
    search: String? = null,
    status: String? = null,
    limit: Int = 40,
    offset: Int = 0,
  ): Result<List<AdminRiderRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListRiders(
      RpcAdminListRidersRequest(
        search = search?.trim()?.ifBlank { null },
        status = status?.takeIf { it.isNotBlank() && it != "ALL" },
        limit = limit,
        offset = offset,
      )
    )
  }

  suspend fun setRiderStatus(riderId: String, status: String, reason: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminSetRiderStatus(RpcAdminSetRiderStatusRequest(riderId, status, reason.trim()))
  }

  suspend fun createRiderAccount(request: EdgeCreateRiderRequest): Result<EdgeCreateRiderResponse> =
    runAdminSafe(edgeFunctionHint = "create-rider-account") {
      ensureAuthorizedSuperAdmin()
      val resp = baseRepository.api.edgeCreateRiderAccount(request)
      if (!resp.error.isNullOrBlank()) error(resp.error)
      resp
    }

  // ---- Phase E: Finance, COD, Settlements & Expenses ----

  suspend fun fetchFinanceSummary(startIso: String, endIso: String): Result<AdminFinanceSummaryDto> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetFinanceSummary(RpcAdminMetricsRequest(startIso, endIso))
  }

  suspend fun listCodPayments(status: String? = null, limit: Int = 50, offset: Int = 0): Result<List<AdminCodPaymentRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListCodPayments(RpcAdminStatusPagedRequest(status?.takeIf { it != "ALL" }, limit, offset))
  }

  suspend fun reconcileCodPayment(paymentId: String, status: String, amountCollectedPkr: Int, reason: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminReconcileCodPayment(RpcAdminReconcileCodRequest(paymentId, status, amountCollectedPkr, reason.trim()))
  }

  suspend fun listSettlements(status: String? = null, limit: Int = 40, offset: Int = 0): Result<List<AdminSettlementRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListSettlements(RpcAdminStatusPagedRequest(status?.takeIf { it != "ALL" }, limit, offset))
  }

  suspend fun createSettlement(merchantId: String, periodLabel: String, notes: String): Result<String> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminCreateMerchantSettlement(RpcAdminCreateSettlementRequest(merchantId, periodLabel.trim(), notes.trim()))
  }

  suspend fun updateSettlementStatus(settlementId: String, status: String, reference: String, notes: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpdateSettlementStatus(RpcAdminUpdateSettlementRequest(settlementId, status, reference.trim(), notes.trim()))
  }

  suspend fun reverseSettlement(settlementId: String, reason: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminReverseSettlement(RpcAdminReverseSettlementRequest(settlementId, reason.trim()))
  }

  suspend fun listExpenses(limit: Int = 50, offset: Int = 0): Result<List<AdminExpenseRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListExpenses(RpcAdminPagedRequest(limit, offset))
  }

  suspend fun addExpense(request: RpcAdminAddExpenseRequest): Result<String> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminAddExpense(request)
  }

  // ---- Phase F: Customers, Complaints & Support Inbox ----

  suspend fun listCustomers(search: String? = null, status: String? = null, limit: Int = 40, offset: Int = 0): Result<List<AdminCustomerRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListCustomers(RpcAdminListCustomersRequest(search?.trim()?.ifBlank { null }, status?.takeIf { it != "ALL" }, limit, offset))
  }

  suspend fun setCustomerStatus(uid: String, status: String, reason: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminSetCustomerStatus(RpcAdminSetCustomerStatusRequest(uid, status, reason.trim()))
  }

  suspend fun listComplaints(status: String? = null, limit: Int = 40, offset: Int = 0): Result<List<AdminComplaintRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListComplaints(RpcAdminStatusPagedRequest(status?.takeIf { it != "ALL" }, limit, offset))
  }

  suspend fun updateComplaint(id: String, status: String, notes: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpdateComplaint(RpcAdminUpdateComplaintRequest(id, status, notes.trim()))
  }

  suspend fun listSupportThreads(limit: Int = 40): Result<List<AdminSupportThreadDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListSupportThreads(RpcAdminLimitRequest(limit))
  }

  suspend fun getSupportMessages(threadUid: String): Result<List<AdminSupportMessageDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetSupportMessages(RpcAdminThreadRequest(threadUid))
  }

  suspend fun sendSupportReply(threadUid: String, body: String, orderCode: String? = null): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminSendSupportReply(RpcAdminSendSupportReplyRequest(threadUid, body.trim(), orderCode?.trim()?.ifBlank { null }))
  }

  // ---- Phase G: Delivery Areas, Offers, Reports & Settings ----

  suspend fun listAdminDeliveryAreas(): Result<List<AdminDeliveryAreaRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListDeliveryAreas()
  }

  suspend fun upsertDeliveryArea(request: RpcAdminUpsertDeliveryAreaRequest): Result<String> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertDeliveryArea(request)
  }

  suspend fun listAdminOffers(): Result<List<AdminOfferRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListOffers()
  }

  suspend fun upsertOffer(request: RpcAdminUpsertOfferRequest): Result<String> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertOffer(request)
  }

  suspend fun fetchReportRows(reportType: String, startIso: String, endIso: String): Result<List<Map<String, Any?>>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetReportRows(RpcAdminReportRequest(reportType, startIso, endIso))
  }

  suspend fun listAppSettings(): Result<List<AdminAppSettingRowDto>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListAppSettings()
  }

  suspend fun upsertAppSetting(request: RpcAdminUpsertSettingRequest): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertAppSetting(request)
  }

  suspend fun getSupportContact(): Result<com.example.domain.model.PublicSupportContact> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.getPublicSupportContact().toDomain()
  }

  suspend fun upsertSupportContact(
    whatsappNumber: String,
    displayLabel: String,
    isEnabled: Boolean,
    reason: String,
  ): Result<com.example.domain.model.PublicSupportContact> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertSupportContact(
      RpcAdminUpsertSupportContactRequest(
        whatsappNumber = whatsappNumber.trim(),
        displayLabel = displayLabel.trim().ifBlank { "BFC Payment Support" },
        isEnabled = isEnabled,
        reason = reason.trim(),
      )
    ).toDomain()
  }

  // ---- Phase 15: Dynamic Platform Markup, Deal Approvals, Delivery Pricing & Financial Breakdown ----

  suspend fun getPlatformPricingSettings(): Result<com.example.domain.model.PlatformPricingSettings> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetPlatformPricingSettings().toDomain()
  }

  suspend fun updatePlatformMarkup(
    markupPercent: Double,
    reason: String,
    effectiveFromIso: String? = null,
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpdatePlatformMarkup(
      RpcAdminUpdatePlatformMarkupRequest(
        markupPercent = markupPercent,
        reason = reason.trim(),
        effectiveFromIso = effectiveFromIso,
      ),
    )
  }

  suspend fun listAdminDeals(
    status: String = "PENDING",
    limit: Int = 60,
    offset: Int = 0,
  ): Result<List<com.example.domain.model.MerchantDeal>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListDeals(
      RpcAdminListDealsRequest(status = status, limit = limit, offset = offset),
    ).map { it.toDomain() }
  }

  suspend fun reviewDeal(
    dealId: String,
    approve: Boolean,
    reason: String = "",
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminReviewDeal(
      RpcAdminReviewDealRequest(dealId = dealId, approve = approve, reason = reason.trim()),
    )
  }

  suspend fun setDealPromotion(
    dealId: String,
    isFeatured: Boolean? = null,
    promoPriority: Int? = null,
    isSuspended: Boolean? = null,
    reason: String = "",
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminSetDealPromotion(
      RpcAdminSetDealPromotionRequest(
        dealId = dealId,
        isFeatured = isFeatured,
        promoPriority = promoPriority,
        isSuspended = isSuspended,
        reason = reason.trim(),
      ),
    )
  }

  suspend fun listDeliveryPricingRules(): Result<List<com.example.domain.model.DeliveryPricingRule>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListDeliveryPricingRules().map { it.toDomain() }
  }

  suspend fun upsertDeliveryPricingRule(
    request: RpcAdminUpsertDeliveryPricingRuleRequest,
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertDeliveryPricingRule(request)
  }

  suspend fun getDeliveryPricingHistory(limit: Int = 30): Result<List<com.example.domain.model.DeliveryPricingHistoryEntry>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetDeliveryPricingHistory(mapOf("p_limit" to limit)).map { it.toDomain() }
  }

  suspend fun getFinancialBreakdown(
    startIso: String,
    endIso: String,
  ): Result<com.example.domain.model.FinancialBreakdown> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetFinancialBreakdown(RpcAdminMetricsRequest(startIso, endIso)).toDomain()
  }

  // ---- Phase 15 Extension: Payment Receiving Accounts & Merchant-Specific Charges ----

  suspend fun listPaymentAccounts(): Result<List<com.example.domain.model.AdminPaymentAccount>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListPaymentAccounts().map { it.toDomain() }
  }

  suspend fun upsertPaymentAccount(request: RpcAdminUpsertPaymentAccountRequest): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertPaymentAccount(request)
  }

  suspend fun getPaymentAccountHistory(limit: Int = 30): Result<List<com.example.domain.model.PaymentAccountHistoryEntry>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetPaymentAccountHistory(mapOf("p_limit" to limit)).map { it.toDomain() }
  }

  suspend fun listPrepaidSubmissions(status: String = "PENDING_VERIFICATION", limit: Int = 50): Result<List<com.example.domain.model.PrepaidPaymentSubmission>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListPendingPrepaidSubmissions(
      RpcAdminListPrepaidSubmissionsRequest(status = status, limit = limit),
    ).map { it.toDomain() }
  }

  suspend fun rejectPrepaidPayment(orderId: String, reason: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminRejectPrepaidPayment(RpcAdminRejectPrepaidPaymentRequest(orderId, reason.trim()))
  }

  suspend fun listMerchantPlatformCharges(): Result<List<com.example.domain.model.MerchantPlatformChargeRow>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListMerchantPlatformCharges().map { it.toDomain() }
  }

  suspend fun upsertMerchantPlatformCharge(
    merchantId: String,
    chargePercent: Double,
    reason: String,
    effectiveFromIso: String? = null,
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpsertMerchantPlatformCharge(
      RpcAdminUpsertMerchantChargeRequest(
        merchantId = merchantId,
        chargePercent = chargePercent,
        reason = reason.trim(),
        effectiveFromIso = effectiveFromIso,
      ),
    )
  }

  suspend fun getMerchantPlatformChargeHistory(
    merchantId: String,
    limit: Int = 30,
  ): Result<List<com.example.domain.model.MerchantPlatformChargeHistoryEntry>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetMerchantPlatformChargeHistory(
      RpcAdminMerchantChargeHistoryRequest(merchantId = merchantId, limit = limit),
    ).map { it.toDomain() }
  }

  // ---- Private Customer Review & Merchant Improvement Management ----

  suspend fun listCustomerReviews(
    merchantId: String? = null,
    category: String? = null,
    status: String? = null,
    startIso: String? = null,
    endIso: String? = null,
    limit: Int = 60,
    offset: Int = 0,
  ): Result<List<com.example.domain.model.AdminCustomerReviewRow>> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminListCustomerReviews(
      RpcAdminListReviewsRequest(
        merchantId = merchantId?.takeIf { it.isNotBlank() && it != "ALL" },
        category = category?.takeIf { it.isNotBlank() && it != "ALL" },
        status = status?.takeIf { it.isNotBlank() && it != "ALL" },
        startIso = startIso,
        endIso = endIso,
        limit = limit,
        offset = offset,
      ),
    ).map { it.toDomain() }
  }

  suspend fun getCustomerReviewDetail(reviewId: String): Result<com.example.domain.model.AdminCustomerReviewDetail> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminGetCustomerReviewDetail(RpcReviewIdRequest(reviewId)).toDomain()
  }

  suspend fun updateCustomerReviewStatus(reviewId: String, newStatus: String, reason: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminUpdateCustomerReviewStatus(
      RpcAdminUpdateReviewStatusRequest(reviewId, newStatus.uppercase(), reason.trim()),
    )
  }

  suspend fun addCustomerReviewNote(reviewId: String, noteText: String): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminAddCustomerReviewNote(
      RpcAdminAddReviewNoteRequest(reviewId, noteText.trim()),
    )
  }

  suspend fun issueMerchantInstruction(
    reviewId: String,
    title: String,
    body: String,
    sharedFeedbackExcerpt: String = "",
  ): Result<Unit> = runAdminSafe {
    ensureAuthorizedSuperAdmin()
    baseRepository.api.adminIssueMerchantInstruction(
      RpcAdminIssueMerchantInstructionRequest(
        reviewId = reviewId,
        title = title.trim(),
        body = body.trim(),
        sharedFeedbackExcerpt = sharedFeedbackExcerpt.trim(),
      ),
    )
  }

  private fun ensureAuthorizedSuperAdmin() {
    if (!baseRepository.isSupabaseConfigured) {
      error("SUPABASE_ANON_KEY is not configured in AI Studio Secrets.")
    }
    val session = baseRepository.sessionStore.currentSession()
      ?: error("Please sign in as a verified SUPER_ADMIN account.")
    if (!session.role.equals("SUPER_ADMIN", ignoreCase = true)) {
      error("Access denied. SUPER_ADMIN role required.")
    }
  }

  private suspend fun <T> runAdminSafe(
    edgeFunctionHint: String? = null,
    block: suspend () -> T,
  ): Result<T> {
    return try {
      Result.success(block())
    } catch (ce: CancellationException) {
      throw ce
    } catch (he: HttpException) {
      val errBody = runCatching { he.response()?.errorBody()?.string() }.getOrNull().orEmpty()
      val msg = when {
        errBody.contains("SUPER_ADMIN_ONLY", ignoreCase = true) ->
          "Backend denied access: account is not an active SUPER_ADMIN."
        errBody.contains("MERCHANT_HAS_ACTIVE_ORDERS", ignoreCase = true) ->
          "Cannot archive merchant while active orders are in progress. Complete or reassign them first."
        errBody.contains("MERCHANT_HAS_OUTSTANDING_SETTLEMENT", ignoreCase = true) ->
          "Cannot archive merchant with unsettled finalized balances. Settle payouts first."
        errBody.contains("NO_UNSETTLED_BALANCE", ignoreCase = true) ->
          "This merchant has no unsettled finalized balance to batch."
        errBody.contains("RIDER_SUSPENDED", ignoreCase = true) ->
          "Cannot assign a suspended rider."
        errBody.contains("ORDER_NOT_REASSIGNABLE", ignoreCase = true) ->
          "Delivered, cancelled, or rejected orders cannot be reassigned."
        errBody.contains("REASON_REQUIRED", ignoreCase = true) ->
          "Please provide a clear reason (at least 3 characters)."
        errBody.contains("NOTES_REQUIRED", ignoreCase = true) ->
          "Please enter review notes (at least 3 characters) for rejection or info requests."
        errBody.contains("INVALID_PRICE", ignoreCase = true) ->
          "Prices/amounts cannot be negative."
        errBody.contains("INVALID_PRODUCT_NAME", ignoreCase = true) ->
          "Product name must be at least 2 characters."
        errBody.contains("INVALID_CATEGORY_NAME", ignoreCase = true) ->
          "Category name must be at least 2 characters."
        errBody.contains("CATEGORY_NOT_FOUND", ignoreCase = true) ->
          "Selected category does not exist."
        errBody.contains("INVALID_COORDINATES", ignoreCase = true) ->
          "Invalid coordinates: latitude must be -90..90 and longitude -180..180."
        errBody.contains("INVALID_COMMISSION_RATE", ignoreCase = true) ->
          "Invalid commission rate: must be between 0% and 100%."
        errBody.contains("NO_ELIGIBLE_COLLECTED_ORDERS", ignoreCase = true) ->
          "This merchant has no unsettled, payment-verified finalized orders."
        errBody.contains("SETTLEMENT_ALREADY_PAID_USE_REVERSAL", ignoreCase = true) ->
          "Paid settlements cannot be changed via status update — use Reverse instead."
        errBody.contains("SETTLEMENT_MUST_BE_APPROVED_FIRST", ignoreCase = true) ->
          "Approve this settlement batch before marking it PAID."
        errBody.contains("SETTLEMENT_REVERSED", ignoreCase = true) || errBody.contains("ALREADY_REVERSED", ignoreCase = true) ->
          "This settlement batch has already been reversed."
        errBody.contains("PREPAID_PAYMENT_NOT_VERIFIED", ignoreCase = true) ->
          "Prepaid payment must be verified before approving or dispatching this order."
        errBody.contains("ORDER_MUST_BE_APPROVED_FIRST", ignoreCase = true) || errBody.contains("ORDER_NOT_AWAITING_APPROVAL", ignoreCase = true) ->
          "Order must be approved via Approve & Dispatch before kitchen dispatch."
        errBody.contains("PAYMENT_AMOUNT_MISMATCH", ignoreCase = true) ->
          "Verified payment amount must match the exact order payable PKR amount."
        errBody.contains("PAYMENT_ALREADY_VERIFIED", ignoreCase = true) ->
          "Prepaid payment has already been verified for this order."
        errBody.contains("ORDER_ALREADY_FINAL", ignoreCase = true) ->
          "Delivered, cancelled, or rejected orders cannot be updated."
        errBody.contains("INVALID_STATUS_TRANSITION", ignoreCase = true) ->
          "This order status transition is not permitted."
        errBody.contains("RIDER_REQUIRED_FOR_STATUS", ignoreCase = true) ->
          "Assign a rider before moving this order to an active delivery status."
        errBody.contains("FULL_AMOUNT_MISMATCH", ignoreCase = true) ->
          "Full COD reconciliation requires collected PKR to match expected PKR."
        errBody.contains("INVALID_PARTIAL_AMOUNT", ignoreCase = true) ->
          "Partial collection must be greater than Rs. 0 and below expected PKR."
        errBody.contains("NONE_REQUIRES_ZERO_AMOUNT", ignoreCase = true) ->
          "Failed collection must record Rs. 0 collected."
        errBody.contains("INVALID_COD_AMOUNT", ignoreCase = true) ->
          "Collected COD amount is out of valid bounds."
        errBody.contains("NOT_A_COD_ORDER", ignoreCase = true) ->
          "Only Cash-on-Delivery orders can be COD reconciled."
        errBody.contains("CANNOT_RECONCILE_CANCELLED_PAYMENT", ignoreCase = true) ->
          "Cancelled payments cannot be reconciled."
        errBody.contains("RIDER_BUSY_WITH_ANOTHER_ORDER", ignoreCase = true) ->
          "Selected rider already has an active delivery in progress."
        errBody.contains("CUSTOMER_NOT_FOUND", ignoreCase = true) ->
          "Customer account not found."
        errBody.contains("INVALID_OVERRIDE_TYPE", ignoreCase = true) ->
          "Select Force Open, Force Closed, Pause, or Clear Override."
        errBody.contains("MERCHANT_NOT_ACTIVE", ignoreCase = true) ->
          "Merchant account must be ACTIVE before applying availability overrides."
        errBody.contains("SERVICE_UNAVAILABLE", ignoreCase = true) ->
          "No active/open partner kitchen is currently available to fulfill this order."
        errBody.contains("INVALID_SCHEDULE_INTERVAL", ignoreCase = true) ->
          "Invalid schedule hours provided."
        errBody.contains("OVERLAPPING_SCHEDULE_INTERVALS", ignoreCase = true) ->
          "Schedule intervals cannot overlap."
        errBody.contains("INVALID_MARKUP_PERCENT", ignoreCase = true) ->
          "Platform markup percentage must be between 0% and 200%."
        errBody.contains("INVALID_PRICING_VALUES", ignoreCase = true) ->
          "Free radius and extra per-km rate must be non-negative."
        errBody.contains("INVALID_SCOPE_TYPE", ignoreCase = true) ->
          "Select a valid rule scope (Global, Area, Merchant, or Promo Override)."
        errBody.contains("REASON_REQUIRED", ignoreCase = true) ->
          "Please provide a short reason (at least 3 characters)."
        errBody.contains("ACCOUNT_TITLE_REQUIRED", ignoreCase = true) ->
          "Account holder name is required when enabling a payment method."
        errBody.contains("ACCOUNT_NUMBER_REQUIRED", ignoreCase = true) ->
          "Receiving mobile/account number is required when enabling a payment method."
        errBody.contains("OVERLAPPING_EFFECTIVE_PERIOD", ignoreCase = true) ->
          "Effective date range overlaps an existing active rate for this merchant."
        errBody.contains("REVIEW_NOT_FOUND", ignoreCase = true) ->
          "Customer review record not found."
        errBody.contains("INVALID_REVIEW_STATUS", ignoreCase = true) ->
          "Select a valid review status."
        errBody.contains("NOTE_TEXT_REQUIRED", ignoreCase = true) ->
          "Internal note cannot be empty."
        errBody.contains("INSTRUCTION_TITLE_REQUIRED", ignoreCase = true) ->
          "Enter an instruction title (at least 3 characters)."
        errBody.contains("INSTRUCTION_BODY_REQUIRED", ignoreCase = true) ->
          "Enter improvement instruction details (at least 5 characters)."
        errBody.contains("INVALID_WHATSAPP_NUMBER", ignoreCase = true) ->
          "Enter a valid WhatsApp phone number with country code (at least 10 digits)."
        errBody.contains("ACTIVE_VARIANT_REQUIRED", ignoreCase = true) ->
          "Merchant must have at least one active variant before approval."
        errBody.contains("HALF_FULL_ACTIVE_PRICE_REQUIRED", ignoreCase = true) ->
          "Enabled Half/Full options require valid prices before approval."
        errBody.contains("TRANSACTION_REF_ALREADY_USED", ignoreCase = true) ->
          "Transaction reference ID was already used on another order."
        errBody.contains("SELF_CATEGORY_RELATIONSHIP_NOT_ALLOWED", ignoreCase = true) ->
          "Source category and related category must be different."
        errBody.contains("INVALID_MAX_PRODUCTS_RANGE", ignoreCase = true) ->
          "Number of displayed products must be between 2 and 3."
        errBody.contains("MAX_GALLERY_IMAGES_EXCEEDED", ignoreCase = true) ->
          "Product gallery exceeds the configured maximum image limit."
        edgeFunctionHint != null && he.code() == 404 ->
          "Edge Function '$edgeFunctionHint' is not deployed yet. Run: supabase functions deploy $edgeFunctionHint"
        errBody.contains("Could not find the function", ignoreCase = true) ->
          "Required SQL migration has not been applied to Supabase yet (apply 007–018 in SQL Editor)."
        he.code() == 401 -> "Session expired. Please sign in again."
        he.code() == 403 -> "Forbidden: SUPER_ADMIN authorization required."
        else -> errBody.take(200).ifBlank { "Request failed (HTTP ${he.code()})." }
      }
      Result.failure(IllegalStateException(msg, he))
    } catch (e: Exception) {
      Result.failure(e)
    }
  }
}
