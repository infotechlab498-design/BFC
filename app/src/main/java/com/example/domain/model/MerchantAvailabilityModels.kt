package com.example.domain.model

import com.example.data.supabase.AvailabilityEvaluationDto
import com.example.data.supabase.BusinessDayScheduleDto
import com.example.data.supabase.BusinessHourIntervalDto
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

object PktAvailabilityHelper {
  val PKT_TIMEZONE: TimeZone = TimeZone.getTimeZone("Asia/Karachi")

  val DAY_NAMES = listOf(
    "Sunday",
    "Monday",
    "Tuesday",
    "Wednesday",
    "Thursday",
    "Friday",
    "Saturday",
  )

  val DAY_SHORT_NAMES = listOf("Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat")

  fun dayName(dayOfWeek: Int): String = DAY_NAMES.getOrElse(dayOfWeek) { "Day $dayOfWeek" }

  fun dayShortName(dayOfWeek: Int): String = DAY_SHORT_NAMES.getOrElse(dayOfWeek) { "D$dayOfWeek" }

  fun defaultEmptyWeek(): List<BusinessDayScheduleDto> = (0..6).map { day ->
    BusinessDayScheduleDto(dayOfWeek = day, isClosed = true, intervals = emptyList())
  }

  fun normalizeWeek(days: List<BusinessDayScheduleDto>): List<BusinessDayScheduleDto> {
    val byDay = days.associateBy { it.dayOfWeek }
    return (0..6).map { day ->
      byDay[day]?.let { existing ->
        existing.copy(
          intervals = existing.intervals.sortedBy { it.sortOrder }
        )
      } ?: BusinessDayScheduleDto(dayOfWeek = day, isClosed = true, intervals = emptyList())
    }
  }

  fun parseHhMmToMinutes(raw: String): Int? {
    val trimmed = raw.trim()
    val parts = trimmed.split(":")
    if (parts.size < 2) return null
    val hour = parts[0].toIntOrNull() ?: return null
    val minute = parts[1].toIntOrNull() ?: return null
    if (hour !in 0..23 || minute !in 0..59) return null
    return hour * 60 + minute
  }

  fun normalizeHhMm(raw: String): String? {
    val mins = parseHhMmToMinutes(raw) ?: return null
    val h = mins / 60
    val m = mins % 60
    return String.format(Locale.US, "%02d:%02d", h, m)
  }

  fun isOvernightInterval(opensAt: String, closesAt: String): Boolean {
    val openMin = parseHhMmToMinutes(opensAt) ?: return false
    val closeMin = parseHhMmToMinutes(closesAt) ?: return false
    return closeMin < openMin
  }

  fun formatMinutesAs12Hour(minutes: Int): String {
    val normalized = ((minutes % 1440) + 1440) % 1440
    val h24 = normalized / 60
    val m = normalized % 60
    val amPm = if (h24 < 12) "AM" else "PM"
    val h12 = when {
      h24 == 0 -> 12
      h24 > 12 -> h24 - 12
      else -> h24
    }
    return String.format(Locale.US, "%d:%02d %s", h12, m, amPm)
  }

  fun formatIntervalLabel(interval: BusinessHourIntervalDto): String {
    val openMin = parseHhMmToMinutes(interval.opensAt)
    val closeMin = parseHhMmToMinutes(interval.closesAt)
    if (openMin == null || closeMin == null) {
      return "${interval.opensAt} – ${interval.closesAt}"
    }
    val overnight = interval.isOvernight || closeMin < openMin
    val suffix = if (overnight) " (+1 day)" else ""
    return "${formatMinutesAs12Hour(openMin)} – ${formatMinutesAs12Hour(closeMin)}$suffix"
  }

