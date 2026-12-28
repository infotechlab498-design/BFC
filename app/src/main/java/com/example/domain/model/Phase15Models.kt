package com.example.domain.model

import androidx.compose.runtime.Immutable
import java.math.BigDecimal
import java.math.RoundingMode

/**
 * Pure BigDecimal pricing helpers for BFC Phase 15.
 * Never hardcodes any platform markup percentage — callers MUST supply the active DB-configured value.
 */
object PricingCalculator {
  private val HUNDRED = BigDecimal("100")

  fun roundMoney(value: BigDecimal): BigDecimal =
    value.setScale(2, RoundingMode.HALF_UP)

  fun parseDecimal(raw: String): BigDecimal? {
    val cleaned = raw.trim().replace(",", "")
    if (cleaned.isEmpty()) return null
    return cleaned.toBigDecimalOrNull()?.let { roundMoney(it) }
  }

  /**
   * markup_amount = ROUND(base_price * (markup_percent / 100), 2)
   */
  fun calculateMarkupAmount(
    basePricePkr: BigDecimal,
    markupPercent: BigDecimal,
  ): BigDecimal {
    require(basePricePkr >= BigDecimal.ZERO) { "Base price must be non-negative" }
    require(markupPercent >= BigDecimal.ZERO) { "Markup percent must be non-negative" }
    return roundMoney(basePricePkr.multiply(markupPercent).divide(HUNDRED, 6, RoundingMode.HALF_UP))
  }

  /**
   * customer_price = ROUND(base_price * (1 + markup_percent / 100), 2)
   */
  fun calculateCustomerPrice(
    basePricePkr: BigDecimal,
    markupPercent: BigDecimal,
  ): BigDecimal {
    require(basePricePkr >= BigDecimal.ZERO) { "Base price must be non-negative" }
    require(markupPercent >= BigDecimal.ZERO) { "Markup percent must be non-negative" }
    val multiplier = BigDecimal.ONE.add(markupPercent.divide(HUNDRED, 8, RoundingMode.HALF_UP))
    return roundMoney(basePricePkr.multiply(multiplier))
  }

  fun formatPkr(amount: BigDecimal?): String {
    if (amount == null) return "—"
    val rounded = roundMoney(amount)
    val neg = rounded < BigDecimal.ZERO
    val abs = rounded.abs()
    val plain = abs.toPlainString()
    val parts = plain.split(".")
    val intPart = parts[0]
    val fracPart = parts.getOrNull(1)?.padEnd(2, '0') ?: "00"
    val grouped = buildString {
      var count = 0
      for (i in intPart.length - 1 downTo 0) {
        if (count > 0 && count % 3 == 0) append(',')
        append(intPart[i])
        count++
      }
    }.reversed()
    val display = if (fracPart == "00") grouped else "$grouped.$fracPart"
    return if (neg) "-Rs. $display" else "Rs. $display"
  }

  fun formatPercent(percent: BigDecimal?): String {
    if (percent == null) return "—"
    val rounded = roundMoney(percent)
    return if (rounded.stripTrailingZeros().scale() <= 0) {
      "${rounded.toBigInteger()}%"
    } else {
      "${rounded.toPlainString()}%"
    }
  }
}

enum class DeliveryFeeStatus {
  CALCULATED,
  CALCULATED_PROMO_FREE,
  ROUTE_DISTANCE_REQUIRED,
  ROUTE_PROVIDER_UNCONFIGURED,
  NO_ACTIVE_RULE,
}

@Immutable
data class DeliveryFeeBreakdown(
  val status: DeliveryFeeStatus,
  val routeDistanceKm: BigDecimal?,
  val freeRadiusKm: BigDecimal,
  val chargeableKm: BigDecimal?,
  val ratePerExtraKmPkr: BigDecimal,
  val deliveryFeePkr: BigDecimal?,
  val ruleId: String = "",
  val ruleVersion: Int = 1,
  val scopeType: String = "GLOBAL_DEFAULT",
  val message: String = "",
)

