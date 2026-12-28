package com.example.data.supabase

import com.example.domain.model.DealItemSummary
import com.example.domain.model.DeliveryPricingHistoryEntry
import com.example.domain.model.DeliveryPricingRule
import com.example.domain.model.DeliveryQuote
import com.example.domain.model.FinancialBreakdown
import com.example.domain.model.LocationPromotionDeal
import com.example.domain.model.MerchantDeal
import com.example.domain.model.PlatformPricingHistoryEntry
import com.example.domain.model.PlatformPricingSettings
import com.squareup.moshi.Json
import java.math.BigDecimal
import java.math.RoundingMode

private fun Double?.toMoneyOrNull(): BigDecimal? =
  this?.let { BigDecimal.valueOf(it).setScale(2, RoundingMode.HALF_UP) }

private fun Double?.toMoneyZero(): BigDecimal =
  this?.let { BigDecimal.valueOf(it).setScale(2, RoundingMode.HALF_UP) }
    ?: BigDecimal.ZERO.setScale(2, RoundingMode.HALF_UP)

// ---- Shared Deal Item DTOs ----

data class DealItemSummaryDto(
  @Json(name = "product_id") val productId: String = "",
  @Json(name = "product_name") val productName: String = "",
  val size: String = "STANDARD",
  val quantity: Int = 1,
)

fun DealItemSummaryDto.toDomain(): DealItemSummary = DealItemSummary(
  productId = productId,
  productName = productName,
  size = size,
  quantity = quantity,
)

data class MerchantDealItemInputDto(
  @Json(name = "product_id") val productId: String,
  val size: String = "STANDARD",
  val quantity: Int = 1,
)

// ---- Public Customer-Facing Promotion & Deal Detail DTOs ----
// STRICT PRIVACY: NEVER add merchant_deal_price_pkr, markup_percent, or markup_amount fields here!

data class RpcGetLocationPromotionsRequest(
  @Json(name = "p_area_id") val areaId: String,
  @Json(name = "p_category_id") val categoryId: String? = null,
  @Json(name = "p_merchant_id") val merchantId: String? = null,
  @Json(name = "p_limit") val limit: Int = 20,
)

data class PublicPromotionDealDto(
  @Json(name = "deal_id") val dealId: String = "",
  val title: String = "",
  val description: String = "",
  @Json(name = "cover_image_url") val coverImageUrl: String? = null,
  @Json(name = "image_key") val imageKey: String = "DEAL_COMBO",
  @Json(name = "category_id") val categoryId: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_display_label") val merchantDisplayLabel: String = "BFC Partner Kitchen",
  @Json(name = "customer_deal_price_pkr") val customerDealPricePkr: Double = 0.0,
  @Json(name = "reference_original_price_pkr") val referenceOriginalPricePkr: Double = 0.0,
  @Json(name = "savings_pkr") val savingsPkr: Double = 0.0,
  @Json(name = "is_featured") val isFeatured: Boolean = false,
  @Json(name = "promo_priority") val promoPriority: Int = 0,
  @Json(name = "valid_until_label") val validUntilLabel: String = "",
  @Json(name = "badge_label") val badgeLabel: String = "DEAL",
  @Json(name = "terms_and_conditions") val termsAndConditions: String = "",
  val items: List<DealItemSummaryDto> = emptyList(),
)

fun PublicPromotionDealDto.toDomain(): LocationPromotionDeal = LocationPromotionDeal(
  dealId = dealId,
  title = title,
  description = description,
  coverImageUrl = coverImageUrl?.takeIf { it.isNotBlank() },
  imageKey = imageKey.ifBlank { "DEAL_COMBO" },
  categoryId = categoryId,
  merchantId = merchantId,
  merchantDisplayLabel = merchantDisplayLabel.ifBlank { "BFC Partner Kitchen" },
  customerDealPricePkr = customerDealPricePkr.toMoneyZero(),
  referenceOriginalPricePkr = referenceOriginalPricePkr.toMoneyZero(),
  savingsPkr = savingsPkr.toMoneyZero(),
  isFeatured = isFeatured,
  promoPriority = promoPriority,
  validUntilLabel = validUntilLabel,
  badgeLabel = badgeLabel.ifBlank { "DEAL" },
  termsAndConditions = termsAndConditions,
  items = items.map { it.toDomain() },
)

data class RpcGetPublicDealDetailRequest(
  @Json(name = "p_deal_id") val dealId: String,
  @Json(name = "p_area_id") val areaId: String? = null,
)

data class PublicDealDetailDto(
  val found: Boolean = false,
  @Json(name = "deal_id") val dealId: String = "",
  val title: String = "",
  val description: String = "",
  @Json(name = "cover_image_url") val coverImageUrl: String? = null,
  @Json(name = "image_key") val imageKey: String = "DEAL_COMBO",
  @Json(name = "category_id") val categoryId: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_display_label") val merchantDisplayLabel: String = "BFC Partner Kitchen",
  @Json(name = "customer_deal_price_pkr") val customerDealPricePkr: Double = 0.0,
  @Json(name = "reference_original_price_pkr") val referenceOriginalPricePkr: Double = 0.0,
  @Json(name = "savings_pkr") val savingsPkr: Double = 0.0,
  @Json(name = "is_featured") val isFeatured: Boolean = false,
  @Json(name = "promo_priority") val promoPriority: Int = 0,
  @Json(name = "valid_until_label") val validUntilLabel: String = "",
  @Json(name = "terms_and_conditions") val termsAndConditions: String = "",
  @Json(name = "is_merchant_open") val isMerchantOpen: Boolean = false,
  @Json(name = "serves_selected_area") val servesSelectedArea: Boolean = false,
  val items: List<DealItemSummaryDto> = emptyList(),
)

