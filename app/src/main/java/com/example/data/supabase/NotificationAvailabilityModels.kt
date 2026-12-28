package com.example.data.supabase

import androidx.compose.runtime.Immutable
import com.squareup.moshi.Json

// ---- Push Tokens & Real-Time Notification Center DTOs ----

data class RpcRegisterPushTokenRequest(
  @Json(name = "p_fcm_token") val fcmToken: String,
  @Json(name = "p_platform") val platform: String = "ANDROID",
  @Json(name = "p_device_id") val deviceId: String? = null,
  @Json(name = "p_app_version") val appVersion: String? = null,
)

data class RpcDeactivatePushTokenRequest(
  @Json(name = "p_fcm_token") val fcmToken: String? = null,
  @Json(name = "p_device_id") val deviceId: String? = null,
)

data class RpcListMyNotificationsRequest(
  @Json(name = "p_category") val category: String? = null,
  @Json(name = "p_unread_only") val unreadOnly: Boolean = false,
  @Json(name = "p_limit") val limit: Int = 50,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class RpcMarkNotificationReadRequest(
  @Json(name = "p_notification_id") val notificationId: String,
)

data class RpcMarkAllNotificationsReadRequest(
  @Json(name = "p_category") val category: String? = null,
)

data class RpcAdminNotificationCenterRequest(
  @Json(name = "p_category") val category: String? = null,
  @Json(name = "p_unread_only") val unreadOnly: Boolean = false,
  @Json(name = "p_limit") val limit: Int = 50,
)

data class RpcCheckUnacknowledgedOrdersRequest(
  @Json(name = "p_timeout_minutes") val timeoutMinutes: Int = 5,
)

@Immutable
data class NotificationCenterResponseDto(
  @Json(name = "unread_count") val unreadCount: Int = 0,
  @Json(name = "urgent_unread_count") val urgentUnreadCount: Int = 0,
  val items: List<SupabaseNotificationDto> = emptyList(),
  @Json(name = "unacknowledged_orders_count") val unacknowledgedOrdersCount: Int = 0,
  @Json(name = "availability_holds_count") val availabilityHoldsCount: Int = 0,
  @Json(name = "awaiting_payment_count") val awaitingPaymentCount: Int = 0,
  @Json(name = "awaiting_approval_count") val awaitingApprovalCount: Int = 0,
)

@Immutable
data class UnacknowledgedOrdersCheckDto(
  @Json(name = "timeout_minutes") val timeoutMinutes: Int = 5,
  @Json(name = "unacknowledged_count") val unacknowledgedCount: Int = 0,
  val orders: List<Map<String, Any?>> = emptyList(),
)

// ---- Admin Dispatch Revalidation / Reassignment Result ----

@Immutable
data class AdminDispatchResultDto(
  val dispatched: Boolean = false,
  val reassigned: Boolean = false,
  val status: String = "AWAITING_ADMIN_APPROVAL",
  @Json(name = "merchant_id") val merchantId: String? = null,
  @Json(name = "merchant_label") val merchantLabel: String? = null,
  @Json(name = "old_merchant_id") val oldMerchantId: String? = null,
  @Json(name = "availability_hold_reason") val availabilityHoldReason: String? = null,
  @Json(name = "next_available_at") val nextAvailableAt: String? = null,
  val message: String = "",
)

// ---- Merchant Availability & Business Hours DTOs ----

@Immutable
data class AvailabilityEvaluationDto(
  @Json(name = "is_available") val isAvailable: Boolean = false,
  @Json(name = "current_status") val currentStatus: String = "CLOSED",
  @Json(name = "availability_reason") val availabilityReason: String = "",
  @Json(name = "next_open_at") val nextOpenAt: String? = null,
  @Json(name = "next_close_at") val nextCloseAt: String? = null,
  val timezone: String = "Asia/Karachi",
  @Json(name = "evaluated_at") val evaluatedAt: String? = null,
  @Json(name = "override_type") val overrideType: String? = null,
  @Json(name = "override_reason") val overrideReason: String? = null,
  @Json(name = "override_ends_at") val overrideEndsAt: String? = null,
  @Json(name = "paused_until") val pausedUntil: String? = null,
)

@Immutable
data class BusinessHourIntervalDto(
  val id: String? = null,
  @Json(name = "opens_at") val opensAt: String = "11:00",
  @Json(name = "closes_at") val closesAt: String = "23:00",
  @Json(name = "is_overnight") val isOvernight: Boolean = false,
  @Json(name = "sort_order") val sortOrder: Int = 0,
)

@Immutable
data class BusinessDayScheduleDto(
  @Json(name = "day_of_week") val dayOfWeek: Int = 0,
  @Json(name = "is_closed") val isClosed: Boolean = true,
  val intervals: List<BusinessHourIntervalDto> = emptyList(),
)

@Immutable
data class MerchantSpecialHoursDto(
  val id: String = "",
  @Json(name = "special_date") val specialDate: String = "",
  @Json(name = "is_closed") val isClosed: Boolean = true,
  @Json(name = "opens_at") val opensAt: String? = null,
  @Json(name = "closes_at") val closesAt: String? = null,
  @Json(name = "is_overnight") val isOvernight: Boolean = false,
  val label: String = "",
)

@Immutable
data class MerchantAvailabilityOverrideDto(
  val id: String = "",
  @Json(name = "override_type") val overrideType: String = "",
  @Json(name = "starts_at") val startsAt: String? = null,
  @Json(name = "ends_at") val endsAt: String? = null,
  val reason: String = "",
  @Json(name = "created_by_role") val createdByRole: String = "",
  @Json(name = "created_at") val createdAt: String? = null,
)

@Immutable
data class MerchantAvailabilityStateDto(
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "public_display_label") val publicDisplayLabel: String = "",
  val status: String = "ACTIVE",
  @Json(name = "accepting_orders") val acceptingOrders: Boolean = true,
  @Json(name = "schedule_configured") val scheduleConfigured: Boolean = false,
  @Json(name = "paused_until") val pausedUntil: String? = null,
  @Json(name = "pause_reason") val pauseReason: String? = null,
  val timezone: String = "Asia/Karachi",
  val evaluation: AvailabilityEvaluationDto = AvailabilityEvaluationDto(),
  @Json(name = "weekly_schedule") val weeklySchedule: List<BusinessDayScheduleDto> = emptyList(),
  @Json(name = "special_hours") val specialHours: List<MerchantSpecialHoursDto> = emptyList(),
  @Json(name = "active_overrides") val activeOverrides: List<MerchantAvailabilityOverrideDto> = emptyList(),
)