  /**
   * Validates the 7-day weekly schedule before calling save_merchant_weekly_schedule.
   * Returns null when valid, or a clear user-facing error message.
   */
  fun validateWeeklySchedule(days: List<BusinessDayScheduleDto>): String? {
    val normalized = normalizeWeek(days)
    val spans = mutableListOf<Triple<Int, Int, String>>()

    for (day in normalized) {
      if (day.isClosed) continue
      if (day.intervals.isEmpty()) {
        return "${dayName(day.dayOfWeek)} is marked open and needs at least one time slot."
      }
      val dayOffset = day.dayOfWeek * 1440
      for (slot in day.intervals) {
        val openMin = parseHhMmToMinutes(slot.opensAt)
          ?: return "Invalid opening time '${slot.opensAt}' on ${dayName(day.dayOfWeek)} (use HH:mm)."
        val closeMin = parseHhMmToMinutes(slot.closesAt)
          ?: return "Invalid closing time '${slot.closesAt}' on ${dayName(day.dayOfWeek)} (use HH:mm)."
        if (openMin == closeMin) {
          return "Opening and closing times cannot be the same on ${dayName(day.dayOfWeek)}."
        }
        val overnight = closeMin < openMin || slot.isOvernight
        val start = dayOffset + openMin
        val end = dayOffset + closeMin + if (overnight) 1440 else 0
        if (end <= start) {
          return "Closing time must be after opening time on ${dayName(day.dayOfWeek)}."
        }
        val label = "${dayShortName(day.dayOfWeek)} ${formatIntervalLabel(slot)}"
        if (end > 7 * 1440) {
          // Split Saturday overnight spillover into [Saturday start..midnight) and [Sunday 00:00..end)
          spans.add(Triple(start, 7 * 1440, label))
          spans.add(Triple(0, end - 7 * 1440, label))
        } else {
          spans.add(Triple(start, end, label))
        }
      }
    }

    val sorted = spans.sortedBy { it.first }
    for (i in 0 until sorted.size - 1) {
      val current = sorted[i]
      val next = sorted[i + 1]
      if (current.second > next.first) {
        return "Schedule slots overlap: ${current.third} overlaps with ${next.third}."
      }
    }
    return null
  }

  fun parseIsoToDate(iso: String?): Date? {
    if (iso.isNullOrBlank()) return null
    val cleaned = iso.trim()
    val patterns = listOf(
      "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXX",
      "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
      "yyyy-MM-dd'T'HH:mm:ssXXX",
      "yyyy-MM-dd'T'HH:mm:ss'Z'",
      "yyyy-MM-dd'T'HH:mm:ss",
      "yyyy-MM-dd HH:mm:ssXXX",
    )
    for (pattern in patterns) {
      val parsed = runCatching {
        SimpleDateFormat(pattern, Locale.US).apply {
          timeZone = TimeZone.getTimeZone("UTC")
        }.parse(cleaned)
      }.getOrNull()
      if (parsed != null) return parsed
    }
    return null
  }

  fun formatPktTimestamp(iso: String?): String {
    val date = parseIsoToDate(iso) ?: return iso?.take(16)?.replace("T", " ").orEmpty()
    val fmt = SimpleDateFormat("EEE, dd MMM • hh:mm a 'PKT'", Locale.US).apply {
      timeZone = PKT_TIMEZONE
    }
    return fmt.format(date)
  }

  fun formatAvailabilityStatusLabel(
    eval: AvailabilityEvaluationDto,
    scheduleConfigured: Boolean,
  ): String = when (eval.currentStatus.uppercase()) {
    "OPEN", "FORCE_OPEN" -> if (eval.overrideType == "FORCE_OPEN") "Force Open (Admin)" else "Open for Orders"
    "PAUSED" -> "Temporarily Paused"
    "FORCE_CLOSED" -> "Force Closed (Admin)"
    "SCHEDULE_NOT_CONFIGURED" -> "Schedule Not Configured"
    "NOT_ACCEPTING_ORDERS" -> "Manual Toggle Off"
    "HOLIDAY_CLOSED" -> "Holiday / Special Closure"
    "ACCOUNT_INACTIVE" -> "Account Suspended"
    else -> if (!scheduleConfigured) "Schedule Not Configured" else "Closed Now"
  }
}