fun PublicDealDetailDto.toDomain(): LocationPromotionDeal? {
  if (!found || dealId.isBlank()) return null
  return LocationPromotionDeal(
    dealId = dealId,
    title = title,
    description = description,
    coverImageUrl = coverImageUrl?.takeIf { it.isNotBlank() },
    imageKey = imageKey.ifBlank { "DEAL_COMBO" },
    categoryId = categoryId,
    merchantId = merchantId,
    merchantDisplayLabel = merchantDisplayLabel.ifBlank { "BFC Partner Kitchen" },
    customerDealPricePkr = customerDealPricePkr.toMoneyZero(),
    referenceOriginalPricePkr = referenceOriginalPricePkr.toMoneyZero(),
    savingsPkr = savingsPkr.toMoneyZero(),
    isFeatured = isFeatured,
    promoPriority = promoPriority,
    validUntilLabel = validUntilLabel,
    badgeLabel = if (isFeatured) "FEATURED" else "DEAL",
    termsAndConditions = termsAndConditions,
    items = items.map { it.toDomain() },
    isMerchantOpen = isMerchantOpen,
    servesSelectedArea = servesSelectedArea,
  )
}

// ---- Merchant Pricing & Deals DTOs ----

data class RpcSubmitBasePriceDecimalRequest(
  @Json(name = "p_product_id") val productId: String,
  @Json(name = "p_standard_pkr") val standardPkr: Double? = null,
  @Json(name = "p_half_pkr") val halfPkr: Double? = null,
  @Json(name = "p_full_pkr") val fullPkr: Double? = null,
  @Json(name = "p_out_of_stock") val outOfStock: Boolean? = null,
)

data class MerchantDealRowDto(
  val id: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "public_display_label") val publicDisplayLabel: String = "",
  val title: String = "",
  val description: String = "",
  @Json(name = "cover_image_url") val coverImageUrl: String? = null,
  @Json(name = "image_key") val imageKey: String = "DEAL_COMBO",
  @Json(name = "category_id") val categoryId: String = "",
  @Json(name = "terms_and_conditions") val termsAndConditions: String = "",
  @Json(name = "merchant_deal_price_pkr") val merchantDealPricePkr: Double = 0.0,
  @Json(name = "markup_percent") val markupPercent: Double? = null,
  @Json(name = "markup_amount_pkr") val markupAmountPkr: Double? = null,
  @Json(name = "customer_deal_price_pkr") val customerDealPricePkr: Double? = null,
  @Json(name = "current_platform_markup_percent") val currentPlatformMarkupPercent: Double? = null,
  @Json(name = "preview_markup_amount_pkr") val previewMarkupAmountPkr: Double? = null,
  @Json(name = "preview_customer_price_pkr") val previewCustomerPricePkr: Double? = null,
  @Json(name = "reference_items_total_pkr") val referenceItemsTotalPkr: Double? = null,
  @Json(name = "starts_at") val startsAt: String = "",
  @Json(name = "ends_at") val endsAt: String = "",
  @Json(name = "daily_start_time") val dailyStartTime: String? = null,
  @Json(name = "daily_end_time") val dailyEndTime: String? = null,
  @Json(name = "stock_limit") val stockLimit: Int? = null,
  @Json(name = "stock_redeemed") val stockRedeemed: Int = 0,
  @Json(name = "is_paused") val isPaused: Boolean = false,
  @Json(name = "is_suspended") val isSuspended: Boolean = false,
  @Json(name = "is_featured") val isFeatured: Boolean = false,
  @Json(name = "promo_priority") val promoPriority: Int = 0,
  @Json(name = "approval_status") val approvalStatus: String = "PENDING",
  @Json(name = "has_pending_revision") val hasPendingRevision: Boolean = false,
  @Json(name = "rejection_reason") val rejectionReason: String? = null,
  @Json(name = "deal_version") val dealVersion: Int = 1,
  @Json(name = "updated_label") val updatedLabel: String = "",
  val items: List<DealItemSummaryDto> = emptyList(),
)

fun MerchantDealRowDto.toDomain(): MerchantDeal = MerchantDeal(
  id = id,
  merchantId = merchantId,
  merchantName = merchantName,
  publicDisplayLabel = publicDisplayLabel,
  title = title,
  description = description,
  coverImageUrl = coverImageUrl?.takeIf { it.isNotBlank() },
  imageKey = imageKey.ifBlank { "DEAL_COMBO" },
  categoryId = categoryId,
  termsAndConditions = termsAndConditions,
  merchantDealPricePkr = merchantDealPricePkr.toMoneyZero(),
  markupPercent = markupPercent.toMoneyOrNull(),
  markupAmountPkr = markupAmountPkr.toMoneyOrNull(),
  customerDealPricePkr = customerDealPricePkr.toMoneyOrNull(),
  currentPlatformMarkupPercent = currentPlatformMarkupPercent.toMoneyOrNull(),
  previewMarkupAmountPkr = previewMarkupAmountPkr.toMoneyOrNull(),
  previewCustomerPricePkr = previewCustomerPricePkr.toMoneyOrNull(),
  referenceItemsTotalPkr = referenceItemsTotalPkr.toMoneyOrNull(),
  startsAtIso = startsAt,
  endsAtIso = endsAt,
  dailyStartTime = dailyStartTime?.takeIf { it.isNotBlank() },
  dailyEndTime = dailyEndTime?.takeIf { it.isNotBlank() },
  stockLimit = stockLimit,
  stockRedeemed = stockRedeemed,
  isPaused = isPaused,
  isSuspended = isSuspended,
  isFeatured = isFeatured,
  promoPriority = promoPriority,
  approvalStatus = approvalStatus,
  hasPendingRevision = hasPendingRevision,
  rejectionReason = rejectionReason?.takeIf { it.isNotBlank() },
  dealVersion = dealVersion,
  updatedLabel = updatedLabel,
  items = items.map { it.toDomain() },
)

