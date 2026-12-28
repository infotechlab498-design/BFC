package com.example.data.supabase

import androidx.compose.runtime.Immutable
import com.squareup.moshi.Json

// ---- Phase D: Orders & Riders DTOs ----

@Immutable
data class AdminOrderItemSnapshotDto(
  val name: String = "",
  val size: String = "",
  val qty: Int = 1,
  @Json(name = "total_pkr") val totalPkr: Int = 0,
  @Json(name = "pricing_mode") val pricingMode: String = "FIXED",
  @Json(name = "variant_id") val variantId: String? = null,
  @Json(name = "variant_label") val variantLabel: String? = null,
  @Json(name = "size_measurement") val sizeMeasurement: String? = null,
)

@Immutable
data class AdminOrderRowDto(
  @Json(name = "order_uuid") val orderUuid: String = "",
  @Json(name = "order_code") val orderCode: String = "",
  @Json(name = "customer_name") val customerName: String = "",
  @Json(name = "customer_phone") val customerPhone: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "merchant_display_label") val merchantDisplayLabel: String = "",
  @Json(name = "rider_id") val riderId: String? = null,
  @Json(name = "rider_code") val riderCode: String? = null,
  @Json(name = "rider_name") val riderName: String? = null,
  @Json(name = "area_id") val areaId: String = "",
  @Json(name = "area_name") val areaName: String = "",
  @Json(name = "delivery_address") val deliveryAddress: String = "",
  @Json(name = "subtotal_pkr") val subtotalPkr: Int = 0,
  @Json(name = "delivery_fee_pkr") val deliveryFeePkr: Int = 0,
  @Json(name = "discount_pkr") val discountPkr: Int = 0,
  @Json(name = "total_pkr") val totalPkr: Int = 0,
  @Json(name = "payment_method") val paymentMethod: String = "COD",
  @Json(name = "payment_status") val paymentStatus: String = "PENDING",
  val status: String = "PLACED",
  @Json(name = "item_count") val itemCount: Int = 0,
  @Json(name = "created_label") val createdLabel: String = "",
  val items: List<AdminOrderItemSnapshotDto> = emptyList(),
  @Json(name = "merchant_acknowledged_at") val merchantAcknowledgedAt: String? = null,
  @Json(name = "reassigned_from_merchant_id") val reassignedFromMerchantId: String? = null,
  @Json(name = "reassignment_reason") val reassignmentReason: String? = null,
  @Json(name = "availability_hold_reason") val availabilityHoldReason: String? = null,
  @Json(name = "availability_hold_at") val availabilityHoldAt: String? = null,
  @Json(name = "unpaid_risk_flag") val unpaidRiskFlag: Boolean = false,
  @Json(name = "unpaid_risk_label") val unpaidRiskLabel: String? = null,
  @Json(name = "provisional_merchant_warning") val provisionalMerchantWarning: String? = null,
  @Json(name = "unpaid_risk_cleared_at") val unpaidRiskClearedAt: String? = null,
)

@Immutable
data class AdminRiderRowDto(
  val id: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "rider_code") val riderCode: String = "",
  @Json(name = "full_name") val fullName: String = "",
  val phone: String = "",
  @Json(name = "vehicle_type") val vehicleType: String = "BIKE",
  val status: String = "ACTIVE",
  @Json(name = "is_online") val isOnline: Boolean = false,
  @Json(name = "is_available") val isAvailable: Boolean = true,
  @Json(name = "active_order_id") val activeOrderId: String? = null,
  val email: String? = null,
  @Json(name = "delivered_count") val deliveredCount: Int = 0,
  @Json(name = "active_orders_count") val activeOrdersCount: Int = 0,
  @Json(name = "cod_held_pkr") val codHeldPkr: Long = 0L,
  @Json(name = "cod_total_collected_pkr") val codTotalCollectedPkr: Long = 0L,
)

