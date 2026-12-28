package com.example.domain.model

import androidx.annotation.DrawableRes
import androidx.compose.runtime.Immutable
import com.example.R

/**
 * Future-ready role enum for single mobile APK routing:
 * Super Admin uses a separate web dashboard.
 */
enum class UserRole {
  CUSTOMER,
  MERCHANT,
  RIDER,
  SUPER_ADMIN,
}

enum class ProductSizeOption(val label: String, val shortHint: String) {
  HALF("Half", "Regular • 1-2 persons"),
  FULL("Full", "Large • 3-4 persons"),
  STANDARD("Standard", "Regular serving"),
}

enum class ProductVisualKind(@DrawableRes val drawableRes: Int) {
  // 14 Unique Pizzas
  PIZZA_M24(R.drawable.img_pizza_m24_special),
  PIZZA_TIKKA(R.drawable.img_pizza_tikka),
  PIZZA_FAJITA(R.drawable.img_pizza_fajita),
  PIZZA_SPICY(R.drawable.img_pizza_hot_spicy),
  PIZZA_MALAI(R.drawable.img_pizza_malai_boti),
  PIZZA_SUPREME(R.drawable.img_pizza_supreme_euro),
  PIZZA_CHEESE(R.drawable.img_pizza_cheese_lover),
  PIZZA_VEGGIE(R.drawable.img_pizza_veggie_lover),
  PIZZA_KABAB(R.drawable.img_pizza_kabab_special),
  PIZZA_PEPPERONI(R.drawable.img_pizza_pepperoni),
  PIZZA_HAWAIIAN(R.drawable.img_pizza_hawaiian),
  PIZZA_CROWN_CRUST(R.drawable.img_pizza_crown_crust),
  PIZZA_ROYAL_CRUST(R.drawable.img_pizza_royal_crust),
  PIZZA_STUFFED_CRUST(R.drawable.img_pizza_stuffed_crust),

  // 13 Unique Other Food Items + Family Combo
  BURGER_ZINGER(R.drawable.img_burger_zinger),
  BURGER_ZINGER_CHEESE(R.drawable.img_burger_zinger_cheese),
  BURGER_PATTY(R.drawable.img_burger_patty),
  CALZONE(R.drawable.img_calzone),
  ROLL(R.drawable.img_chicken_rolls),
  SHAWARMA(R.drawable.img_shawarma),
  WINGS(R.drawable.img_fried_wings),
  NUGGETS(R.drawable.img_chicken_nuggets),
  FRIES_MEDIUM(R.drawable.img_fries_medium),
  FRIES_LARGE(R.drawable.img_fries_large),
  LOADED_FRIES(R.drawable.img_loaded_fries),
  PIZZA_SANDWICH(R.drawable.img_pizza_sandwich),
  DRINK_PEPSI(R.drawable.img_drink_pepsi),
  DRINK_7UP(R.drawable.img_drink_7up),
  DRINK_WATER(R.drawable.img_drink_water),
  DRINK_MIRINDA(R.drawable.img_drink_mirinda),
  DRINK_MINT_MARGARITA(R.drawable.img_drink_mint_margarita),
  DRINK(R.drawable.img_drinks),
  DEAL_COMBO(R.drawable.img_deal_family_combo),
}

enum class CategoryId(val title: String) {
  PIZZA("Pizza"),
  BURGERS("Burgers"),
  ROLLS("Rolls"),
  SHAWARMA("Shawarma"),
  CHICKEN("Chicken"),
  FRIES("Fries"),
  DRINKS("Drinks"),
  DEALS("Deals"),
}

@Immutable
data class FoodCategory(
  val id: CategoryId,
  val name: String,
  val subtitle: String,
  val visualKind: ProductVisualKind,
  val itemCount: Int,
)

/**
 * Customer-facing Product model.
 * CRITICAL SECURITY INVARIANT: Never contains merchant supply prices or margins.
 */
