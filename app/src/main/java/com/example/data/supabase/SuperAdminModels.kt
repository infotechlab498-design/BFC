package com.example.data.supabase

import androidx.compose.runtime.Immutable
import com.squareup.moshi.Json

// ---- Super Admin Navigation & Date Filters ----

enum class AdminSection(
  val title: String,
  val group: String,
  val phaseNote: String? = null,
) {
  OVERVIEW("Overview", "Command Center"),
  MERCHANTS("Merchants", "Operations"),
  MERCHANT_APPROVALS("Merchant Approvals", "Operations"),
  PRODUCTS("Products", "Catalog & Network"),
  PRICE_APPROVALS("Price Approvals", "Catalog & Network"),
  DEAL_APPROVALS("Deal Approvals", "Catalog & Network"),
  PLATFORM_PRICING("Platform Defaults", "Finance"),
  MERCHANT_CHARGES("Merchant Charges", "Finance"),
  PAYMENT_MANAGEMENT("Payment Accounts", "Finance"),
  DELIVERY_PRICING("Delivery Pricing", "Finance"),
  ORDERS("Orders", "Operations"),
  RIDERS("Riders", "Operations"),
  CUSTOMERS("Customers", "Operations"),
  FINANCE("Finance", "Finance"),
  COD_RECONCILIATION("COD Reconciliation", "Finance"),
  SETTLEMENTS("Settlements", "Finance"),
  EXPENSES("Expenses", "Finance"),
  CHATS("Chats & Support", "Communication"),
  CUSTOMER_REVIEWS("Customer Reviews", "Communication"),
  DELIVERY_AREAS("Delivery Areas", "Catalog & Network"),
  OFFERS("Offers & Promos", "Catalog & Network"),
  REPORTS("Reports", "Governance"),
  AUDIT_LOGS("Audit Logs", "Governance"),
  SETTINGS("Settings", "Governance"),
}

enum class AdminDateFilter(val label: String) {
  TODAY("Today"),
  YESTERDAY("Yesterday"),
  LAST_7_DAYS("Last 7 Days"),
  LAST_30_DAYS("Last 30 Days"),
  THIS_MONTH("This Month"),
  PREVIOUS_MONTH("Prev Month"),
  CUSTOM("Custom"),
}

// ---- RPC Request / Response DTOs ----

data class RpcAdminMetricsRequest(
  @Json(name = "p_start") val startIso: String,
  @Json(name = "p_end") val endIso: String,
)

data class AdminTrendPointDto(
  @Json(name = "day_date") val dayDate: String = "",
  val label: String = "",
  val orders: Int = 0,
  @Json(name = "gmv_pkr") val gmvPkr: Long = 0L,
  @Json(name = "profit_pkr") val profitPkr: Long = 0L,
)

data class AdminMerchantRankDto(
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "public_display_label") val publicDisplayLabel: String = "",
  @Json(name = "orders_count") val ordersCount: Int = 0,
  @Json(name = "gmv_pkr") val gmvPkr: Long = 0L,
  @Json(name = "profit_pkr") val profitPkr: Long = 0L,
)

data class AdminProductRankDto(
  @Json(name = "product_id") val productId: String = "",
  @Json(name = "product_name") val productName: String = "",
  @Json(name = "qty_sold") val qtySold: Int = 0,
  @Json(name = "revenue_pkr") val revenuePkr: Long = 0L,
)

data class AdminRiderRankDto(
  @Json(name = "rider_id") val riderId: String = "",
  @Json(name = "rider_code") val riderCode: String = "",
  @Json(name = "full_name") val fullName: String = "",
  @Json(name = "is_online") val isOnline: Boolean = false,
  @Json(name = "delivered_count") val deliveredCount: Int = 0,
  @Json(name = "active_count") val activeCount: Int = 0,
)

