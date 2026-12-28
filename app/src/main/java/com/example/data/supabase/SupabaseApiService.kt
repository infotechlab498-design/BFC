package com.example.data.supabase

import okhttp3.RequestBody
import retrofit2.http.Body
import retrofit2.http.DELETE
import retrofit2.http.GET
import retrofit2.http.Header
import retrofit2.http.Headers
import retrofit2.http.PATCH
import retrofit2.http.POST
import retrofit2.http.Path
import retrofit2.http.Query

interface SupabaseApiService {

  // ---- Auth (GoTrue) ----

  @POST("auth/v1/token?grant_type=password")
  suspend fun signInWithPassword(@Body body: SupabaseSignInRequest): SupabaseAuthResponse

  @POST("auth/v1/signup")
  suspend fun signUp(@Body body: SupabaseSignUpRequest): SupabaseAuthResponse

  @POST("auth/v1/token?grant_type=refresh_token")
  suspend fun refreshToken(@Body body: SupabaseRefreshRequest): SupabaseAuthResponse

  @POST("auth/v1/recover")
  suspend fun recoverPassword(@Body body: SupabaseRecoverPasswordRequest)

  @POST("auth/v1/logout")
  suspend fun logout()

  // ---- Public Catalogue (Readable by Guests via RLS) ----

  @GET("rest/v1/product_categories?select=*&is_active=eq.true&order=sort_order.asc")
  suspend fun getCategories(): List<SupabaseCategoryDto>

  @GET("rest/v1/products?select=*&is_active=eq.true&order=sort_order.asc")
  suspend fun getProducts(): List<SupabaseProductDto>

  @GET("rest/v1/special_offers?select=*&is_active=eq.true&order=sort_order.asc")
  suspend fun getSpecialOffers(): List<SupabaseSpecialOfferDto>

  @GET("rest/v1/delivery_areas?select=*&is_active=eq.true&order=sort_order.asc")
  suspend fun getDeliveryAreas(): List<SupabaseDeliveryAreaDto>

  // ---- Authenticated Customer Data (Scoped by RLS) ----

  @GET("rest/v1/profiles?select=*&limit=1")
  suspend fun getMyProfile(
    @Query("id") idFilter: String,
  ): List<SupabaseProfileDto>

  @Headers("Prefer: return=representation")
  @PATCH("rest/v1/profiles")
  suspend fun updateMyProfile(
    @Query("id") idFilter: String,
    @Body body: SupabaseProfileUpdateRequest,
  ): List<SupabaseProfileDto>

  @GET("rest/v1/addresses?select=*&order=is_default.desc,updated_at.desc")
  suspend fun getMyAddresses(): List<SupabaseAddressDto>

  @Headers("Prefer: return=representation")
  @POST("rest/v1/addresses")
  suspend fun insertAddress(@Body body: SupabaseAddressDto): List<SupabaseAddressDto>

  @DELETE("rest/v1/addresses")
  suspend fun deleteAddress(
    @Query("id") idFilter: String,
    @Query("customer_id") customerFilter: String,
  )

  @POST("rest/v1/rpc/set_default_address")
  suspend fun setDefaultAddress(@Body body: RpcSetDefaultAddressRequest)

  @Headers("Prefer: resolution=merge-duplicates,return=minimal")
  @POST("rest/v1/cart_items?on_conflict=customer_id,item_key")
  suspend fun upsertCartItem(@Body body: SupabaseCartItemUpsertDto)

  @DELETE("rest/v1/cart_items")
  suspend fun deleteCartItem(
    @Query("customer_id") customerFilter: String,
    @Query("item_key") keyFilter: String,
  )

  @DELETE("rest/v1/cart_items")
  suspend fun clearCartItems(
    @Query("customer_id") customerFilter: String,
  )

  @GET("rest/v1/orders?select=*,order_items(*)&order=created_at.desc&limit=40")
  suspend fun getMyOrders(): List<SupabaseOrderDto>

  @GET("rest/v1/notifications?select=*&order=created_at.desc&limit=30")
  suspend fun getMyNotifications(): List<SupabaseNotificationDto>

  @POST("rest/v1/rpc/mark_notifications_read")
  suspend fun markNotificationsReadRpc(): Int