/**
 * Pure BigDecimal delivery fee engine matching Migration 014 calculate_delivery_fee():
 * chargeable_km = CEIL(GREATEST(0, route_distance_km - free_radius_km))
 * delivery_fee  = chargeable_km * rate_per_extra_km_pkr
 *
 * When routeDistanceKm is null (e.g. route provider unconfigured), fee is NOT fabricated.
 */
object DeliveryFeeCalculator {
  fun calculateFee(
    routeDistanceKm: BigDecimal?,
    freeRadiusKm: BigDecimal,
    ratePerExtraKmPkr: BigDecimal,
    minFeePkr: BigDecimal? = null,
    maxFeePkr: BigDecimal? = null,
    isFreeOverride: Boolean = false,
    ruleId: String = "global-default-v1",
    ruleVersion: Int = 1,
    scopeType: String = "GLOBAL_DEFAULT",
  ): DeliveryFeeBreakdown {
    val freeRadius = PricingCalculator.roundMoney(freeRadiusKm.max(BigDecimal.ZERO))
    val rate = PricingCalculator.roundMoney(ratePerExtraKmPkr.max(BigDecimal.ZERO))

    if (isFreeOverride) {
      return DeliveryFeeBreakdown(
        status = DeliveryFeeStatus.CALCULATED_PROMO_FREE,
        routeDistanceKm = routeDistanceKm?.let { PricingCalculator.roundMoney(it) },
        freeRadiusKm = freeRadius,
        chargeableKm = BigDecimal.ZERO.setScale(2, RoundingMode.HALF_UP),
        ratePerExtraKmPkr = rate,
        deliveryFeePkr = BigDecimal.ZERO.setScale(2, RoundingMode.HALF_UP),
        ruleId = ruleId,
        ruleVersion = ruleVersion,
        scopeType = scopeType,
        message = "Promotional free delivery applied.",
      )
    }

    if (routeDistanceKm == null || routeDistanceKm < BigDecimal.ZERO) {
      return DeliveryFeeBreakdown(
        status = DeliveryFeeStatus.ROUTE_DISTANCE_REQUIRED,
        routeDistanceKm = null,
        freeRadiusKm = freeRadius,
        chargeableKm = null,
        ratePerExtraKmPkr = rate,
        deliveryFeePkr = null,
        ruleId = ruleId,
        ruleVersion = ruleVersion,
        scopeType = scopeType,
        message = "Verified road-route distance is required to compute distance-based delivery fee.",
      )
    }

    val roundedDist = PricingCalculator.roundMoney(routeDistanceKm)
    val excess = roundedDist.subtract(freeRadius)
    val chargeableKm = if (excess <= BigDecimal.ZERO) {
      BigDecimal.ZERO.setScale(2, RoundingMode.HALF_UP)
    } else {
      excess.setScale(0, RoundingMode.CEILING).setScale(2, RoundingMode.HALF_UP)
    }

    var fee = PricingCalculator.roundMoney(chargeableKm.multiply(rate))
    if (minFeePkr != null && fee > BigDecimal.ZERO && fee < minFeePkr) {
      fee = PricingCalculator.roundMoney(minFeePkr)
    }
    if (maxFeePkr != null && fee > maxFeePkr) {
      fee = PricingCalculator.roundMoney(maxFeePkr)
    }

    return DeliveryFeeBreakdown(
      status = DeliveryFeeStatus.CALCULATED,
      routeDistanceKm = roundedDist,
      freeRadiusKm = freeRadius,
      chargeableKm = chargeableKm,
      ratePerExtraKmPkr = rate,
      deliveryFeePkr = fee,
      ruleId = ruleId,
      ruleVersion = ruleVersion,
      scopeType = scopeType,
    )
  }
}

