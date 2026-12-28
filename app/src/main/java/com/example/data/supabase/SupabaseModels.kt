package com.example.data.supabase

import com.squareup.moshi.Json

// ---- Auth DTOs (Supabase GoTrue /auth/v1/*) ----

data class SupabaseSignInRequest(
  val email: String,
  val password: String,
)

data class SupabaseSignUpRequest(
  val email: String,
  val password: String,
  val data: Map<String, String> = emptyMap(),
)

data class SupabaseRefreshRequest(
  @Json(name = "refresh_token") val refreshToken: String,
)

data class SupabaseAuthUser(
  val id: String,
  val email: String? = null,
  @Json(name = "user_metadata") val userMetadata: Map<String, Any?>? = null,
)

data class SupabaseAuthResponse(
  @Json(name = "access_token") val accessToken: String? = null,
  @Json(name = "refresh_token") val refreshToken: String? = null,
  @Json(name = "expires_in") val expiresIn: Long = 3600L,
  val user: SupabaseAuthUser? = null,
  val msg: String? = null,
  @Json(name = "error_description") val errorDescription: String? = null,
)

data class SupabaseSession(
  val accessToken: String,
  val refreshToken: String,
  val expiresAtEpochSec: Long,
  val userId: String,
  val email: String,
  val fullName: String,
  val phone: String,
  val role: String,
  val merchantId: String? = null,
  val riderId: String? = null,
)

data class SupabaseRecoverPasswordRequest(
  val email: String,
)

data class SupabaseProfileUpdateRequest(
  @Json(name = "full_name") val fullName: String,
  val phone: String,
)

data class SupabaseCartItemUpsertDto(
  @Json(name = "customer_id") val customerId: String,
  @Json(name = "item_key") val itemKey: String,
  @Json(name = "product_id") val productId: String,
  val size: String,
  val quantity: Int,
  @Json(name = "is_offer_bundle") val isOfferBundle: Boolean = false,
  @Json(name = "offer_id") val offerId: String? = null,
  @Json(name = "pricing_mode") val pricingMode: String = "FIXED",
  @Json(name = "variant_id") val variantId: String? = null,
  @Json(name = "variant_label") val variantLabel: String? = null,
  @Json(name = "size_measurement") val sizeMeasurement: String? = null,
)

// ---- Profile & Public Catalog DTOs (PostgREST /rest/v1/*) ----

data class SupabaseProfileDto(
  val id: String,
  val role: String = "CUSTOMER",
  @Json(name = "merchant_id") val merchantId: String? = null,
  @Json(name = "rider_id") val riderId: String? = null,
  @Json(name = "full_name") val fullName: String = "BFC Customer",
  val email: String? = null,
  val phone: String? = null,
  val status: String = "ACTIVE",
)

data class SupabaseCategoryDto(
  val id: String,
  val name: String,
  val subtitle: String = "",
  @Json(name = "image_key") val imageKey: String = "PIZZA_TIKKA",
  @Json(name = "sort_order") val sortOrder: Int = 0,
  @Json(name = "item_count") val itemCount: Int = 0,
)

/**
 * Customer-facing product DTO.
 * Mirrors public.products — NEVER contains merchant supply cost or margin fields.
 */
data class SupabaseProductDto(
  val id: String,
  @Json(name = "category_id") val categoryId: String,
  val name: String,
  val description: String = "",
  @Json(name = "image_key") val imageKey: String = "PIZZA_TIKKA",
  @Json(name = "image_url") val imageUrl: String? = null,
  @Json(name = "base_retail_price_pkr") val baseRetailPricePkr: Int,
  @Json(name = "original_retail_price_pkr") val originalRetailPricePkr: Int? = null,
  @Json(name = "half_retail_price_pkr") val halfRetailPricePkr: Int? = null,
  @Json(name = "full_retail_price_pkr") val fullRetailPricePkr: Int? = null,
  val rating: Double = 4.7,
  @Json(name = "prep_minutes_label") val prepMinutesLabel: String = "20-25 min",
  @Json(name = "is_available") val isAvailable: Boolean = true,
  @Json(name = "is_popular") val isPopular: Boolean = false,
  @Json(name = "is_best_seller") val isBestSeller: Boolean = false,
  @Json(name = "is_recommended") val isRecommended: Boolean = false,
  @Json(name = "badge_label") val badgeLabel: String? = null,
  @Json(name = "spice_level") val spiceLevel: Int = 0,
)