data class RpcAdminListOrdersRequest(
  @Json(name = "p_search") val search: String? = null,
  @Json(name = "p_status") val status: String? = null,
  @Json(name = "p_merchant_id") val merchantId: String? = null,
  @Json(name = "p_area_id") val areaId: String? = null,
  @Json(name = "p_limit") val limit: Int = 30,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcAdminReassignRiderRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_rider_id") val riderId: String,
  @Json(name = "p_reason") val reason: String,
)

data class RpcAdminUpdateOrderStatusRequest(
  @Json(name = "p_order_id") val orderId: String,
  @Json(name = "p_status") val status: String,
  @Json(name = "p_reason") val reason: String,
)

data class RpcAdminListRidersRequest(
  @Json(name = "p_search") val search: String? = null,
  @Json(name = "p_status") val status: String? = null,
  @Json(name = "p_merchant_id") val merchantId: String? = null,
  @Json(name = "p_limit") val limit: Int = 40,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcAdminSetRiderStatusRequest(
  @Json(name = "p_rider_id") val riderId: String,
  @Json(name = "p_status") val status: String,
  @Json(name = "p_reason") val reason: String,
)

data class EdgeCreateRiderRequest(
  @Json(name = "full_name") val fullName: String,
  val email: String,
  val phone: String = "",
  val password: String,
  @Json(name = "merchant_id") val merchantId: String,
  @Json(name = "vehicle_type") val vehicleType: String = "BIKE",
  @Json(name = "rider_code") val riderCode: String = "",
)

data class EdgeCreateRiderResponse(
  @Json(name = "rider_id") val riderId: String? = null,
  @Json(name = "rider_code") val riderCode: String? = null,
  val email: String? = null,
  val message: String? = null,
  val error: String? = null,
)

// ---- Phase E: Finance, COD, Settlements & Expenses DTOs ----

@Immutable
data class AdminFinanceSummaryDto(
  @Json(name = "gmv_pkr") val gmvPkr: Long = 0L,
  @Json(name = "total_supply_cost_pkr") val totalSupplyCostPkr: Long = 0L,
  @Json(name = "gross_product_contribution_pkr") val grossProductContributionPkr: Long = 0L,
  @Json(name = "delivery_revenue_pkr") val deliveryRevenuePkr: Long = 0L,
  @Json(name = "delivery_expense_pkr") val deliveryExpensePkr: Long = 0L,
  @Json(name = "bfc_promo_subsidy_pkr") val bfcPromoSubsidyPkr: Long = 0L,
  @Json(name = "merchant_promo_share_pkr") val merchantPromoSharePkr: Long = 0L,
  @Json(name = "other_variable_cost_pkr") val otherVariableCostPkr: Long = 0L,
  @Json(name = "operational_expenses_pkr") val operationalExpensesPkr: Long = 0L,
  @Json(name = "net_bfc_profit_pkr") val netBfcProfitPkr: Long = 0L,
  @Json(name = "cod_expected_pkr") val codExpectedPkr: Long = 0L,
  @Json(name = "cod_held_by_riders_pkr") val codHeldByRidersPkr: Long = 0L,
  @Json(name = "cod_settled_pkr") val codSettledPkr: Long = 0L,
  @Json(name = "cod_disputed_pkr") val codDisputedPkr: Long = 0L,
  @Json(name = "outstanding_settlements_pkr") val outstandingSettlementsPkr: Long = 0L,
)

@Immutable
data class AdminCodPaymentRowDto(
  val id: String = "",
  @Json(name = "order_id") val orderId: String = "",
  @Json(name = "order_code") val orderCode: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "rider_name") val riderName: String = "",
  @Json(name = "amount_expected_pkr") val amountExpectedPkr: Int = 0,
  @Json(name = "amount_collected_pkr") val amountCollectedPkr: Int = 0,
  val status: String = "PENDING",
  @Json(name = "updated_label") val updatedLabel: String = "",
)

@Immutable
data class AdminSettlementRowDto(
  val id: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "period_label") val periodLabel: String = "",
  @Json(name = "gross_supply_pkr") val grossSupplyPkr: Long = 0L,
  @Json(name = "promo_share_pkr") val promoSharePkr: Long = 0L,
  @Json(name = "net_payout_pkr") val netPayoutPkr: Long = 0L,
  val status: String = "PENDING",
  @Json(name = "payment_reference") val paymentReference: String = "",
  val notes: String = "",
  @Json(name = "created_label") val createdLabel: String = "",
  @Json(name = "paid_label") val paidLabel: String = "",
)