data class AdminRecentOrderDto(
  @Json(name = "order_uuid") val orderUuid: String = "",
  @Json(name = "order_code") val orderCode: String = "",
  @Json(name = "customer_name") val customerName: String = "",
  @Json(name = "merchant_display_label") val merchantDisplayLabel: String = "",
  val status: String = "",
  @Json(name = "payment_status") val paymentStatus: String = "",
  @Json(name = "total_pkr") val totalPkr: Int = 0,
  @Json(name = "created_label") val createdLabel: String = "",
)

data class AdminComplaintSummaryDto(
  val id: String = "",
  @Json(name = "order_code") val orderCode: String = "",
  val subject: String = "",
  val severity: String = "MEDIUM",
  val status: String = "OPEN",
  @Json(name = "created_label") val createdLabel: String = "",
)

@Immutable
data class AdminDashboardMetricsDto(
  @Json(name = "total_merchants") val totalMerchants: Int = 0,
  @Json(name = "active_merchants") val activeMerchants: Int = 0,
  @Json(name = "suspended_merchants") val suspendedMerchants: Int = 0,
  @Json(name = "pending_applications") val pendingApplications: Int = 0,
  @Json(name = "total_customers") val totalCustomers: Int = 0,
  @Json(name = "total_riders") val totalRiders: Int = 0,
  @Json(name = "active_riders") val activeRiders: Int = 0,
  @Json(name = "pending_price_approvals") val pendingPriceApprovals: Int = 0,
  @Json(name = "open_complaints") val openComplaints: Int = 0,
  @Json(name = "total_orders") val totalOrders: Int = 0,
  @Json(name = "new_orders") val newOrders: Int = 0,
  @Json(name = "processing_orders") val processingOrders: Int = 0,
  @Json(name = "out_for_delivery_orders") val outForDeliveryOrders: Int = 0,
  @Json(name = "delivered_orders") val deliveredOrders: Int = 0,
  @Json(name = "cancelled_orders") val cancelledOrders: Int = 0,
  @Json(name = "gross_order_value_pkr") val grossOrderValuePkr: Long = 0L,
  @Json(name = "bfc_commission_revenue_pkr") val bfcCommissionRevenuePkr: Long = 0L,
  @Json(name = "delivery_revenue_pkr") val deliveryRevenuePkr: Long = 0L,
  @Json(name = "operational_expenses_pkr") val operationalExpensesPkr: Long = 0L,
  @Json(name = "net_bfc_profit_pkr") val netBfcProfitPkr: Long = 0L,
  @Json(name = "outstanding_merchant_settlements_pkr") val outstandingMerchantSettlementsPkr: Long = 0L,
  @Json(name = "daily_trends") val dailyTrends: List<AdminTrendPointDto> = emptyList(),
  @Json(name = "top_merchants") val topMerchants: List<AdminMerchantRankDto> = emptyList(),
  @Json(name = "top_products") val topProducts: List<AdminProductRankDto> = emptyList(),
  @Json(name = "rider_performance") val riderPerformance: List<AdminRiderRankDto> = emptyList(),
  @Json(name = "recent_orders") val recentOrders: List<AdminRecentOrderDto> = emptyList(),
  @Json(name = "recent_complaints") val recentComplaints: List<AdminComplaintSummaryDto> = emptyList(),
)

@Immutable
data class AdminAuditLogDto(
  val id: String = "",
  @Json(name = "actor_uid") val actorUid: String? = null,
  @Json(name = "actor_role") val actorRole: String? = null,
  val action: String = "",
  @Json(name = "target_table") val targetTable: String = "",
  @Json(name = "target_id") val targetId: String = "",
  val reason: String? = null,
  @Json(name = "reference_id") val referenceId: String? = null,
  @Json(name = "created_at") val createdAt: String = "",
)

// ---- Phase B: Merchant Management & Onboarding DTOs ----