@Immutable
data class Product(
  val id: String,
  val name: String,
  val categoryId: CategoryId,
  val description: String,
  val visualKind: ProductVisualKind,
  val basePricePkr: Int,
  val originalPricePkr: Int? = null,
  val halfPricePkr: Int? = null,
  val fullPricePkr: Int? = null,
  val rating: Double,
  val prepMinutes: String,
  val isAvailable: Boolean = true,
  val isPopular: Boolean = false,
  val isRecommended: Boolean = false,
  val isBestSeller: Boolean = false,
  val badgeLabel: String? = null,
  val spiceLevel: Int = 0, // 0 = mild, 1 = medium, 2 = hot
  val pricingMode: PricingMode = PricingMode.FIXED,
  val halfLabel: String = "Half",
  val fullLabel: String = "Full",
  val isHalfActive: Boolean = true,
  val isFullActive: Boolean = true,
  val variants: List<ProductVariantOption> = emptyList(),
  val primaryImageUrl: String? = null,
  val galleryImages: List<ProductGalleryImage> = emptyList(),
  val isCatalogVisible: Boolean = true,
  val hasApprovedMerchantInArea: Boolean = true,
  val merchantCohortKey: String? = null,
) {
  val resolvedGalleryImages: List<ProductGalleryImage>
    get() {
      val ordered = galleryImages
        .filter { !it.imageUrl.isNullOrBlank() || it.fallbackResId != null }
        .sortedWith(compareByDescending<ProductGalleryImage> { it.isPrimary }.thenBy { it.sortOrder })
        .distinctBy { it.imageUrl?.trim()?.lowercase() ?: it.id }
      if (ordered.isNotEmpty()) return ordered
      val fallback = visualKind.drawableRes
      val url = primaryImageUrl?.trim()?.takeIf { it.isNotBlank() }
      return listOf(
        ProductGalleryImage(
          id = "${id}_primary",
          imageUrl = url,
          fallbackResId = fallback,
          isPrimary = true,
          sortOrder = 0,
        ),
      )
    }

  val effectiveHalfLabel: String
    get() = halfLabel.trim().ifBlank { "Half" }

  val effectiveFullLabel: String
    get() = fullLabel.trim().ifBlank { "Full" }

  val activeHalfPricePkr: Int?
    get() = if (isHalfActive) halfPricePkr else null

  val activeFullPricePkr: Int?
    get() = if (isFullActive) fullPricePkr else null

  val activeVariants: List<ProductVariantOption>
    get() = variants.sortedBy { it.sortOrder }

  val hasActiveVariants: Boolean
    get() = pricingMode == PricingMode.VARIANT && activeVariants.isNotEmpty()

  val supportsHalfAndFull: Boolean
    get() = !hasActiveVariants &&
      (activeHalfPricePkr != null || activeFullPricePkr != null) &&
      (pricingMode == PricingMode.HALF_FULL || (activeHalfPricePkr != null && activeFullPricePkr != null))

  val startingPricePkr: Int
    get() = when {
      hasActiveVariants -> activeVariants.minOf { it.customerPriceIntPkr.coerceAtLeast(1) }
      supportsHalfAndFull -> listOfNotNull(activeHalfPricePkr, activeFullPricePkr).minOrNull() ?: basePricePkr
      else -> basePricePkr
    }

  val hasMultipleCustomerOptions: Boolean
    get() = hasActiveVariants || listOfNotNull(activeHalfPricePkr, activeFullPricePkr).size >= 2

  fun labelForSize(size: ProductSizeOption): String = when (size) {
    ProductSizeOption.HALF -> effectiveHalfLabel
    ProductSizeOption.FULL -> effectiveFullLabel
    ProductSizeOption.STANDARD -> size.label
  }

  fun priceForSize(size: ProductSizeOption): Int = when (size) {
    ProductSizeOption.HALF -> activeHalfPricePkr ?: basePricePkr
    ProductSizeOption.FULL -> activeFullPricePkr ?: basePricePkr
    ProductSizeOption.STANDARD -> when {
      hasActiveVariants -> activeVariants.first().customerPriceIntPkr
      pricingMode == PricingMode.HALF_FULL -> activeHalfPricePkr ?: activeFullPricePkr ?: basePricePkr
      else -> basePricePkr
    }
  }

  val defaultSize: ProductSizeOption
    get() = when {
      hasActiveVariants -> ProductSizeOption.STANDARD
      activeHalfPricePkr != null && pricingMode == PricingMode.HALF_FULL -> ProductSizeOption.HALF
      activeFullPricePkr != null && pricingMode == PricingMode.HALF_FULL -> ProductSizeOption.FULL
      supportsHalfAndFull -> ProductSizeOption.HALF
      else -> ProductSizeOption.STANDARD
    }

  val discountPercent: Int?
    get() {
      val original = originalPricePkr ?: return null
      if (original <= basePricePkr) return null
      return (((original - basePricePkr) * 100.0) / original).toInt()
    }
}