@Immutable
data class PublicServiceAvailabilityDto(
  @Json(name = "area_id") val areaId: String = "",
  @Json(name = "area_name") val areaName: String? = null,
  @Json(name = "is_service_available") val isServiceAvailable: Boolean = true,
  val reason: String = "OPEN",
  @Json(name = "next_available_at") val nextAvailableAt: String? = null,
  val timezone: String = "Asia/Karachi",
  val message: String = "",
)

@Immutable
data class AdminMerchantAvailabilityOverviewDto(
  @Json(name = "merchant_id") val merchantId: String = "",
  val name: String = "",
  val status: String = "ACTIVE",
  @Json(name = "accepting_orders") val acceptingOrders: Boolean = true,
  @Json(name = "schedule_configured") val scheduleConfigured: Boolean = false,
  @Json(name = "paused_until") val pausedUntil: String? = null,
  @Json(name = "pause_reason") val pauseReason: String? = null,
  val evaluation: AvailabilityEvaluationDto = AvailabilityEvaluationDto(),
)

data class RpcGetMerchantAvailabilityRequest(
  @Json(name = "p_merchant_id") val merchantId: String? = null,
)

data class RpcSaveMerchantWeeklyScheduleRequest(
  @Json(name = "p_days") val days: List<BusinessDayScheduleDto>,
  @Json(name = "p_merchant_id") val merchantId: String? = null,
)

data class RpcCopyMerchantDayScheduleRequest(
  @Json(name = "p_source_day") val sourceDay: Int,
  @Json(name = "p_target_days") val targetDays: List<Int>,
  @Json(name = "p_merchant_id") val merchantId: String? = null,
)

data class RpcSetMerchantAcceptingOrdersRequest(
  @Json(name = "p_accepting") val accepting: Boolean,
  @Json(name = "p_merchant_id") val merchantId: String? = null,
)

data class RpcSetMerchantTemporaryPauseRequest(
  @Json(name = "p_pause_minutes") val pauseMinutes: Int? = null,
  @Json(name = "p_reason") val reason: String = "",
  @Json(name = "p_resume") val resume: Boolean = false,
  @Json(name = "p_merchant_id") val merchantId: String? = null,
)

data class RpcSetMerchantAvailabilityOverrideRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
  @Json(name = "p_override_type") val overrideType: String,
  @Json(name = "p_duration_minutes") val durationMinutes: Int? = null,
  @Json(name = "p_reason") val reason: String = "",
)

data class RpcUpsertMerchantSpecialHoursRequest(
  @Json(name = "p_special_date") val specialDate: String,
  @Json(name = "p_is_closed") val isClosed: Boolean,
  @Json(name = "p_opens_at") val opensAt: String? = null,
  @Json(name = "p_closes_at") val closesAt: String? = null,
  @Json(name = "p_is_overnight") val isOvernight: Boolean = false,
  @Json(name = "p_label") val label: String = "",
  @Json(name = "p_merchant_id") val merchantId: String? = null,
)

data class RpcDeleteMerchantSpecialHoursRequest(
  @Json(name = "p_special_id") val specialId: String,
)

data class RpcPublicServiceAvailabilityRequest(
  @Json(name = "p_area_id") val areaId: String,
)