@Immutable
data class AdminExpenseRowDto(
  val id: String = "",
  val category: String = "OPS",
  val title: String = "",
  @Json(name = "amount_pkr") val amountPkr: Int = 0,
  @Json(name = "expense_date") val expenseDate: String = "",
  @Json(name = "reference_id") val referenceId: String = "",
  val notes: String = "",
)

data class RpcAdminStatusPagedRequest(
  @Json(name = "p_status") val status: String? = null,
  @Json(name = "p_limit") val limit: Int = 50,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcAdminReconcileCodRequest(
  @Json(name = "p_payment_id") val paymentId: String,
  @Json(name = "p_status") val status: String,
  @Json(name = "p_amount_collected_pkr") val amountCollectedPkr: Int,
  @Json(name = "p_reason") val reason: String,
)

data class RpcAdminCreateSettlementRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
  @Json(name = "p_period_label") val periodLabel: String,
  @Json(name = "p_notes") val notes: String = "",
)

data class RpcAdminUpdateSettlementRequest(
  @Json(name = "p_settlement_id") val settlementId: String,
  @Json(name = "p_status") val status: String,
  @Json(name = "p_payment_reference") val paymentReference: String = "",
  @Json(name = "p_notes") val notes: String = "",
)

data class RpcAdminReverseSettlementRequest(
  @Json(name = "p_settlement_id") val settlementId: String,
  @Json(name = "p_reason") val reason: String,
)

data class RpcAdminPagedRequest(
  @Json(name = "p_limit") val limit: Int = 50,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcAdminAddExpenseRequest(
  @Json(name = "p_category") val category: String,
  @Json(name = "p_title") val title: String,
  @Json(name = "p_amount_pkr") val amountPkr: Int,
  @Json(name = "p_expense_date") val expenseDate: String? = null,
  @Json(name = "p_reference_id") val referenceId: String = "",
  @Json(name = "p_notes") val notes: String = "",
)

// ---- Phase F: Customers, Complaints & Support Inbox DTOs ----

@Immutable
data class AdminCustomerRowDto(
  val uid: String = "",
  @Json(name = "full_name") val fullName: String = "",
  val email: String = "",
  val phone: String = "",
  val status: String = "ACTIVE",
  @Json(name = "orders_count") val ordersCount: Int = 0,
  @Json(name = "total_spend_pkr") val totalSpendPkr: Long = 0L,
  @Json(name = "addresses_count") val addressesCount: Int = 0,
  @Json(name = "joined_label") val joinedLabel: String = "",
)

@Immutable
data class AdminComplaintRowDto(
  val id: String = "",
  @Json(name = "order_code") val orderCode: String = "",
  val subject: String = "",
  val description: String = "",
  val severity: String = "MEDIUM",
  val status: String = "OPEN",
  @Json(name = "resolution_notes") val resolutionNotes: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "created_label") val createdLabel: String = "",
)

@Immutable
data class AdminSupportThreadDto(
  @Json(name = "thread_uid") val threadUid: String = "",
  @Json(name = "user_name") val userName: String = "",
  @Json(name = "user_email") val userEmail: String = "",
  @Json(name = "user_role") val userRole: String = "CUSTOMER",
  @Json(name = "last_message") val lastMessage: String = "",
  @Json(name = "unread_count") val unreadCount: Int = 0,
  @Json(name = "has_flag") val hasFlag: Boolean = false,
  @Json(name = "last_at") val lastAt: String = "",
)

@Immutable
data class AdminSupportMessageDto(
  val id: String = "",
  @Json(name = "thread_uid") val threadUid: String = "",
  @Json(name = "sender_role") val senderRole: String = "",
  @Json(name = "order_code") val orderCode: String = "",
  val body: String = "",
  @Json(name = "is_flagged_intent") val isFlaggedIntent: Boolean = false,
  @Json(name = "sent_at") val sentAt: String = "",
)