data class SupabaseSpecialOfferDto(
  val id: String,
  val title: String,
  @Json(name = "highlight_badge") val highlightBadge: String,
  val subtitle: String = "",
  val description: String = "",
  @Json(name = "image_key") val imageKey: String = "PIZZA_TIKKA",
  @Json(name = "banner_image_key") val bannerImageKey: String = "HERO_BANNER",
  @Json(name = "original_price_pkr") val originalPricePkr: Int,
  @Json(name = "discounted_price_pkr") val discountedPricePkr: Int,
  @Json(name = "expiry_label") val expiryLabel: String = "Limited time",
  @Json(name = "promo_code") val promoCode: String = "",
  @Json(name = "included_items") val includedItems: List<String> = emptyList(),
  @Json(name = "min_order_pkr") val minOrderPkr: Int = 0,
  @Json(name = "linked_product_id") val linkedProductId: String? = null,
)

data class SupabaseDeliveryAreaDto(
  val id: String,
  val city: String,
  val name: String,
  @Json(name = "display_label") val displayLabel: String,
  @Json(name = "center_lat") val centerLat: Double,
  @Json(name = "center_lng") val centerLng: Double,
  @Json(name = "radius_km") val radiusKm: Double = 7.0,
  @Json(name = "delivery_fee_pkr") val deliveryFeePkr: Int = 100,
  @Json(name = "free_delivery_threshold_pkr") val freeDeliveryThresholdPkr: Int = 1500,
  @Json(name = "min_order_pkr") val minOrderPkr: Int = 0,
)

data class SupabaseAddressDto(
  val id: String? = null,
  @Json(name = "customer_id") val customerId: String,
  val label: String,
  @Json(name = "full_address") val fullAddress: String,
  @Json(name = "area_id") val areaId: String? = null,
  @Json(name = "area_name") val areaName: String,
  val lat: Double,
  val lng: Double,
  @Json(name = "is_gps_confirmed") val isGpsConfirmed: Boolean = true,
  @Json(name = "is_default") val isDefault: Boolean = false,
)

data class SupabaseOrderItemDto(
  val id: String? = null,
  @Json(name = "order_id") val orderId: String,
  @Json(name = "product_id") val productId: String,
  @Json(name = "product_name_snapshot") val productNameSnapshot: String,
  @Json(name = "image_key_snapshot") val imageKeySnapshot: String = "PIZZA_TIKKA",
  val size: String = "STANDARD",
  @Json(name = "size_label_snapshot") val sizeLabelSnapshot: String = "Standard",
  val quantity: Int = 1,
  @Json(name = "unit_retail_price_pkr") val unitRetailPricePkr: Int = 0,
  @Json(name = "line_retail_total_pkr") val lineRetailTotalPkr: Int = 0,
  @Json(name = "is_offer_bundle") val isOfferBundle: Boolean = false,
  @Json(name = "pricing_mode") val pricingMode: String = "FIXED",
  @Json(name = "variant_id") val variantId: String? = null,
  @Json(name = "variant_label") val variantLabel: String? = null,
  @Json(name = "size_measurement") val sizeMeasurement: String? = null,
)

data class SupabaseOrderDto(
  val id: String,
  @Json(name = "order_code") val orderCode: String,
  @Json(name = "customer_phone") val customerPhone: String = "",
  @Json(name = "merchant_display_label") val merchantDisplayLabel: String = "BFC Partner Kitchen",
  @Json(name = "rider_name") val riderName: String? = null,
  @Json(name = "rider_id") val riderId: String? = null,
  @Json(name = "rider_code") val riderCode: String? = null,
  @Json(name = "delivery_address_snapshot") val deliveryAddressSnapshot: Map<String, Any?>? = null,
  @Json(name = "payment_method") val paymentMethod: String = "COD",
  @Json(name = "payment_status") val paymentStatus: String = "PENDING",
  @Json(name = "subtotal_pkr") val subtotalPkr: Int = 0,
  @Json(name = "delivery_fee_pkr") val deliveryFeePkr: Int = 0,
  @Json(name = "discount_pkr") val discountPkr: Int = 0,
  @Json(name = "total_pkr") val totalPkr: Int = 0,
  val status: String = "PLACED",
  @Json(name = "estimated_delivery_label") val estimatedDeliveryLabel: String = "25-35 min",
  @Json(name = "created_at") val createdAt: String = "",
  @Json(name = "order_items") val orderItems: List<SupabaseOrderItemDto> = emptyList(),
  @Json(name = "unpaid_risk_flag") val unpaidRiskFlag: Boolean = false,
  @Json(name = "unpaid_risk_label") val unpaidRiskLabel: String? = null,
  @Json(name = "provisional_merchant_warning") val provisionalMerchantWarning: String? = null,
  @Json(name = "unpaid_risk_cleared_at") val unpaidRiskClearedAt: String? = null,
)