@Immutable
data class SpecialOffer(
  val id: String,
  val title: String,
  val highlightBadge: String,
  val subtitle: String,
  val description: String,
  val visualKind: ProductVisualKind,
  @DrawableRes val bannerResId: Int,
  val originalPricePkr: Int,
  val discountedPricePkr: Int,
  val expiryLabel: String,
  val promoCode: String,
  val includedItems: List<String>,
  val minOrderPkr: Int = 0,
  val linkedProductId: String? = null,
) {
  val savingsPkr: Int
    get() = (originalPricePkr - discountedPricePkr).coerceAtLeast(0)

  val discountPercent: Int
    get() = if (originalPricePkr > 0 && discountedPricePkr < originalPricePkr) {
      (((originalPricePkr - discountedPricePkr) * 100.0) / originalPricePkr).toInt()
    } else {
      0
    }
}

@Immutable
data class CartItem(
  val key: String,
  val productId: String,
  val name: String,
  val visualKind: ProductVisualKind,
  val size: ProductSizeOption,
  val unitPricePkr: Int,
  val quantity: Int,
  val isOfferBundle: Boolean = false,
  val dealId: String? = null,
  val isMerchantDeal: Boolean = false,
  val pricingMode: PricingMode = PricingMode.FIXED,
  val variantId: String? = null,
  val variantLabel: String? = null,
  val sizeMeasurement: String? = null,
) {
  val lineTotalPkr: Int
    get() = unitPricePkr * quantity

  val optionDisplayLabel: String
    get() = buildString {
      val primary = variantLabel?.takeIf { it.isNotBlank() } ?: size.label
      append(primary)
      val measure = sizeMeasurement?.takeIf { it.isNotBlank() }
      if (measure != null && !primary.contains(measure, ignoreCase = true)) {
        append(" • ")
        append(measure)
      }
    }
}

enum class OrderStatus(
  val label: String,
  val stepIndex: Int,
  val subtitle: String,
  val isTerminal: Boolean = false,
) {
  AWAITING_PAYMENT("Awaiting Payment", 0, "Complete payment so we can verify and queue your order."),
  AWAITING_ADMIN_APPROVAL("Pending Approval", 0, "Waiting for BFC Admin approval before kitchen dispatch."),
  PLACED("Placed", 0, "Order received. Waiting for partner kitchen confirmation."),
  MERCHANT_ACCEPTED("Accepted", 0, "Partner kitchen accepted your order."),
  PREPARING("Preparing", 0, "Partner kitchen is preparing your food fresh."),
  READY_FOR_PICKUP("Ready", 1, "Packed fresh and matching with a nearby rider."),
  RIDER_OFFERED("Assigning", 1, "Offering pickup to the nearest available rider."),
  RIDER_ASSIGNED("Rider Assigned", 1, "A rider is heading to the kitchen for pickup."),
  PICKED_UP("Picked Up", 1, "Rider has collected your sealed order."),
  ON_THE_WAY("On the Way", 2, "Your order is on the way to your location!"),
  DELIVERED("Delivered", 3, "Delivered safely. Enjoy your meal!", isTerminal = true),
  CANCELLED("Cancelled", 0, "This order was cancelled.", isTerminal = true),
  REJECTED("Rejected", 0, "Partner kitchen could not fulfill this order.", isTerminal = true),
  NO_RIDER_AVAILABLE("No Rider", 1, "Searching for an available rider. Ops notified.");

  companion object {
    /** 4-step customer tracker milestones preserved for the existing tracking UI. */
    val customerSteps: List<OrderStatus> = listOf(PREPARING, PICKED_UP, ON_THE_WAY, DELIVERED)
  }
}