  @PATCH("rest/v1/notifications")
  suspend fun markAllNotificationsRead(
    @Query("recipient_uid") recipientFilter: String,
    @Query("is_read") unreadFilter: String = "eq.false",
    @Body patch: Map<String, Boolean> = mapOf("is_read" to true),
    @Header("Prefer") prefer: String = "return=minimal",
  )

  // ---- Atomic Customer PostgreSQL RPCs ----

  @POST("rest/v1/rpc/merge_guest_cart")
  suspend fun mergeGuestCart(@Body body: RpcMergeCartRequest)

  @POST("rest/v1/rpc/validate_checkout")
  suspend fun validateCheckout(@Body body: RpcValidateCheckoutRequest): RpcValidateCheckoutResponse

  @POST("rest/v1/rpc/place_cod_order")
  suspend fun placeCodOrder(@Body body: RpcPlaceCodOrderRequest): RpcPlaceCodOrderResponse

  @POST("rest/v1/rpc/place_prepaid_order")
  suspend fun placePrepaidOrder(@Body body: RpcPlacePrepaidOrderRequest): RpcPlaceCodOrderResponse

  @POST("rest/v1/rpc/get_my_loyalty_summary")
  suspend fun getMyLoyaltySummary(): CustomerLoyaltySummaryDto

  @POST("rest/v1/rpc/get_order_chat_messages")
  suspend fun getOrderChatMessages(@Body body: RpcOrderChatOrderRequest): OrderChatStateDto

  @POST("rest/v1/rpc/send_order_chat_message")
  suspend fun sendOrderChatMessage(@Body body: RpcSendOrderChatMessageRequest): OrderChatMessageDto

  // ---- Merchant Operations (Role-Scoped by RLS & RPC Guards) ----

  @GET("rest/v1/merchants?select=*&limit=1")
  suspend fun getMerchantProfile(
    @Query("id") idFilter: String,
  ): List<SupabaseMerchantDto>

  @GET("rest/v1/orders?select=*,order_items(*)&order=created_at.desc&limit=50")
  suspend fun getMerchantOrders(
    @Query("merchant_id") merchantFilter: String,
  ): List<SupabaseOrderDto>

  @GET("rest/v1/merchant_products?select=*&order=product_id.asc")
  suspend fun getMerchantProducts(
    @Query("merchant_id") merchantFilter: String,
  ): List<SupabaseMerchantProductDto>

  @GET("rest/v1/merchant_payouts?select=*&order=created_at.desc&limit=40")
  suspend fun getMerchantPayouts(): List<SupabaseMerchantPayoutDto>

  @POST("rest/v1/rpc/merchant_order_action")
  suspend fun merchantOrderAction(@Body body: RpcMerchantOrderActionRequest): Map<String, Any?>

  @POST("rest/v1/rpc/toggle_merchant_open_status")
  suspend fun toggleMerchantOpenStatus(@Body body: RpcToggleMerchantOpenRequest): Map<String, Any?>

  @POST("rest/v1/rpc/submit_merchant_supply_price")
  suspend fun submitMerchantSupplyPrice(@Body body: RpcSubmitSupplyPriceRequest)

  @GET("rest/v1/merchant_onboarding_requests?select=*&order=created_at.desc&limit=10")
  suspend fun getMyOnboardingRequests(): List<SupabaseOnboardingRequestDto>

  @Headers("Prefer: return=representation")
  @POST("rest/v1/merchant_onboarding_requests")
  suspend fun submitOnboardingRequest(
    @Body body: SupabaseOnboardingRequestCreateDto,
  ): List<SupabaseOnboardingRequestDto>

  // ---- Rider Operations (Role-Scoped by RLS & RPC Guards) ----

  @GET("rest/v1/riders?select=*&limit=1")
  suspend fun getRiderProfile(
    @Query("id") idFilter: String,
  ): List<SupabaseRiderDto>

  @GET("rest/v1/rider_offers?select=*&status=eq.PENDING&order=created_at.desc&limit=20")
  suspend fun getPendingRiderOffers(): List<SupabaseRiderOfferDto>

  @GET("rest/v1/orders?select=*,order_items(*)&order=created_at.desc&limit=30")
  suspend fun getRiderOrders(
    @Query("rider_id") riderFilter: String,
  ): List<SupabaseOrderDto>

  @POST("rest/v1/rpc/accept_rider_offer")
  suspend fun acceptRiderOffer(@Body body: RpcRiderOfferActionRequest): Map<String, Any?>