@Immutable
data class AdminMerchantRowDto(
  val id: String = "",
  val name: String = "",
  @Json(name = "public_display_label") val publicDisplayLabel: String = "",
  @Json(name = "owner_name") val ownerName: String = "",
  val description: String = "",
  val address: String = "",
  val lat: Double = 33.6261,
  val lng: Double = 73.0714,
  @Json(name = "max_delivery_radius_km") val maxDeliveryRadiusKm: Double = 8.0,
  @Json(name = "avg_prep_minutes") val avgPrepMinutes: Int = 25,
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "is_open_now") val isOpenNow: Boolean = false,
  @Json(name = "accepting_orders") val acceptingOrders: Boolean = true,
  @Json(name = "schedule_configured") val scheduleConfigured: Boolean = false,
  @Json(name = "paused_until") val pausedUntil: String? = null,
  @Json(name = "pause_reason") val pauseReason: String = "",
  @Json(name = "availability_status") val availabilityStatus: String = "CLOSED",
  @Json(name = "availability_reason") val availabilityReason: String = "",
  @Json(name = "next_open_at") val nextOpenAt: String? = null,
  @Json(name = "next_close_at") val nextCloseAt: String? = null,
  val status: String = "ACTIVE",
  @Json(name = "default_delivery_fee_pkr") val defaultDeliveryFeePkr: Int = 100,
  @Json(name = "commission_rate_bps") val commissionRateBps: Int = 1500,
  @Json(name = "commission_notes") val commissionNotes: String = "",
  @Json(name = "opening_time_label") val openingTimeLabel: String = "11:00 AM",
  @Json(name = "closing_time_label") val closingTimeLabel: String = "01:00 AM",
  @Json(name = "logo_url") val logoUrl: String? = null,
  @Json(name = "cover_image_url") val coverImageUrl: String? = null,
  @Json(name = "contact_phone") val contactPhone: String = "",
  @Json(name = "base_delivery_expense_pkr") val baseDeliveryExpensePkr: Int = 60,
  @Json(name = "extra_per_km_expense_pkr") val extraPerKmExpensePkr: Int = 15,
  @Json(name = "variable_ops_cost_pkr") val variableOpsCostPkr: Int = 10,
  @Json(name = "area_ids") val areaIds: List<String> = emptyList(),
  @Json(name = "active_orders_count") val activeOrdersCount: Int = 0,
  @Json(name = "delivered_orders_count") val deliveredOrdersCount: Int = 0,
  @Json(name = "total_gmv_pkr") val totalGmvPkr: Long = 0L,
  @Json(name = "total_commission_pkr") val totalCommissionPkr: Long = 0L,
  @Json(name = "outstanding_settlement_pkr") val outstandingSettlementPkr: Long = 0L,
  @Json(name = "open_complaints_count") val openComplaintsCount: Int = 0,
  @Json(name = "owner_email") val ownerEmail: String? = null,
)

@Immutable
data class AdminMerchantDetailStatsDto(
  @Json(name = "recent_orders") val recentOrders: List<AdminRecentOrderDto> = emptyList(),
  val complaints: List<AdminComplaintSummaryDto> = emptyList(),
)

@Immutable
data class AdminApprovalHistoryEntryDto(
  val decision: String = "",
  val notes: String = "",
  @Json(name = "by_uid") val byUid: String? = null,
  val at: String = "",
)

@Immutable
data class AdminOnboardingAppDto(
  val id: String = "",
  @Json(name = "applicant_uid") val applicantUid: String = "",
  @Json(name = "kitchen_name") val kitchenName: String = "",
  val city: String = "",
  @Json(name = "area_name") val areaName: String = "",
  val address: String = "",
  @Json(name = "contact_phone") val contactPhone: String = "",
  val notes: String = "",
  val status: String = "PENDING",
  @Json(name = "admin_notes") val adminNotes: String? = null,
  @Json(name = "approval_history") val approvalHistory: List<AdminApprovalHistoryEntryDto> = emptyList(),
  @Json(name = "reviewed_at") val reviewedAt: String? = null,
  @Json(name = "created_at") val createdAt: String = "",
)