data class SupabaseNotificationDto(
  val id: String,
  @Json(name = "recipient_uid") val recipientUid: String? = null,
  val role: String? = null,
  val type: String = "SYSTEM",
  val category: String = "SYSTEM",
  @Json(name = "merchant_id") val merchantId: String? = null,
  val priority: String = "NORMAL",
  val title: String,
  val body: String,
  @Json(name = "related_order_id") val relatedOrderId: String? = null,
  @Json(name = "related_offer_id") val relatedOfferId: String? = null,
  @Json(name = "action_payload") val actionPayload: Map<String, Any?>? = null,
  @Json(name = "is_read") val isRead: Boolean = false,
  @Json(name = "read_at") val readAt: String? = null,
  @Json(name = "created_at") val createdAt: String = "",
  @Json(name = "created_label") val createdLabel: String? = null,
)

// ---- RPC Request & Response DTOs ----

data class RpcCartItemPayload(
  val key: String,
  @Json(name = "product_id") val productId: String,
  val size: String,
  val quantity: Int,
  @Json(name = "is_offer_bundle") val isOfferBundle: Boolean = false,
  @Json(name = "offer_id") val offerId: String? = null,
  @Json(name = "is_merchant_deal") val isMerchantDeal: Boolean = false,
  @Json(name = "deal_id") val dealId: String? = null,
  @Json(name = "pricing_mode") val pricingMode: String = "FIXED",
  @Json(name = "variant_id") val variantId: String? = null,
  @Json(name = "variant_label") val variantLabel: String? = null,
  @Json(name = "size_measurement") val sizeMeasurement: String? = null,
)

data class RpcMergeCartRequest(
  @Json(name = "p_items") val items: List<RpcCartItemPayload>,
)

data class RpcValidateCheckoutRequest(
  @Json(name = "p_area_id") val areaId: String,
  @Json(name = "p_lat") val lat: Double,
  @Json(name = "p_lng") val lng: Double,
  @Json(name = "p_items") val items: List<RpcCartItemPayload>,
  @Json(name = "p_promo_code") val promoCode: String? = null,
  @Json(name = "p_reward_code") val rewardCode: String? = null,
)

data class RpcValidateCheckoutResponse(
  val eligible: Boolean = false,
  val reason: String? = null,
  @Json(name = "next_available_at") val nextAvailableAt: String? = null,
  val message: String? = null,
  @Json(name = "area_id") val areaId: String? = null,
  @Json(name = "area_name") val areaName: String? = null,
  @Json(name = "subtotal_pkr") val subtotalPkr: Int = 0,
  @Json(name = "delivery_fee_pkr") val deliveryFeePkr: Int = 0,
  @Json(name = "discount_pkr") val discountPkr: Int = 0,
  @Json(name = "total_pkr") val totalPkr: Int = 0,
  @Json(name = "estimated_delivery_label") val estimatedDeliveryLabel: String? = null,
  @Json(name = "min_order_pkr") val minOrderPkr: Int? = null,
  @Json(name = "delivery_distance_status") val deliveryDistanceStatus: String? = null,
  @Json(name = "delivery_route_distance_km") val deliveryRouteDistanceKm: Double? = null,
  @Json(name = "delivery_free_radius_km") val deliveryFreeRadiusKm: Double? = null,
  @Json(name = "delivery_chargeable_km") val deliveryChargeableKm: Double? = null,
  @Json(name = "delivery_rate_per_km_pkr") val deliveryRatePerKmPkr: Double? = null,
  @Json(name = "delivery_pricing_rule_id") val deliveryPricingRuleId: String? = null,
  @Json(name = "delivery_pricing_rule_version") val deliveryPricingRuleVersion: Int? = null,
  @Json(name = "delivery_pricing_message") val deliveryPricingMessage: String? = null,
)