  @POST("rest/v1/rpc/decline_rider_offer")
  suspend fun declineRiderOffer(@Body body: RpcRiderOfferActionRequest): Map<String, Any?>

  @POST("rest/v1/rpc/rider_order_action")
  suspend fun riderOrderAction(@Body body: RpcRiderOrderActionRequest): Map<String, Any?>

  @POST("rest/v1/rpc/rider_record_cod_collection")
  suspend fun riderRecordCodCollection(@Body body: RpcRiderRecordCodRequest): Map<String, Any?>

  @POST("rest/v1/rpc/toggle_rider_online_status")
  suspend fun toggleRiderOnlineStatus(@Body body: RpcToggleRiderOnlineRequest): Map<String, Any?>

  // ---- Super Admin Operations (Strictly guarded by SUPER_ADMIN RLS & RPC) ----

  @POST("rest/v1/rpc/get_admin_dashboard_metrics")
  suspend fun getAdminDashboardMetrics(
    @Body body: RpcAdminMetricsRequest,
  ): AdminDashboardMetricsDto

  @GET("rest/v1/audit_logs?select=id,actor_uid,actor_role,action,target_table,target_id,reason,reference_id,created_at&order=created_at.desc")
  suspend fun getAdminAuditLogs(
    @Query("limit") limit: Int = 50,
    @Query("offset") offset: Int = 0,
  ): List<AdminAuditLogDto>

  // ---- Phase B: Admin Merchant Management & Onboarding ----

  @POST("rest/v1/rpc/admin_list_merchants")
  suspend fun adminListMerchants(
    @Body body: RpcAdminListMerchantsRequest,
  ): List<AdminMerchantRowDto>

  @POST("rest/v1/rpc/admin_update_merchant")
  suspend fun adminUpdateMerchant(
    @Body body: RpcAdminUpdateMerchantRequest,
  )

  @POST("rest/v1/rpc/admin_set_merchant_status")
  suspend fun adminSetMerchantStatus(
    @Body body: RpcAdminSetMerchantStatusRequest,
  )

  @POST("rest/v1/rpc/admin_get_merchant_detail_stats")
  suspend fun adminGetMerchantDetailStats(
    @Body body: RpcAdminMerchantDetailRequest,
  ): AdminMerchantDetailStatsDto

  @POST("rest/v1/rpc/admin_review_onboarding_request")
  suspend fun adminReviewOnboardingRequest(
    @Body body: RpcAdminReviewOnboardingRequest,
  )

  @GET("rest/v1/merchant_onboarding_requests?select=*&order=created_at.desc")
  suspend fun adminGetOnboardingRequests(
    @Query("status") statusFilter: String? = null,
    @Query("limit") limit: Int = 50,
    @Query("offset") offset: Int = 0,
  ): List<AdminOnboardingAppDto>

  @POST("functions/v1/create-merchant-account")
  suspend fun edgeCreateMerchantAccount(
    @Body body: EdgeCreateMerchantRequest,
  ): EdgeCreateMerchantResponse

  @POST("functions/v1/admin-reset-password")
  suspend fun edgeAdminResetPassword(
    @Body body: EdgeAdminResetPasswordRequest,
  ): EdgeMessageResponse

  // ---- Phase C: Admin Products, Categories & Supply Price Approvals ----

  @POST("rest/v1/rpc/admin_list_categories")
  suspend fun adminListCategories(): List<AdminCategoryRowDto>

  @POST("rest/v1/rpc/admin_upsert_category")
  suspend fun adminUpsertCategory(
    @Body body: RpcAdminUpsertCategoryRequest,
  ): String

  @POST("rest/v1/rpc/admin_list_products")
  suspend fun adminListProducts(
    @Body body: RpcAdminListProductsRequest,
  ): List<AdminProductRowDto>

  @POST("rest/v1/rpc/admin_upsert_product")
  suspend fun adminUpsertProduct(
    @Body body: RpcAdminUpsertProductRequest,
  ): String

  @POST("rest/v1/rpc/admin_set_area_retail_override")
  suspend fun adminSetAreaRetailOverride(
    @Body body: RpcAdminSetAreaOverrideRequest,
  )