data class RpcMerchantUpsertDealRequest(
  @Json(name = "p_deal_id") val dealId: String = "",
  @Json(name = "p_title") val title: String,
  @Json(name = "p_description") val description: String,
  @Json(name = "p_cover_image_url") val coverImageUrl: String? = null,
  @Json(name = "p_image_key") val imageKey: String = "DEAL_COMBO",
  @Json(name = "p_category_id") val categoryId: String,
  @Json(name = "p_merchant_deal_price_pkr") val merchantDealPricePkr: Double,
  @Json(name = "p_starts_at") val startsAtIso: String,
  @Json(name = "p_ends_at") val endsAtIso: String,
  @Json(name = "p_daily_start_time") val dailyStartTime: String? = null,
  @Json(name = "p_daily_end_time") val dailyEndTime: String? = null,
  @Json(name = "p_stock_limit") val stockLimit: Int? = null,
  @Json(name = "p_terms") val terms: String = "",
  @Json(name = "p_items") val items: List<MerchantDealItemInputDto>,
)

data class RpcMerchantToggleDealPauseRequest(
  @Json(name = "p_deal_id") val dealId: String,
  @Json(name = "p_paused") val paused: Boolean,
)

// ---- Super Admin Platform Pricing, Deals & Delivery Pricing DTOs ----

data class PlatformPricingHistoryDto(
  val id: String = "",
  @Json(name = "old_markup_percent") val oldMarkupPercent: Double? = null,
  @Json(name = "new_markup_percent") val newMarkupPercent: Double = 0.0,
  @Json(name = "old_version") val oldVersion: Int? = null,
  @Json(name = "new_version") val newVersion: Int = 1,
  @Json(name = "changed_by_email") val changedByEmail: String = "",
  val reason: String = "",
  @Json(name = "effective_from") val effectiveFrom: String = "",
  @Json(name = "created_label") val createdLabel: String = "",
)

data class AdminPlatformPricingSettingsDto(
  @Json(name = "markup_percent") val markupPercent: Double = 0.0,
  val version: Int = 1,
  @Json(name = "effective_from") val effectiveFrom: String = "",
  @Json(name = "updated_by_email") val updatedByEmail: String = "",
  val reason: String = "",
  @Json(name = "route_distance_provider") val routeDistanceProvider: String = "UNCONFIGURED",
  @Json(name = "route_distance_configured") val routeDistanceConfigured: Boolean = false,
  val history: List<PlatformPricingHistoryDto> = emptyList(),
)

fun AdminPlatformPricingSettingsDto.toDomain(): PlatformPricingSettings = PlatformPricingSettings(
  markupPercent = markupPercent.toMoneyZero(),
  version = version,
  effectiveFromIso = effectiveFrom,
  updatedByEmail = updatedByEmail,
  reason = reason,
  routeDistanceProvider = routeDistanceProvider,
  routeDistanceConfigured = routeDistanceConfigured,
  history = history.map {
    PlatformPricingHistoryEntry(
      id = it.id,
      oldMarkupPercent = it.oldMarkupPercent.toMoneyOrNull(),
      newMarkupPercent = it.newMarkupPercent.toMoneyZero(),
      oldVersion = it.oldVersion,
      newVersion = it.newVersion,
      changedByEmail = it.changedByEmail,
      reason = it.reason,
      effectiveFromIso = it.effectiveFrom,
      createdLabel = it.createdLabel,
    )
  },
)

data class RpcAdminUpdatePlatformMarkupRequest(
  @Json(name = "p_markup_percent") val markupPercent: Double,
  @Json(name = "p_reason") val reason: String,
  @Json(name = "p_effective_from") val effectiveFromIso: String? = null,
)

