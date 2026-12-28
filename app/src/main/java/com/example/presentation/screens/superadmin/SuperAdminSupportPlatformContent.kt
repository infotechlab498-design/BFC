package com.example.presentation.screens.superadmin

import android.content.Intent
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Assessment
import androidx.compose.material.icons.filled.Chat
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.LocalOffer
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.People
import androidx.compose.material.icons.filled.ReportProblem
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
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
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminAppSettingRowDto
import com.example.data.supabase.AdminComplaintRowDto
import com.example.data.supabase.AdminCustomerRowDto
import com.example.data.supabase.AdminDateFilter
import com.example.data.supabase.AdminDeliveryAreaRowDto
import com.example.data.supabase.AdminOfferRowDto
import com.example.data.supabase.RpcAdminUpsertDeliveryAreaRequest
import com.example.data.supabase.RpcAdminUpsertOfferRequest
import com.example.data.supabase.RpcAdminUpsertSettingRequest
import com.example.data.supabase.formatPkrLong
import com.example.data.supabase.normalizeBfcSlugId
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
import kotlin.math.roundToInt

// ---- Phase F: Customers ----

@Composable
fun SuperAdminCustomersContent(
  opsState: SuperAdminOpsUiState,
  onSearchChange: (String) -> Unit,
  onApplySearch: () -> Unit,
  onStatusFilterChange: (String) -> Unit,
  onRefresh: () -> Unit,
  onSetCustomerStatus: (uid: String, status: String, reason: String, (Boolean) -> Unit) -> Unit,
  onInspectLoyalty: (uid: String) -> Unit = {},
  onCloseLoyalty: () -> Unit = {},
) {
  var statusTarget by remember { mutableStateOf<Pair<AdminCustomerRowDto, String>?>(null) }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    item {
      OutlinedTextField(
        value = opsState.customerSearch,
        onValueChange = onSearchChange,
        label = { Text("Search customer name, email, phone") },
        singleLine = true,
        trailingIcon = {
          IconButton(onClick = onApplySearch, modifier = Modifier.testTag("admin_customer_search_btn")) {
            Icon(Icons.Filled.Search, contentDescription = "Search customers", tint = BfcCharcoal)
          }
        },
        modifier = Modifier.fillMaxWidth().testTag("admin_customer_search_input"),
      )
    }
    item {
      Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        listOf("ALL", "ACTIVE", "SUSPENDED").forEach { st ->
          FilterChip(
            selected = opsState.customerStatusFilter == st,
            onClick = { onStatusFilterChange(st) },
            label = { Text(st) },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    if (opsState.customers.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.People, "No customers found", "Registered customer profiles appear here.") }
    } else {
      items(opsState.customers, key = { it.uid }) { cust ->
        val isActive = cust.status.equals("ACTIVE", ignoreCase = true)
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
              Column(modifier = Modifier.weight(1f)) {
                Text(cust.fullName.ifBlank { "Unnamed Customer" }, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                Text(cust.email.ifBlank { cust.phone }, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              }
              StatusTag(label = cust.status, isPositive = isActive)
            }
            if (cust.phone.isNotBlank() && cust.email.isNotBlank()) {
              Text("Phone: ${cust.phone}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
            }
            Text(
              text = "${cust.ordersCount} orders • Spend ${formatPkrLong(cust.totalSpendPkr)} • ${cust.addressesCount} addresses • Joined ${cust.joinedLabel}",
              style = MaterialTheme.typography.labelSmall,
              color = BfcCharcoal,
            )
            HorizontalDivider(color = BfcBorder)
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
              OutlinedButton(
                onClick = { onInspectLoyalty(cust.uid) },
                modifier = Modifier.weight(1f).height(48.dp),
              ) {
                Text("COD / Coins", color = BfcInfoBlue, fontWeight = FontWeight.Bold)
              }
              OutlinedButton(
                onClick = { statusTarget = cust to if (isActive) "SUSPENDED" else "ACTIVE" },
                border = BorderStroke(1.dp, if (isActive) BfcRed.copy(alpha = 0.5f) else BfcSuccess.copy(alpha = 0.6f)),
                modifier = Modifier.weight(1f).height(48.dp).testTag("admin_customer_toggle_${cust.uid}"),
              ) {
                Text(
                  text = if (isActive) "Suspend" else "Reactivate",
                  color = if (isActive) BfcRed else BfcSuccess,
                  fontWeight = FontWeight.Bold,
                )
              }
            }
          }
        }
      }
    }
  }

  statusTarget?.let { (cust, nextStatus) ->
    val suspending = nextStatus == "SUSPENDED"
    ReasonConfirmDialog(
      title = if (suspending) "Suspend ${cust.fullName.ifBlank { cust.email }}?" else "Reactivate ${cust.fullName.ifBlank { cust.email }}?",
      subtitle = if (suspending) "Customer will be blocked from placing new orders until reactivated." else "Customer ordering access will be restored.",
      isMutating = opsState.isMutating,
      confirmLabel = if (suspending) "Suspend" else "Reactivate",
      isDestructive = suspending,
      onDismiss = { statusTarget = null },
      onConfirm = { reason ->
        onSetCustomerStatus(cust.uid, nextStatus, reason) { ok -> if (ok) statusTarget = null }
      },
    )
  }

  opsState.activeCustomerLoyalty?.let { detail ->
    AlertDialog(
      onDismissRequest = onCloseLoyalty,
      title = { Text("COD & Loyalty Summary", fontWeight = FontWeight.Bold) },
      text = {
        Column(modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
          Text("COD Verified: ${if (detail.isCodVerified) "YES" else "NO"} • Blocked: ${if (detail.codBlocked) "YES" else "NO"}", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
          Text("Premium Customer: ${if (detail.isPremiumCustomer) "YES" else "NO"} • Total Coins: ${detail.totalCoins}", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
          if (detail.monthlyHistory.isNotEmpty()) {
            Text("Monthly History (PKT):", style = MaterialTheme.typography.labelMedium, color = BfcMutedText)
            detail.monthlyHistory.forEach { m ->
              Text("${m.monthKey}: ${m.qualifyingOrdersCount}/${m.thresholdSnapshot} • ${if (m.isQualified) "Qualified (+${m.coinsAwarded}c)" else "Not qualified"}", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            }
          }
          if (detail.rewards.isNotEmpty()) {
            Text("Rewards:", style = MaterialTheme.typography.labelMedium, color = BfcMutedText)
            detail.rewards.forEach { r ->
              Text("${r.rewardCode} (${r.discountPercent}%) — ${r.status}", style = MaterialTheme.typography.bodySmall, color = BfcSuccess)
            }
          }
        }
      },
      confirmButton = { TextButton(onClick = onCloseLoyalty) { Text("Close") } },
    )
  }
}

// ---- Phase F: Support Inbox & Complaints ----

@Composable
fun SuperAdminChatsSupportContent(
  opsState: SuperAdminOpsUiState,
  onComplaintFilterChange: (String) -> Unit,
  onRefresh: () -> Unit,
  onOpenThread: (String) -> Unit,
  onCloseThread: () -> Unit,
  onSendReply: (threadUid: String, body: String, orderCode: String?, (Boolean) -> Unit) -> Unit,
  onUpdateComplaint: (id: String, status: String, notes: String, (Boolean) -> Unit) -> Unit,
) {
  var showComplaints by remember { mutableStateOf(false) }
  var editingComplaint by remember { mutableStateOf<AdminComplaintRowDto?>(null) }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    item {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        FilterChip(
          selected = !showComplaints,
          onClick = { showComplaints = false },
          label = { Text("Support Inbox (${opsState.supportThreads.size})") },
          colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
          modifier = Modifier.weight(1f).height(48.dp).testTag("admin_tab_inbox"),
        )
        FilterChip(
          selected = showComplaints,
          onClick = { showComplaints = true },
          label = { Text("Complaints (${opsState.complaints.size})") },
          colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
          modifier = Modifier.weight(1f).height(48.dp).testTag("admin_tab_complaints"),
        )
      }
    }

    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }

    if (!showComplaints) {
      if (opsState.supportThreads.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
        item { EmptyRoleCard(Icons.Filled.Chat, "No support threads", "Customer, merchant, and rider messages appear here.") }
      } else {
        items(opsState.supportThreads, key = { it.threadUid }) { thread ->
          Surface(
            shape = RoundedCornerShape(16.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, if (thread.hasFlag) BfcOrange else BfcBorder),
            modifier = Modifier
              .fillMaxWidth()
              .clickable { onOpenThread(thread.threadUid) }
              .testTag("admin_thread_${thread.threadUid}"),
          ) {
            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text(
                  text = "${thread.userName.ifBlank { thread.userEmail }} (${thread.userRole})",
                  style = MaterialTheme.typography.titleSmall,
                  color = BfcCharcoal,
                  fontWeight = FontWeight.Bold,
                  modifier = Modifier.weight(1f),
                  maxLines = 1,
                  overflow = TextOverflow.Ellipsis,
                )
                if (thread.unreadCount > 0) {
                  Box(
                    modifier = Modifier
                      .clip(RoundedCornerShape(8.dp))
                      .background(BfcRed)
                      .padding(horizontal = 8.dp, vertical = 2.dp),
                  ) {
                    Text("${thread.unreadCount} new", style = MaterialTheme.typography.labelSmall, color = BfcWhite, fontWeight = FontWeight.Bold)
                  }
                }
              }
              Text(thread.lastMessage, style = MaterialTheme.typography.bodySmall, color = BfcMutedText, maxLines = 2, overflow = TextOverflow.Ellipsis)
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text(thread.lastAt, style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
                if (thread.hasFlag) {
                  Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Icon(Icons.Filled.Flag, contentDescription = "Flagged message", tint = BfcOrange, modifier = Modifier.size(14.dp))
                    Text("Flagged intent", style = MaterialTheme.typography.labelSmall, color = BfcOrange, fontWeight = FontWeight.Bold)
                  }
                }
              }
            }
          }
        }
      }
    } else {
      item {
        Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          listOf("ALL", "OPEN", "IN_REVIEW", "ESCALATED", "RESOLVED", "CLOSED").forEach { st ->
            FilterChip(
              selected = opsState.complaintStatusFilter == st,
              onClick = { onComplaintFilterChange(st) },
              label = { Text(st.replace("_", " ")) },
              colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
              modifier = Modifier.height(48.dp),
            )
          }
        }
      }
      if (opsState.complaints.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
        item { EmptyRoleCard(Icons.Filled.ReportProblem, "No complaints", "Escalated issues matching this status appear here.") }
      } else {
        items(opsState.complaints, key = { it.id }) { c ->
          val resolved = c.status in setOf("RESOLVED", "CLOSED")
          Surface(shape = RoundedCornerShape(16.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text(c.subject, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                StatusTag(label = c.status.replace("_", " "), isPositive = resolved, isWarning = c.status == "ESCALATED")
              }
              Text("Order #${c.orderCode.ifBlank { "N/A" }} • ${c.merchantName.ifBlank { "Platform" }} • ${c.severity} • ${c.createdLabel}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
              if (c.description.isNotBlank()) {
                Text(c.description, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
              }
              if (c.resolutionNotes.isNotBlank()) {
                Text("Notes: ${c.resolutionNotes}", style = MaterialTheme.typography.bodySmall, color = BfcInfoBlue)
              }
              HorizontalDivider(color = BfcBorder)
              OutlinedButton(onClick = { editingComplaint = c }, modifier = Modifier.fillMaxWidth().height(48.dp)) {
                Icon(Icons.Filled.Edit, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcCharcoal)
                Spacer(Modifier.width(6.dp))
                Text("Update Status & Notes", color = BfcCharcoal, fontWeight = FontWeight.Bold)
              }
            }
          }
        }
      }
    }
  }

  opsState.activeThreadUid?.let { threadUid ->
    val thread = opsState.supportThreads.firstOrNull { it.threadUid == threadUid }
    var replyText by remember(threadUid) { mutableStateOf("") }
    var orderCodeText by remember(threadUid) { mutableStateOf("") }
    AlertDialog(
      onDismissRequest = onCloseThread,
      title = { Text(thread?.userName?.ifBlank { thread.userEmail } ?: "Support Thread", fontWeight = FontWeight.Bold) },
      text = {
        Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Column(
            modifier = Modifier
              .fillMaxWidth()
              .heightIn(min = 120.dp, max = 260.dp)
              .clip(RoundedCornerShape(10.dp))
              .background(BfcBackground)
              .verticalScroll(rememberScrollState())
              .padding(8.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
          ) {
            if (opsState.activeThreadMessages.isEmpty()) {
              Text("No messages loaded.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            } else {
              opsState.activeThreadMessages.forEach { msg ->
                val isAdmin = msg.senderRole.equals("SUPER_ADMIN", ignoreCase = true)
                Surface(
                  shape = RoundedCornerShape(10.dp),
                  color = if (isAdmin) BfcRedSoft else BfcWhite,
                  border = BorderStroke(1.dp, if (msg.isFlaggedIntent) BfcOrange else BfcBorder),
                  modifier = Modifier.fillMaxWidth(),
                ) {
                  Column(modifier = Modifier.padding(8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                      text = "${msg.senderRole} • ${msg.sentAt}" + if (msg.orderCode.isNotBlank()) " • #${msg.orderCode}" else "",
                      style = MaterialTheme.typography.labelSmall,
                      color = if (isAdmin) BfcRed else BfcMutedText,
                      fontWeight = FontWeight.Bold,
                    )
                    Text(msg.body, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
                  }
                }
              }
            }
          }
          OutlinedTextField(
            value = orderCodeText,
            onValueChange = { orderCodeText = it },
            label = { Text("Order # reference (optional)") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
          )
          OutlinedTextField(
            value = replyText,
            onValueChange = { replyText = it },
            label = { Text("Reply message") },
            minLines = 2,
            maxLines = 4,
            modifier = Modifier.fillMaxWidth().testTag("admin_support_reply_input"),
          )
        }
      },
      confirmButton = {
        Button(
          onClick = {
            onSendReply(threadUid, replyText.trim(), orderCodeText.trim().ifBlank { null }) { ok ->
              if (ok) { replyText = ""; orderCodeText = "" }
            }
          },
          enabled = replyText.trim().isNotEmpty() && !opsState.isMutating,
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.height(48.dp).testTag("admin_support_reply_send"),
        ) {
          Icon(Icons.AutoMirrored.Filled.Send, contentDescription = null, modifier = Modifier.size(16.dp))
          Spacer(Modifier.width(6.dp))
          Text("Send")
        }
      },
      dismissButton = {
        TextButton(onClick = onCloseThread, modifier = Modifier.height(48.dp)) { Text("Close") }
      },
    )
  }

  editingComplaint?.let { c ->
    var status by remember(c.id) { mutableStateOf(c.status) }
    var notes by remember(c.id) { mutableStateOf(c.resolutionNotes) }
    AlertDialog(
      onDismissRequest = { editingComplaint = null },
      title = { Text("Resolve Complaint", fontWeight = FontWeight.Bold) },
      text = {
        Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text(c.subject, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = BfcCharcoal)
          Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("OPEN", "IN_REVIEW", "ESCALATED", "RESOLVED", "CLOSED").forEach { st ->
              FilterChip(
                selected = status == st,
                onClick = { status = st },
                label = { Text(st.replace("_", " ")) },
                colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
                modifier = Modifier.height(48.dp),
              )
            }
          }
          OutlinedTextField(
            value = notes,
            onValueChange = { notes = it },
            label = { Text("Resolution notes") },
            minLines = 2,
            maxLines = 4,
            modifier = Modifier.fillMaxWidth(),
          )
        }
      },
      confirmButton = {
        Button(
          onClick = { onUpdateComplaint(c.id, status, notes.trim()) { ok -> if (ok) editingComplaint = null } },
          enabled = !opsState.isMutating,
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.height(48.dp),
        ) { Text("Save") }
      },
      dismissButton = {
        TextButton(onClick = { editingComplaint = null }, modifier = Modifier.height(48.dp)) { Text("Cancel") }
      },
    )
  }
}