data class RpcPlaceCodOrderRequest(
  @Json(name = "p_idempotency_key") val idempotencyKey: String,
  @Json(name = "p_area_id") val areaId: String,
  @Json(name = "p_lat") val lat: Double,
  @Json(name = "p_lng") val lng: Double,
  @Json(name = "p_full_address") val fullAddress: String,
  @Json(name = "p_contact_phone") val contactPhone: String,
  @Json(name = "p_instructions") val instructions: String,
  @Json(name = "p_items") val items: List<RpcCartItemPayload>,
  @Json(name = "p_promo_code") val promoCode: String? = null,
  @Json(name = "p_reward_code") val rewardCode: String? = null,
)

data class RpcPlaceCodOrderResponse(
  @Json(name = "order_id") val orderId: String,
  @Json(name = "order_code") val orderCode: String,
  val status: String,
  @Json(name = "payment_method") val paymentMethod: String? = null,
  @Json(name = "payment_status") val paymentStatus: String? = null,
  @Json(name = "subtotal_pkr") val subtotalPkr: Int,
  @Json(name = "delivery_fee_pkr") val deliveryFeePkr: Int,
  @Json(name = "discount_pkr") val discountPkr: Int,
  @Json(name = "total_pkr") val totalPkr: Int,
  @Json(name = "merchant_display_label") val merchantDisplayLabel: String,
  @Json(name = "estimated_delivery_label") val estimatedDeliveryLabel: String,
  val duplicate: Boolean = false,
  @Json(name = "unpaid_risk_flag") val unpaidRiskFlag: Boolean = false,
  @Json(name = "unpaid_risk_label") val unpaidRiskLabel: String? = null,
)

data class RpcSetDefaultAddressRequest(
  @Json(name = "p_address_id") val addressId: String,
)

// ---- Merchant DTOs ----

data class SupabaseMerchantDto(
  val id: String,
  val name: String,
  @Json(name = "public_display_label") val publicDisplayLabel: String,
  val address: String,
  @Json(name = "avg_prep_minutes") val avgPrepMinutes: Int = 25,
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "is_open_now") val isOpenNow: Boolean = false,
  @Json(name = "accepting_orders") val acceptingOrders: Boolean = true,
  @Json(name = "schedule_configured") val scheduleConfigured: Boolean = false,
  @Json(name = "paused_until") val pausedUntil: String? = null,
  @Json(name = "pause_reason") val pauseReason: String? = null,
)

data class SupabaseMerchantProductDto(
  @Json(name = "merchant_id") val merchantId: String,
  @Json(name = "product_id") val productId: String,
  @Json(name = "is_available") val isAvailable: Boolean = true,
  @Json(name = "is_out_of_stock_today") val isOutOfStockToday: Boolean = false,
  @Json(name = "approved_supply_standard_pkr") val approvedSupplyStandardPkr: Int? = null,
  @Json(name = "approved_supply_half_pkr") val approvedSupplyHalfPkr: Int? = null,
  @Json(name = "approved_supply_full_pkr") val approvedSupplyFullPkr: Int? = null,
  @Json(name = "pending_supply_standard_pkr") val pendingSupplyStandardPkr: Int? = null,
  @Json(name = "pending_supply_half_pkr") val pendingSupplyHalfPkr: Int? = null,
  @Json(name = "pending_supply_full_pkr") val pendingSupplyFullPkr: Int? = null,
  @Json(name = "approval_status") val approvalStatus: String = "APPROVED",
  @Json(name = "has_pending_price_change") val hasPendingPriceChange: Boolean = false,
)