data class RpcAdminListDealsRequest(
  @Json(name = "p_status") val status: String = "PENDING",
  @Json(name = "p_limit") val limit: Int = 60,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcAdminReviewDealRequest(
  @Json(name = "p_deal_id") val dealId: String,
  @Json(name = "p_approve") val approve: Boolean,
  @Json(name = "p_reason") val reason: String = "",
)

data class RpcAdminSetDealPromotionRequest(
  @Json(name = "p_deal_id") val dealId: String,
  @Json(name = "p_is_featured") val isFeatured: Boolean? = null,
  @Json(name = "p_promo_priority") val promoPriority: Int? = null,
  @Json(name = "p_is_suspended") val isSuspended: Boolean? = null,
  @Json(name = "p_reason") val reason: String = "",
)

data class RpcQuoteDeliveryFeeRequest(
  @Json(name = "p_area_id") val areaId: String,
  @Json(name = "p_route_distance_km") val routeDistanceKm: Double? = null,
  @Json(name = "p_promo_code") val promoCode: String? = null,
)

data class DeliveryQuoteDto(
  @Json(name = "fee_status") val feeStatus: String = "ROUTE_DISTANCE_REQUIRED",
  @Json(name = "rule_id") val ruleId: String? = null,
  @Json(name = "rule_version") val ruleVersion: Int? = null,
  @Json(name = "scope_type") val scopeType: String? = null,
  @Json(name = "route_distance_km") val routeDistanceKm: Double? = null,
  @Json(name = "free_radius_km") val freeRadiusKm: Double? = null,
  @Json(name = "chargeable_km") val chargeableKm: Double? = null,
  @Json(name = "rate_per_extra_km_pkr") val ratePerExtraKmPkr: Double? = null,
  @Json(name = "delivery_fee_pkr") val deliveryFeePkr: Double? = null,
  @Json(name = "route_provider_configured") val routeProviderConfigured: Boolean = false,
  @Json(name = "route_provider") val routeProvider: String = "UNCONFIGURED",
  val message: String = "",
)

fun DeliveryQuoteDto.toDomain(): DeliveryQuote = DeliveryQuote(
  feeStatus = feeStatus,
  ruleId = ruleId,
  ruleVersion = ruleVersion,
  scopeType = scopeType,
  routeDistanceKm = routeDistanceKm.toMoneyOrNull(),
  freeRadiusKm = freeRadiusKm.toMoneyOrNull(),
  chargeableKm = chargeableKm.toMoneyOrNull(),
  ratePerExtraKmPkr = ratePerExtraKmPkr.toMoneyOrNull(),
  deliveryFeePkr = deliveryFeePkr.toMoneyOrNull(),
  routeProviderConfigured = routeProviderConfigured,
  routeProvider = routeProvider,
  message = message,
)

data class DeliveryPricingRuleDto(
  val id: String = "",
  @Json(name = "scope_type") val scopeType: String = "GLOBAL_DEFAULT",
  val title: String = "",
  @Json(name = "area_id") val areaId: String? = null,
  @Json(name = "merchant_id") val merchantId: String? = null,
  @Json(name = "promo_code") val promoCode: String? = null,
  @Json(name = "free_radius_km") val freeRadiusKm: Double = 2.0,
  @Json(name = "rate_per_extra_km_pkr") val ratePerExtraKmPkr: Double = 15.0,
  @Json(name = "min_delivery_fee_pkr") val minDeliveryFeePkr: Double? = null,
  @Json(name = "max_delivery_fee_pkr") val maxDeliveryFeePkr: Double? = null,
  @Json(name = "is_free_delivery_override") val isFreeDeliveryOverride: Boolean = false,
  @Json(name = "rule_version") val ruleVersion: Int = 1,
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "effective_from") val effectiveFrom: String = "",
  @Json(name = "effective_to") val effectiveTo: String? = null,
  @Json(name = "updated_label") val updatedLabel: String = "",
)

fun DeliveryPricingRuleDto.toDomain(): DeliveryPricingRule = DeliveryPricingRule(
  id = id,
  scopeType = scopeType,
  title = title,
  areaId = areaId?.takeIf { it.isNotBlank() },
  merchantId = merchantId?.takeIf { it.isNotBlank() },
  promoCode = promoCode?.takeIf { it.isNotBlank() },
  freeRadiusKm = freeRadiusKm.toMoneyZero(),
  ratePerExtraKmPkr = ratePerExtraKmPkr.toMoneyZero(),
  minFeePkr = minDeliveryFeePkr.toMoneyOrNull(),
  maxFeePkr = maxDeliveryFeePkr.toMoneyOrNull(),
  isFreeOverride = isFreeDeliveryOverride,
  ruleVersion = ruleVersion,
  isActive = isActive,
  effectiveFromIso = effectiveFrom,
  effectiveToIso = effectiveTo,
  updatedLabel = updatedLabel,
)

data class RpcAdminUpsertDeliveryPricingRuleRequest(
  @Json(name = "p_id") val id: String,
  @Json(name = "p_scope_type") val scopeType: String,
  @Json(name = "p_title") val title: String,
  @Json(name = "p_area_id") val areaId: String? = null,
  @Json(name = "p_merchant_id") val merchantId: String? = null,
  @Json(name = "p_promo_code") val promoCode: String? = null,
  @Json(name = "p_free_radius_km") val freeRadiusKm: Double,
  @Json(name = "p_rate_per_extra_km_pkr") val ratePerExtraKmPkr: Double,
  @Json(name = "p_min_fee_pkr") val minFeePkr: Double? = null,
  @Json(name = "p_max_fee_pkr") val maxFeePkr: Double? = null,
  @Json(name = "p_is_free_override") val isFreeOverride: Boolean = false,
  @Json(name = "p_is_active") val isActive: Boolean = true,
  @Json(name = "p_effective_from") val effectiveFromIso: String? = null,
  @Json(name = "p_effective_to") val effectiveToIso: String? = null,
  @Json(name = "p_reason") val reason: String,
)

data class DeliveryPricingHistoryDto(
  val id: String = "",
  @Json(name = "rule_id") val ruleId: String = "",
  @Json(name = "scope_type") val scopeType: String = "",
  @Json(name = "rule_version") val ruleVersion: Int = 1,
  @Json(name = "changed_by_email") val changedByEmail: String = "",
  val reason: String = "",
  @Json(name = "created_label") val createdLabel: String = "",
)

fun DeliveryPricingHistoryDto.toDomain(): DeliveryPricingHistoryEntry = DeliveryPricingHistoryEntry(
  id = id,
  ruleId = ruleId,
  scopeType = scopeType,
  ruleVersion = ruleVersion,
  changedByEmail = changedByEmail,
  reason = reason,
  createdLabel = createdLabel,
)

data class FinancialBreakdownDto(
  @Json(name = "merchant_base_product_revenue_pkr") val merchantBaseProductRevenuePkr: Double = 0.0,
  @Json(name = "merchant_base_deal_revenue_pkr") val merchantBaseDealRevenuePkr: Double = 0.0,
  @Json(name = "bfc_markup_revenue_pkr") val bfcMarkupRevenuePkr: Double = 0.0,
  @Json(name = "delivery_fees_collected_pkr") val deliveryFeesCollectedPkr: Double = 0.0,
  @Json(name = "delivery_costs_pkr") val deliveryCostsPkr: Double = 0.0,
  @Json(name = "merchant_payable_pkr") val merchantPayablePkr: Double = 0.0,
  @Json(name = "cod_collected_pkr") val codCollectedPkr: Double = 0.0,
  @Json(name = "refunds_pkr") val refundsPkr: Double = 0.0,
  @Json(name = "discounts_pkr") val discountsPkr: Double = 0.0,
  @Json(name = "bfc_promo_funding_pkr") val bfcPromoFundingPkr: Double = 0.0,
  @Json(name = "merchant_promo_funding_pkr") val merchantPromoFundingPkr: Double = 0.0,
  @Json(name = "net_bfc_contribution_pkr") val netBfcContributionPkr: Double = 0.0,
  @Json(name = "active_platform_markup_percent") val activePlatformMarkupPercent: Double = 0.0,
)