  @POST("rest/v1/rpc/admin_list_pending_supply_prices")
  suspend fun adminListPendingSupplyPrices(
    @Body body: RpcAdminListSupplyPricesRequest,
  ): List<AdminSupplyPriceRowDto>

  @POST("rest/v1/rpc/admin_review_supply_price")
  suspend fun adminReviewSupplyPrice(
    @Body body: RpcAdminReviewSupplyPriceRequest,
  )

  @POST("rest/v1/rpc/admin_get_price_history")
  suspend fun adminGetPriceHistory(
    @Body body: RpcAdminPriceHistoryRequest,
  ): List<AdminPriceHistoryRowDto>

  // ---- Phase D: Orders & Riders ----

  @POST("rest/v1/rpc/admin_list_orders")
  suspend fun adminListOrders(@Body body: RpcAdminListOrdersRequest): List<AdminOrderRowDto>

  @POST("rest/v1/rpc/admin_reassign_order_rider")
  suspend fun adminReassignOrderRider(@Body body: RpcAdminReassignRiderRequest)

  @POST("rest/v1/rpc/admin_update_order_status")
  suspend fun adminUpdateOrderStatus(@Body body: RpcAdminUpdateOrderStatusRequest)

  @POST("rest/v1/rpc/admin_list_riders")
  suspend fun adminListRiders(@Body body: RpcAdminListRidersRequest): List<AdminRiderRowDto>

  @POST("rest/v1/rpc/admin_set_rider_status")
  suspend fun adminSetRiderStatus(@Body body: RpcAdminSetRiderStatusRequest)

  @POST("functions/v1/create-rider-account")
  suspend fun edgeCreateRiderAccount(@Body body: EdgeCreateRiderRequest): EdgeCreateRiderResponse

  // ---- Phase E: Finance, COD, Settlements & Expenses ----

  @POST("rest/v1/rpc/admin_get_finance_summary")
  suspend fun adminGetFinanceSummary(@Body body: RpcAdminMetricsRequest): AdminFinanceSummaryDto

  @POST("rest/v1/rpc/admin_list_cod_payments")
  suspend fun adminListCodPayments(@Body body: RpcAdminStatusPagedRequest): List<AdminCodPaymentRowDto>

  @POST("rest/v1/rpc/admin_reconcile_cod_payment")
  suspend fun adminReconcileCodPayment(@Body body: RpcAdminReconcileCodRequest)

  @POST("rest/v1/rpc/admin_list_settlements")
  suspend fun adminListSettlements(@Body body: RpcAdminStatusPagedRequest): List<AdminSettlementRowDto>

  @POST("rest/v1/rpc/admin_create_merchant_settlement")
  suspend fun adminCreateMerchantSettlement(@Body body: RpcAdminCreateSettlementRequest): String

  @POST("rest/v1/rpc/admin_update_settlement_status")
  suspend fun adminUpdateSettlementStatus(@Body body: RpcAdminUpdateSettlementRequest)

  @POST("rest/v1/rpc/admin_reverse_settlement")
  suspend fun adminReverseSettlement(@Body body: RpcAdminReverseSettlementRequest)

  @POST("rest/v1/rpc/admin_list_expenses")
  suspend fun adminListExpenses(@Body body: RpcAdminPagedRequest): List<AdminExpenseRowDto>

  @POST("rest/v1/rpc/admin_add_expense")
  suspend fun adminAddExpense(@Body body: RpcAdminAddExpenseRequest): String

  // ---- Phase F: Customers, Complaints & Support Inbox ----

  @POST("rest/v1/rpc/admin_list_customers")
  suspend fun adminListCustomers(@Body body: RpcAdminListCustomersRequest): List<AdminCustomerRowDto>

  @POST("rest/v1/rpc/admin_set_customer_status")
  suspend fun adminSetCustomerStatus(@Body body: RpcAdminSetCustomerStatusRequest)

  @POST("rest/v1/rpc/admin_list_complaints")
  suspend fun adminListComplaints(@Body body: RpcAdminStatusPagedRequest): List<AdminComplaintRowDto>

  @POST("rest/v1/rpc/admin_update_complaint")
  suspend fun adminUpdateComplaint(@Body body: RpcAdminUpdateComplaintRequest)

  @POST("rest/v1/rpc/admin_list_support_threads")
  suspend fun adminListSupportThreads(@Body body: RpcAdminLimitRequest): List<AdminSupportThreadDto>