data class RpcAdminListCustomersRequest(
  @Json(name = "p_search") val search: String? = null,
  @Json(name = "p_status") val status: String? = null,
  @Json(name = "p_limit") val limit: Int = 40,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcAdminSetCustomerStatusRequest(
  @Json(name = "p_customer_uid") val customerUid: String,
  @Json(name = "p_status") val status: String,
  @Json(name = "p_reason") val reason: String,
)

data class RpcAdminUpdateComplaintRequest(
  @Json(name = "p_complaint_id") val complaintId: String,
  @Json(name = "p_status") val status: String,
  @Json(name = "p_resolution_notes") val resolutionNotes: String,
)

data class RpcAdminLimitRequest(
  @Json(name = "p_limit") val limit: Int = 40,
)

data class RpcAdminThreadRequest(
  @Json(name = "p_thread_uid") val threadUid: String,
)

data class RpcAdminSendSupportReplyRequest(
  @Json(name = "p_thread_uid") val threadUid: String,
  @Json(name = "p_body") val body: String,
  @Json(name = "p_order_code") val orderCode: String? = null,
)

// ---- Phase G: Delivery Areas, Offers, Reports & Settings DTOs ----

@Immutable
data class AdminDeliveryAreaRowDto(
  val id: String = "",
  val city: String = "",
  val name: String = "",
  @Json(name = "display_label") val displayLabel: String = "",
  @Json(name = "center_lat") val centerLat: Double = 33.6261,
  @Json(name = "center_lng") val centerLng: Double = 73.0714,
  @Json(name = "radius_km") val radiusKm: Double = 7.0,
  @Json(name = "delivery_fee_pkr") val deliveryFeePkr: Int = 100,
  @Json(name = "free_delivery_threshold_pkr") val freeDeliveryThresholdPkr: Int = 1500,
  @Json(name = "min_order_pkr") val minOrderPkr: Int = 0,
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "sort_order") val sortOrder: Int = 0,
  @Json(name = "merchants_count") val merchantsCount: Int = 0,
)

@Immutable
data class AdminOfferRowDto(
  val id: String = "",
  val title: String = "",
  @Json(name = "highlight_badge") val highlightBadge: String = "DEAL",
  val subtitle: String = "",
  val description: String = "",
  @Json(name = "promo_code") val promoCode: String = "",
  @Json(name = "original_price_pkr") val originalPricePkr: Int = 0,
  @Json(name = "discounted_price_pkr") val discountedPricePkr: Int = 0,
  @Json(name = "min_order_pkr") val minOrderPkr: Int = 0,
  @Json(name = "expiry_label") val expiryLabel: String = "Limited time",
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "bfc_funding_percent") val bfcFundingPercent: Double = 100.0,
  @Json(name = "merchant_funding_percent") val merchantFundingPercent: Double = 0.0,
)

@Immutable
data class AdminAppSettingRowDto(
  val key: String = "",
  @Json(name = "value_json") val valueJson: String = "",
  @Json(name = "is_public") val isPublic: Boolean = false,
  @Json(name = "updated_label") val updatedLabel: String = "",
)

data class RpcAdminUpsertDeliveryAreaRequest(
  @Json(name = "p_id") val id: String,
  @Json(name = "p_city") val city: String,
  @Json(name = "p_name") val name: String,
  @Json(name = "p_display_label") val displayLabel: String,
  @Json(name = "p_center_lat") val centerLat: Double,
  @Json(name = "p_center_lng") val centerLng: Double,
  @Json(name = "p_radius_km") val radiusKm: Double,
  @Json(name = "p_delivery_fee_pkr") val deliveryFeePkr: Int,
  @Json(name = "p_free_threshold_pkr") val freeThresholdPkr: Int,
  @Json(name = "p_min_order_pkr") val minOrderPkr: Int,
  @Json(name = "p_is_active") val isActive: Boolean,
  @Json(name = "p_sort_order") val sortOrder: Int,
)