fun FinancialBreakdownDto.toDomain(): FinancialBreakdown = FinancialBreakdown(
  merchantBaseProductRevenuePkr = merchantBaseProductRevenuePkr.toMoneyZero(),
  merchantBaseDealRevenuePkr = merchantBaseDealRevenuePkr.toMoneyZero(),
  bfcMarkupRevenuePkr = bfcMarkupRevenuePkr.toMoneyZero(),
  deliveryFeesCollectedPkr = deliveryFeesCollectedPkr.toMoneyZero(),
  deliveryCostsPkr = deliveryCostsPkr.toMoneyZero(),
  merchantPayablePkr = merchantPayablePkr.toMoneyZero(),
  codCollectedPkr = codCollectedPkr.toMoneyZero(),
  refundsPkr = refundsPkr.toMoneyZero(),
  discountsPkr = discountsPkr.toMoneyZero(),
  bfcPromoFundingPkr = bfcPromoFundingPkr.toMoneyZero(),
  merchantPromoFundingPkr = merchantPromoFundingPkr.toMoneyZero(),
  netBfcContributionPkr = netBfcContributionPkr.toMoneyZero(),
  activePlatformMarkupPercent = activePlatformMarkupPercent.toMoneyZero(),
)

// ---- Edge Function: calculate-route-distance DTOs ----

data class EdgeRouteDistanceRequest(
  @Json(name = "origin_lat") val originLat: Double,
  @Json(name = "origin_lng") val originLng: Double,
  @Json(name = "destination_lat") val destinationLat: Double,
  @Json(name = "destination_lng") val destinationLng: Double,
)

data class EdgeRouteDistanceResponse(
  val ok: Boolean = false,
  val status: String = "ROUTE_PROVIDER_NOT_CONFIGURED",
  val provider: String? = null,
  @Json(name = "route_distance_km") val routeDistanceKm: Double? = null,
  @Json(name = "duration_minutes") val durationMinutes: Double? = null,
  val message: String? = null,
)

// ---- Phase 15 Extension DTOs: Platform Payment Accounts & Merchant-Specific Platform Charges ----

data class PublicPaymentAccountDto(
  val provider: String = "",
  @Json(name = "display_name") val displayName: String = "",
  @Json(name = "account_title") val accountTitle: String = "",
  @Json(name = "account_number") val accountNumber: String = "",
  val iban: String = "",
  @Json(name = "provider_type") val providerType: String = "WALLET",
  @Json(name = "qr_image_url") val qrImageUrl: String? = null,
  val instructions: String = "",
)

fun PublicPaymentAccountDto.toDomain(): com.example.domain.model.PublicPaymentAccount =
  com.example.domain.model.PublicPaymentAccount(
    provider = provider,
    displayName = displayName,
    accountTitle = accountTitle,
    accountNumber = accountNumber,
    qrImageUrl = qrImageUrl?.takeIf { it.isNotBlank() },
    instructions = instructions,
    iban = iban,
    providerType = providerType.ifBlank { "WALLET" },
  )

data class AdminPaymentAccountDto(
  val id: String = "",
  @Json(name = "display_name") val displayName: String = "",
  @Json(name = "account_title") val accountTitle: String = "",
  @Json(name = "account_number") val accountNumber: String = "",
  val iban: String = "",
  @Json(name = "provider_type") val providerType: String = "WALLET",
  @Json(name = "qr_image_url") val qrImageUrl: String? = null,
  val instructions: String = "",
  @Json(name = "is_enabled") val isEnabled: Boolean = false,
  @Json(name = "account_version") val accountVersion: Int = 1,
  @Json(name = "updated_by_email") val updatedByEmail: String = "",
  @Json(name = "updated_label") val updatedLabel: String = "",
)

fun AdminPaymentAccountDto.toDomain(): com.example.domain.model.AdminPaymentAccount =
  com.example.domain.model.AdminPaymentAccount(
    id = id,
    displayName = displayName,
    accountTitle = accountTitle,
    accountNumber = accountNumber,
    qrImageUrl = qrImageUrl?.takeIf { it.isNotBlank() },
    instructions = instructions,
    isEnabled = isEnabled,
    accountVersion = accountVersion,
    updatedByEmail = updatedByEmail,
    updatedLabel = updatedLabel,
    iban = iban,
    providerType = providerType.ifBlank { "WALLET" },
  )

data class PaymentAccountHistoryDto(
  val id: String = "",
  @Json(name = "account_id") val accountId: String = "",
  @Json(name = "account_version") val accountVersion: Int = 1,
  @Json(name = "changed_by_email") val changedByEmail: String = "",
  val reason: String = "",
  @Json(name = "created_label") val createdLabel: String = "",
)

fun PaymentAccountHistoryDto.toDomain(): com.example.domain.model.PaymentAccountHistoryEntry =
  com.example.domain.model.PaymentAccountHistoryEntry(
    id = id,
    accountId = accountId,
    accountVersion = accountVersion,
    changedByEmail = changedByEmail,
    reason = reason,
    createdLabel = createdLabel,
  )