@Immutable
data class DealItemSummary(
  val productId: String,
  val productName: String,
  val size: String = "STANDARD",
  val quantity: Int = 1,
)

@Immutable
data class MerchantDealItemInput(
  val productId: String,
  val size: String = "STANDARD",
  val quantity: Int = 1,
)

/**
 * Customer-facing promotion deal.
 * STRICT PRIVACY: Contains NO merchant base price, markup percent, or markup amount.
 */
@Immutable
data class LocationPromotionDeal(
  val dealId: String,
  val title: String,
  val description: String,
  val coverImageUrl: String?,
  val imageKey: String,
  val categoryId: String,
  val merchantId: String,
  val merchantDisplayLabel: String,
  val customerDealPricePkr: BigDecimal,
  val referenceOriginalPricePkr: BigDecimal,
  val savingsPkr: BigDecimal,
  val isFeatured: Boolean,
  val promoPriority: Int,
  val validUntilLabel: String,
  val badgeLabel: String,
  val termsAndConditions: String,
  val items: List<DealItemSummary> = emptyList(),
  val isMerchantOpen: Boolean = true,
  val servesSelectedArea: Boolean = true,
)

@Immutable
data class MerchantDeal(
  val id: String,
  val merchantId: String,
  val merchantName: String = "",
  val publicDisplayLabel: String = "",
  val title: String,
  val description: String,
  val coverImageUrl: String?,
  val imageKey: String,
  val categoryId: String,
  val termsAndConditions: String,
  val merchantDealPricePkr: BigDecimal,
  val markupPercent: BigDecimal?,
  val markupAmountPkr: BigDecimal?,
  val customerDealPricePkr: BigDecimal?,
  val currentPlatformMarkupPercent: BigDecimal? = null,
  val previewMarkupAmountPkr: BigDecimal? = null,
  val previewCustomerPricePkr: BigDecimal? = null,
  val referenceItemsTotalPkr: BigDecimal?,
  val startsAtIso: String,
  val endsAtIso: String,
  val dailyStartTime: String?,
  val dailyEndTime: String?,
  val stockLimit: Int?,
  val stockRedeemed: Int,
  val isPaused: Boolean,
  val isSuspended: Boolean,
  val isFeatured: Boolean,
  val promoPriority: Int,
  val approvalStatus: String,
  val hasPendingRevision: Boolean,
  val rejectionReason: String?,
  val dealVersion: Int,
  val updatedLabel: String,
  val items: List<DealItemSummary> = emptyList(),
)

@Immutable
data class PlatformPricingHistoryEntry(
  val id: String,
  val oldMarkupPercent: BigDecimal?,
  val newMarkupPercent: BigDecimal,
  val oldVersion: Int?,
  val newVersion: Int,
  val changedByEmail: String,
  val reason: String,
  val effectiveFromIso: String,
  val createdLabel: String,
)

@Immutable
data class PlatformPricingSettings(
  val markupPercent: BigDecimal,
  val version: Int,
  val effectiveFromIso: String,
  val updatedByEmail: String,
  val reason: String,
  val routeDistanceProvider: String,
  val routeDistanceConfigured: Boolean,
  val history: List<PlatformPricingHistoryEntry> = emptyList(),
)

@Immutable
data class DeliveryPricingRule(
  val id: String,
  val scopeType: String,
  val title: String,
  val areaId: String?,
  val merchantId: String?,
  val promoCode: String?,
  val freeRadiusKm: BigDecimal,
  val ratePerExtraKmPkr: BigDecimal,
  val minFeePkr: BigDecimal?,
  val maxFeePkr: BigDecimal?,
  val isFreeOverride: Boolean,
  val ruleVersion: Int,
  val isActive: Boolean,
  val effectiveFromIso: String,
  val effectiveToIso: String?,
  val updatedLabel: String,
)