data class RpcAdminUpsertOfferRequest(
  @Json(name = "p_id") val id: String,
  @Json(name = "p_title") val title: String,
  @Json(name = "p_highlight_badge") val highlightBadge: String,
  @Json(name = "p_subtitle") val subtitle: String,
  @Json(name = "p_description") val description: String,
  @Json(name = "p_promo_code") val promoCode: String,
  @Json(name = "p_original_price_pkr") val originalPricePkr: Int,
  @Json(name = "p_discounted_price_pkr") val discountedPricePkr: Int,
  @Json(name = "p_min_order_pkr") val minOrderPkr: Int,
  @Json(name = "p_expiry_label") val expiryLabel: String,
  @Json(name = "p_bfc_funding_percent") val bfcFundingPercent: Double,
  @Json(name = "p_is_active") val isActive: Boolean,
)

data class RpcAdminReportRequest(
  @Json(name = "p_report_type") val reportType: String,
  @Json(name = "p_start") val startIso: String,
  @Json(name = "p_end") val endIso: String,
)

data class RpcAdminUpsertSettingRequest(
  @Json(name = "p_key") val key: String,
  @Json(name = "p_value_json") val valueJson: String,
  @Json(name = "p_is_public") val isPublic: Boolean,
  @Json(name = "p_reason") val reason: String = "Admin platform setting update",
)

/**
 * Formats Moshi-deserialized whole-number Doubles (e.g. `1500.0`) as integers (`1500`).
 */
fun formatCsvValue(raw: Any?): String = when (raw) {
  null -> ""
  is Double -> if (raw.isFinite() && raw % 1.0 == 0.0 && raw in Long.MIN_VALUE.toDouble()..Long.MAX_VALUE.toDouble()) {
    raw.toLong().toString()
  } else {
    raw.toString()
  }
  is Float -> if (raw.isFinite() && raw % 1.0f == 0.0f) raw.toLong().toString() else raw.toString()
  else -> raw.toString()
}

/**
 * Escapes a single CSV cell and guards against spreadsheet formula injection
 * (`=`, `+`, `-`, `@`, tab, CR).
 */
fun escapeCsvCell(raw: Any?): String {
  val s = formatCsvValue(raw)
  val safe = if (s.isNotEmpty() && s[0] in charArrayOf('=', '+', '-', '@', '\t', '\r')) "'$s" else s
  val escaped = safe.replace("\"", "\"\"")
  return "\"$escaped\""
}

fun buildCsvFromMaps(rows: List<Map<String, Any?>>): String {
  if (rows.isEmpty()) return ""
  val headers = rows.first().keys.toList()
  return buildString {
    appendLine(headers.joinToString(",") { escapeCsvCell(it) })
    rows.forEach { row ->
      appendLine(headers.joinToString(",") { key -> escapeCsvCell(row[key]) })
    }
  }
}

/**
 * Normalizes delivery area and offer IDs to match BFC seed format (lowercase underscore).
 */
fun normalizeBfcSlugId(raw: String): String =
  raw.trim()
    .lowercase()
    .replace(Regex("[^a-z0-9_]+"), "_")
    .trim('_')

/**
 * Business-rule gate for rider-only order chat: active strictly while rider is assigned
 * and order is ON_THE_WAY (equivalent to OUT_FOR_DELIVERY).
 */
fun isRiderOrderChatOpen(status: String, riderAssigned: Boolean): Boolean =
  riderAssigned && status.equals("ON_THE_WAY", ignoreCase = true)

/**
 * Determines whether a customer can select Cash on Delivery based purely on backend-verified state.
 */
fun isCodOptionEnabled(isCodVerifiedFromBackend: Boolean, codBlocked: Boolean): Boolean =
  isCodVerifiedFromBackend && !codBlocked

/**
 * Formats integer PKR value cleanly for loyalty & verification labels.
 */
fun formatLoyaltyBadge(isPremium: Boolean, isCodVerified: Boolean, totalCoins: Int): String = when {
  isPremium -> "Premium • $totalCoins coins"
  isCodVerified -> "COD Verified • $totalCoins coins"
  else -> "Prepaid Only • $totalCoins coins"
}