data class RpcAdminUpsertPaymentAccountRequest(
  @Json(name = "p_id") val id: String,
  @Json(name = "p_account_title") val accountTitle: String,
  @Json(name = "p_account_number") val accountNumber: String,
  @Json(name = "p_qr_image_url") val qrImageUrl: String? = null,
  @Json(name = "p_instructions") val instructions: String = "",
  @Json(name = "p_is_enabled") val isEnabled: Boolean = false,
  @Json(name = "p_reason") val reason: String,
  @Json(name = "p_iban") val iban: String = "",
)

data class RpcSubmitCustomerPaymentProofRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_provider") val provider: String,
  @Json(name = "p_transaction_reference") val transactionReference: String,
  @Json(name = "p_evidence_path") val evidencePath: String? = null,
)

data class PrepaidPaymentSubmissionDto(
  @Json(name = "payment_id") val paymentId: String = "",
  @Json(name = "order_id") val orderId: String = "",
  @Json(name = "order_code") val orderCode: String = "",
  @Json(name = "customer_id") val customerId: String = "",
  @Json(name = "customer_name") val customerName: String = "Customer",
  @Json(name = "customer_phone") val customerPhone: String = "",
  val provider: String? = null,
  @Json(name = "receiving_account_snapshot") val receivingAccountSnapshot: Map<String, Any?>? = null,
  @Json(name = "amount_expected_pkr") val amountExpectedPkr: Int = 0,
  @Json(name = "amount_collected_pkr") val amountCollectedPkr: Int = 0,
  @Json(name = "transaction_reference") val transactionReference: String = "",
  @Json(name = "payment_evidence_path") val paymentEvidencePath: String? = null,
  val status: String = "PENDING_VERIFICATION",
  @Json(name = "rejection_reason") val rejectionReason: String? = null,
  @Json(name = "submitted_label") val submittedLabel: String = "",
)

fun PrepaidPaymentSubmissionDto.toDomain(): com.example.domain.model.PrepaidPaymentSubmission =
  com.example.domain.model.PrepaidPaymentSubmission(
    paymentId = paymentId,
    orderId = orderId,
    orderCode = orderCode,
    customerId = customerId,
    customerName = customerName,
    customerPhone = customerPhone,
    provider = provider,
    accountTitleSnapshot = receivingAccountSnapshot?.get("account_title") as? String,
    accountNumberSnapshot = receivingAccountSnapshot?.get("account_number") as? String,
    amountExpectedPkr = amountExpectedPkr,
    amountCollectedPkr = amountCollectedPkr,
    transactionReference = transactionReference,
    paymentEvidencePath = paymentEvidencePath,
    status = status,
    rejectionReason = rejectionReason?.takeIf { it.isNotBlank() },
    submittedLabel = submittedLabel,
    ibanSnapshot = (receivingAccountSnapshot?.get("iban") as? String)?.takeIf { it.isNotBlank() },
    providerType = (receivingAccountSnapshot?.get("provider_type") as? String)?.takeIf { it.isNotBlank() } ?: "WALLET",
  )

data class RpcAdminListPrepaidSubmissionsRequest(
  @Json(name = "p_status") val status: String = "PENDING_VERIFICATION",
  @Json(name = "p_limit") val limit: Int = 50,
)

data class RpcAdminRejectPrepaidPaymentRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_reason") val reason: String,
)

data class MerchantPlatformChargeRowDto(
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "merchant_status") val merchantStatus: String = "ACTIVE",
  @Json(name = "effective_charge_percent") val effectiveChargePercent: Double = 15.0,
  val version: Int = 0,
  @Json(name = "effective_from_label") val effectiveFromLabel: String = "",
  @Json(name = "updated_by_email") val updatedByEmail: String = "",
  val reason: String = "",
  @Json(name = "products_count") val productsCount: Int = 0,
  @Json(name = "deals_count") val dealsCount: Int = 0,
  @Json(name = "pending_products_count") val pendingProductsCount: Int = 0,
  @Json(name = "pending_deals_count") val pendingDealsCount: Int = 0,
)

fun MerchantPlatformChargeRowDto.toDomain(): com.example.domain.model.MerchantPlatformChargeRow =
  com.example.domain.model.MerchantPlatformChargeRow(
    merchantId = merchantId,
    merchantName = merchantName,
    merchantStatus = merchantStatus,
    effectiveChargePercent = effectiveChargePercent.toMoneyZero(),
    version = version,
    effectiveFromLabel = effectiveFromLabel,
    updatedByEmail = updatedByEmail,
    reason = reason,
    productsCount = productsCount,
    dealsCount = dealsCount,
    pendingProductsCount = pendingProductsCount,
    pendingDealsCount = pendingDealsCount,
  )

data class RpcAdminUpsertMerchantChargeRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
  @Json(name = "p_charge_percent") val chargePercent: Double,
  @Json(name = "p_reason") val reason: String,
  @Json(name = "p_effective_from") val effectiveFromIso: String? = null,
)

data class RpcAdminMerchantChargeHistoryRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
  @Json(name = "p_limit") val limit: Int = 30,
)

data class MerchantPlatformChargeHistoryDto(
  val id: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "old_charge_percent") val oldChargePercent: Double? = null,
  @Json(name = "new_charge_percent") val newChargePercent: Double = 0.0,
  @Json(name = "old_version") val oldVersion: Int? = null,
  @Json(name = "new_version") val newVersion: Int = 1,
  @Json(name = "changed_by_email") val changedByEmail: String = "",
  val reason: String = "",
  @Json(name = "effective_from_label") val effectiveFromLabel: String = "",
  @Json(name = "created_label") val createdLabel: String = "",
)