@Immutable
data class DeliveryPricingHistoryEntry(
  val id: String,
  val ruleId: String,
  val scopeType: String,
  val ruleVersion: Int,
  val changedByEmail: String,
  val reason: String,
  val createdLabel: String,
)

@Immutable
data class DeliveryQuote(
  val feeStatus: String,
  val ruleId: String?,
  val ruleVersion: Int?,
  val scopeType: String?,
  val routeDistanceKm: BigDecimal?,
  val freeRadiusKm: BigDecimal?,
  val chargeableKm: BigDecimal?,
  val ratePerExtraKmPkr: BigDecimal?,
  val deliveryFeePkr: BigDecimal?,
  val routeProviderConfigured: Boolean,
  val routeProvider: String,
  val message: String,
)

@Immutable
data class FinancialBreakdown(
  val merchantBaseProductRevenuePkr: BigDecimal,
  val merchantBaseDealRevenuePkr: BigDecimal,
  val bfcMarkupRevenuePkr: BigDecimal,
  val deliveryFeesCollectedPkr: BigDecimal,
  val deliveryCostsPkr: BigDecimal,
  val merchantPayablePkr: BigDecimal,
  val codCollectedPkr: BigDecimal,
  val refundsPkr: BigDecimal,
  val discountsPkr: BigDecimal,
  val bfcPromoFundingPkr: BigDecimal,
  val merchantPromoFundingPkr: BigDecimal,
  val netBfcContributionPkr: BigDecimal,
  val activePlatformMarkupPercent: BigDecimal,
)

// ---- Phase 15 Extension: Platform Payment Receiving Accounts & Merchant-Specific Charges ----

/**
 * Customer-facing BFC-owned receiving account (JazzCash, Easypaisa, NayaPay, UBL, Meezan Bank).
 * Never contains credentials, PINs, OTPs, passwords, or administrative history.
 */
@Immutable
data class PublicPaymentAccount(
  val provider: String,
  val displayName: String,
  val accountTitle: String,
  val accountNumber: String,
  val qrImageUrl: String?,
  val instructions: String,
  val iban: String = "",
  val providerType: String = "WALLET",
)

@Immutable
data class AdminPaymentAccount(
  val id: String,
  val displayName: String,
  val accountTitle: String,
  val accountNumber: String,
  val qrImageUrl: String?,
  val instructions: String,
  val isEnabled: Boolean,
  val accountVersion: Int,
  val updatedByEmail: String,
  val updatedLabel: String,
  val iban: String = "",
  val providerType: String = "WALLET",
)

@Immutable
data class PaymentAccountHistoryEntry(
  val id: String,
  val accountId: String,
  val accountVersion: Int,
  val changedByEmail: String,
  val reason: String,
  val createdLabel: String,
)

@Immutable
data class PrepaidPaymentSubmission(
  val paymentId: String,
  val orderId: String,
  val orderCode: String,
  val customerId: String,
  val customerName: String,
  val customerPhone: String,
  val provider: String?,
  val accountTitleSnapshot: String?,
  val accountNumberSnapshot: String?,
  val amountExpectedPkr: Int,
  val amountCollectedPkr: Int,
  val transactionReference: String,
  val paymentEvidencePath: String?,
  val status: String,
  val rejectionReason: String?,
  val submittedLabel: String,
  val ibanSnapshot: String? = null,
  val providerType: String = "WALLET",
)

@Immutable
data class MerchantPlatformChargeRow(
  val merchantId: String,
  val merchantName: String,
  val merchantStatus: String,
  val effectiveChargePercent: BigDecimal,
  val version: Int,
  val effectiveFromLabel: String,
  val updatedByEmail: String,
  val reason: String,
  val productsCount: Int,
  val dealsCount: Int,
  val pendingProductsCount: Int,
  val pendingDealsCount: Int,
)