@Immutable
data class CustomerOrder(
  val orderId: String,
  val createdAtLabel: String,
  val items: List<CartItem>,
  val subtotalPkr: Int,
  val deliveryFeePkr: Int,
  val discountPkr: Int,
  val totalPkr: Int,
  val deliveryAddress: String,
  val contactPhone: String,
  val paymentMethod: String,
  val status: OrderStatus,
  val assignedKitchenLabel: String,
  val estimatedDelivery: String,
  val riderName: String,
  val riderCode: String,
  val dbOrderUuid: String? = null,
  val paymentStatus: String = "PENDING",
  val hasAssignedRider: Boolean = false,
  val unpaidRiskFlag: Boolean = false,
  val unpaidRiskLabel: String? = null,
  val provisionalMerchantWarning: String? = null,
  val unpaidRiskClearedAt: String? = null,
) {
  val isActive: Boolean
    get() = !status.isTerminal

  val isWaitingForPaymentVerification: Boolean
    get() = paymentMethod.equals("Prepaid", ignoreCase = true) && (
      unpaidRiskFlag ||
        paymentStatus.equals("AWAITING_PAYMENT", ignoreCase = true) ||
        paymentStatus.equals("PENDING_VERIFICATION", ignoreCase = true) ||
        paymentStatus.equals("PAYMENT_REJECTED", ignoreCase = true)
      )

  /** Rider-only order chat opens strictly when a rider is assigned and status is ON_THE_WAY. */
  val canChatWithRider: Boolean
    get() = status == OrderStatus.ON_THE_WAY && hasAssignedRider && dbOrderUuid != null
}

@Immutable
data class SavedAddress(
  val id: String,
  val label: String,
  val fullAddress: String,
  val area: String,
  val gpsConfirmed: Boolean = true,
  val isDefault: Boolean = false,
)

@Immutable
data class CustomerAccount(
  val fullName: String,
  val email: String,
  val phone: String,
  val role: UserRole = UserRole.CUSTOMER,
  val merchantId: String? = null,
  val riderId: String? = null,
)

@Immutable
data class MerchantProfile(
  val id: String,
  val name: String,
  val publicDisplayLabel: String,
  val address: String,
  val avgPrepMinutes: Int,
  val isActive: Boolean,
  val isOpenNow: Boolean,
  val acceptingOrders: Boolean = true,
  val scheduleConfigured: Boolean = false,
  val pausedUntil: String? = null,
  val pauseReason: String? = null,
)

@Immutable
data class MerchantProductPrice(
  val productId: String,
  val productName: String,
  val approvedStandardPkr: Int?,
  val approvedHalfPkr: Int?,
  val approvedFullPkr: Int?,
  val pendingStandardPkr: Int?,
  val pendingHalfPkr: Int?,
  val pendingFullPkr: Int?,
  val approvalStatus: String,
  val hasPendingPriceChange: Boolean,
  val isOutOfStockToday: Boolean,
)

@Immutable
data class MerchantPayoutSummary(
  val orderCode: String,
  val totalSupplyCostPkr: Int,
  val merchantPromoSharePkr: Int,
  val netMerchantPayoutPkr: Int,
  val commissionStatus: String,
  val paymentStatus: String?,
  val createdAtLabel: String,
)

@Immutable
data class MerchantOnboardingRequest(
  val id: String,
  val kitchenName: String,
  val city: String,
  val areaName: String,
  val status: String,
  val createdAtLabel: String,
)

@Immutable
data class RiderProfile(
  val id: String,
  val riderCode: String,
  val fullName: String,
  val phone: String,
  val vehicleType: String,
  val isOnline: Boolean,
  val isAvailable: Boolean,
  val activeOrderId: String?,
)

@Immutable
data class RiderDeliveryOffer(
  val offerId: String,
  val orderId: String,
  val orderCode: String,
  val pickupLabel: String,
  val dropoffArea: String,
  val dropoffShortAddress: String,
  val codAmountPkr: Int,
  val expiresAtLabel: String,
  val status: String,
)

@Immutable
data class AppNotification(
  val id: String,
  val title: String,
  val body: String,
  val timeAgo: String,
  val isUnread: Boolean = false,
  val type: String = "SYSTEM",
  val category: String = "SYSTEM",
  val priority: String = "NORMAL",
  val merchantId: String? = null,
  val relatedOrderId: String? = null,
  val actionScreen: String? = null,
  val actionOrderCode: String? = null,
)

fun formatPkr(amount: Int): String {
  val digits = amount.toString()
  val formatted = buildString {
    var count = 0
    for (i in digits.length - 1 downTo 0) {
      if (count > 0 && count % 3 == 0) append(',')
      append(digits[i])
      count++
    }
  }.reversed()
  return "Rs. $formatted"
}