fun MerchantPlatformChargeHistoryDto.toDomain(): com.example.domain.model.MerchantPlatformChargeHistoryEntry =
  com.example.domain.model.MerchantPlatformChargeHistoryEntry(
    id = id,
    merchantId = merchantId,
    oldChargePercent = oldChargePercent.toMoneyOrNull(),
    newChargePercent = newChargePercent.toMoneyZero(),
    oldVersion = oldVersion,
    newVersion = newVersion,
    changedByEmail = changedByEmail,
    reason = reason,
    effectiveFromLabel = effectiveFromLabel,
    createdLabel = createdLabel,
  )

// ---- Phase 17 DTOs: Public Catalog Pricing, Merchant Pricing Modes/Variants & Support Contact ----

data class RpcGetPublicCatalogPricingRequest(
  @Json(name = "p_area_id") val areaId: String? = null,
)

data class PublicCatalogVariantDto(
  @Json(name = "variant_id") val variantId: String = "",
  @Json(name = "display_name") val displayName: String = "",
  val description: String = "",
  @Json(name = "size_measurement") val sizeMeasurement: String = "",
  @Json(name = "sort_order") val sortOrder: Int = 0,
  @Json(name = "customer_price_pkr") val customerPricePkr: Double = 0.0,
)

fun PublicCatalogVariantDto.toDomain(): com.example.domain.model.ProductVariantOption =
  com.example.domain.model.ProductVariantOption(
    variantId = variantId,
    displayName = displayName,
    description = description,
    sizeMeasurement = sizeMeasurement,
    sortOrder = sortOrder,
    customerPricePkr = customerPricePkr.toMoneyZero(),
  )

data class PublicCatalogPricingDto(
  @Json(name = "product_id") val productId: String = "",
  @Json(name = "pricing_mode") val pricingMode: String = "FIXED",
  @Json(name = "half_label") val halfLabel: String = "Half",
  @Json(name = "full_label") val fullLabel: String = "Full",
  @Json(name = "is_half_active") val isHalfActive: Boolean = true,
  @Json(name = "is_full_active") val isFullActive: Boolean = true,
  @Json(name = "standard_price_pkr") val standardPricePkr: Int? = null,
  @Json(name = "half_price_pkr") val halfPricePkr: Int? = null,
  @Json(name = "full_price_pkr") val fullPricePkr: Int? = null,
  val variants: List<PublicCatalogVariantDto> = emptyList(),
  @Json(name = "merchant_cohort_key") val merchantCohortKey: String? = null,
  @Json(name = "has_approved_merchant_in_area") val hasApprovedMerchantInArea: Boolean = true,
  @Json(name = "primary_image_url") val primaryImageUrl: String? = null,
  @Json(name = "gallery_images") val galleryImages: List<ProductGalleryImageDto> = emptyList(),
)

data class MerchantVariantEntryDto(
  @Json(name = "variant_id") val variantId: String = "",
  @Json(name = "display_name") val displayName: String = "",
  @Json(name = "pending_display_name") val pendingDisplayName: String? = null,
  val description: String = "",
  @Json(name = "pending_description") val pendingDescription: String? = null,
  @Json(name = "size_measurement") val sizeMeasurement: String = "",
  @Json(name = "pending_size_measurement") val pendingSizeMeasurement: String? = null,
  @Json(name = "sort_order") val sortOrder: Int = 0,
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "merchant_base_price_pkr") val merchantBasePricePkr: Double? = null,
  @Json(name = "pending_base_price_pkr") val pendingBasePricePkr: Double? = null,
  @Json(name = "approval_status") val approvalStatus: String = "DRAFT",
  @Json(name = "has_pending_change") val hasPendingChange: Boolean = false,
  @Json(name = "rejection_reason") val rejectionReason: String? = null,
  @Json(name = "variant_version") val variantVersion: Int = 1,
)

fun MerchantVariantEntryDto.toDomain(): com.example.domain.model.MerchantVariantEntry =
  com.example.domain.model.MerchantVariantEntry(
    variantId = variantId.takeIf { it.isNotBlank() },
    displayName = displayName,
    pendingDisplayName = pendingDisplayName?.takeIf { it.isNotBlank() },
    description = description,
    pendingDescription = pendingDescription?.takeIf { it.isNotBlank() },
    sizeMeasurement = sizeMeasurement,
    pendingSizeMeasurement = pendingSizeMeasurement?.takeIf { it.isNotBlank() },
    sortOrder = sortOrder,
    isActive = isActive,
    merchantBasePricePkr = merchantBasePricePkr.toMoneyOrNull(),
    pendingBasePricePkr = pendingBasePricePkr.toMoneyOrNull(),
    approvalStatus = approvalStatus,
    hasPendingChange = hasPendingChange,
    rejectionReason = rejectionReason?.takeIf { it.isNotBlank() },
    variantVersion = variantVersion,
  )

data class MerchantPricingCatalogItemDto(
  @Json(name = "product_id") val productId: String = "",
  @Json(name = "product_name") val productName: String = "",
  @Json(name = "category_id") val categoryId: String = "",
  @Json(name = "pricing_mode") val pricingMode: String = "FIXED",
  @Json(name = "pending_pricing_mode") val pendingPricingMode: String? = null,
  @Json(name = "half_label") val halfLabel: String = "Half",
  @Json(name = "full_label") val fullLabel: String = "Full",
  @Json(name = "pending_half_label") val pendingHalfLabel: String? = null,
  @Json(name = "pending_full_label") val pendingFullLabel: String? = null,
  @Json(name = "is_half_active") val isHalfActive: Boolean = true,
  @Json(name = "is_full_active") val isFullActive: Boolean = true,
  @Json(name = "pending_is_half_active") val pendingIsHalfActive: Boolean? = null,
  @Json(name = "pending_is_full_active") val pendingIsFullActive: Boolean? = null,
  @Json(name = "approved_base_std_pkr") val approvedBaseStdPkr: Double? = null,
  @Json(name = "approved_base_half_pkr") val approvedBaseHalfPkr: Double? = null,
  @Json(name = "approved_base_full_pkr") val approvedBaseFullPkr: Double? = null,
  @Json(name = "pending_base_std_pkr") val pendingBaseStdPkr: Double? = null,
  @Json(name = "pending_base_half_pkr") val pendingBaseHalfPkr: Double? = null,
  @Json(name = "pending_base_full_pkr") val pendingBaseFullPkr: Double? = null,
  @Json(name = "approval_status") val approvalStatus: String = "DRAFT",
  @Json(name = "has_pending_price_change") val hasPendingPriceChange: Boolean = false,
  @Json(name = "is_out_of_stock_today") val isOutOfStockToday: Boolean = false,
  @Json(name = "rejection_reason") val rejectionReason: String? = null,
  val variants: List<MerchantVariantEntryDto> = emptyList(),
)