@Immutable
data class MerchantPlatformChargeHistoryEntry(
  val id: String,
  val merchantId: String,
  val oldChargePercent: BigDecimal?,
  val newChargePercent: BigDecimal,
  val oldVersion: Int?,
  val newVersion: Int,
  val changedByEmail: String,
  val reason: String,
  val effectiveFromLabel: String,
  val createdLabel: String,
)

/**
 * Pure merchant-specific platform charge calculator.
 * Resolves the owning merchant's independent charge percentage.
 * Falls back to defaultForNewMerchant (15.00%) ONLY when a merchant has no explicit assignment.
 */
object MerchantChargeCalculator {
  val DEFAULT_NEW_MERCHANT_PERCENT: BigDecimal = BigDecimal("15.00")

  fun resolveEffectivePercent(
    merchantId: String,
    assignedRates: Map<String, BigDecimal>,
    defaultForNewMerchant: BigDecimal = DEFAULT_NEW_MERCHANT_PERCENT,
  ): BigDecimal = PricingCalculator.roundMoney(
    assignedRates[merchantId] ?: defaultForNewMerchant,
  )

  fun calculatePlatformCharge(
    merchantId: String,
    merchantBasePricePkr: BigDecimal,
    assignedRates: Map<String, BigDecimal>,
    defaultForNewMerchant: BigDecimal = DEFAULT_NEW_MERCHANT_PERCENT,
  ): BigDecimal {
    val pct = resolveEffectivePercent(merchantId, assignedRates, defaultForNewMerchant)
    return PricingCalculator.calculateMarkupAmount(merchantBasePricePkr, pct)
  }

  fun calculateCustomerPrice(
    merchantId: String,
    merchantBasePricePkr: BigDecimal,
    assignedRates: Map<String, BigDecimal>,
    defaultForNewMerchant: BigDecimal = DEFAULT_NEW_MERCHANT_PERCENT,
  ): BigDecimal {
    val pct = resolveEffectivePercent(merchantId, assignedRates, defaultForNewMerchant)
    return PricingCalculator.calculateCustomerPrice(merchantBasePricePkr, pct)
  }
}

// ---- Phase 17: Flexible Product Pricing Modes, Variants, Support Contact & External Providers ----

enum class PricingMode(val label: String, val shortHint: String) {
  FIXED("Fixed Price", "Single price"),
  HALF_FULL("Half / Full", "Two portions"),
  VARIANT("Custom Variants", "Multiple sizes / weights");

  companion object {
    fun fromWire(raw: String?): PricingMode =
      entries.firstOrNull { it.name.equals(raw?.trim(), ignoreCase = true) } ?: FIXED
  }
}

/**
 * Customer-facing approved variant option.
 * STRICT PRIVACY: NEVER contains merchant base prices or platform markup values.
 */
@Immutable
data class ProductVariantOption(
  val variantId: String,
  val displayName: String,
  val description: String = "",
  val sizeMeasurement: String = "",
  val sortOrder: Int = 0,
  val customerPricePkr: BigDecimal,
) {
  val customerPriceIntPkr: Int
    get() = customerPricePkr.setScale(0, RoundingMode.HALF_UP).toInt().coerceAtLeast(0)
}

@Immutable
data class MerchantVariantEntry(
  val variantId: String? = null,
  val displayName: String,
  val pendingDisplayName: String? = null,
  val description: String = "",
  val pendingDescription: String? = null,
  val sizeMeasurement: String = "",
  val pendingSizeMeasurement: String? = null,
  val sortOrder: Int = 0,
  val isActive: Boolean = true,
  val merchantBasePricePkr: BigDecimal? = null,
  val pendingBasePricePkr: BigDecimal? = null,
  val approvalStatus: String = "DRAFT",
  val hasPendingChange: Boolean = false,
  val rejectionReason: String? = null,
  val variantVersion: Int = 1,
)