  @POST("rest/v1/rpc/admin_get_support_messages")
  suspend fun adminGetSupportMessages(@Body body: RpcAdminThreadRequest): List<AdminSupportMessageDto>

  @POST("rest/v1/rpc/admin_send_support_reply")
  suspend fun adminSendSupportReply(@Body body: RpcAdminSendSupportReplyRequest)

  // ---- Phase G: Delivery Areas, Offers, Reports & Settings ----

  @POST("rest/v1/rpc/admin_list_delivery_areas")
  suspend fun adminListDeliveryAreas(): List<AdminDeliveryAreaRowDto>

  @POST("rest/v1/rpc/admin_upsert_delivery_area")
  suspend fun adminUpsertDeliveryArea(@Body body: RpcAdminUpsertDeliveryAreaRequest): String

  @POST("rest/v1/rpc/admin_list_offers")
  suspend fun adminListOffers(): List<AdminOfferRowDto>

  @POST("rest/v1/rpc/admin_upsert_offer")
  suspend fun adminUpsertOffer(@Body body: RpcAdminUpsertOfferRequest): String

  @POST("rest/v1/rpc/admin_get_report_rows")
  suspend fun adminGetReportRows(@Body body: RpcAdminReportRequest): List<Map<String, Any?>>

  @POST("rest/v1/rpc/admin_list_app_settings")
  suspend fun adminListAppSettings(): List<AdminAppSettingRowDto>

  @POST("rest/v1/rpc/admin_upsert_app_setting")
  suspend fun adminUpsertAppSetting(@Body body: RpcAdminUpsertSettingRequest)

  @POST("rest/v1/rpc/admin_verify_prepaid_payment")
  suspend fun adminVerifyPrepaidPayment(@Body body: RpcAdminVerifyPrepaidRequest)

  @POST("rest/v1/rpc/admin_approve_and_dispatch_order")
  suspend fun adminApproveAndDispatchOrder(@Body body: RpcAdminApproveOrderRequest): AdminDispatchResultDto

  @POST("rest/v1/rpc/admin_get_customer_loyalty_detail")
  suspend fun adminGetCustomerLoyaltyDetail(@Body body: RpcAdminCustomerUidRequest): AdminCustomerLoyaltyDetailDto

  // ---- Prompt 12: Push Tokens, Real-Time Notification Centers & Merchant Availability ----

  @POST("rest/v1/rpc/register_device_push_token")
  suspend fun registerDevicePushToken(@Body body: RpcRegisterPushTokenRequest): Map<String, Any?>

  @POST("rest/v1/rpc/deactivate_device_push_token")
  suspend fun deactivateDevicePushToken(@Body body: RpcDeactivatePushTokenRequest): Int

  @POST("rest/v1/rpc/list_my_notifications")
  suspend fun listMyNotifications(@Body body: RpcListMyNotificationsRequest): NotificationCenterResponseDto

  @POST("rest/v1/rpc/mark_notification_read")
  suspend fun markNotificationRead(@Body body: RpcMarkNotificationReadRequest): Boolean

  @POST("rest/v1/rpc/mark_all_notifications_read")
  suspend fun markAllNotificationsReadRpc(@Body body: RpcMarkAllNotificationsReadRequest): Int

  @POST("rest/v1/rpc/admin_get_notification_center")
  suspend fun adminGetNotificationCenter(@Body body: RpcAdminNotificationCenterRequest): NotificationCenterResponseDto

  @POST("rest/v1/rpc/check_unacknowledged_merchant_orders")
  suspend fun checkUnacknowledgedMerchantOrders(@Body body: RpcCheckUnacknowledgedOrdersRequest): UnacknowledgedOrdersCheckDto

  @POST("rest/v1/rpc/get_public_service_availability")
  suspend fun getPublicServiceAvailability(@Body body: RpcPublicServiceAvailabilityRequest): PublicServiceAvailabilityDto

  @POST("rest/v1/rpc/get_merchant_availability_state")
  suspend fun getMerchantAvailabilityState(@Body body: RpcGetMerchantAvailabilityRequest): MerchantAvailabilityStateDto

  @POST("rest/v1/rpc/save_merchant_weekly_schedule")
  suspend fun saveMerchantWeeklySchedule(@Body body: RpcSaveMerchantWeeklyScheduleRequest): MerchantAvailabilityStateDto