fun MerchantPricingCatalogItemDto.toDomain(): com.example.domain.model.MerchantProductPricingItem =
  com.example.domain.model.MerchantProductPricingItem(
    productId = productId,
    productName = productName,
    categoryId = categoryId,
    pricingMode = com.example.domain.model.PricingMode.fromWire(pricingMode),
    pendingPricingMode = pendingPricingMode?.let { com.example.domain.model.PricingMode.fromWire(it) },
    halfLabel = halfLabel.ifBlank { "Half" },
    fullLabel = fullLabel.ifBlank { "Full" },
    pendingHalfLabel = pendingHalfLabel?.takeIf { it.isNotBlank() },
    pendingFullLabel = pendingFullLabel?.takeIf { it.isNotBlank() },
    isHalfActive = isHalfActive,
    isFullActive = isFullActive,
    pendingIsHalfActive = pendingIsHalfActive,
    pendingIsFullActive = pendingIsFullActive,
    approvedBaseStdPkr = approvedBaseStdPkr.toMoneyOrNull(),
    approvedBaseHalfPkr = approvedBaseHalfPkr.toMoneyOrNull(),
    approvedBaseFullPkr = approvedBaseFullPkr.toMoneyOrNull(),
    pendingBaseStdPkr = pendingBaseStdPkr.toMoneyOrNull(),
    pendingBaseHalfPkr = pendingBaseHalfPkr.toMoneyOrNull(),
    pendingBaseFullPkr = pendingBaseFullPkr.toMoneyOrNull(),
    approvalStatus = approvalStatus,
    hasPendingPriceChange = hasPendingPriceChange,
    isOutOfStockToday = isOutOfStockToday,
    rejectionReason = rejectionReason?.takeIf { it.isNotBlank() },
    variants = variants.map { it.toDomain() },
  )

data class RpcMerchantVariantInputDto(
  @Json(name = "variant_id") val variantId: String? = null,
  @Json(name = "display_name") val displayName: String,
  val description: String = "",
  @Json(name = "size_measurement") val sizeMeasurement: String = "",
  @Json(name = "sort_order") val sortOrder: Int = 0,
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "merchant_base_price_pkr") val merchantBasePricePkr: Double,
)

data class RpcMerchantSubmitProductPricingRequest(
  @Json(name = "p_product_id") val productId: String,
  @Json(name = "p_pricing_mode") val pricingMode: String,
  @Json(name = "p_standard_pkr") val standardPkr: Double? = null,
  @Json(name = "p_half_pkr") val halfPkr: Double? = null,
  @Json(name = "p_full_pkr") val fullPkr: Double? = null,
  @Json(name = "p_half_label") val halfLabel: String = "Half",
  @Json(name = "p_full_label") val fullLabel: String = "Full",
  @Json(name = "p_is_half_active") val isHalfActive: Boolean = true,
  @Json(name = "p_is_full_active") val isFullActive: Boolean = true,
  @Json(name = "p_out_of_stock") val outOfStock: Boolean? = null,
  @Json(name = "p_variants") val variants: List<RpcMerchantVariantInputDto> = emptyList(),
  @Json(name = "p_submit_for_approval") val submitForApproval: Boolean = true,
)

data class RpcMerchantToggleVariantActiveRequest(
  @Json(name = "p_variant_id") val variantId: String,
  @Json(name = "p_is_active") val isActive: Boolean,
)

data class RpcMerchantReorderVariantsRequest(
  @Json(name = "p_product_id") val productId: String,
  @Json(name = "p_variant_ids") val variantIds: List<String>,
)

data class RpcVariantIdRequest(
  @Json(name = "p_variant_id") val variantId: String,
)

data class RpcAdminReviewProductPricingRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
  @Json(name = "p_product_id") val productId: String,
  @Json(name = "p_approve") val approve: Boolean,
  @Json(name = "p_reason") val reason: String = "",
  @Json(name = "p_variant_id") val variantId: String? = null,
)

data class PublicSupportContactDto(
  @Json(name = "whatsapp_number") val whatsappNumber: String = "",
  @Json(name = "display_label") val displayLabel: String = "BFC Payment Support",
  @Json(name = "is_enabled") val isEnabled: Boolean = false,
)

fun PublicSupportContactDto.toDomain(): com.example.domain.model.PublicSupportContact =
  com.example.domain.model.PublicSupportContact(
    whatsappNumber = whatsappNumber,
    displayLabel = displayLabel.ifBlank { "BFC Payment Support" },
    isEnabled = isEnabled,
  )

data class RpcAdminUpsertSupportContactRequest(
  @Json(name = "p_whatsapp_number") val whatsappNumber: String,
  @Json(name = "p_display_label") val displayLabel: String = "BFC Payment Support",
  @Json(name = "p_is_enabled") val isEnabled: Boolean = false,
  @Json(name = "p_reason") val reason: String,
)