@Immutable
data class MerchantProductPricingItem(
  val productId: String,
  val productName: String,
  val categoryId: String,
  val pricingMode: PricingMode,
  val pendingPricingMode: PricingMode? = null,
  val halfLabel: String = "Half",
  val fullLabel: String = "Full",
  val pendingHalfLabel: String? = null,
  val pendingFullLabel: String? = null,
  val isHalfActive: Boolean = true,
  val isFullActive: Boolean = true,
  val pendingIsHalfActive: Boolean? = null,
  val pendingIsFullActive: Boolean? = null,
  val approvedBaseStdPkr: BigDecimal? = null,
  val approvedBaseHalfPkr: BigDecimal? = null,
  val approvedBaseFullPkr: BigDecimal? = null,
  val pendingBaseStdPkr: BigDecimal? = null,
  val pendingBaseHalfPkr: BigDecimal? = null,
  val pendingBaseFullPkr: BigDecimal? = null,
  val approvalStatus: String = "DRAFT",
  val hasPendingPriceChange: Boolean = false,
  val isOutOfStockToday: Boolean = false,
  val rejectionReason: String? = null,
  val variants: List<MerchantVariantEntry> = emptyList(),
)

@Immutable
data class PublicSupportContact(
  val whatsappNumber: String = "",
  val displayLabel: String = "BFC Payment Support",
  val isEnabled: Boolean = false,
) {
  val isAvailable: Boolean
    get() = isEnabled && whatsappNumber.filter { it.isDigit() }.length >= 10
}

@Immutable
data class PaymentProviderMeta(
  val providerId: String,
  val displayTitle: String,
  val providerType: String,
  val shortBadge: String,
  val packageNames: List<String>,
  val playStorePackageId: String?,
  val supportsIban: Boolean,
)

object PaymentProviderCatalog {
  private val metas: Map<String, PaymentProviderMeta> = listOf(
    PaymentProviderMeta(
      providerId = "JAZZCASH",
      displayTitle = "JazzCash",
      providerType = "WALLET",
      shortBadge = "Mobile Wallet",
      packageNames = listOf("com.techlogix.mobilinkcustomer"),
      playStorePackageId = "com.techlogix.mobilinkcustomer",
      supportsIban = false,
    ),
    PaymentProviderMeta(
      providerId = "EASYPAISA",
      displayTitle = "Easypaisa",
      providerType = "WALLET",
      shortBadge = "Mobile Wallet",
      packageNames = listOf("pk.com.telenor.phoenix"),
      playStorePackageId = "pk.com.telenor.phoenix",
      supportsIban = false,
    ),
    PaymentProviderMeta(
      providerId = "NAYAPAY",
      displayTitle = "NayaPay",
      providerType = "WALLET",
      shortBadge = "Digital Wallet",
      packageNames = listOf("com.nayapay.app"),
      playStorePackageId = "com.nayapay.app",
      supportsIban = false,
    ),
    PaymentProviderMeta(
      providerId = "UBL",
      displayTitle = "UBL Bank",
      providerType = "BANK",
      shortBadge = "Bank Transfer",
      packageNames = listOf("app.com.brd"),
      playStorePackageId = "app.com.brd",
      supportsIban = true,
    ),
    PaymentProviderMeta(
      providerId = "MEEZAN_BANK",
      displayTitle = "Meezan Bank",
      providerType = "BANK",
      shortBadge = "Bank Transfer",
      packageNames = listOf("com.meezanbank.mb"),
      playStorePackageId = "com.meezanbank.mb",
      supportsIban = true,
    ),
  ).associateBy { it.providerId }

  fun resolve(providerId: String): PaymentProviderMeta =
    metas[providerId.trim().uppercase()] ?: PaymentProviderMeta(
      providerId = providerId.trim().uppercase(),
      displayTitle = providerId,
      providerType = "WALLET",
      shortBadge = "Payment",
      packageNames = emptyList(),
      playStorePackageId = null,
      supportsIban = false,
    )

  fun normalizeDigitsOnly(raw: String): String = raw.filter { it.isDigit() }
}