  @POST("rest/v1/rpc/copy_merchant_day_schedule")
  suspend fun copyMerchantDaySchedule(@Body body: RpcCopyMerchantDayScheduleRequest): MerchantAvailabilityStateDto

  @POST("rest/v1/rpc/set_merchant_accepting_orders")
  suspend fun setMerchantAcceptingOrders(@Body body: RpcSetMerchantAcceptingOrdersRequest): MerchantAvailabilityStateDto

  @POST("rest/v1/rpc/set_merchant_temporary_pause")
  suspend fun setMerchantTemporaryPause(@Body body: RpcSetMerchantTemporaryPauseRequest): MerchantAvailabilityStateDto

  @POST("rest/v1/rpc/set_merchant_availability_override")
  suspend fun setMerchantAvailabilityOverride(@Body body: RpcSetMerchantAvailabilityOverrideRequest): MerchantAvailabilityStateDto

  @POST("rest/v1/rpc/upsert_merchant_special_hours")
  suspend fun upsertMerchantSpecialHours(@Body body: RpcUpsertMerchantSpecialHoursRequest): MerchantAvailabilityStateDto

  @POST("rest/v1/rpc/delete_merchant_special_hours")
  suspend fun deleteMerchantSpecialHours(@Body body: RpcDeleteMerchantSpecialHoursRequest): MerchantAvailabilityStateDto

  @POST("rest/v1/rpc/admin_get_merchants_availability_overview")
  suspend fun adminGetMerchantsAvailabilityOverview(): List<AdminMerchantAvailabilityOverviewDto>

  // ---- Phase 15: Dynamic Markup, Merchant Deals, Area Promotions & Delivery Pricing ----

  @POST("rest/v1/rpc/get_location_promotions")
  suspend fun getLocationPromotions(@Body body: RpcGetLocationPromotionsRequest): List<PublicPromotionDealDto>

  @POST("rest/v1/rpc/get_public_deal_detail")
  suspend fun getPublicDealDetail(@Body body: RpcGetPublicDealDetailRequest): PublicDealDetailDto

  @POST("rest/v1/rpc/quote_delivery_fee")
  suspend fun quoteDeliveryFee(@Body body: RpcQuoteDeliveryFeeRequest): DeliveryQuoteDto

  @POST("rest/v1/rpc/submit_merchant_base_price_decimal")
  suspend fun submitMerchantBasePriceDecimal(@Body body: RpcSubmitBasePriceDecimalRequest)

  @POST("rest/v1/rpc/merchant_list_my_deals")
  suspend fun merchantListMyDeals(): List<MerchantDealRowDto>

  @POST("rest/v1/rpc/merchant_upsert_deal")
  suspend fun merchantUpsertDeal(@Body body: RpcMerchantUpsertDealRequest): Map<String, Any?>

  @POST("rest/v1/rpc/merchant_toggle_deal_pause")
  suspend fun merchantToggleDealPause(@Body body: RpcMerchantToggleDealPauseRequest)

  @POST("rest/v1/rpc/admin_get_platform_pricing_settings")
  suspend fun adminGetPlatformPricingSettings(): AdminPlatformPricingSettingsDto

  @POST("rest/v1/rpc/admin_update_platform_markup")
  suspend fun adminUpdatePlatformMarkup(@Body body: RpcAdminUpdatePlatformMarkupRequest): Map<String, Any?>

  @POST("rest/v1/rpc/admin_list_deals")
  suspend fun adminListDeals(@Body body: RpcAdminListDealsRequest): List<MerchantDealRowDto>

  @POST("rest/v1/rpc/admin_review_deal")
  suspend fun adminReviewDeal(@Body body: RpcAdminReviewDealRequest): Map<String, Any?>

  @POST("rest/v1/rpc/admin_set_deal_promotion")
  suspend fun adminSetDealPromotion(@Body body: RpcAdminSetDealPromotionRequest)

  @POST("rest/v1/rpc/admin_list_delivery_pricing_rules")
  suspend fun adminListDeliveryPricingRules(): List<DeliveryPricingRuleDto>

  @POST("rest/v1/rpc/admin_upsert_delivery_pricing_rule")
  suspend fun adminUpsertDeliveryPricingRule(@Body body: RpcAdminUpsertDeliveryPricingRuleRequest): Map<String, Any?>

