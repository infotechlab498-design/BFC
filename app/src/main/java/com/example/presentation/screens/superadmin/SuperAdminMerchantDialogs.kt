package com.example.presentation.screens.superadmin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.LockReset
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminMerchantDetailStatsDto
import com.example.data.supabase.AdminMerchantRowDto
import com.example.data.supabase.EdgeCreateMerchantRequest
import com.example.data.supabase.MerchantAvailabilityStateDto
import com.example.data.supabase.RpcAdminUpdateMerchantRequest
import com.example.data.supabase.SupabaseDeliveryAreaDto
import com.example.data.supabase.formatCommissionPercent
import com.example.data.supabase.formatPkrLong
import com.example.domain.model.PktAvailabilityHelper
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcInfoBlue
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcWhite

@Composable
internal fun AddOrEditMerchantDialog(
  existing: AdminMerchantRowDto?,
  deliveryAreas: List<SupabaseDeliveryAreaDto>,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onCreate: (EdgeCreateMerchantRequest) -> Unit,
  onUpdate: (RpcAdminUpdateMerchantRequest) -> Unit,
) {
  val isEdit = existing != null
  var businessName by remember(existing) { mutableStateOf(existing?.name.orEmpty()) }
  var displayLabel by remember(existing) { mutableStateOf(existing?.publicDisplayLabel.orEmpty()) }
  var ownerName by remember(existing) { mutableStateOf(existing?.ownerName.orEmpty()) }
  var email by remember(existing) { mutableStateOf(existing?.ownerEmail.orEmpty()) }
  var phone by remember(existing) { mutableStateOf(existing?.contactPhone.orEmpty()) }
  var password by remember { mutableStateOf("") }
  var showPassword by remember { mutableStateOf(false) }
  var description by remember(existing) { mutableStateOf(existing?.description.orEmpty()) }
  var address by remember(existing) { mutableStateOf(existing?.address.orEmpty()) }
  var latText by remember(existing) { mutableStateOf((existing?.lat ?: 33.6261).toString()) }
  var lngText by remember(existing) { mutableStateOf((existing?.lng ?: 73.0714).toString()) }
  var radiusText by remember(existing) { mutableStateOf((existing?.maxDeliveryRadiusKm ?: 8.0).toString()) }
  var prepMinText by remember(existing) { mutableStateOf((existing?.avgPrepMinutes ?: 25).toString()) }
  var deliveryFeeText by remember(existing) { mutableStateOf((existing?.defaultDeliveryFeePkr ?: 100).toString()) }
  var commissionPctText by remember(existing) {
    val pct = (existing?.commissionRateBps ?: 1500) / 100.0
    mutableStateOf(if (pct % 1.0 == 0.0) pct.toInt().toString() else pct.toString())
  }
  var commissionNotes by remember(existing) { mutableStateOf(existing?.commissionNotes.orEmpty()) }
  var openingTime by remember(existing) { mutableStateOf(existing?.openingTimeLabel ?: "11:00 AM") }
  var closingTime by remember(existing) { mutableStateOf(existing?.closingTimeLabel ?: "01:00 AM") }
  var enableInitialCatalog by remember { mutableStateOf(true) }
  var validationError by remember { mutableStateOf<String?>(null) }

  val selectedAreas = remember(existing) {
    mutableStateListOf<String>().apply { addAll(existing?.areaIds.orEmpty()) }
  }

  AlertDialog(
    onDismissRequest = {
      password = ""
      onDismiss()
    },
    containerColor = BfcWhite,
    title = {
      Text(
        text = if (isEdit) "Edit Merchant" else "Create Merchant Account",
        style = MaterialTheme.typography.titleLarge,
        color = BfcCharcoal,
        fontWeight = FontWeight.Bold,
      )
    },
    text = {
      Column(
        modifier = Modifier
          .fillMaxWidth()
          .heightIn(max = 460.dp)
          .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        if (!isEdit) {
          Text(
            text = "Provisioned securely via the create-merchant-account Edge Function. Plaintext password is never stored in database or audit logs.",
            style = MaterialTheme.typography.bodySmall,
            color = BfcInfoBlue,
          )
        }
        OutlinedTextField(value = businessName, onValueChange = { businessName = it }, label = { Text("Business / Kitchen Name *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        if (isEdit) {
          OutlinedTextField(value = displayLabel, onValueChange = { displayLabel = it }, label = { Text("Customer Display Label *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
        OutlinedTextField(value = ownerName, onValueChange = { ownerName = it }, label = { Text("Owner Full Name *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        if (!isEdit) {
          OutlinedTextField(
            value = email,
            onValueChange = { email = it },
            label = { Text("Owner Login Email *") },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
            modifier = Modifier.fillMaxWidth(),
          )
          OutlinedTextField(
            value = password,
            onValueChange = { password = it },
            label = { Text("Initial Password (min 8 chars) *") },
            singleLine = true,
            visualTransformation = if (showPassword) VisualTransformation.None else PasswordVisualTransformation(),
            trailingIcon = {
              IconButton(onClick = { showPassword = !showPassword }) {
                Icon(if (showPassword) Icons.Filled.VisibilityOff else Icons.Filled.Visibility, contentDescription = "Toggle password visibility")
              }
            },
            modifier = Modifier.fillMaxWidth(),
          )
        }
        OutlinedTextField(
          value = phone,
          onValueChange = { phone = it },
          label = { Text("Phone (optional E.164, e.g. +92300...)") },
          singleLine = true,
          keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
          modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(value = address, onValueChange = { address = it }, label = { Text("Street Address *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = description, onValueChange = { description = it }, label = { Text("Description") }, maxLines = 2, modifier = Modifier.fillMaxWidth())

        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = latText, onValueChange = { latText = it }, label = { Text("Lat") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.weight(1f))
          OutlinedTextField(value = lngText, onValueChange = { lngText = it }, label = { Text("Lng") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = radiusText, onValueChange = { radiusText = it }, label = { Text("Radius (km)") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.weight(1f))
          OutlinedTextField(value = prepMinText, onValueChange = { prepMinText = it }, label = { Text("Prep (min)") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = deliveryFeeText, onValueChange = { deliveryFeeText = it }, label = { Text("Delivery PKR") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
          OutlinedTextField(value = commissionPctText, onValueChange = { commissionPctText = it }, label = { Text("Commission %") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.weight(1f))
        }
        OutlinedTextField(value = commissionNotes, onValueChange = { commissionNotes = it }, label = { Text("Commission / Contract Notes") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = openingTime, onValueChange = { openingTime = it }, label = { Text("Opens") }, singleLine = true, modifier = Modifier.weight(1f))
          OutlinedTextField(value = closingTime, onValueChange = { closingTime = it }, label = { Text("Closes") }, singleLine = true, modifier = Modifier.weight(1f))
        }

        if (deliveryAreas.isNotEmpty()) {
          HorizontalDivider(color = BfcBorder)
          Text("Delivery Coverage Areas", style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
          deliveryAreas.forEach { area ->
            val checked = area.id in selectedAreas
            Row(
              modifier = Modifier.fillMaxWidth(),
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Checkbox(
                checked = checked,
                onCheckedChange = { isChecked ->
                  if (isChecked && area.id !in selectedAreas) selectedAreas.add(area.id)
                  else if (!isChecked) selectedAreas.remove(area.id)
                },
              )
              Text("${area.name} (${area.city})", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            }
          }
        }

        if (!isEdit) {
          Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
          ) {
            Text("Link active catalog items (PENDING)", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal, modifier = Modifier.weight(1f))
            Switch(checked = enableInitialCatalog, onCheckedChange = { enableInitialCatalog = it })
          }
        }

        validationError?.let { msg ->
          Text(msg, style = MaterialTheme.typography.bodySmall, color = BfcRed, fontWeight = FontWeight.Medium)
        }
      }
    },
    confirmButton = {
      Button(
        enabled = !isMutating,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        onClick = {
          val lat = latText.toDoubleOrNull()
          val lng = lngText.toDoubleOrNull()
          val radius = radiusText.toDoubleOrNull() ?: 8.0
          val prep = prepMinText.toIntOrNull() ?: 25
          val fee = deliveryFeeText.toIntOrNull() ?: 100
          val pct = commissionPctText.toDoubleOrNull()
          val bps = pct?.let { (it * 100).toInt() }

          when {
            businessName.trim().length < 3 -> validationError = "Business name must be at least 3 characters."
            ownerName.trim().length < 2 -> validationError = "Owner name is required."
            address.trim().length < 3 -> validationError = "Street address is required."
            lat == null || lat !in -90.0..90.0 -> validationError = "Latitude must be between -90 and 90."
            lng == null || lng !in -180.0..180.0 -> validationError = "Longitude must be between -180 and 180."
            bps == null || bps !in 0..10000 -> validationError = "Commission % must be between 0 and 100."
            !isEdit && !email.trim().contains("@") -> validationError = "Valid login email is required."
            !isEdit && password.length < 8 -> validationError = "Password must be at least 8 characters."
            else -> {
              validationError = null
              if (existing == null) {
                val pwdSnapshot = password
                password = ""
                onCreate(
                  EdgeCreateMerchantRequest(
                    businessName = businessName.trim(),
                    ownerName = ownerName.trim(),
                    email = email.trim().lowercase(),
                    phone = phone.trim(),
                    password = pwdSnapshot,
                    address = address.trim(),
                    description = description.trim(),
                    lat = lat,
                    lng = lng,
                    maxRadiusKm = radius.coerceAtLeast(0.5),
                    avgPrepMinutes = prep.coerceAtLeast(5),
                    defaultDeliveryFeePkr = fee.coerceAtLeast(0),
                    commissionRateBps = bps,
                    commissionNotes = commissionNotes.trim(),
                    openingTimeLabel = openingTime.trim().ifBlank { "11:00 AM" },
                    closingTimeLabel = closingTime.trim().ifBlank { "01:00 AM" },
                    areaIds = selectedAreas.toList(),
                    enableInitialCatalog = enableInitialCatalog,
                  )
                )
              } else {
                onUpdate(
                  RpcAdminUpdateMerchantRequest(
                    merchantId = existing.id,
                    name = businessName.trim(),
                    publicDisplayLabel = displayLabel.trim().ifBlank { "BFC Partner Kitchen (${businessName.trim().take(28)})" },
                    ownerName = ownerName.trim(),
                    description = description.trim(),
                    address = address.trim(),
                    lat = lat,
                    lng = lng,
                    maxRadiusKm = radius.coerceAtLeast(0.5),
                    avgPrepMinutes = prep.coerceAtLeast(5),
                    contactPhone = phone.trim(),
                    defaultDeliveryFeePkr = fee.coerceAtLeast(0),
                    commissionRateBps = bps,
                    commissionNotes = commissionNotes.trim(),
                    openingTimeLabel = openingTime.trim().ifBlank { "11:00 AM" },
                    closingTimeLabel = closingTime.trim().ifBlank { "01:00 AM" },
                    areaIds = selectedAreas.toList(),
                  )
                )
              }
            }
          }
        },
        modifier = Modifier.height(48.dp),
      ) {
        Text(if (isMutating) "Saving..." else if (isEdit) "Save Changes" else "Create Account", color = BfcWhite, fontWeight = FontWeight.Bold)
      }
    },
    dismissButton = {
      TextButton(
        onClick = {
          password = ""
          onDismiss()
        },
        modifier = Modifier.height(48.dp),
      ) { Text("Cancel") }
    },
  )
}

@Composable
internal fun MerchantDetailManageDialog(
  merchant: AdminMerchantRowDto,
  deliveryAreas: List<SupabaseDeliveryAreaDto>,
  stats: AdminMerchantDetailStatsDto?,
  availability: MerchantAvailabilityStateDto? = null,
  isLoadingAvailability: Boolean = false,
  isLoadingStats: Boolean,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onEdit: () -> Unit,
  onResetPassword: () -> Unit,
  onChangeStatus: (String) -> Unit,
  onOpenAvailabilityOverride: () -> Unit = {},
) {
  val (bg, fg, statusLabel) = merchantStatusColors(merchant.status)
  val areaNames = merchant.areaIds.mapNotNull { id ->
    deliveryAreas.firstOrNull { it.id == id }?.name ?: id
  }

  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        Column(modifier = Modifier.weight(1f)) {
          Text(merchant.name, style = MaterialTheme.typography.titleLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
          Text(merchant.publicDisplayLabel, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        }
        Box(modifier = Modifier.clip(RoundedCornerShape(999.dp)).background(bg).padding(horizontal = 10.dp, vertical = 4.dp)) {
          Text(statusLabel, style = MaterialTheme.typography.labelSmall, color = fg, fontWeight = FontWeight.Bold)
        }
      }
    },
    text = {
      Column(
        modifier = Modifier.fillMaxWidth().heightIn(max = 460.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(10.dp),
      ) {
        Surface(shape = RoundedCornerShape(12.dp), color = BfcBackground, modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            DetailRow("Owner", merchant.ownerName.ifBlank { "—" })
            DetailRow("Login Email", merchant.ownerEmail ?: "Not linked")
            DetailRow("Phone", merchant.contactPhone.ifBlank { "—" })
            DetailRow("Address", merchant.address)
            DetailRow("Hours", "${merchant.openingTimeLabel} – ${merchant.closingTimeLabel}")
            DetailRow("Prep / Radius", "${merchant.avgPrepMinutes} min • ${merchant.maxDeliveryRadiusKm} km")
            DetailRow("Delivery Fee", formatPkrLong(merchant.defaultDeliveryFeePkr.toLong()))
            DetailRow("Commission", formatCommissionPercent(merchant.commissionRateBps))
            DetailRow("Areas", areaNames.joinToString(", ").ifBlank { "None assigned" })
            DetailRow("Delivered Orders", merchant.deliveredOrdersCount.toString())
            DetailRow("Active Orders", merchant.activeOrdersCount.toString())
            DetailRow("GMV / Due", "${formatPkrLong(merchant.totalGmvPkr)} / ${formatPkrLong(merchant.outstandingSettlementPkr)}")
            val liveStatusText = when {
              isLoadingAvailability -> "Checking live schedule..."
              availability != null -> PktAvailabilityHelper.formatAvailabilityStatusLabel(
                availability.evaluation,
                availability.scheduleConfigured,
              )
              else -> if (merchant.isOpenNow) "Open" else "Closed"
            }
            DetailRow("Live Availability", liveStatusText)
            availability?.evaluation?.nextOpenAt?.takeIf { !availability.evaluation.isAvailable }?.let { next ->
              DetailRow("Next Open (PKT)", PktAvailabilityHelper.formatPktTimestamp(next))
            }
          }
        }

        // Actions
        OutlinedButton(
          onClick = onOpenAvailabilityOverride,
          enabled = !isMutating,
          border = BorderStroke(1.dp, BfcOrange),
          modifier = Modifier.fillMaxWidth().height(48.dp).testTag("admin_merchant_override_button"),
        ) {
          Text("Availability & Force Override", color = BfcOrange, fontWeight = FontWeight.Bold)
        }

        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedButton(
            onClick = onEdit,
            enabled = !isMutating,
            modifier = Modifier.weight(1f).height(48.dp),
          ) {
            Icon(Icons.Filled.Edit, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcCharcoal)
            Spacer(Modifier.width(4.dp))
            Text("Edit", color = BfcCharcoal, fontWeight = FontWeight.Bold)
          }
          OutlinedButton(
            onClick = onResetPassword,
            enabled = !isMutating && !merchant.ownerEmail.isNullOrBlank(),
            modifier = Modifier.weight(1f).height(48.dp),
          ) {
            Icon(Icons.Filled.LockReset, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcInfoBlue)
            Spacer(Modifier.width(4.dp))
            Text("Password", color = BfcInfoBlue, fontWeight = FontWeight.Bold)
          }
        }

        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          if (merchant.status != "ACTIVE") {
            Button(
              onClick = { onChangeStatus("ACTIVE") },
              enabled = !isMutating,
              colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
              modifier = Modifier.weight(1f).height(48.dp),
            ) { Text("Reactivate", color = BfcWhite, fontWeight = FontWeight.Bold) }
          }
          if (merchant.status == "ACTIVE") {
            OutlinedButton(
              onClick = { onChangeStatus("SUSPENDED") },
              enabled = !isMutating,
              border = BorderStroke(1.dp, BfcOrange),
              modifier = Modifier.weight(1f).height(48.dp),
            ) { Text("Suspend", color = BfcOrange, fontWeight = FontWeight.Bold) }
          }
          if (merchant.status != "DEACTIVATED") {
            OutlinedButton(
              onClick = { onChangeStatus("DEACTIVATED") },
              enabled = !isMutating,
              border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.6f)),
              modifier = Modifier.weight(1f).height(48.dp),
            ) { Text("Archive", color = BfcRed, fontWeight = FontWeight.Bold) }
          }
        }

        HorizontalDivider(color = BfcBorder)
        Text("Recent Orders & Complaints", style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        if (isLoadingStats) {
          Box(modifier = Modifier.fillMaxWidth().padding(12.dp), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = BfcRed, modifier = Modifier.size(24.dp))
          }
        } else {
          val orders = stats?.recentOrders.orEmpty()
          if (orders.isEmpty()) {
            Text("No orders recorded for this merchant yet.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
          } else {
            orders.take(6).forEach { o ->
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text("#${o.orderCode} • ${o.status}", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal, modifier = Modifier.weight(1f))
                Text(formatPkrLong(o.totalPkr.toLong()), style = MaterialTheme.typography.labelSmall, color = BfcRed, fontWeight = FontWeight.Bold)
              }
            }
          }
          val complaints = stats?.complaints.orEmpty()
          if (complaints.isNotEmpty()) {
            Spacer(Modifier.height(4.dp))
            Text("Complaints (${complaints.size})", style = MaterialTheme.typography.labelMedium, color = BfcOrange, fontWeight = FontWeight.Bold)
            complaints.take(5).forEach { c ->
              Text("• ${c.orderCode}: ${c.subject} (${c.status})", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            }
          }
        }
      }
    },
    confirmButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) {
        Text("Close", color = BfcCharcoal, fontWeight = FontWeight.Bold)
      }
    },
  )
}

@Composable
private fun DetailRow(label: String, value: String) {
  Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
    Text(label, style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
    Text(value, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal, fontWeight = FontWeight.Medium)
  }
}

@Composable
internal fun AdminAvailabilityOverrideDialog(
  merchant: AdminMerchantRowDto,
  availability: MerchantAvailabilityStateDto?,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onConfirm: (overrideType: String, durationMinutes: Int?, reason: String) -> Unit,
) {
  var selectedType by remember { mutableStateOf("FORCE_CLOSED") }
  var durationText by remember { mutableStateOf("60") }
  var reason by remember { mutableStateOf("") }

  val options = listOf(
    "FORCE_CLOSED" to "Force Close Kitchen",
    "FORCE_OPEN" to "Force Open Kitchen",
    "PAUSED" to "Temporary Pause",
    "CLEAR" to "Clear Active Overrides",
  )
  val needsDuration = selectedType != "CLEAR"
  val durInt = durationText.toIntOrNull()
  val valid = (!needsDuration || durInt == null || durInt in 5..1440) &&
    (selectedType == "CLEAR" || reason.trim().length >= 3)

  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text("Availability Override • ${merchant.name}", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(
        modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        if (availability != null) {
          Text(
            text = "Current: ${availability.evaluation.currentStatus} — ${availability.evaluation.availabilityReason}",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
        }
        options.forEach { (type, label) ->
          val selected = selectedType == type
          Surface(
            shape = RoundedCornerShape(10.dp),
            color = if (selected) BfcRedSoft else BfcBackground,
            border = BorderStroke(1.dp, if (selected) BfcRed else BfcBorder),
            modifier = Modifier
              .fillMaxWidth()
              .clip(RoundedCornerShape(10.dp))
              .clickable { selectedType = type }
              .testTag("override_option_$type"),
          ) {
            Row(
              modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Text(
                text = label,
                style = MaterialTheme.typography.labelLarge,
                color = if (selected) BfcRed else BfcCharcoal,
                fontWeight = FontWeight.Bold,
              )
            }
          }
        }
        if (needsDuration) {
          OutlinedTextField(
            value = durationText,
            onValueChange = { durationText = it.filter(Char::isDigit) },
            label = { Text("Duration in minutes (optional, 5-1440)") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
          )
        }
        OutlinedTextField(
          value = reason,
          onValueChange = { reason = it },
          label = { Text("Audit Reason ${if (selectedType == "CLEAR") "(optional)" else "(min 3 chars) *"}") },
          maxLines = 2,
          modifier = Modifier.fillMaxWidth().testTag("override_reason_input"),
        )
      }
    },
    confirmButton = {
      Button(
        onClick = { onConfirm(selectedType, if (needsDuration) durInt else null, reason.trim()) },
        enabled = !isMutating && valid,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.height(48.dp).testTag("override_confirm_button"),
      ) {
        Text(if (isMutating) "Applying..." else "Apply Override", color = BfcWhite)
      }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
internal fun MerchantStatusReasonDialog(
  merchantName: String,
  targetStatus: String,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onConfirm: (String) -> Unit,
) {
  var reason by remember { mutableStateOf("") }
  val title = when (targetStatus) {
    "ACTIVE" -> "Reactivate Merchant"
    "SUSPENDED" -> "Suspend Merchant"
    else -> "Archive (Deactivate) Merchant"
  }
  val note = when (targetStatus) {
    "DEACTIVATED" -> "Archival is blocked automatically if active orders or unsettled finalized balances remain."
    "SUSPENDED" -> "Suspending closes the kitchen and suspends its linked merchant profile immediately."
    else -> "Reactivating allows the merchant to sign in and accept orders again."
  }
  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text(title, fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("$merchantName — $note", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        OutlinedTextField(
          value = reason,
          onValueChange = { reason = it },
          label = { Text("Reason (min 3 chars, logged immutably) *") },
          maxLines = 3,
          modifier = Modifier.fillMaxWidth(),
        )
      }
    },
    confirmButton = {
      Button(
        onClick = { onConfirm(reason.trim()) },
        enabled = !isMutating && reason.trim().length >= 3,
        colors = ButtonDefaults.buttonColors(containerColor = if (targetStatus == "ACTIVE") BfcSuccess else BfcRed),
        modifier = Modifier.height(48.dp),
      ) {
        Text(if (isMutating) "Updating..." else "Confirm", color = BfcWhite, fontWeight = FontWeight.Bold)
      }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
internal fun AdminResetPasswordDialog(
  initialEmail: String,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onSubmit: (email: String, newPassword: String?, reason: String) -> Unit,
) {
  var email by remember(initialEmail) { mutableStateOf(initialEmail) }
  var useTempPassword by remember { mutableStateOf(false) }
  var tempPassword by remember { mutableStateOf("") }
  var showPwd by remember { mutableStateOf(false) }
  var reason by remember { mutableStateOf("Admin password reset") }

  AlertDialog(
    onDismissRequest = {
      tempPassword = ""
      onDismiss()
    },
    containerColor = BfcWhite,
    title = { Text("Reset Merchant Password", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(value = email, onValueChange = { email = it }, label = { Text("Account Email *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
          Text("Set temporary password instead of email link", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal, modifier = Modifier.weight(1f))
          Switch(checked = useTempPassword, onCheckedChange = { useTempPassword = it })
        }
        if (useTempPassword) {
          OutlinedTextField(
            value = tempPassword,
            onValueChange = { tempPassword = it },
            label = { Text("Temporary Password (min 8 chars) *") },
            singleLine = true,
            visualTransformation = if (showPwd) VisualTransformation.None else PasswordVisualTransformation(),
            trailingIcon = {
              IconButton(onClick = { showPwd = !showPwd }) {
                Icon(if (showPwd) Icons.Filled.VisibilityOff else Icons.Filled.Visibility, contentDescription = "Toggle password visibility")
              }
            },
            modifier = Modifier.fillMaxWidth(),
          )
        }
        OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Audit Reason") }, singleLine = true, modifier = Modifier.fillMaxWidth())
      }
    },
    confirmButton = {
      Button(
        onClick = {
          val pwd = if (useTempPassword) tempPassword else null
          tempPassword = ""
          onSubmit(email.trim(), pwd, reason.trim())
        },
        enabled = !isMutating && email.contains("@") && (!useTempPassword || tempPassword.length >= 8),
        colors = ButtonDefaults.buttonColors(containerColor = BfcInfoBlue),
        modifier = Modifier.height(48.dp),
      ) {
        Text(if (isMutating) "Processing..." else if (useTempPassword) "Set Temp Password" else "Send Reset Email", color = BfcWhite, fontWeight = FontWeight.Bold)
      }
    },
    dismissButton = {
      TextButton(onClick = { tempPassword = ""; onDismiss() }, modifier = Modifier.height(48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
internal fun OnboardingReviewDialog(
  kitchenName: String,
  decision: String,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onConfirm: (String) -> Unit,
) {
  var notes by remember { mutableStateOf("") }
  val requiresNotes = decision == "REJECT" || decision == "REQUEST_INFO"
  val label = when (decision) {
    "APPROVE" -> "Approve Application"
    "REJECT" -> "Reject Application"
    else -> "Request More Info"
  }
  val accent = when (decision) {
    "APPROVE" -> BfcSuccess
    "REJECT" -> BfcRed
    else -> BfcInfoBlue
  }

  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text(label, fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
          text = if (decision == "APPROVE") {
            "Marks $kitchenName as APPROVED and notifies the applicant. Use '+ Add' under Merchants to provision their login account & supply prices."
          } else {
            "Notes will be saved to approval history and sent to the applicant."
          },
          style = MaterialTheme.typography.bodySmall,
          color = BfcMutedText,
        )
        OutlinedTextField(
          value = notes,
          onValueChange = { notes = it },
          label = { Text(if (requiresNotes) "Admin Notes (min 3 chars) *" else "Admin Notes (optional)") },
          maxLines = 3,
          modifier = Modifier.fillMaxWidth(),
        )
      }
    },
    confirmButton = {
      Button(
        onClick = { onConfirm(notes.trim()) },
        enabled = !isMutating && (!requiresNotes || notes.trim().length >= 3),
        colors = ButtonDefaults.buttonColors(containerColor = accent),
        modifier = Modifier.height(48.dp),
      ) {
        Text(if (isMutating) "Saving..." else "Submit Decision", color = BfcWhite, fontWeight = FontWeight.Bold)
      }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") }
    },
  )
}