data class RpcAdminListMerchantsRequest(
  @Json(name = "p_search") val search: String? = null,
  @Json(name = "p_status") val status: String? = null,
  @Json(name = "p_area_id") val areaId: String? = null,
  @Json(name = "p_limit") val limit: Int = 25,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcAdminUpdateMerchantRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
  @Json(name = "p_name") val name: String,
  @Json(name = "p_public_display_label") val publicDisplayLabel: String,
  @Json(name = "p_owner_name") val ownerName: String,
  @Json(name = "p_description") val description: String,
  @Json(name = "p_address") val address: String,
  @Json(name = "p_lat") val lat: Double,
  @Json(name = "p_lng") val lng: Double,
  @Json(name = "p_max_radius_km") val maxRadiusKm: Double,
  @Json(name = "p_avg_prep_minutes") val avgPrepMinutes: Int,
  @Json(name = "p_contact_phone") val contactPhone: String,
  @Json(name = "p_default_delivery_fee_pkr") val defaultDeliveryFeePkr: Int,
  @Json(name = "p_commission_rate_bps") val commissionRateBps: Int,
  @Json(name = "p_commission_notes") val commissionNotes: String,
  @Json(name = "p_opening_time_label") val openingTimeLabel: String,
  @Json(name = "p_closing_time_label") val closingTimeLabel: String,
  @Json(name = "p_area_ids") val areaIds: List<String>,
  @Json(name = "p_reason") val reason: String = "Admin merchant profile update",
)

data class RpcAdminSetMerchantStatusRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
  @Json(name = "p_status") val status: String,
  @Json(name = "p_reason") val reason: String,
)

data class RpcAdminMerchantDetailRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
)

data class RpcAdminReviewOnboardingRequest(
  @Json(name = "p_request_id") val requestId: String,
  @Json(name = "p_decision") val decision: String,
  @Json(name = "p_admin_notes") val adminNotes: String,
)

data class EdgeCreateMerchantRequest(
  @Json(name = "business_name") val businessName: String,
  @Json(name = "owner_name") val ownerName: String,
  val email: String,
  val phone: String = "",
  val password: String,
  val address: String,
  val description: String = "",
  val lat: Double = 33.6261,
  val lng: Double = 73.0714,
  @Json(name = "max_radius_km") val maxRadiusKm: Double = 8.0,
  @Json(name = "avg_prep_minutes") val avgPrepMinutes: Int = 25,
  @Json(name = "default_delivery_fee_pkr") val defaultDeliveryFeePkr: Int = 100,
  @Json(name = "commission_rate_bps") val commissionRateBps: Int = 1500,
  @Json(name = "commission_notes") val commissionNotes: String = "",
  @Json(name = "opening_time_label") val openingTimeLabel: String = "11:00 AM",
  @Json(name = "closing_time_label") val closingTimeLabel: String = "01:00 AM",
  @Json(name = "area_ids") val areaIds: List<String> = emptyList(),
  @Json(name = "enable_initial_catalog") val enableInitialCatalog: Boolean = true,
)

data class EdgeCreateMerchantResponse(
  @Json(name = "merchant_id") val merchantId: String? = null,
  @Json(name = "owner_uid") val ownerUid: String? = null,
  val email: String? = null,
  val status: String? = null,
  val message: String? = null,
  val error: String? = null,
)

data class EdgeAdminResetPasswordRequest(
  val email: String,
  @Json(name = "new_password") val newPassword: String? = null,
  val reason: String = "Admin password reset",
)

data class EdgeMessageResponse(
  val message: String? = null,
  val error: String? = null,
)

// ---- Phase C: Products, Categories & Supply Price Approvals DTOs ----