data class SupabaseMerchantPayoutDto(
  @Json(name = "order_code") val orderCode: String,
  @Json(name = "total_supply_cost_pkr") val totalSupplyCostPkr: Int = 0,
  @Json(name = "merchant_promo_share_pkr") val merchantPromoSharePkr: Int = 0,
  @Json(name = "net_merchant_payout_pkr") val netMerchantPayoutPkr: Int = 0,
  @Json(name = "commission_status") val commissionStatus: String = "PROVISIONAL",
  @Json(name = "payment_status") val paymentStatus: String? = null,
  @Json(name = "created_at") val createdAt: String = "",
)

data class SupabaseOnboardingRequestDto(
  val id: String,
  @Json(name = "kitchen_name") val kitchenName: String,
  val city: String,
  @Json(name = "area_name") val areaName: String,
  val status: String = "PENDING",
  @Json(name = "created_at") val createdAt: String = "",
)

data class SupabaseOnboardingRequestCreateDto(
  @Json(name = "applicant_uid") val applicantUid: String,
  @Json(name = "kitchen_name") val kitchenName: String,
  val city: String,
  @Json(name = "area_name") val areaName: String,
  val address: String,
  @Json(name = "contact_phone") val contactPhone: String,
  val notes: String = "",
)

data class RpcMerchantOrderActionRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_action") val action: String,
)

data class RpcToggleMerchantOpenRequest(
  @Json(name = "p_is_open") val isOpen: Boolean,
)

data class RpcSubmitSupplyPriceRequest(
  @Json(name = "p_product_id") val productId: String,
  @Json(name = "p_standard_pkr") val standardPkr: Int? = null,
  @Json(name = "p_half_pkr") val halfPkr: Int? = null,
  @Json(name = "p_full_pkr") val fullPkr: Int? = null,
  @Json(name = "p_out_of_stock") val outOfStock: Boolean? = null,
)

// ---- Rider DTOs ----

data class SupabaseRiderDto(
  val id: String,
  @Json(name = "merchant_id") val merchantId: String,
  @Json(name = "rider_code") val riderCode: String,
  @Json(name = "full_name") val fullName: String,
  val phone: String = "",
  @Json(name = "vehicle_type") val vehicleType: String = "BIKE",
  @Json(name = "is_online") val isOnline: Boolean = false,
  @Json(name = "is_available") val isAvailable: Boolean = true,
  @Json(name = "active_order_id") val activeOrderId: String? = null,
)

data class SupabaseRiderOfferDto(
  val id: String,
  @Json(name = "order_id") val orderId: String,
  @Json(name = "order_code") val orderCode: String,
  @Json(name = "pickup_label") val pickupLabel: String,
  @Json(name = "dropoff_area") val dropoffArea: String,
  @Json(name = "dropoff_short_address") val dropoffShortAddress: String,
  @Json(name = "cod_amount_pkr") val codAmountPkr: Int = 0,
  @Json(name = "expires_at") val expiresAt: String = "",
  val status: String = "PENDING",
)

data class RpcRiderOfferActionRequest(
  @Json(name = "p_offer_id") val offerId: String,
)

data class RpcRiderOrderActionRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_action") val action: String,
  @Json(name = "p_cod_collected_pkr") val codCollectedPkr: Int? = null,
)

data class RpcToggleRiderOnlineRequest(
  @Json(name = "p_is_online") val isOnline: Boolean,
)

// ---- Prompt 09: Prepaid, Loyalty, Explicit COD Collection & Rider-Only Order Chat ----

data class RpcPlacePrepaidOrderRequest(
  @Json(name = "p_idempotency_key") val idempotencyKey: String,
  @Json(name = "p_area_id") val areaId: String,
  @Json(name = "p_lat") val lat: Double,
  @Json(name = "p_lng") val lng: Double,
  @Json(name = "p_full_address") val fullAddress: String,
  @Json(name = "p_contact_phone") val contactPhone: String,
  @Json(name = "p_instructions") val instructions: String,
  @Json(name = "p_items") val items: List<RpcCartItemPayload>,
  @Json(name = "p_promo_code") val promoCode: String? = null,
  @Json(name = "p_reward_code") val rewardCode: String? = null,
)

data class LoyaltyRewardDto(
  @Json(name = "reward_code") val rewardCode: String = "",
  @Json(name = "milestone_coins") val milestoneCoins: Int = 50,
  @Json(name = "discount_percent") val discountPercent: Int = 70,
  @Json(name = "max_deal_price_pkr") val maxDealPricePkr: Int = 1500,
  val status: String = "AVAILABLE",
  @Json(name = "issued_label") val issuedLabel: String? = null,
  @Json(name = "redeemed_label") val redeemedLabel: String? = null,
)