  @POST("rest/v1/rpc/admin_get_delivery_pricing_history")
  suspend fun adminGetDeliveryPricingHistory(@Body body: Map<String, Int>): List<DeliveryPricingHistoryDto>

  @POST("rest/v1/rpc/admin_get_financial_breakdown")
  suspend fun adminGetFinancialBreakdown(@Body body: RpcAdminMetricsRequest): FinancialBreakdownDto

  @POST("functions/v1/calculate-route-distance")
  suspend fun edgeCalculateRouteDistance(@Body body: EdgeRouteDistanceRequest): EdgeRouteDistanceResponse

  // ---- Phase 15 Extension: Platform Payment Receiving Accounts & Merchant-Specific Charges ----

  @POST("rest/v1/rpc/get_enabled_payment_accounts")
  suspend fun getEnabledPaymentAccounts(): List<PublicPaymentAccountDto>

  @POST("storage/v1/object/payment-evidence/{objectPath}")
  suspend fun uploadPaymentEvidence(
    @Path(value = "objectPath", encoded = true) objectPath: String,
    @Header("Content-Type") contentType: String,
    @Header("x-upsert") upsert: String = "false",
    @Body body: RequestBody,
  ): Map<String, Any?>

  @POST("rest/v1/rpc/submit_customer_payment_proof")
  suspend fun submitCustomerPaymentProof(@Body body: RpcSubmitCustomerPaymentProofRequest): Map<String, Any?>

  @POST("rest/v1/rpc/admin_list_payment_accounts")
  suspend fun adminListPaymentAccounts(): List<AdminPaymentAccountDto>

  @POST("rest/v1/rpc/admin_upsert_payment_account")
  suspend fun adminUpsertPaymentAccount(@Body body: RpcAdminUpsertPaymentAccountRequest): Map<String, Any?>

  @POST("rest/v1/rpc/admin_get_payment_account_history")
  suspend fun adminGetPaymentAccountHistory(@Body body: Map<String, Int>): List<PaymentAccountHistoryDto>

  @POST("rest/v1/rpc/admin_list_pending_prepaid_submissions")
  suspend fun adminListPendingPrepaidSubmissions(@Body body: RpcAdminListPrepaidSubmissionsRequest): List<PrepaidPaymentSubmissionDto>

  @POST("rest/v1/rpc/admin_reject_prepaid_payment")
  suspend fun adminRejectPrepaidPayment(@Body body: RpcAdminRejectPrepaidPaymentRequest)

  @POST("rest/v1/rpc/admin_list_merchant_platform_charges")
  suspend fun adminListMerchantPlatformCharges(): List<MerchantPlatformChargeRowDto>

  @POST("rest/v1/rpc/admin_upsert_merchant_platform_charge")
  suspend fun adminUpsertMerchantPlatformCharge(@Body body: RpcAdminUpsertMerchantChargeRequest): Map<String, Any?>

  @POST("rest/v1/rpc/admin_get_merchant_platform_charge_history")
  suspend fun adminGetMerchantPlatformChargeHistory(@Body body: RpcAdminMerchantChargeHistoryRequest): List<MerchantPlatformChargeHistoryDto>

  // ---- Private Customer Review & Merchant Improvement System (Migration 015) ----

  @POST("rest/v1/rpc/get_reviewable_merchants")
  suspend fun getReviewableMerchants(): List<ReviewableMerchantDto>

  @POST("rest/v1/rpc/submit_customer_review")
  suspend fun submitCustomerReview(@Body body: RpcSubmitCustomerReviewRequest): Map<String, Any?>

  @POST("rest/v1/rpc/list_my_customer_reviews")
  suspend fun listMyCustomerReviews(): List<CustomerReviewItemDto>

  @POST("rest/v1/rpc/admin_list_customer_reviews")
  suspend fun adminListCustomerReviews(@Body body: RpcAdminListReviewsRequest): List<AdminCustomerReviewRowDto>

  @POST("rest/v1/rpc/admin_get_customer_review_detail")
  suspend fun adminGetCustomerReviewDetail(@Body body: RpcReviewIdRequest): AdminCustomerReviewDetailDto

  @POST("rest/v1/rpc/admin_update_customer_review_status")
  suspend fun adminUpdateCustomerReviewStatus(@Body body: RpcAdminUpdateReviewStatusRequest): Map<String, Any?>