val BFC_IMAGE_KEY_PRESETS = listOf(
  "PIZZA_TIKKA", "PIZZA_FAJITA", "PIZZA_MALAI", "PIZZA_PEPPERONI",
  "PIZZA_SUPREME", "PIZZA_CHEESE", "PIZZA_VEGGIE", "PIZZA_KABAB",
  "PIZZA_CROWN_CRUST", "PIZZA_STUFFED_CRUST", "PIZZA_ROYAL_CRUST", "PIZZA_HAWAIIAN",
  "PIZZA_SPICY", "PIZZA_M24", "PIZZA_SANDWICH", "CALZONE",
  "BURGER_ZINGER", "BURGER_ZINGER_CHEESE", "BURGER_PATTY",
  "FRIES_MEDIUM", "FRIES_LARGE", "LOADED_FRIES", "NUGGETS", "DEAL_COMBO",
  "DRINK_PEPSI", "DRINK_7UP", "DRINK_MIRINDA", "DRINK_MINT_MARGARITA", "DRINK_WATER",
)

@Immutable
data class AdminCategoryRowDto(
  val id: String = "",
  val name: String = "",
  val subtitle: String = "",
  @Json(name = "image_key") val imageKey: String = "PIZZA_TIKKA",
  @Json(name = "image_url") val imageUrl: String? = null,
  @Json(name = "sort_order") val sortOrder: Int = 0,
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "total_products_count") val totalProductsCount: Int = 0,
  @Json(name = "active_products_count") val activeProductsCount: Int = 0,
)

@Immutable
data class AdminAreaPriceOverrideDto(
  @Json(name = "area_id") val areaId: String = "",
  @Json(name = "area_name") val areaName: String = "",
  @Json(name = "standard_price_pkr") val standardPricePkr: Int? = null,
  @Json(name = "half_price_pkr") val halfPricePkr: Int? = null,
  @Json(name = "full_price_pkr") val fullPricePkr: Int? = null,
)

@Immutable
data class AdminProductRowDto(
  val id: String = "",
  @Json(name = "category_id") val categoryId: String = "",
  @Json(name = "category_name") val categoryName: String = "",
  val name: String = "",
  val description: String = "",
  @Json(name = "image_key") val imageKey: String = "PIZZA_TIKKA",
  @Json(name = "image_url") val imageUrl: String? = null,
  @Json(name = "base_retail_price_pkr") val baseRetailPricePkr: Int = 0,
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
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "sort_order") val sortOrder: Int = 0,
  @Json(name = "approved_merchants_count") val approvedMerchantsCount: Int = 0,
  @Json(name = "pending_approvals_count") val pendingApprovalsCount: Int = 0,
  @Json(name = "area_overrides") val areaOverrides: List<AdminAreaPriceOverrideDto> = emptyList(),
  @Json(name = "gallery_images") val galleryImages: List<ProductGalleryImageDto> = emptyList(),
)

@Immutable
data class AdminSupplyVariantDto(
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
  @Json(name = "applied_markup_percent") val appliedMarkupPercent: Double? = null,
  @Json(name = "approved_markup_amount_pkr") val approvedMarkupAmountPkr: Double? = null,
  @Json(name = "approved_customer_price_pkr") val approvedCustomerPricePkr: Double? = null,
  @Json(name = "preview_markup_amount_pkr") val previewMarkupAmountPkr: Double? = null,
  @Json(name = "preview_customer_price_pkr") val previewCustomerPricePkr: Double? = null,
  @Json(name = "approval_status") val approvalStatus: String = "PENDING",
  @Json(name = "has_pending_change") val hasPendingChange: Boolean = false,
  @Json(name = "rejection_reason") val rejectionReason: String? = null,
  @Json(name = "variant_version") val variantVersion: Int = 1,
)