data class MonthlyQualificationDto(
  @Json(name = "month_key") val monthKey: String = "",
  @Json(name = "qualifying_orders_count") val qualifyingOrdersCount: Int = 0,
  @Json(name = "threshold_snapshot") val thresholdSnapshot: Int = 5,
  @Json(name = "is_qualified") val isQualified: Boolean = false,
  @Json(name = "coins_awarded") val coinsAwarded: Int = 0,
)

data class CustomerLoyaltySummaryDto(
  @Json(name = "current_month_key") val currentMonthKey: String = "",
  @Json(name = "previous_month_key") val previousMonthKey: String = "",
  @Json(name = "monthly_threshold") val monthlyThreshold: Int = 5,
  @Json(name = "current_month_qualifying_orders") val currentMonthQualifyingOrders: Int = 0,
  @Json(name = "is_cod_verified") val isCodVerified: Boolean = false,
  @Json(name = "cod_blocked") val codBlocked: Boolean = false,
  @Json(name = "is_premium_customer") val isPremiumCustomer: Boolean = false,
  @Json(name = "total_coins") val totalCoins: Int = 0,
  @Json(name = "reward_milestone_coins") val rewardMilestoneCoins: Int = 50,
  @Json(name = "coins_to_next_reward") val coinsToNextReward: Int = 50,
  val rewards: List<LoyaltyRewardDto> = emptyList(),
  @Json(name = "monthly_history") val monthlyHistory: List<MonthlyQualificationDto> = emptyList(),
)

data class RpcAdminCustomerUidRequest(
  @Json(name = "p_customer_uid") val customerUid: String,
)

data class CoinLedgerEntryDto(
  @Json(name = "delta_coins") val deltaCoins: Int = 0,
  val reason: String = "",
  @Json(name = "month_key") val monthKey: String = "",
  val notes: String = "",
  @Json(name = "created_label") val createdLabel: String = "",
)

data class AdminCustomerLoyaltyDetailDto(
  @Json(name = "customer_uid") val customerUid: String = "",
  @Json(name = "is_cod_verified") val isCodVerified: Boolean = false,
  @Json(name = "cod_blocked") val codBlocked: Boolean = false,
  @Json(name = "is_premium_customer") val isPremiumCustomer: Boolean = false,
  @Json(name = "total_coins") val totalCoins: Int = 0,
  @Json(name = "monthly_history") val monthlyHistory: List<MonthlyQualificationDto> = emptyList(),
  @Json(name = "coin_ledger") val coinLedger: List<CoinLedgerEntryDto> = emptyList(),
  val rewards: List<LoyaltyRewardDto> = emptyList(),
)

data class RpcRiderRecordCodRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_amount_collected_pkr") val amountCollectedPkr: Int,
  @Json(name = "p_outcome") val outcome: String,
  @Json(name = "p_notes") val notes: String = "",
)

data class RpcOrderChatOrderRequest(
  @Json(name = "p_order_id") val orderId: String,
)

data class RpcSendOrderChatMessageRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_body") val body: String,
)

data class OrderChatMessageDto(
  val id: String = "",
  @Json(name = "sender_role") val senderRole: String = "",
  val body: String = "",
  @Json(name = "is_mine") val isMine: Boolean = false,
  @Json(name = "sent_time") val sentTime: String = "",
)

data class OrderChatStateDto(
  @Json(name = "order_id") val orderId: String = "",
  @Json(name = "order_status") val orderStatus: String = "",
  @Json(name = "chat_open") val chatOpen: Boolean = false,
  @Json(name = "can_send") val canSend: Boolean = false,
  val messages: List<OrderChatMessageDto> = emptyList(),
)

data class RpcAdminVerifyPrepaidRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_transaction_reference") val transactionReference: String,
  @Json(name = "p_amount_paid_pkr") val amountPaidPkr: Int,
  @Json(name = "p_notes") val notes: String = "",
)

data class RpcAdminApproveOrderRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_notes") val notes: String = "Approved for merchant dispatch",
)