  @POST("rest/v1/rpc/admin_add_customer_review_note")
  suspend fun adminAddCustomerReviewNote(@Body body: RpcAdminAddReviewNoteRequest): Map<String, Any?>

  @POST("rest/v1/rpc/admin_issue_merchant_instruction")
  suspend fun adminIssueMerchantInstruction(@Body body: RpcAdminIssueMerchantInstructionRequest): Map<String, Any?>

  @POST("rest/v1/rpc/merchant_list_my_improvement_instructions")
  suspend fun merchantListMyImprovementInstructions(): List<MerchantImprovementInstructionDto>

  @POST("rest/v1/rpc/merchant_respond_to_instruction")
  suspend fun merchantRespondToInstruction(@Body body: RpcMerchantRespondInstructionRequest): Map<String, Any?>

  // ---- Phase 17: Flexible Product Pricing Modes, Variants & Support Contact ----

  @POST("rest/v1/rpc/get_public_catalog_pricing")
  suspend fun getPublicCatalogPricing(@Body body: RpcGetPublicCatalogPricingRequest): List<PublicCatalogPricingDto>

  @POST("rest/v1/rpc/merchant_get_my_pricing_catalog")
  suspend fun merchantGetMyPricingCatalog(): List<MerchantPricingCatalogItemDto>

  @POST("rest/v1/rpc/merchant_submit_product_pricing")
  suspend fun merchantSubmitProductPricing(@Body body: RpcMerchantSubmitProductPricingRequest): Map<String, Any?>

  @POST("rest/v1/rpc/merchant_toggle_variant_active")
  suspend fun merchantToggleVariantActive(@Body body: RpcMerchantToggleVariantActiveRequest)

  @POST("rest/v1/rpc/merchant_reorder_variants")
  suspend fun merchantReorderVariants(@Body body: RpcMerchantReorderVariantsRequest)

  @POST("rest/v1/rpc/merchant_delete_draft_variant")
  suspend fun merchantDeleteDraftVariant(@Body body: RpcVariantIdRequest)

  @POST("rest/v1/rpc/admin_review_product_pricing")
  suspend fun adminReviewProductPricing(@Body body: RpcAdminReviewProductPricingRequest)

  @POST("rest/v1/rpc/get_public_support_contact")
  suspend fun getPublicSupportContact(): PublicSupportContactDto

  @POST("rest/v1/rpc/admin_upsert_support_contact")
  suspend fun adminUpsertSupportContact(@Body body: RpcAdminUpsertSupportContactRequest): PublicSupportContactDto

  // ---- Phase 18: Product Gallery, Customization Settings & Category Relationships ----

  @POST("rest/v1/rpc/get_public_product_experience_config")
  suspend fun getPublicProductExperienceConfig(): PublicProductExperienceConfigDto

  @POST("storage/v1/object/product-images/{objectPath}")
  suspend fun uploadPublicProductImage(
    @Path(value = "objectPath", encoded = true) objectPath: String,
    @Header("Content-Type") contentType: String,
    @Header("x-upsert") upsert: String = "true",
    @Body body: RequestBody,
  ): Map<String, Any?>

  @POST("rest/v1/rpc/admin_list_product_gallery")
  suspend fun adminListProductGallery(@Body body: RpcProductIdRequest): List<ProductGalleryImageDto>

  @POST("rest/v1/rpc/admin_save_product_gallery")
  suspend fun adminSaveProductGallery(@Body body: RpcAdminSaveProductGalleryRequest): List<ProductGalleryImageDto>

  @POST("rest/v1/rpc/admin_list_category_relationships")
  suspend fun adminListCategoryRelationships(): List<CategoryRelationshipDto>

  @POST("rest/v1/rpc/admin_upsert_category_relationship")
  suspend fun adminUpsertCategoryRelationship(@Body body: RpcAdminUpsertCategoryRelationshipRequest): CategoryRelationshipDto

  @POST("rest/v1/rpc/admin_delete_category_relationship")
  suspend fun adminDeleteCategoryRelationship(@Body body: RpcAdminDeleteCategoryRelationshipRequest)

  @POST("rest/v1/rpc/admin_reorder_category_relationships")
  suspend fun adminReorderCategoryRelationships(@Body body: RpcAdminReorderCategoryRelationshipsRequest)
}
