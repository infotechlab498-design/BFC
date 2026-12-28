package com.example.presentation.screens.superadmin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.DeliveryDining
import androidx.compose.material.icons.filled.ReceiptLong
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material.icons.filled.WarningAmber
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminMerchantRowDto
import com.example.data.supabase.AdminOrderRowDto
import com.example.data.supabase.AdminRiderRowDto
import com.example.data.supabase.EdgeCreateRiderRequest
import com.example.data.supabase.formatPkrLong
import com.example.presentation.screens.EmptyRoleCard
import com.example.presentation.state.SuperAdminOpsUiState
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcInfoBlue
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcOrangeSoft
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcSuccessSoft
import com.example.ui.theme.BfcWhite

@Composable
fun SuperAdminOrdersContent(
  opsState: SuperAdminOpsUiState,
  onSearchChange: (String) -> Unit,
  onApplySearch: () -> Unit,
  onStatusFilterChange: (String) -> Unit,
  onRefresh: () -> Unit,
  onReassignRider: (orderUuid: String, riderId: String, reason: String, (Boolean) -> Unit) -> Unit,
  onUpdateStatus: (orderUuid: String, status: String, reason: String, (Boolean) -> Unit) -> Unit,
  onVerifyPrepaidPayment: (orderUuid: String, txRef: String, amountPkr: Int, notes: String, (Boolean) -> Unit) -> Unit = { _, _, _, _, _ -> },
  onApproveAndDispatch: (orderUuid: String, notes: String, (Boolean) -> Unit) -> Unit = { _, _, _ -> },
) {
  var reassignTarget by remember { mutableStateOf<AdminOrderRowDto?>(null) }
  var statusTarget by remember { mutableStateOf<AdminOrderRowDto?>(null) }
  var verifyPaymentTarget by remember { mutableStateOf<AdminOrderRowDto?>(null) }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    item {
      OutlinedTextField(
        value = opsState.orderSearch,
        onValueChange = onSearchChange,
        label = { Text("Search order #, customer, phone, rider") },
        singleLine = true,
        trailingIcon = {
          IconButton(onClick = onApplySearch) {
            Icon(Icons.Filled.Search, contentDescription = "Search orders", tint = BfcCharcoal)
          }
        },
        modifier = Modifier.fillMaxWidth(),
      )
    }
    item {
      Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        listOf("ALL", "AWAITING_PAYMENT", "AWAITING_ADMIN_APPROVAL", "PLACED", "PREPARING", "READY_FOR_PICKUP", "RIDER_ASSIGNED", "ON_THE_WAY", "DELIVERED", "CANCELLED").forEach { st ->
          FilterChip(
            selected = opsState.orderStatusFilter == st,
            onClick = { onStatusFilterChange(st) },
            label = { Text(st.replace("_", " ")) },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }
    opsState.errorMessage?.let { err ->
      item { AdminInlineErrorCard(err, onRefresh) }
    }
    if (opsState.orders.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item {
        EmptyRoleCard(Icons.Filled.ReceiptLong, "No orders found", "Live orders across all merchants appear here.")
      }
    } else {
      items(opsState.orders, key = { it.orderUuid }) { order ->
        val canAct = order.status !in setOf("DELIVERED", "CANCELLED", "REJECTED")
        Surface(shape = RoundedCornerShape(16.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
              Text("#${order.orderCode} • ${order.customerName}", style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
              Text(formatPkrLong(order.totalPkr.toLong()), style = MaterialTheme.typography.titleSmall, color = BfcRed, fontWeight = FontWeight.Bold)
            }
            Text("${order.merchantName} • ${order.areaName} • ${order.createdLabel}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            Text("Status: ${order.status.replace("_", " ")} • ${order.paymentMethod} (${order.paymentStatus}) • Rider: ${order.riderName ?: "Unassigned"}", style = MaterialTheme.typography.labelSmall, color = BfcCharcoal)
            if (order.unpaidRiskFlag) {
              Surface(
                shape = RoundedCornerShape(10.dp),
                color = BfcRedSoft,
                border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.6f)),
                modifier = Modifier.fillMaxWidth().testTag("admin_order_unpaid_risk_${order.orderUuid}"),
              ) {
                Row(
                  modifier = Modifier.padding(10.dp),
                  verticalAlignment = Alignment.CenterVertically,
                  horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                  Icon(Icons.Filled.WarningAmber, contentDescription = null, tint = BfcRed, modifier = Modifier.size(18.dp))
                  Column(modifier = Modifier.weight(1f)) {
                    Text(
                      text = order.unpaidRiskLabel ?: "UNPAID — PAYMENT NOT VERIFIED",
                      style = MaterialTheme.typography.labelSmall,
                      color = BfcRed,
                      fontWeight = FontWeight.ExtraBold,
                    )
                    Text(
                      text = order.provisionalMerchantWarning
                        ?: "DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION",
                      style = MaterialTheme.typography.labelSmall,
                      color = BfcCharcoal,
                    )
                  }
                }
              }
            } else if (order.paymentMethod.equals("PREPAID", ignoreCase = true) && !order.unpaidRiskClearedAt.isNullOrBlank()) {
              Surface(
                shape = RoundedCornerShape(8.dp),
                color = BfcSuccessSoft,
                modifier = Modifier.testTag("admin_order_paid_verified_${order.orderUuid}"),
              ) {
                Text(
                  text = "PAYMENT VERIFIED",
                  style = MaterialTheme.typography.labelSmall,
                  color = BfcSuccess,
                  fontWeight = FontWeight.Bold,
                  modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
                )
              }
            }
            if (!order.availabilityHoldReason.isNullOrBlank()) {
              Surface(
                shape = RoundedCornerShape(10.dp),
                color = BfcOrangeSoft,
                border = BorderStroke(1.dp, BfcOrange.copy(alpha = 0.5f)),
                modifier = Modifier.fillMaxWidth().testTag("admin_order_hold_banner_${order.orderUuid}"),
              ) {
                Text(
                  text = "Dispatch Hold: ${order.availabilityHoldReason}",
                  style = MaterialTheme.typography.labelSmall,
                  color = BfcOrange,
                  fontWeight = FontWeight.Bold,
                  modifier = Modifier.padding(8.dp),
                )
              }
            }
            if (!order.reassignmentReason.isNullOrBlank()) {
              Text(
                text = "Reassigned: ${order.reassignmentReason}",
                style = MaterialTheme.typography.labelSmall,
                color = BfcInfoBlue,
                fontWeight = FontWeight.SemiBold,
              )
            }
            if (order.status == "PLACED" && order.merchantAcknowledgedAt.isNullOrBlank()) {
              Text(
                text = "Waiting for kitchen acknowledgment",
                style = MaterialTheme.typography.labelSmall,
                color = BfcRed,
                fontWeight = FontWeight.SemiBold,
              )
            }
            if (order.items.isNotEmpty()) {
              Text(
                text = order.items.joinToString(", ") { item ->
                  val opt = item.variantLabel?.takeIf { it.isNotBlank() } ?: item.size.takeIf { it.isNotBlank() }
                  if (opt != null) "${item.qty}× ${item.name} ($opt)" else "${item.qty}× ${item.name}"
                },
                style = MaterialTheme.typography.bodySmall,
                color = BfcMutedText,
                maxLines = 2,
              )
            }
            if (canAct) {
              HorizontalDivider(color = BfcBorder)
              if (order.status == "AWAITING_PAYMENT") {
                Button(
                  onClick = { verifyPaymentTarget = order },
                  colors = ButtonDefaults.buttonColors(containerColor = BfcOrange),
                  modifier = Modifier.fillMaxWidth().height(48.dp),
                ) {
                  Text("Verify Prepaid Payment", color = BfcWhite, fontWeight = FontWeight.Bold)
                }
              } else if (order.status == "AWAITING_ADMIN_APPROVAL") {
                Button(
                  onClick = { onApproveAndDispatch(order.orderUuid, "Approved by Super Admin") {} },
                  colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                  enabled = !opsState.isMutating,
                  modifier = Modifier.fillMaxWidth().height(48.dp),
                ) {
                  Text("Approve & Dispatch to Merchant", color = BfcWhite, fontWeight = FontWeight.Bold)
                }
              }
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(
                  onClick = { reassignTarget = order },
                  enabled = order.status !in setOf("AWAITING_PAYMENT", "AWAITING_ADMIN_APPROVAL"),
                  modifier = Modifier.weight(1f).height(48.dp),
                ) {
                  Icon(Icons.Filled.SwapHoriz, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcInfoBlue)
                  Spacer(Modifier.width(4.dp))
                  Text("Rider", color = BfcInfoBlue, fontWeight = FontWeight.Bold)
                }
                OutlinedButton(
                  onClick = { statusTarget = order },
                  border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.5f)),
                  modifier = Modifier.weight(1f).height(48.dp),
                ) {
                  Text("Status / Cancel", color = BfcRed, fontWeight = FontWeight.Bold)
                }
              }
            }
          }
        }
      }
    }
  }

  reassignTarget?.let { order ->
    ReassignRiderDialog(
      order = order,
      riders = opsState.riders.filter { it.status == "ACTIVE" },
      isMutating = opsState.isMutating,
      onDismiss = { reassignTarget = null },
      onConfirm = { riderId, reason -> onReassignRider(order.orderUuid, riderId, reason) { ok -> if (ok) reassignTarget = null } },
    )
  }
  statusTarget?.let { order ->
    OverrideOrderStatusDialog(
      order = order,
      isMutating = opsState.isMutating,
      onDismiss = { statusTarget = null },
      onConfirm = { nextStatus, reason -> onUpdateStatus(order.orderUuid, nextStatus, reason) { ok -> if (ok) statusTarget = null } },
    )
  }
  verifyPaymentTarget?.let { order ->
    var txRef by remember(order.orderUuid) { mutableStateOf("") }
    var amountInput by remember(order.orderUuid) { mutableStateOf(order.totalPkr.toString()) }
    var notes by remember(order.orderUuid) { mutableStateOf("") }
    AlertDialog(
      onDismissRequest = { verifyPaymentTarget = null },
      title = { Text("Verify Payment • #${order.orderCode}", fontWeight = FontWeight.Bold) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text("Expected amount: ${formatPkrLong(order.totalPkr.toLong())}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
          OutlinedTextField(value = txRef, onValueChange = { txRef = it }, label = { Text("Transaction Reference") }, singleLine = true, modifier = Modifier.fillMaxWidth())
          OutlinedTextField(value = amountInput, onValueChange = { amountInput = it.filter(Char::isDigit) }, label = { Text("Amount Paid (PKR)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
          OutlinedTextField(value = notes, onValueChange = { notes = it }, label = { Text("Verification Notes") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
      },
      confirmButton = {
        Button(
          onClick = {
            val amt = amountInput.toIntOrNull() ?: return@Button
            onVerifyPrepaidPayment(order.orderUuid, txRef.trim(), amt, notes.trim()) { ok ->
              if (ok) verifyPaymentTarget = null
            }
          },
          enabled = txRef.trim().length >= 3 && (amountInput.toIntOrNull() ?: 0) == order.totalPkr && !opsState.isMutating,
          colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
          modifier = Modifier.height(48.dp),
        ) { Text("Confirm Verified", color = BfcWhite) }
      },
      dismissButton = { TextButton(onClick = { verifyPaymentTarget = null }) { Text("Cancel") } },
    )
  }
}

@Composable
fun SuperAdminRidersContent(
  opsState: SuperAdminOpsUiState,
  merchants: List<AdminMerchantRowDto>,
  onSearchChange: (String) -> Unit,
  onApplySearch: () -> Unit,
  onStatusFilterChange: (String) -> Unit,
  onRefresh: () -> Unit,
  onSetRiderStatus: (riderId: String, status: String, reason: String, (Boolean) -> Unit) -> Unit,
  onCreateRider: (EdgeCreateRiderRequest, (Boolean) -> Unit) -> Unit,
) {
  var showCreateDialog by remember { mutableStateOf(false) }
  var statusTarget by remember { mutableStateOf<Pair<AdminRiderRowDto, String>?>(null) }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    item {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        OutlinedTextField(
          value = opsState.riderSearch,
          onValueChange = onSearchChange,
          label = { Text("Search rider name, code, phone") },
          singleLine = true,
          trailingIcon = { IconButton(onClick = onApplySearch) { Icon(Icons.Filled.Search, contentDescription = "Search riders") } },
          modifier = Modifier.weight(1f),
        )
        Button(
          onClick = { showCreateDialog = true },
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.height(52.dp),
        ) {
          Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcWhite)
          Spacer(Modifier.width(4.dp))
          Text("Add", color = BfcWhite, fontWeight = FontWeight.Bold)
        }
      }
    }
    item {
      Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf("ALL" to "All", "ACTIVE" to "Active", "SUSPENDED" to "Suspended").forEach { (k, lbl) ->
          FilterChip(
            selected = opsState.riderStatusFilter == k,
            onClick = { onStatusFilterChange(k) },
            label = { Text(lbl) },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    if (opsState.riders.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.DeliveryDining, "No riders found", "Provision rider accounts via + Add (Edge Function).") }
    } else {
      items(opsState.riders, key = { it.id }) { r ->
        val (bg, fg) = if (r.status == "ACTIVE") BfcSuccessSoft to BfcSuccess else BfcRedSoft to BfcRed
        Surface(shape = RoundedCornerShape(16.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
              Column(modifier = Modifier.weight(1f)) {
                Text("${r.fullName} (${r.riderCode})", style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                Text("${r.merchantName} • ${r.vehicleType} • ${r.phone}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              }
              Box(modifier = Modifier.clip(RoundedCornerShape(999.dp)).background(bg).padding(horizontal = 8.dp, vertical = 4.dp)) {
                Text(if (r.isOnline && r.status == "ACTIVE") "ONLINE" else r.status, style = MaterialTheme.typography.labelSmall, color = fg, fontWeight = FontWeight.Bold)
              }
            }
            Text(
              text = "${r.deliveredCount} delivered • ${r.activeOrdersCount} active • COD Held: ${formatPkrLong(r.codHeldPkr)}",
              style = MaterialTheme.typography.labelMedium,
              color = if (r.codHeldPkr > 0) BfcOrange else BfcCharcoal,
              fontWeight = FontWeight.SemiBold,
            )
            OutlinedButton(
              onClick = { statusTarget = r to if (r.status == "ACTIVE") "SUSPENDED" else "ACTIVE" },
              border = BorderStroke(1.dp, if (r.status == "ACTIVE") BfcRed.copy(alpha = 0.5f) else BfcSuccess),
              modifier = Modifier.fillMaxWidth().height(48.dp),
            ) {
              Text(if (r.status == "ACTIVE") "Suspend Rider" else "Reactivate Rider", color = if (r.status == "ACTIVE") BfcRed else BfcSuccess, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }
  }

  if (showCreateDialog) {
    CreateRiderDialog(
      merchants = merchants,
      isMutating = opsState.isMutating,
      onDismiss = { showCreateDialog = false },
      onCreate = { req -> onCreateRider(req) { ok -> if (ok) showCreateDialog = false } },
    )
  }
  statusTarget?.let { (rider, next) ->
    ReasonConfirmDialog(
      title = if (next == "SUSPENDED") "Suspend Rider" else "Reactivate Rider",
      subtitle = "${rider.fullName} (${rider.riderCode})",
      isMutating = opsState.isMutating,
      confirmLabel = if (next == "SUSPENDED") "Suspend" else "Reactivate",
      isDestructive = next == "SUSPENDED",
      onDismiss = { statusTarget = null },
      onConfirm = { reason -> onSetRiderStatus(rider.id, next, reason) { ok -> if (ok) statusTarget = null } },
    )
  }
}

@Composable
private fun ReassignRiderDialog(
  order: AdminOrderRowDto,
  riders: List<AdminRiderRowDto>,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onConfirm: (String, String) -> Unit,
) {
  var selectedRiderId by remember { mutableStateOf(riders.firstOrNull()?.id.orEmpty()) }
  var reason by remember { mutableStateOf("") }
  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text("Reassign Rider (#${order.orderCode})", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(modifier = Modifier.heightIn(max = 360.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (riders.isEmpty()) {
          Text("No active riders available.", style = MaterialTheme.typography.bodySmall, color = BfcRed)
        } else {
          riders.forEach { r ->
            FilterChip(
              selected = selectedRiderId == r.id,
              onClick = { selectedRiderId = r.id },
              label = { Text("${r.fullName} (${r.riderCode}) • ${if (r.isOnline) "Online" else "Offline"}") },
              modifier = Modifier.fillMaxWidth().height(48.dp),
            )
          }
          OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Reason (min 3 chars) *") }, modifier = Modifier.fillMaxWidth())
        }
      }
    },
    confirmButton = {
      Button(
        onClick = { onConfirm(selectedRiderId, reason.trim()) },
        enabled = !isMutating && selectedRiderId.isNotBlank() && reason.trim().length >= 3,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.height(48.dp),
      ) { Text("Assign", color = BfcWhite, fontWeight = FontWeight.Bold) }
    },
    dismissButton = { TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
  )
}

@Composable
private fun OverrideOrderStatusDialog(
  order: AdminOrderRowDto,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onConfirm: (String, String) -> Unit,
) {
  val preDispatchLocked = order.status in setOf("AWAITING_PAYMENT", "AWAITING_ADMIN_APPROVAL")
  val allowedStatuses = remember(order.orderUuid, order.status, order.riderId) {
    if (preDispatchLocked) {
      listOf("CANCELLED")
    } else {
      listOf("PREPARING", "READY_FOR_PICKUP", "ON_THE_WAY", "DELIVERED", "CANCELLED")
        .filter { st -> st != "ON_THE_WAY" || !order.riderId.isNullOrBlank() }
    }
  }
  var nextStatus by remember(order.orderUuid) { mutableStateOf(allowedStatuses.lastOrNull() ?: "CANCELLED") }
  var reason by remember(order.orderUuid) { mutableStateOf("") }
  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text("Update Order #${order.orderCode}", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (preDispatchLocked) {
          Text(
            "Pre-dispatch orders cannot skip verification/approval. Only cancellation is permitted here.",
            style = MaterialTheme.typography.bodySmall,
            color = BfcOrange,
          )
        }
        Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
          allowedStatuses.forEach { st ->
            FilterChip(selected = nextStatus == st, onClick = { nextStatus = st }, label = { Text(st.replace("_", " ")) }, modifier = Modifier.height(48.dp))
          }
        }
        OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Audit Reason (min 3 chars) *") }, maxLines = 3, modifier = Modifier.fillMaxWidth())
      }
    },
    confirmButton = {
      Button(
        onClick = { onConfirm(nextStatus, reason.trim()) },
        enabled = !isMutating && reason.trim().length >= 3,
        colors = ButtonDefaults.buttonColors(containerColor = if (nextStatus == "CANCELLED") BfcRed else BfcSuccess),
        modifier = Modifier.height(48.dp),
      ) { Text("Apply", color = BfcWhite, fontWeight = FontWeight.Bold) }
    },
    dismissButton = { TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
  )
}

@Composable
private fun CreateRiderDialog(
  merchants: List<AdminMerchantRowDto>,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onCreate: (EdgeCreateRiderRequest) -> Unit,
) {
  var fullName by remember { mutableStateOf("") }
  var email by remember { mutableStateOf("") }
  var phone by remember { mutableStateOf("") }
  var password by remember { mutableStateOf("") }
  var riderCode by remember { mutableStateOf("") }
  var vehicle by remember { mutableStateOf("BIKE") }
  var merchantId by remember { mutableStateOf(merchants.firstOrNull()?.id.orEmpty()) }
  var err by remember { mutableStateOf<String?>(null) }

  AlertDialog(
    onDismissRequest = { password = ""; onDismiss() },
    containerColor = BfcWhite,
    title = { Text("Create Rider Account", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(modifier = Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Provisioned via create-rider-account Edge Function. Password is never stored in plaintext.", style = MaterialTheme.typography.bodySmall, color = BfcInfoBlue)
        OutlinedTextField(value = fullName, onValueChange = { fullName = it }, label = { Text("Full Name *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = email, onValueChange = { email = it }, label = { Text("Login Email *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = phone, onValueChange = { phone = it }, label = { Text("Phone (+92...)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = password, onValueChange = { password = it }, label = { Text("Initial Password (min 8 chars) *") }, singleLine = true, visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = riderCode, onValueChange = { riderCode = it }, label = { Text("Rider Code (optional, e.g. BFC-R-09)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
          listOf("BIKE", "BICYCLE", "CAR").forEach { v ->
            FilterChip(selected = vehicle == v, onClick = { vehicle = v }, label = { Text(v) }, modifier = Modifier.height(48.dp))
          }
        }
        if (merchants.isNotEmpty()) {
          Text("Assigned Merchant *", style = MaterialTheme.typography.labelMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
          Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            merchants.forEach { m ->
              FilterChip(selected = merchantId == m.id, onClick = { merchantId = m.id }, label = { Text(m.name) }, modifier = Modifier.height(48.dp))
            }
          }
        } else {
          OutlinedTextField(value = merchantId, onValueChange = { merchantId = it }, label = { Text("Merchant ID *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
        err?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = BfcRed) }
      }
    },
    confirmButton = {
      Button(
        enabled = !isMutating,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        onClick = {
          when {
            fullName.trim().length < 2 -> err = "Enter rider name."
            !email.contains("@") -> err = "Enter valid email."
            password.length < 8 -> err = "Password must be at least 8 chars."
            merchantId.isBlank() -> err = "Assign a merchant."
            else -> {
              val pwd = password
              password = ""
              err = null
              onCreate(EdgeCreateRiderRequest(fullName.trim(), email.trim().lowercase(), phone.trim(), pwd, merchantId.trim(), vehicle, riderCode.trim()))
            }
          }
        },
        modifier = Modifier.height(48.dp),
      ) { Text("Create Rider", color = BfcWhite, fontWeight = FontWeight.Bold) }
    },
    dismissButton = { TextButton(onClick = { password = ""; onDismiss() }, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
  )
}

@Composable
internal fun AdminInlineErrorCard(message: String, onRetry: () -> Unit) {
  Surface(shape = RoundedCornerShape(14.dp), color = BfcRedSoft, border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.35f)), modifier = Modifier.fillMaxWidth()) {
    Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Text(message, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
      OutlinedButton(onClick = onRetry, modifier = Modifier.height(48.dp)) { Text("Retry", color = BfcRed, fontWeight = FontWeight.Bold) }
    }
  }
}

@Composable
internal fun ReasonConfirmDialog(
  title: String,
  subtitle: String,
  isMutating: Boolean,
  confirmLabel: String,
  isDestructive: Boolean,
  minReasonLength: Int = 3,
  onDismiss: () -> Unit,
  onConfirm: (String) -> Unit,
) {
  var reason by remember { mutableStateOf("") }
  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text(title, fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(subtitle, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Reason (min $minReasonLength chars) *") }, maxLines = 3, modifier = Modifier.fillMaxWidth())
      }
    },
    confirmButton = {
      Button(
        onClick = { onConfirm(reason.trim()) },
        enabled = !isMutating && reason.trim().length >= minReasonLength,
        colors = ButtonDefaults.buttonColors(containerColor = if (isDestructive) BfcRed else BfcSuccess),
        modifier = Modifier.height(48.dp),
      ) { Text(confirmLabel, color = BfcWhite, fontWeight = FontWeight.Bold) }
    },
    dismissButton = { TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
  )
}