// ---- Phase G: Delivery Areas ----

@Composable
fun SuperAdminDeliveryAreasContent(
  opsState: SuperAdminOpsUiState,
  onRefresh: () -> Unit,
  onUpsertArea: (RpcAdminUpsertDeliveryAreaRequest, (Boolean) -> Unit) -> Unit,
) {
  var editing by remember { mutableStateOf<AdminDeliveryAreaRowDto?>(null) }
  var showCreate by remember { mutableStateOf(false) }

  LazyColumn(modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    item {
      Button(
        onClick = { showCreate = true },
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.fillMaxWidth().height(48.dp).testTag("admin_add_area_btn"),
      ) {
        Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Text("Add Delivery Area", fontWeight = FontWeight.Bold)
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    if (opsState.adminAreas.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.LocationOn, "No delivery areas", "Configure cities, fees, and coverage radius.") }
    } else {
      items(opsState.adminAreas, key = { it.id }) { area ->
        Surface(shape = RoundedCornerShape(16.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
              Column(modifier = Modifier.weight(1f)) {
                Text(area.displayLabel.ifBlank { area.name }, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                Text("${area.city} • ID: ${area.id} • ${area.merchantsCount} merchants", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
              }
              StatusTag(label = if (area.isActive) "ACTIVE" else "PAUSED", isPositive = area.isActive)
            }
            Text(
              "Fee PKR ${area.deliveryFeePkr} • Free above PKR ${area.freeDeliveryThresholdPkr} • Min PKR ${area.minOrderPkr} • Radius ${area.radiusKm} km",
              style = MaterialTheme.typography.bodySmall,
              color = BfcCharcoal,
            )
            OutlinedButton(onClick = { editing = area }, modifier = Modifier.fillMaxWidth().height(48.dp)) {
              Icon(Icons.Filled.Edit, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcCharcoal)
              Spacer(Modifier.width(6.dp))
              Text("Edit Coverage & Fee", color = BfcCharcoal, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }
  }

  if (showCreate || editing != null) {
    AreaEditorDialog(
      existing = editing,
      isMutating = opsState.isMutating,
      onDismiss = { showCreate = false; editing = null },
      onSave = { req -> onUpsertArea(req) { ok -> if (ok) { showCreate = false; editing = null } } },
    )
  }
}

@Composable
private fun AreaEditorDialog(
  existing: AdminDeliveryAreaRowDto?,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onSave: (RpcAdminUpsertDeliveryAreaRequest) -> Unit,
) {
  var id by remember { mutableStateOf(existing?.id ?: "") }
  var city by remember { mutableStateOf(existing?.city ?: "Rawalpindi") }
  var name by remember { mutableStateOf(existing?.name ?: "") }
  var label by remember { mutableStateOf(existing?.displayLabel ?: "") }
  var fee by remember { mutableStateOf((existing?.deliveryFeePkr ?: 100).toString()) }
  var freeAbove by remember { mutableStateOf((existing?.freeDeliveryThresholdPkr ?: 1500).toString()) }
  var minOrder by remember { mutableStateOf((existing?.minOrderPkr ?: 0).toString()) }
  var radius by remember { mutableStateOf((existing?.radiusKm ?: 7.0).toString()) }
  var sortOrder by remember { mutableStateOf((existing?.sortOrder ?: 10).toString()) }
  var isActive by remember { mutableStateOf(existing?.isActive ?: true) }

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text(if (existing == null) "New Delivery Area" else "Edit Area", fontWeight = FontWeight.Bold) },
    text = {
      Column(modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(value = id, onValueChange = { id = it }, label = { Text("Area ID (e.g. rwp-saddar)") }, enabled = existing == null, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = city, onValueChange = { city = it }, label = { Text("City") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("Area name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = label, onValueChange = { label = it }, label = { Text("Display label") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = fee, onValueChange = { fee = it }, label = { Text("Fee PKR") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.weight(1f))
          OutlinedTextField(value = minOrder, onValueChange = { minOrder = it }, label = { Text("Min PKR") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = freeAbove, onValueChange = { freeAbove = it }, label = { Text("Free above") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.weight(1f))
          OutlinedTextField(value = radius, onValueChange = { radius = it }, label = { Text("Radius km") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true, modifier = Modifier.weight(1f))
        }
        OutlinedTextField(value = sortOrder, onValueChange = { sortOrder = it }, label = { Text("Sort order") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
          Text("Active for orders", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal)
          Switch(checked = isActive, onCheckedChange = { isActive = it })
        }
      }
    },
    confirmButton = {
      Button(
        onClick = {
          onSave(
            RpcAdminUpsertDeliveryAreaRequest(
              id = normalizeBfcSlugId(id),
              city = city.trim(),
              name = name.trim(),
              displayLabel = label.trim().ifBlank { "${name.trim()}, ${city.trim()}" },
              centerLat = existing?.centerLat ?: 33.6261,
              centerLng = existing?.centerLng ?: 73.0714,
              radiusKm = radius.toDoubleOrNull() ?: 7.0,
              deliveryFeePkr = fee.toIntOrNull() ?: 100,
              freeThresholdPkr = freeAbove.toIntOrNull() ?: 1500,
              minOrderPkr = minOrder.toIntOrNull() ?: 0,
              isActive = isActive,
              sortOrder = sortOrder.toIntOrNull() ?: 10,
            ),
          )
        },
        enabled = id.isNotBlank() && city.isNotBlank() && name.isNotBlank() && !isMutating,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.height(48.dp),
      ) { Text("Save Area") }
    },
    dismissButton = { TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
  )
}

// ---- Phase G: Offers & Funding Split ----

@Composable
fun SuperAdminOffersContent(
  opsState: SuperAdminOpsUiState,
  onRefresh: () -> Unit,
  onUpsertOffer: (RpcAdminUpsertOfferRequest, (Boolean) -> Unit) -> Unit,
) {
  var editing by remember { mutableStateOf<AdminOfferRowDto?>(null) }
  var showCreate by remember { mutableStateOf(false) }

  LazyColumn(modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    item {
      Button(
        onClick = { showCreate = true },
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.fillMaxWidth().height(48.dp).testTag("admin_add_offer_btn"),
      ) {
        Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Text("Create Special Offer", fontWeight = FontWeight.Bold)
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    if (opsState.offers.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.LocalOffer, "No offers configured", "Manage promotions and BFC vs Merchant subsidy splits.") }
    } else {
      items(opsState.offers, key = { it.id }) { offer ->
        Surface(shape = RoundedCornerShape(16.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
              Column(modifier = Modifier.weight(1f)) {
                Text(offer.title, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                Text("Code: ${offer.promoCode.ifBlank { "NONE" }} • ${offer.highlightBadge} • ${offer.expiryLabel}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
              }
              StatusTag(label = if (offer.isActive) "LIVE" else "OFF", isPositive = offer.isActive)
            }
            Text(
              "PKR ${offer.discountedPricePkr} (was PKR ${offer.originalPricePkr}) • Min order PKR ${offer.minOrderPkr}",
              style = MaterialTheme.typography.bodySmall,
              color = BfcCharcoal,
            )
            Text(
              "Funding split: BFC ${offer.bfcFundingPercent.roundToInt()}% / Merchant ${offer.merchantFundingPercent.roundToInt()}%",
              style = MaterialTheme.typography.labelSmall,
              color = BfcInfoBlue,
              fontWeight = FontWeight.SemiBold,
            )
            OutlinedButton(onClick = { editing = offer }, modifier = Modifier.fillMaxWidth().height(48.dp)) {
              Icon(Icons.Filled.Edit, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcCharcoal)
              Spacer(Modifier.width(6.dp))
              Text("Edit Offer & Split", color = BfcCharcoal, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }
  }

  if (showCreate || editing != null) {
    OfferEditorDialog(
      existing = editing,
      isMutating = opsState.isMutating,
      onDismiss = { showCreate = false; editing = null },
      onSave = { req -> onUpsertOffer(req) { ok -> if (ok) { showCreate = false; editing = null } } },
    )
  }
}

@Composable
private fun OfferEditorDialog(
  existing: AdminOfferRowDto?,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onSave: (RpcAdminUpsertOfferRequest) -> Unit,
) {
  var id by remember { mutableStateOf(existing?.id ?: "") }
  var title by remember { mutableStateOf(existing?.title ?: "") }
  var badge by remember { mutableStateOf(existing?.highlightBadge ?: "DEAL") }
  var subtitle by remember { mutableStateOf(existing?.subtitle ?: "") }
  var description by remember { mutableStateOf(existing?.description ?: "") }
  var code by remember { mutableStateOf(existing?.promoCode ?: "") }
  var origPrice by remember { mutableStateOf((existing?.originalPricePkr ?: 1000).toString()) }
  var discPrice by remember { mutableStateOf((existing?.discountedPricePkr ?: 800).toString()) }
  var minOrder by remember { mutableStateOf((existing?.minOrderPkr ?: 500).toString()) }
  var expiry by remember { mutableStateOf(existing?.expiryLabel ?: "Limited time") }
  var bfcPct by remember { mutableFloatStateOf((existing?.bfcFundingPercent ?: 100.0).toFloat()) }
  var isActive by remember { mutableStateOf(existing?.isActive ?: true) }

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text(if (existing == null) "Create Offer" else "Edit Offer", fontWeight = FontWeight.Bold) },
    text = {
      Column(modifier = Modifier.fillMaxWidth().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(value = id, onValueChange = { id = it }, label = { Text("Offer ID (e.g. offer-eid-1)") }, enabled = existing == null, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = title, onValueChange = { title = it }, label = { Text("Title") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = code, onValueChange = { code = it.uppercase() }, label = { Text("Promo code") }, singleLine = true, modifier = Modifier.weight(1f))
          OutlinedTextField(value = badge, onValueChange = { badge = it }, label = { Text("Badge") }, singleLine = true, modifier = Modifier.weight(1f))
        }
        OutlinedTextField(value = subtitle, onValueChange = { subtitle = it }, label = { Text("Subtitle") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = description, onValueChange = { description = it }, label = { Text("Description") }, maxLines = 3, modifier = Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = origPrice, onValueChange = { origPrice = it }, label = { Text("Original PKR") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.weight(1f))
          OutlinedTextField(value = discPrice, onValueChange = { discPrice = it }, label = { Text("Offer PKR") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = minOrder, onValueChange = { minOrder = it }, label = { Text("Min order") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.weight(1f))
          OutlinedTextField(value = expiry, onValueChange = { expiry = it }, label = { Text("Expiry label") }, singleLine = true, modifier = Modifier.weight(1f))
        }
        Text(
          "Funding Split: BFC ${bfcPct.roundToInt()}% / Merchant ${100 - bfcPct.roundToInt()}%",
          style = MaterialTheme.typography.labelMedium,
          color = BfcCharcoal,
          fontWeight = FontWeight.Bold,
        )
        Slider(
          value = bfcPct,
          onValueChange = { bfcPct = (it / 5f).roundToInt() * 5f },
          valueRange = 0f..100f,
          colors = SliderDefaults.colors(thumbColor = BfcRed, activeTrackColor = BfcRed),
        )
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
          Text("Active", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal)
          Switch(checked = isActive, onCheckedChange = { isActive = it })
        }
      }
    },
    confirmButton = {
      Button(
        onClick = {
          onSave(
            RpcAdminUpsertOfferRequest(
              id = normalizeBfcSlugId(id),
              title = title.trim(),
              highlightBadge = badge.trim().ifBlank { "DEAL" },
              subtitle = subtitle.trim(),
              description = description.trim(),
              promoCode = code.trim(),
              originalPricePkr = origPrice.toIntOrNull() ?: 0,
              discountedPricePkr = discPrice.toIntOrNull() ?: 0,
              minOrderPkr = minOrder.toIntOrNull() ?: 0,
              expiryLabel = expiry.trim().ifBlank { "Limited time" },
              bfcFundingPercent = bfcPct.roundToInt().toDouble(),
              isActive = isActive,
            ),
          )
        },
        enabled = id.isNotBlank() && title.isNotBlank() && !isMutating,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.height(48.dp),
      ) { Text("Save Offer") }
    },
    dismissButton = { TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
  )
}

// ---- Phase G: Reports & Safe CSV Export ----

@Composable
fun SuperAdminReportsContent(
  opsState: SuperAdminOpsUiState,
  onSelectReportType: (String) -> Unit,
  onSelectDateFilter: (AdminDateFilter) -> Unit,
  onRefresh: () -> Unit,
) {
  val context = LocalContext.current

  LazyColumn(modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    item {
      Text("Report Type", style = MaterialTheme.typography.labelMedium, color = BfcMutedText, fontWeight = FontWeight.Bold)
      Spacer(Modifier.height(4.dp))
      Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf("ORDERS", "MERCHANTS", "PAYMENTS", "EXPENSES").forEach { type ->
          FilterChip(
            selected = opsState.reportType == type,
            onClick = { onSelectReportType(type) },
            label = { Text(type) },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }
    item {
      Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf(AdminDateFilter.TODAY, AdminDateFilter.LAST_7_DAYS, AdminDateFilter.LAST_30_DAYS, AdminDateFilter.THIS_MONTH, AdminDateFilter.PREVIOUS_MONTH).forEach { f ->
          FilterChip(
            selected = opsState.financeDateFilter == f,
            onClick = { onSelectDateFilter(f); onRefresh() },
            label = { Text(f.label) },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcCharcoal, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    if (opsState.reportRows.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.Assessment, "No report rows", "Select a wider date window or another report type.") }
    } else if (opsState.reportRows.isNotEmpty()) {
      item {
        Surface(shape = RoundedCornerShape(16.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
              Text("${opsState.reportType} Report", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              Text("${opsState.reportRows.size} rows", style = MaterialTheme.typography.labelMedium, color = BfcRed, fontWeight = FontWeight.Bold)
            }
            Text("Formula-injection protected CSV preview:", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
            Box(
              modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 100.dp, max = 260.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(BfcBackground)
                .horizontalScroll(rememberScrollState())
                .verticalScroll(rememberScrollState())
                .padding(10.dp),
            ) {
              Text(
                text = opsState.reportCsvPreview.lines().take(25).joinToString("\n"),
                style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace),
                color = BfcCharcoal,
              )
            }
            Button(
              onClick = {
                val share = Intent(Intent.ACTION_SEND).apply {
                  type = "text/csv"
                  putExtra(Intent.EXTRA_SUBJECT, "BFC_${opsState.reportType}_${opsState.financeDateFilter.name}.csv")
                  putExtra(Intent.EXTRA_TEXT, opsState.reportCsvPreview)
                }
                context.startActivity(Intent.createChooser(share, "Export BFC CSV Report"))
              },
              colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
              modifier = Modifier.fillMaxWidth().height(48.dp).testTag("admin_export_csv_btn"),
            ) {
              Icon(Icons.Filled.Share, contentDescription = null, modifier = Modifier.size(18.dp))
              Spacer(Modifier.width(8.dp))
              Text("Export / Share CSV", fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }
  }
}

// ---- Phase G: Platform Settings ----

@Composable
fun SuperAdminSettingsContent(
  opsState: SuperAdminOpsUiState,
  onRefresh: () -> Unit,
  onUpsertSetting: (RpcAdminUpsertSettingRequest, (Boolean) -> Unit) -> Unit,
  onUpsertSupportContact: (whatsappNumber: String, displayLabel: String, isEnabled: Boolean, reason: String, (Boolean) -> Unit) -> Unit = { _, _, _, _, _ -> },
) {
  var editing by remember { mutableStateOf<AdminAppSettingRowDto?>(null) }
  var showCreate by remember { mutableStateOf(false) }
  var showWhatsappDialog by remember { mutableStateOf(false) }

  LazyColumn(modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    item {
      val sc = opsState.supportContact
      Surface(
        shape = RoundedCornerShape(16.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, if (sc?.isAvailable == true) BfcSuccess.copy(alpha = 0.45f) else BfcBorder),
        modifier = Modifier.fillMaxWidth().testTag("admin_whatsapp_support_card"),
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
          Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.weight(1f)) {
              Icon(Icons.Filled.Chat, contentDescription = null, tint = BfcSuccess, modifier = Modifier.size(20.dp))
              Text(
                text = sc?.displayLabel?.ifBlank { "Official WhatsApp Payment Support" } ?: "Official WhatsApp Payment Support",
                style = MaterialTheme.typography.titleSmall,
                color = BfcCharcoal,
                fontWeight = FontWeight.Bold,
              )
            }
            StatusTag(
              label = if (sc?.isAvailable == true) "ENABLED" else "DISABLED",
              isPositive = sc?.isAvailable == true,
              isWarning = false,
            )
          }
          Text(
            text = if (!sc?.whatsappNumber.isNullOrBlank()) {
              "WhatsApp #: ${sc?.whatsappNumber}"
            } else {
              "Not configured — Contact BFC on WhatsApp button stays hidden in customer checkout."
            },
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
          OutlinedButton(
            onClick = { showWhatsappDialog = true },
            enabled = !opsState.isMutating,
            modifier = Modifier.fillMaxWidth().height(48.dp).testTag("admin_edit_whatsapp_support_button"),
          ) {
            Icon(Icons.Filled.Edit, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcCharcoal)
            Spacer(Modifier.width(6.dp))
            Text("Configure WhatsApp Support", color = BfcCharcoal, fontWeight = FontWeight.Bold)
          }
        }
      }
    }

    item {
      Button(
        onClick = { showCreate = true },
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.fillMaxWidth().height(48.dp).testTag("admin_add_setting_btn"),
      ) {
        Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Text("Add Setting Key", fontWeight = FontWeight.Bold)
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    if (opsState.settings.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.Settings, "No settings found", "Store public and admin-only JSON config keys here.") }
    } else {
      items(opsState.settings, key = { it.key }) { setting ->
        Surface(shape = RoundedCornerShape(16.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
              Text(setting.key, style = MaterialTheme.typography.titleSmall.copy(fontFamily = FontFamily.Monospace), color = BfcCharcoal, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
              StatusTag(label = if (setting.isPublic) "PUBLIC" else "ADMIN ONLY", isPositive = !setting.isPublic, isWarning = setting.isPublic)
            }
            Text(setting.valueJson, style = MaterialTheme.typography.bodySmall.copy(fontFamily = FontFamily.Monospace), color = BfcMutedText, maxLines = 3, overflow = TextOverflow.Ellipsis)
            Text("Updated: ${setting.updatedLabel}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
            OutlinedButton(onClick = { editing = setting }, modifier = Modifier.fillMaxWidth().height(48.dp)) {
              Icon(Icons.Filled.Edit, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcCharcoal)
              Spacer(Modifier.width(6.dp))
              Text("Edit Setting", color = BfcCharcoal, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }
  }

  if (showWhatsappDialog) {
    EditSupportContactDialog(
      current = opsState.supportContact,
      isMutating = opsState.isMutating,
      onDismiss = { showWhatsappDialog = false },
      onSave = { number, label, enabled, reason ->
        onUpsertSupportContact(number, label, enabled, reason) { ok ->
          if (ok) showWhatsappDialog = false
        }
      },
    )
  }

  if (showCreate || editing != null) {
    SettingEditorDialog(
      existing = editing,
      isMutating = opsState.isMutating,
      onDismiss = { showCreate = false; editing = null },
      onSave = { req -> onUpsertSetting(req) { ok -> if (ok) { showCreate = false; editing = null } } },
    )
  }
}

@Composable
private fun EditSupportContactDialog(
  current: com.example.domain.model.PublicSupportContact?,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onSave: (whatsappNumber: String, displayLabel: String, isEnabled: Boolean, reason: String) -> Unit,
) {
  var number by remember(current) { mutableStateOf(current?.whatsappNumber.orEmpty()) }
  var displayLabel by remember(current) { mutableStateOf(current?.displayLabel ?: "BFC Payment Support") }
  var isEnabled by remember(current) { mutableStateOf(current?.isEnabled ?: false) }
  var reason by remember { mutableStateOf("") }
  val digitsCount = number.count { it.isDigit() }
  val canSave = !isMutating &&
    reason.trim().length >= 3 &&
    (!isEnabled || digitsCount >= 10)

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Official WhatsApp Payment Support", fontWeight = FontWeight.Bold) },
    text = {
      Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
          Text("Show WhatsApp button to customers", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal)
          Switch(checked = isEnabled, onCheckedChange = { isEnabled = it })
        }
        OutlinedTextField(
          value = number,
          onValueChange = { number = it },
          label = { Text("WhatsApp Number (e.g. +923001234567)") },
          singleLine = true,
          keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
          modifier = Modifier.fillMaxWidth().testTag("whatsapp_support_number_input"),
        )
        OutlinedTextField(
          value = displayLabel,
          onValueChange = { displayLabel = it },
          label = { Text("Support Label") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
          value = reason,
          onValueChange = { reason = it },
          label = { Text("Audit Reason (min 3 chars)") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth().testTag("whatsapp_support_reason_input"),
        )
      }
    },
    confirmButton = {
      Button(
        onClick = {
          onSave(
            number.trim(),
            displayLabel.trim().ifBlank { "BFC Payment Support" },
            isEnabled,
            reason.trim(),
          )
        },
        enabled = canSave,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.height(48.dp).testTag("whatsapp_support_save_button"),
      ) { Text("Save Support Contact") }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
private fun SettingEditorDialog(
  existing: AdminAppSettingRowDto?,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onSave: (RpcAdminUpsertSettingRequest) -> Unit,
) {
  var key by remember { mutableStateOf(existing?.key ?: "") }
  var valueJson by remember { mutableStateOf(existing?.valueJson ?: "{}") }
  var isPublic by remember { mutableStateOf(existing?.isPublic ?: false) }
  var reason by remember { mutableStateOf("") }

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text(if (existing == null) "Add Platform Setting" else "Edit Setting", fontWeight = FontWeight.Bold) },
    text = {
      Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(value = key, onValueChange = { key = it }, label = { Text("Setting key") }, enabled = existing == null, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = valueJson, onValueChange = { valueJson = it }, label = { Text("Value (JSON)") }, minLines = 3, maxLines = 6, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Audit reason") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
          Text("Expose publicly to app", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal)
          Switch(checked = isPublic, onCheckedChange = { isPublic = it })
        }
      }
    },
    confirmButton = {
      Button(
        onClick = {
          onSave(
            RpcAdminUpsertSettingRequest(
              key = key.trim(),
              valueJson = valueJson.trim(),
              isPublic = isPublic,
              reason = reason.trim().ifBlank { "Admin platform setting update" },
            ),
          )
        },
        enabled = key.isNotBlank() && valueJson.isNotBlank() && !isMutating,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.height(48.dp),
      ) { Text("Save Setting") }
    },
    dismissButton = { TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
  )
}

@Composable
private fun StatusTag(label: String, isPositive: Boolean, isWarning: Boolean = false) {
  val bg: Color
  val fg: Color
  when {
    isWarning -> { bg = BfcOrangeSoft; fg = BfcOrange }
    isPositive -> { bg = BfcSuccessSoft; fg = BfcSuccess }
    else -> { bg = BfcRedSoft; fg = BfcRed }
  }
  Box(
    modifier = Modifier
      .clip(RoundedCornerShape(8.dp))
      .background(bg)
      .padding(horizontal = 8.dp, vertical = 4.dp),
  ) {
    Text(label, style = MaterialTheme.typography.labelSmall, color = fg, fontWeight = FontWeight.Bold)
  }
}
