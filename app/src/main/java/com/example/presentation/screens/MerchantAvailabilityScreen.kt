package com.example.presentation.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.EventBusy
import androidx.compose.material.icons.filled.PauseCircle
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.data.supabase.BusinessDayScheduleDto
import com.example.data.supabase.BusinessHourIntervalDto
import com.example.domain.model.PktAvailabilityHelper
import com.example.presentation.state.BfcUiState
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcOrangeSoft
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcSuccessSoft
import com.example.ui.theme.BfcWhite
import com.example.ui.theme.currentResponsive

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MerchantAvailabilityScreen(
  uiState: BfcUiState,
  onBack: () -> Unit,
  onRefresh: () -> Unit,
  onSaveWeeklySchedule: (List<BusinessDayScheduleDto>) -> Unit,
  onCopyDaySchedule: (sourceDay: Int, targetDays: List<Int>) -> Unit,
  onSetAcceptingOrders: (Boolean) -> Unit,
  onPauseOrders: (minutes: Int, reason: String) -> Unit,
  onResumeOrders: () -> Unit,
  onUpsertSpecialHours: (date: String, isClosed: Boolean, opensAt: String?, closesAt: String?, isOvernight: Boolean, label: String) -> Unit,
  onDeleteSpecialHours: (specialId: String) -> Unit,
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)

  val resp = currentResponsive()
  val state = uiState.merchantAvailability
  var draftWeek by remember(state?.weeklySchedule) {
    mutableStateOf(
      if (state?.weeklySchedule.isNullOrEmpty()) {
        PktAvailabilityHelper.defaultEmptyWeek()
      } else {
        PktAvailabilityHelper.normalizeWeek(state!!.weeklySchedule)
      }
    )
  }

  var addSlotTargetDay by remember { mutableStateOf<Int?>(null) }
  var copySourceDay by remember { mutableStateOf<Int?>(null) }
  var showCustomPauseDialog by remember { mutableStateOf(false) }
  var showSpecialHoursDialog by remember { mutableStateOf(false) }

  LaunchedEffect(state) {
    if (state == null && !uiState.isAvailabilityBusy) {
      onRefresh()
    }
  }

  val validationError = remember(draftWeek) {
    PktAvailabilityHelper.validateWeeklySchedule(draftWeek)
  }

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground)
      .navigationBarsPadding()
      .testTag("merchant_availability_screen"),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    Surface(color = BfcWhite, shadowElevation = 2.dp, modifier = Modifier.fillMaxWidth()) {
      Row(
        modifier = Modifier
          .fillMaxWidth()
          .padding(horizontal = 8.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
      ) {
        IconButton(
          onClick = onBack,
          modifier = Modifier.testTag("merchant_availability_back_button"),
        ) {
          Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back to dashboard", tint = BfcCharcoal)
        }
        Column(modifier = Modifier.weight(1f)) {
          Text(
            text = "Shop Timings & Availability",
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.Bold,
            color = BfcCharcoal,
          )
          Text(
            text = "Business Timezone: Asia/Karachi (PKT)",
            style = MaterialTheme.typography.labelSmall,
            color = BfcMutedText,
          )
        }
        IconButton(
          onClick = onRefresh,
          modifier = Modifier.testTag("merchant_availability_refresh_button"),
        ) {
          Icon(Icons.Filled.Refresh, contentDescription = "Refresh availability", tint = BfcCharcoal)
        }
      }
    }

    if (uiState.isAvailabilityBusy) {
      LinearProgressIndicator(modifier = Modifier.fillMaxWidth(), color = BfcRed, trackColor = BfcRedSoft)
    }

    LazyColumn(
      modifier = Modifier
        .weight(1f)
        .fillMaxWidth()
        .then(if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp) else Modifier),
      contentPadding = PaddingValues(horizontal = resp.horizontalPadding, vertical = 14.dp),
      verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
      // 1. Live Evaluation Banner
      item {
        val eval = state?.evaluation
        val isOpen = eval?.isAvailable == true
        val statusLabel = if (eval != null) {
          PktAvailabilityHelper.formatAvailabilityStatusLabel(eval, state.scheduleConfigured)
        } else {
          "Loading shop status..."
        }
        val badgeBg = when {
          isOpen -> BfcSuccessSoft
          eval?.currentStatus == "PAUSED" || eval?.currentStatus == "SCHEDULE_NOT_CONFIGURED" -> BfcOrangeSoft
          else -> BfcRedSoft
        }
        val badgeFg = when {
          isOpen -> BfcSuccess
          eval?.currentStatus == "PAUSED" || eval?.currentStatus == "SCHEDULE_NOT_CONFIGURED" -> BfcOrange
          else -> BfcRed
        }

        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth().testTag("merchant_live_status_card"),
        ) {
          Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
              modifier = Modifier.fillMaxWidth(),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.SpaceBetween,
            ) {
              Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.AccessTime, contentDescription = null, tint = badgeFg)
                Text("Live Storefront Status", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
              }
              Box(
                modifier = Modifier
                  .clip(RoundedCornerShape(999.dp))
                  .background(badgeBg)
                  .padding(horizontal = 10.dp, vertical = 4.dp),
              ) {
                Text(statusLabel, style = MaterialTheme.typography.labelMedium, color = badgeFg, fontWeight = FontWeight.Bold)
              }
            }
            if (!eval?.availabilityReason.isNullOrBlank()) {
              Text(eval!!.availabilityReason, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            }
            if (!eval?.nextCloseAt.isNullOrBlank()) {
              Text(
                "Closes at: ${PktAvailabilityHelper.formatPktTimestamp(eval!!.nextCloseAt)}",
                style = MaterialTheme.typography.labelMedium,
                color = BfcSuccess,
              )
            } else if (!eval?.nextOpenAt.isNullOrBlank()) {
              Text(
                "Next opening: ${PktAvailabilityHelper.formatPktTimestamp(eval!!.nextOpenAt)}",
                style = MaterialTheme.typography.labelMedium,
                color = BfcOrange,
                fontWeight = FontWeight.SemiBold,
              )
            }

            if (state != null && !state.scheduleConfigured) {
              Surface(
                shape = RoundedCornerShape(10.dp),
                color = BfcOrangeSoft,
                modifier = Modifier.fillMaxWidth(),
              ) {
                Row(
                  modifier = Modifier.padding(10.dp),
                  horizontalArrangement = Arrangement.spacedBy(8.dp),
                  verticalAlignment = Alignment.CenterVertically,
                ) {
                  Icon(Icons.Filled.Warning, contentDescription = null, tint = BfcOrange, modifier = Modifier.size(18.dp))
                  Text(
                    "Set your weekly schedule below before your kitchen can receive dispatched orders.",
                    style = MaterialTheme.typography.bodySmall,
                    color = BfcCharcoal,
                  )
                }
              }
            }

            state?.activeOverrides?.firstOrNull { it.createdByRole == "SUPER_ADMIN" }?.let { adminOv ->
              Surface(
                shape = RoundedCornerShape(10.dp),
                color = BfcRedSoft,
                modifier = Modifier.fillMaxWidth(),
              ) {
                Text(
                  text = "Super Admin Override Active (${adminOv.overrideType}): ${adminOv.reason}",
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcRed,
                  fontWeight = FontWeight.SemiBold,
                  modifier = Modifier.padding(10.dp),
                )
              }
            }
          }
        }
      }

      // 2. Quick Controls: Master Accepting Orders Switch + Temporary Pause
      item {
        val accepting = state?.acceptingOrders ?: true
        val pausedUntil = state?.pausedUntil
        val isPaused = evalIsPaused(state?.evaluation?.currentStatus, pausedUntil)

        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(
              modifier = Modifier.fillMaxWidth(),
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Column(modifier = Modifier.weight(1f)) {
                Text("Accepting Orders (Master Switch)", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
                Text(
                  if (accepting) "Follows your weekly timetable & holidays" else "Manually closed for incoming orders",
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcMutedText,
                )
              }
              Switch(
                checked = accepting,
                enabled = !uiState.isAvailabilityBusy,
                onCheckedChange = onSetAcceptingOrders,
                colors = SwitchDefaults.colors(checkedThumbColor = BfcWhite, checkedTrackColor = BfcSuccess),
                modifier = Modifier.testTag("merchant_accepting_orders_switch"),
              )
            }

            HorizontalDivider(color = BfcBorder)
            Text("Temporary Pause (Busy Kitchen)", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)

            if (isPaused) {
              Surface(shape = RoundedCornerShape(10.dp), color = BfcOrangeSoft, modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                  Text(
                    "Paused until ${PktAvailabilityHelper.formatPktTimestamp(pausedUntil)}",
                    style = MaterialTheme.typography.labelLarge,
                    color = BfcOrange,
                    fontWeight = FontWeight.Bold,
                  )
                  if (!state?.pauseReason.isNullOrBlank()) {
                    Text("Reason: ${state!!.pauseReason}", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
                  }
                  Button(
                    onClick = onResumeOrders,
                    enabled = !uiState.isAvailabilityBusy,
                    colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("resume_merchant_orders_button"),
                  ) {
                    Icon(Icons.Filled.PlayArrow, contentDescription = null)
                    Spacer(Modifier.width(6.dp))
                    Text("Resume Orders Now")
                  }
                }
              }
            }

            FlowRow(
              horizontalArrangement = Arrangement.spacedBy(8.dp),
              verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
              listOf(15, 30, 60).forEach { mins ->
                FilterChip(
                  selected = false,
                  enabled = !uiState.isAvailabilityBusy,
                  onClick = { onPauseOrders(mins, "High kitchen volume ($mins min pause)") },
                  leadingIcon = { Icon(Icons.Filled.PauseCircle, contentDescription = null, modifier = Modifier.size(16.dp)) },
                  label = { Text("Pause ${mins}m") },
                  modifier = Modifier.heightIn(min = 48.dp).testTag("pause_${mins}_button"),
                )
              }
              FilterChip(
                selected = false,
                enabled = !uiState.isAvailabilityBusy,
                onClick = { showCustomPauseDialog = true },
                label = { Text("Custom Pause...") },
                modifier = Modifier.heightIn(min = 48.dp).testTag("pause_custom_button"),
              )
            }
          }
        }
      }

      // 3. Weekly Business Hours Editor (Sun..Sat)
      item {
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("Weekly Opening & Closing Schedule", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
            Text(
              "Supports multiple daily shifts (e.g. Lunch + Dinner) and overnight closing past midnight.",
              style = MaterialTheme.typography.bodySmall,
              color = BfcMutedText,
            )

            draftWeek.forEach { day ->
              val dayName = PktAvailabilityHelper.dayName(day.dayOfWeek)
              Surface(
                shape = RoundedCornerShape(12.dp),
                color = BfcBackground,
                border = BorderStroke(1.dp, BfcBorder),
                modifier = Modifier.fillMaxWidth().testTag("day_schedule_card_${day.dayOfWeek}"),
              ) {
                Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                  Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                  ) {
                    Text(dayName, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                      Text(
                        text = if (day.isClosed) "Closed" else "Open",
                        style = MaterialTheme.typography.labelMedium,
                        color = if (day.isClosed) BfcMutedText else BfcSuccess,
                        fontWeight = FontWeight.Bold,
                      )
                      Switch(
                        checked = !day.isClosed,
                        onCheckedChange = { isOpen ->
                          draftWeek = draftWeek.map { d ->
                            if (d.dayOfWeek != day.dayOfWeek) d
                            else if (isOpen) {
                              val existing = d.intervals.ifEmpty {
                                listOf(BusinessHourIntervalDto(opensAt = "11:00", closesAt = "23:00", isOvernight = false, sortOrder = 0))
                              }
                              d.copy(isClosed = false, intervals = existing)
                            } else {
                              d.copy(isClosed = true)
                            }
                          }
                        },
                        modifier = Modifier.testTag("day_open_switch_${day.dayOfWeek}"),
                      )
                    }
                  }

                  if (!day.isClosed) {
                    day.intervals.forEachIndexed { idx, slot ->
                      Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                      ) {
                        Text(
                          text = PktAvailabilityHelper.formatIntervalLabel(slot),
                          style = MaterialTheme.typography.bodyMedium,
                          color = BfcCharcoal,
                          fontWeight = FontWeight.Medium,
                          modifier = Modifier.weight(1f),
                        )
                        IconButton(
                          onClick = {
                            draftWeek = draftWeek.map { d ->
                              if (d.dayOfWeek != day.dayOfWeek) d
                              else {
                                val nextList = d.intervals.filterIndexed { i, _ -> i != idx }
                                d.copy(
                                  intervals = nextList,
                                  isClosed = nextList.isEmpty(),
                                )
                              }
                            }
                          },
                          modifier = Modifier.testTag("remove_slot_${day.dayOfWeek}_$idx"),
                        ) {
                          Icon(Icons.Filled.Delete, contentDescription = "Remove time slot", tint = BfcRed)
                        }
                      }
                    }

                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                      OutlinedButton(
                        onClick = { addSlotTargetDay = day.dayOfWeek },
                        modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("add_slot_${day.dayOfWeek}"),
                      ) {
                        Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Add Slot")
                      }
                      OutlinedButton(
                        onClick = { copySourceDay = day.dayOfWeek },
                        enabled = !uiState.isAvailabilityBusy && day.intervals.isNotEmpty(),
                        modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("copy_day_${day.dayOfWeek}"),
                      ) {
                        Icon(Icons.Filled.ContentCopy, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("Copy Day")
                      }
                    }
                  }
                }
              }
            }

            if (validationError != null) {
              Surface(shape = RoundedCornerShape(10.dp), color = BfcRedSoft, modifier = Modifier.fillMaxWidth()) {
                Text(
                  text = validationError,
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcRed,
                  fontWeight = FontWeight.SemiBold,
                  modifier = Modifier.padding(10.dp),
                )
              }
            }

            Button(
              onClick = { onSaveWeeklySchedule(draftWeek) },
              enabled = !uiState.isAvailabilityBusy && validationError == null,
              colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
              modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp)
                .testTag("save_weekly_schedule_button"),
            ) {
              Text("Save Weekly Timings", color = BfcWhite, fontWeight = FontWeight.Bold)
            }
          }
        }
      }

      // 4. Special Hours & Holidays
      item {
        val specialList = state?.specialHours.orEmpty()
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
              modifier = Modifier.fillMaxWidth(),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.SpaceBetween,
            ) {
              Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.EventBusy, contentDescription = null, tint = BfcOrange)
                Text("Holidays & Special Hours", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
              }
              OutlinedButton(
                onClick = { showSpecialHoursDialog = true },
                modifier = Modifier.heightIn(min = 48.dp).testTag("add_special_hours_button"),
              ) {
                Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(4.dp))
                Text("Add Date")
              }
            }

            if (specialList.isEmpty()) {
              Text(
                "No holidays or custom date hours configured.",
                style = MaterialTheme.typography.bodySmall,
                color = BfcMutedText,
              )
            } else {
              specialList.forEach { sp ->
                Surface(
                  shape = RoundedCornerShape(10.dp),
                  color = BfcBackground,
                  modifier = Modifier.fillMaxWidth(),
                ) {
                  Row(
                    modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                  ) {
                    Column(modifier = Modifier.weight(1f)) {
                      Text(
                        "${sp.specialDate} • ${sp.label.ifBlank { "Special Schedule" }}",
                        style = MaterialTheme.typography.labelLarge,
                        fontWeight = FontWeight.Bold,
                      )
                      Text(
                        if (sp.isClosed) "Closed all day"
                        else "${sp.opensAt.orEmpty()} – ${sp.closesAt.orEmpty()}${if (sp.isOvernight) " (+1 day)" else ""}",
                        style = MaterialTheme.typography.bodySmall,
                        color = if (sp.isClosed) BfcRed else BfcSuccess,
                      )
                    }
                    IconButton(
                      onClick = { onDeleteSpecialHours(sp.id) },
                      enabled = !uiState.isAvailabilityBusy,
                      modifier = Modifier.testTag("delete_special_${sp.id}"),
                    ) {
                      Icon(Icons.Filled.Delete, contentDescription = "Remove special date", tint = BfcRed)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  addSlotTargetDay?.let { targetDay ->
    AddScheduleSlotDialog(
      dayName = PktAvailabilityHelper.dayName(targetDay),
      onDismiss = { addSlotTargetDay = null },
      onConfirm = { openRaw, closeRaw ->
        val openNorm = PktAvailabilityHelper.normalizeHhMm(openRaw) ?: return@AddScheduleSlotDialog
        val closeNorm = PktAvailabilityHelper.normalizeHhMm(closeRaw) ?: return@AddScheduleSlotDialog
        val overnight = PktAvailabilityHelper.isOvernightInterval(openNorm, closeNorm)
        draftWeek = draftWeek.map { d ->
          if (d.dayOfWeek != targetDay) d
          else {
            val nextSlots = d.intervals + BusinessHourIntervalDto(
              opensAt = openNorm,
              closesAt = closeNorm,
              isOvernight = overnight,
              sortOrder = d.intervals.size,
            )
            d.copy(isClosed = false, intervals = nextSlots)
          }
        }
        addSlotTargetDay = null
      },
    )
  }

  copySourceDay?.let { srcDay ->
    CopyDayDialog(
      sourceDay = srcDay,
      onDismiss = { copySourceDay = null },
      onConfirm = { targets ->
        copySourceDay = null
        onCopyDaySchedule(srcDay, targets)
      },
    )
  }

  if (showCustomPauseDialog) {
    CustomPauseDialog(
      onDismiss = { showCustomPauseDialog = false },
      onConfirm = { mins, reason ->
        showCustomPauseDialog = false
        onPauseOrders(mins, reason)
      },
    )
  }

  if (showSpecialHoursDialog) {
    SpecialHoursDialog(
      onDismiss = { showSpecialHoursDialog = false },
      onConfirm = { date, isClosed, openAt, closeAt, label ->
        showSpecialHoursDialog = false
        val overnight = !isClosed && openAt != null && closeAt != null &&
          PktAvailabilityHelper.isOvernightInterval(openAt, closeAt)
        onUpsertSpecialHours(date, isClosed, openAt, closeAt, overnight, label)
      },
    )
  }
}

private fun evalIsPaused(status: String?, pausedUntil: String?): Boolean =
  status.equals("PAUSED", ignoreCase = true) || !pausedUntil.isNullOrBlank()

@Composable
private fun AddScheduleSlotDialog(
  dayName: String,
  onDismiss: () -> Unit,
  onConfirm: (opensAt: String, closesAt: String) -> Unit,
) {
  var opensInput by remember { mutableStateOf("11:00") }
  var closesInput by remember { mutableStateOf("23:00") }
  val valid = PktAvailabilityHelper.normalizeHhMm(opensInput) != null &&
    PktAvailabilityHelper.normalizeHhMm(closesInput) != null &&
    PktAvailabilityHelper.normalizeHhMm(opensInput) != PktAvailabilityHelper.normalizeHhMm(closesInput)

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Add Shift • $dayName", fontWeight = FontWeight.Bold) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text("Enter 24-hour PKT times (HH:mm). Closing before opening is treated as overnight (+1 day).", style = MaterialTheme.typography.bodySmall)
        OutlinedTextField(
          value = opensInput,
          onValueChange = { opensInput = it },
          label = { Text("Opens At (HH:mm)") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth().testTag("slot_opens_input"),
        )
        OutlinedTextField(
          value = closesInput,
          onValueChange = { closesInput = it },
          label = { Text("Closes At (HH:mm)") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth().testTag("slot_closes_input"),
        )
      }
    },
    confirmButton = {
      Button(
        onClick = { onConfirm(opensInput, closesInput) },
        enabled = valid,
        modifier = Modifier.heightIn(min = 48.dp).testTag("slot_confirm_button"),
      ) { Text("Add") }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
private fun CopyDayDialog(
  sourceDay: Int,
  onDismiss: () -> Unit,
  onConfirm: (List<Int>) -> Unit,
) {
  var selectedDays by remember { mutableStateOf((0..6).filter { it != sourceDay }.toSet()) }
  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Copy ${PktAvailabilityHelper.dayName(sourceDay)} Hours", fontWeight = FontWeight.Bold) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        (0..6).filter { it != sourceDay }.forEach { day ->
          val checked = day in selectedDays
          Row(
            modifier = Modifier
              .fillMaxWidth()
              .heightIn(min = 48.dp)
              .clickable {
                selectedDays = if (checked) selectedDays - day else selectedDays + day
              },
            verticalAlignment = Alignment.CenterVertically,
          ) {
            Checkbox(
              checked = checked,
              onCheckedChange = { next ->
                selectedDays = if (next) selectedDays + day else selectedDays - day
              },
            )
            Text(PktAvailabilityHelper.dayName(day), style = MaterialTheme.typography.bodyMedium)
          }
        }
      }
    },
    confirmButton = {
      Button(
        onClick = { onConfirm(selectedDays.sorted()) },
        enabled = selectedDays.isNotEmpty(),
        modifier = Modifier.heightIn(min = 48.dp).testTag("copy_day_confirm_button"),
      ) { Text("Copy") }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
private fun CustomPauseDialog(
  onDismiss: () -> Unit,
  onConfirm: (minutes: Int, reason: String) -> Unit,
) {
  var minutesText by remember { mutableStateOf("45") }
  var reasonText by remember { mutableStateOf("Kitchen overwhelmed with walk-in rush") }
  val mins = minutesText.toIntOrNull()
  val valid = mins != null && mins in 5..720

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Custom Temporary Pause", fontWeight = FontWeight.Bold) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        OutlinedTextField(
          value = minutesText,
          onValueChange = { minutesText = it.filter(Char::isDigit) },
          label = { Text("Duration (5 - 720 minutes)") },
          keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
          singleLine = true,
          modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
          value = reasonText,
          onValueChange = { reasonText = it },
          label = { Text("Reason") },
          maxLines = 2,
          modifier = Modifier.fillMaxWidth(),
        )
      }
    },
    confirmButton = {
      Button(
        onClick = { if (mins != null) onConfirm(mins, reasonText) },
        enabled = valid,
        modifier = Modifier.heightIn(min = 48.dp),
      ) { Text("Pause Kitchen") }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
private fun SpecialHoursDialog(
  onDismiss: () -> Unit,
  onConfirm: (date: String, isClosed: Boolean, opensAt: String?, closesAt: String?, label: String) -> Unit,
) {
  var dateText by remember { mutableStateOf("") }
  var labelText by remember { mutableStateOf("Public Holiday") }
  var isClosed by remember { mutableStateOf(true) }
  var opensText by remember { mutableStateOf("14:00") }
  var closesText by remember { mutableStateOf("23:00") }

  val dateValid = Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(dateText.trim())
  val hoursValid = isClosed || (
    PktAvailabilityHelper.normalizeHhMm(opensText) != null &&
      PktAvailabilityHelper.normalizeHhMm(closesText) != null &&
      PktAvailabilityHelper.normalizeHhMm(opensText) != PktAvailabilityHelper.normalizeHhMm(closesText)
    )

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Holiday / Special Date", fontWeight = FontWeight.Bold) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(
          value = dateText,
          onValueChange = { dateText = it },
          label = { Text("Date (YYYY-MM-DD)") },
          placeholder = { Text("2026-03-23") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth().testTag("special_date_input"),
        )
        OutlinedTextField(
          value = labelText,
          onValueChange = { labelText = it },
          label = { Text("Label (e.g., Eid Holiday, Ramadan Hours)") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth(),
        )
        Row(
          modifier = Modifier.fillMaxWidth(),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.SpaceBetween,
        ) {
          Text("Closed all day", style = MaterialTheme.typography.bodyMedium)
          Switch(checked = isClosed, onCheckedChange = { isClosed = it })
        }
        if (!isClosed) {
          OutlinedTextField(
            value = opensText,
            onValueChange = { opensText = it },
            label = { Text("Opens At (HH:mm)") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
          )
          OutlinedTextField(
            value = closesText,
            onValueChange = { closesText = it },
            label = { Text("Closes At (HH:mm)") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
          )
        }
      }
    },
    confirmButton = {
      Button(
        onClick = {
          onConfirm(
            dateText.trim(),
            isClosed,
            if (isClosed) null else PktAvailabilityHelper.normalizeHhMm(opensText),
            if (isClosed) null else PktAvailabilityHelper.normalizeHhMm(closesText),
            labelText.trim(),
          )
        },
        enabled = dateValid && hoursValid,
        modifier = Modifier.heightIn(min = 48.dp).testTag("special_confirm_button"),
      ) { Text("Save Date") }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text("Cancel") }
    },
  )
}