@Immutable
data class AdminSupplyPriceRowDto(
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "product_id") val productId: String = "",
  @Json(name = "product_name") val productName: String = "",
  @Json(name = "base_retail_price_pkr") val baseRetailPricePkr: Int = 0,
  @Json(name = "half_retail_price_pkr") val halfRetailPricePkr: Int? = null,
  @Json(name = "full_retail_price_pkr") val fullRetailPricePkr: Int? = null,
  @Json(name = "approved_supply_standard_pkr") val approvedSupplyStandardPkr: Int? = null,
  @Json(name = "approved_supply_half_pkr") val approvedSupplyHalfPkr: Int? = null,
  @Json(name = "approved_supply_full_pkr") val approvedSupplyFullPkr: Int? = null,
  @Json(name = "pending_supply_standard_pkr") val pendingSupplyStandardPkr: Int? = null,
  @Json(name = "pending_supply_half_pkr") val pendingSupplyHalfPkr: Int? = null,
  @Json(name = "pending_supply_full_pkr") val pendingSupplyFullPkr: Int? = null,
  @Json(name = "approval_status") val approvalStatus: String = "PENDING",
  @Json(name = "has_pending_price_change") val hasPendingPriceChange: Boolean = false,
  @Json(name = "is_available") val isAvailable: Boolean = true,
  @Json(name = "is_out_of_stock_today") val isOutOfStockToday: Boolean = false,
  @Json(name = "rejection_reason") val rejectionReason: String? = null,
  @Json(name = "submitted_label") val submittedLabel: String = "",
  @Json(name = "updated_label") val updatedLabel: String = "",
  @Json(name = "approved_base_std_pkr") val approvedBaseStdPkr: Double? = null,
  @Json(name = "approved_base_half_pkr") val approvedBaseHalfPkr: Double? = null,
  @Json(name = "approved_base_full_pkr") val approvedBaseFullPkr: Double? = null,
  @Json(name = "pending_base_std_pkr") val pendingBaseStdPkr: Double? = null,
  @Json(name = "pending_base_half_pkr") val pendingBaseHalfPkr: Double? = null,
  @Json(name = "pending_base_full_pkr") val pendingBaseFullPkr: Double? = null,
  @Json(name = "current_platform_markup_percent") val currentPlatformMarkupPercent: Double? = null,
  @Json(name = "applied_markup_percent") val appliedMarkupPercent: Double? = null,
  @Json(name = "approved_markup_std_pkr") val approvedMarkupStdPkr: Double? = null,
  @Json(name = "approved_customer_std_pkr") val approvedCustomerStdPkr: Double? = null,
  @Json(name = "approved_customer_half_pkr") val approvedCustomerHalfPkr: Double? = null,
  @Json(name = "approved_customer_full_pkr") val approvedCustomerFullPkr: Double? = null,
  @Json(name = "preview_markup_amount_std_pkr") val previewMarkupAmountStdPkr: Double? = null,
  @Json(name = "preview_customer_price_std_pkr") val previewCustomerPriceStdPkr: Double? = null,
  @Json(name = "preview_customer_price_half_pkr") val previewCustomerPriceHalfPkr: Double? = null,
  @Json(name = "preview_customer_price_full_pkr") val previewCustomerPriceFullPkr: Double? = null,
  @Json(name = "price_version") val priceVersion: Int? = null,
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
  val variants: List<AdminSupplyVariantDto> = emptyList(),
)

@Immutable
data class AdminPriceHistoryRowDto(
  val id: String = "",
  val type: String = "",
  @Json(name = "product_id") val productId: String = "",
  @Json(name = "product_name") val productName: String = "",
  @Json(name = "merchant_id") val merchantId: String? = null,
  @Json(name = "merchant_name") val merchantName: String? = null,
  @Json(name = "area_id") val areaId: String? = null,
  @Json(name = "area_name") val areaName: String? = null,
  @Json(name = "standard_price_pkr") val standardPricePkr: Int? = null,
  @Json(name = "half_price_pkr") val halfPricePkr: Int? = null,
  @Json(name = "full_price_pkr") val fullPricePkr: Int? = null,
  @Json(name = "is_active") val isActive: Boolean = true,
  @Json(name = "effective_label") val effectiveLabel: String = "",
)

data class RpcAdminUpsertCategoryRequest(
  @Json(name = "p_id") val id: String,
  @Json(name = "p_name") val name: String,
  @Json(name = "p_subtitle") val subtitle: String,
  @Json(name = "p_image_key") val imageKey: String,
  @Json(name = "p_image_url") val imageUrl: String? = null,
  @Json(name = "p_sort_order") val sortOrder: Int = 0,
  @Json(name = "p_is_active") val isActive: Boolean = true,
  @Json(name = "p_reason") val reason: String = "Admin category update",
)

data class RpcAdminListProductsRequest(
  @Json(name = "p_search") val search: String? = null,
  @Json(name = "p_category_id") val categoryId: String? = null,
  @Json(name = "p_include_inactive") val includeInactive: Boolean = true,
  @Json(name = "p_limit") val limit: Int = 40,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcAdminUpsertProductRequest(
  @Json(name = "p_id") val id: String,
  @Json(name = "p_category_id") val categoryId: String,
  @Json(name = "p_name") val name: String,
  @Json(name = "p_description") val description: String,
  @Json(name = "p_image_key") val imageKey: String,
  @Json(name = "p_image_url") val imageUrl: String? = null,
  @Json(name = "p_base_retail_price_pkr") val baseRetailPricePkr: Int,
  @Json(name = "p_original_retail_price_pkr") val originalRetailPricePkr: Int? = null,
  @Json(name = "p_half_retail_price_pkr") val halfRetailPricePkr: Int? = null,
  @Json(name = "p_full_retail_price_pkr") val fullRetailPricePkr: Int? = null,
  @Json(name = "p_prep_minutes_label") val prepMinutesLabel: String = "20-25 min",
  @Json(name = "p_is_available") val isAvailable: Boolean = true,
  @Json(name = "p_is_popular") val isPopular: Boolean = false,
  @Json(name = "p_is_best_seller") val isBestSeller: Boolean = false,
  @Json(name = "p_is_recommended") val isRecommended: Boolean = false,
  @Json(name = "p_badge_label") val badgeLabel: String? = null,
  @Json(name = "p_spice_level") val spiceLevel: Int = 0,
  @Json(name = "p_is_active") val isActive: Boolean = true,
  @Json(name = "p_sort_order") val sortOrder: Int = 0,
  @Json(name = "p_reason") val reason: String = "Admin product update",
)

data class RpcAdminSetAreaOverrideRequest(
  @Json(name = "p_area_id") val areaId: String,
  @Json(name = "p_product_id") val productId: String,
  @Json(name = "p_standard_price_pkr") val standardPricePkr: Int? = null,
  @Json(name = "p_half_price_pkr") val halfPricePkr: Int? = null,
  @Json(name = "p_full_price_pkr") val fullPricePkr: Int? = null,
  @Json(name = "p_is_active") val isActive: Boolean = true,
  @Json(name = "p_reason") val reason: String = "Area retail price override",
)

data class RpcAdminListSupplyPricesRequest(
  @Json(name = "p_filter_status") val filterStatus: String = "PENDING",
  @Json(name = "p_limit") val limit: Int = 50,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcAdminReviewSupplyPriceRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
  @Json(name = "p_product_id") val productId: String,
  @Json(name = "p_approve") val approve: Boolean,
  @Json(name = "p_reason") val reason: String = "",
)

data class RpcAdminPriceHistoryRequest(
  @Json(name = "p_product_id") val productId: String? = null,
  @Json(name = "p_merchant_id") val merchantId: String? = null,
  @Json(name = "p_limit") val limit: Int = 40,
)

fun formatPkrLong(amount: Long): String {
  val negative = amount < 0
  val digits = kotlin.math.abs(amount).toString()
  val formatted = buildString {
    var count = 0
    for (i in digits.length - 1 downTo 0) {
      if (count > 0 && count % 3 == 0) append(',')
      append(digits[i])
      count++
    }
  }.reversed()
  return if (negative) "-Rs. $formatted" else "Rs. $formatted"
}

fun formatCommissionPercent(bps: Int): String {
  val whole = bps / 100
  val frac = bps % 100
  return if (frac == 0) "$whole%" else String.format(java.util.Locale.US, "%.2f%%", bps / 100.0)
}
