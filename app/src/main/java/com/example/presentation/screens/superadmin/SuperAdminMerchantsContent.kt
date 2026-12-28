package com.example.presentation.screens.superadmin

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ErrorOutline
import androidx.compose.material.icons.filled.FactCheck
import androidx.compose.material.icons.filled.HelpOutline
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Phone
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Storefront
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
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminMerchantRowDto
import com.example.data.supabase.AdminOnboardingAppDto
import com.example.data.supabase.EdgeCreateMerchantRequest
import com.example.data.supabase.RpcAdminUpdateMerchantRequest
import com.example.data.supabase.formatCommissionPercent
import com.example.data.supabase.formatPkrLong
import com.example.presentation.screens.EmptyRoleCard
import com.example.presentation.state.SuperAdminUiState
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcInfoBlue
import com.example.ui.theme.BfcInfoBlueSoft
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcOrangeSoft
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcSuccessSoft
import com.example.ui.theme.BfcWhite

@Composable
fun SuperAdminMerchantsContent(
  uiState: SuperAdminUiState,
  onSearchChange: (String) -> Unit,
  onApplySearch: () -> Unit,
  onStatusFilterChange: (String) -> Unit,
  onAreaFilterChange: (String) -> Unit,
  onLoadMore: () -> Unit,
  onRefresh: () -> Unit,
  onCreateMerchant: (EdgeCreateMerchantRequest, (Boolean) -> Unit) -> Unit,
  onUpdateMerchant: (RpcAdminUpdateMerchantRequest, (Boolean) -> Unit) -> Unit,
  onSetMerchantStatus: (merchantId: String, status: String, reason: String, (Boolean) -> Unit) -> Unit,
  onLoadDetailStats: (String) -> Unit,
  onClearDetailStats: () -> Unit,
  onResetPassword: (email: String, newPassword: String?, reason: String, (Boolean) -> Unit) -> Unit,
  onLoadMerchantAvailability: (String) -> Unit = {},
  onApplyMerchantOverride: (merchantId: String, overrideType: String, durationMinutes: Int?, reason: String, (Boolean) -> Unit) -> Unit = { _, _, _, _, _ -> },
) {
  var showAddDialog by remember { mutableStateOf(false) }
  var selectedMerchant by remember { mutableStateOf<AdminMerchantRowDto?>(null) }
  var editingMerchant by remember { mutableStateOf<AdminMerchantRowDto?>(null) }
  var statusTarget by remember { mutableStateOf<Pair<AdminMerchantRowDto, String>?>(null) }
  var resetPasswordEmail by remember { mutableStateOf<String?>(null) }
  var overrideTarget by remember { mutableStateOf<AdminMerchantRowDto?>(null) }

  // Keep selected merchant synced if refreshed
  val activeSelectedMerchant = selectedMerchant?.let { sel ->
    uiState.merchants.firstOrNull { it.id == sel.id } ?: sel
  }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    // Search & Add button bar
    item {
      Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        OutlinedTextField(
          value = uiState.merchantSearch,
          onValueChange = onSearchChange,
          label = { Text("Search kitchen, owner, phone") },
          singleLine = true,
          trailingIcon = {
            IconButton(
              onClick = onApplySearch,
              modifier = Modifier.testTag("admin_merchant_search_button"),
            ) {
              Icon(Icons.Filled.Search, contentDescription = "Search merchants", tint = BfcCharcoal)
            }
          },
          modifier = Modifier.weight(1f).testTag("admin_merchant_search_input"),
        )
        Button(
          onClick = { showAddDialog = true },
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          contentPadding = PaddingValues(horizontal = 14.dp),
          modifier = Modifier.height(52.dp).testTag("admin_add_merchant_button"),
        ) {
          Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcWhite)
          Spacer(Modifier.width(4.dp))
          Text("Add", color = BfcWhite, fontWeight = FontWeight.Bold)
        }
      }
    }

    // Status filter chips
    item {
      Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        listOf("ALL" to "All", "ACTIVE" to "Active", "SUSPENDED" to "Suspended", "DEACTIVATED" to "Archived").forEach { (key, label) ->
          FilterChip(
            selected = uiState.merchantStatusFilter == key,
            onClick = { onStatusFilterChange(key) },
            label = { Text(label) },
            colors = FilterChipDefaults.filterChipColors(
              selectedContainerColor = BfcRed,
              selectedLabelColor = BfcWhite,
            ),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }

    // Delivery area filter chips (only shown when loaded from live Supabase)
    if (uiState.deliveryAreas.isNotEmpty()) {
      item {
        Row(
          modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          FilterChip(
            selected = uiState.merchantAreaFilter == "ALL",
            onClick = { onAreaFilterChange("ALL") },
            label = { Text("All Areas") },
            leadingIcon = { Icon(Icons.Filled.LocationOn, contentDescription = null, modifier = Modifier.size(16.dp)) },
            colors = FilterChipDefaults.filterChipColors(
              selectedContainerColor = BfcCharcoal,
              selectedLabelColor = BfcWhite,
              selectedLeadingIconColor = BfcWhite,
            ),
            modifier = Modifier.height(48.dp),
          )
          uiState.deliveryAreas.forEach { area ->
            FilterChip(
              selected = uiState.merchantAreaFilter == area.id,
              onClick = { onAreaFilterChange(area.id) },
              label = { Text(area.name, maxLines = 1) },
              colors = FilterChipDefaults.filterChipColors(
                selectedContainerColor = BfcCharcoal,
                selectedLabelColor = BfcWhite,
              ),
              modifier = Modifier.height(48.dp),
            )
          }
        }
      }
    }

    // Error Banner (honest, never substitutes demo data)
    uiState.errorMessage?.let { err ->
      item {
        Surface(
          shape = RoundedCornerShape(14.dp),
          color = BfcRedSoft,
          border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.35f)),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
              Icon(Icons.Filled.ErrorOutline, contentDescription = null, tint = BfcRed)
              Text("Merchant Directory Unavailable", style = MaterialTheme.typography.titleSmall, color = BfcRed, fontWeight = FontWeight.Bold)
            }
            Text(err, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            OutlinedButton(onClick = onRefresh, modifier = Modifier.height(48.dp)) {
              Text("Retry", color = BfcRed, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }

    // List
    if (uiState.merchants.isEmpty() && !uiState.isLoadingMerchants && uiState.errorMessage == null) {
      item {
        EmptyRoleCard(
          icon = Icons.Filled.Storefront,
          title = "No merchants matched",
          body = "Adjust filters or tap + Add to provision a verified merchant partner account.",
        )
      }
    } else {
      items(uiState.merchants, key = { it.id }) { merchant ->
        MerchantDirectoryCard(
          merchant = merchant,
          onClick = {
            selectedMerchant = merchant
            onLoadDetailStats(merchant.id)
            onLoadMerchantAvailability(merchant.id)
          },
        )
      }
    }

    if (uiState.merchantsHasMore) {
      item {
        OutlinedButton(
          onClick = onLoadMore,
          enabled = !uiState.isLoadingMerchants,
          modifier = Modifier.fillMaxWidth().height(48.dp).testTag("admin_merchants_load_more"),
        ) {
          Text(if (uiState.isLoadingMerchants) "Loading..." else "Load More Merchants", color = BfcCharcoal)
        }
      }
    }
  }

  // ---- Dialogs ----

  if (showAddDialog) {
    AddOrEditMerchantDialog(
      existing = null,
      deliveryAreas = uiState.deliveryAreas,
      isMutating = uiState.isMutating,
      onDismiss = { showAddDialog = false },
      onCreate = { req ->
        onCreateMerchant(req) { ok -> if (ok) showAddDialog = false }
      },
      onUpdate = { },
    )
  }

  editingMerchant?.let { target ->
    AddOrEditMerchantDialog(
      existing = target,
      deliveryAreas = uiState.deliveryAreas,
      isMutating = uiState.isMutating,
      onDismiss = { editingMerchant = null },
      onCreate = { },
      onUpdate = { req ->
        onUpdateMerchant(req) { ok -> if (ok) editingMerchant = null }
      },
    )
  }

  activeSelectedMerchant?.let { merchant ->
    MerchantDetailManageDialog(
      merchant = merchant,
      deliveryAreas = uiState.deliveryAreas,
      stats = uiState.selectedMerchantStats,
      availability = uiState.selectedMerchantAvailability,
      isLoadingAvailability = uiState.isLoadingMerchantAvailability,
      isLoadingStats = uiState.isLoadingMerchantStats,
      isMutating = uiState.isMutating,
      onDismiss = {
        selectedMerchant = null
        onClearDetailStats()
      },
      onEdit = {
        editingMerchant = merchant
      },
      onResetPassword = {
        val email = merchant.ownerEmail.orEmpty()
        resetPasswordEmail = email
      },
      onChangeStatus = { targetStatus ->
        statusTarget = merchant to targetStatus
      },
      onOpenAvailabilityOverride = {
        overrideTarget = merchant
      },
    )
  }

  overrideTarget?.let { merchant ->
    AdminAvailabilityOverrideDialog(
      merchant = merchant,
      availability = uiState.selectedMerchantAvailability,
      isMutating = uiState.isMutating,
      onDismiss = { overrideTarget = null },
      onConfirm = { overrideType, durationMins, reason ->
        onApplyMerchantOverride(merchant.id, overrideType, durationMins, reason) { ok ->
          if (ok) overrideTarget = null
        }
      },
    )
  }

  statusTarget?.let { (merchant, nextStatus) ->
    MerchantStatusReasonDialog(
      merchantName = merchant.name,
      targetStatus = nextStatus,
      isMutating = uiState.isMutating,
      onDismiss = { statusTarget = null },
      onConfirm = { reason ->
        onSetMerchantStatus(merchant.id, nextStatus, reason) { ok ->
          if (ok) {
            statusTarget = null
          }
        }
      },
    )
  }

  resetPasswordEmail?.let { email ->
    AdminResetPasswordDialog(
      initialEmail = email,
      isMutating = uiState.isMutating,
      onDismiss = { resetPasswordEmail = null },
      onSubmit = { targetEmail, tempPass, reason ->
        onResetPassword(targetEmail, tempPass, reason) { ok ->
          if (ok) resetPasswordEmail = null
        }
      },
    )
  }
}

@Composable
private fun MerchantDirectoryCard(
  merchant: AdminMerchantRowDto,
  onClick: () -> Unit,
) {
  val (badgeBg, badgeFg, statusLabel) = merchantStatusColors(merchant.status)
  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier
      .fillMaxWidth()
      .clip(RoundedCornerShape(16.dp))
      .clickable(onClick = onClick)
      .testTag("admin_merchant_card_${merchant.id}"),
  ) {
    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
      ) {
        Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
          Text(
            text = merchant.name,
            style = MaterialTheme.typography.titleMedium,
            color = BfcCharcoal,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
          )
          Text(
            text = buildString {
              if (merchant.ownerName.isNotBlank()) append("${merchant.ownerName} • ")
              append(merchant.contactPhone.ifBlank { merchant.ownerEmail ?: "No contact" })
            },
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
          )
        }
        Box(
          modifier = Modifier
            .clip(RoundedCornerShape(999.dp))
            .background(badgeBg)
            .padding(horizontal = 10.dp, vertical = 4.dp),
        ) {
          Text(statusLabel, style = MaterialTheme.typography.labelSmall, color = badgeFg, fontWeight = FontWeight.Bold)
        }
      }

      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        MetricPill("GMV", formatPkrLong(merchant.totalGmvPkr), BfcCharcoal, Modifier.weight(1f))
        MetricPill("Commission", formatPkrLong(merchant.totalCommissionPkr), BfcInfoBlue, Modifier.weight(1f))
        MetricPill("Due", formatPkrLong(merchant.outstandingSettlementPkr), if (merchant.outstandingSettlementPkr > 0) BfcRed else BfcSuccess, Modifier.weight(1f))
      }

      HorizontalDivider(color = BfcBorder)
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
      ) {
        Text(
          text = "${merchant.areaIds.size} area(s) • ${formatCommissionPercent(merchant.commissionRateBps)} fee • ${merchant.activeOrdersCount} active",
          style = MaterialTheme.typography.labelSmall,
          color = BfcMutedText,
          modifier = Modifier.weight(1f),
        )
        if (merchant.openComplaintsCount > 0) {
          Text(
            text = "${merchant.openComplaintsCount} complaint(s)",
            style = MaterialTheme.typography.labelSmall,
            color = BfcOrange,
            fontWeight = FontWeight.Bold,
          )
        } else {
          val (availLabel, availColor) = when {
            merchant.status != "ACTIVE" -> "INACTIVE" to BfcMutedText
            merchant.availabilityStatus == "FORCE_CLOSED" -> "FORCE CLOSED" to BfcRed
            merchant.availabilityStatus == "FORCE_OPEN" -> "FORCE OPEN" to BfcSuccess
            !merchant.scheduleConfigured -> "NO SCHEDULE" to BfcOrange
            !merchant.pausedUntil.isNullOrBlank() -> "PAUSED" to BfcOrange
            !merchant.acceptingOrders -> "TOGGLE OFF" to BfcOrange
            merchant.isOpenNow -> "OPEN" to BfcSuccess
            else -> "CLOSED" to BfcMutedText
          }
          Text(
            text = availLabel,
            style = MaterialTheme.typography.labelSmall,
            color = availColor,
            fontWeight = FontWeight.Bold,
          )
        }
      }
    }
  }
}

@Composable
private fun MetricPill(label: String, value: String, accent: Color, modifier: Modifier = Modifier) {
  Column(
    modifier = modifier
      .clip(RoundedCornerShape(10.dp))
      .background(BfcBackground)
      .padding(horizontal = 8.dp, vertical = 6.dp),
  ) {
    Text(label, style = MaterialTheme.typography.labelSmall, color = BfcMutedText, maxLines = 1)
    Text(value, style = MaterialTheme.typography.labelMedium, color = accent, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
  }
}

@Composable
fun SuperAdminMerchantApprovalsContent(
  uiState: SuperAdminUiState,
  onFilterChange: (String) -> Unit,
  onRefresh: () -> Unit,
  onReview: (requestId: String, decision: String, notes: String, (Boolean) -> Unit) -> Unit,
) {
  var pendingReview by remember { mutableStateOf<Pair<AdminOnboardingAppDto, String>?>(null) }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    item {
      Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        listOf(
          "PENDING" to "Pending",
          "INFO_REQUESTED" to "Info Requested",
          "APPROVED" to "Approved",
          "REJECTED" to "Rejected",
          "ALL" to "All",
        ).forEach { (key, label) ->
          FilterChip(
            selected = uiState.onboardingStatusFilter == key,
            onClick = { onFilterChange(key) },
            label = { Text(label) },
            colors = FilterChipDefaults.filterChipColors(
              selectedContainerColor = BfcRed,
              selectedLabelColor = BfcWhite,
            ),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }

    uiState.errorMessage?.let { err ->
      item {
        Surface(
          shape = RoundedCornerShape(14.dp),
          color = BfcRedSoft,
          border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.35f)),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(err, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            OutlinedButton(onClick = onRefresh, modifier = Modifier.height(48.dp)) {
              Text("Retry", color = BfcRed, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }

    if (uiState.onboardingApps.isEmpty() && !uiState.isLoadingOnboarding && uiState.errorMessage == null) {
      item {
        EmptyRoleCard(
          icon = Icons.Filled.FactCheck,
          title = "No applications here",
          body = "Partner applications submitted from the app appear here for verification and approval.",
        )
      }
    } else {
      items(uiState.onboardingApps, key = { it.id }) { app ->
        OnboardingApplicationCard(
          app = app,
          isMutating = uiState.isMutating,
          onApprove = { pendingReview = app to "APPROVE" },
          onRequestInfo = { pendingReview = app to "REQUEST_INFO" },
          onReject = { pendingReview = app to "REJECT" },
        )
      }
    }
  }

  pendingReview?.let { (app, decision) ->
    OnboardingReviewDialog(
      kitchenName = app.kitchenName,
      decision = decision,
      isMutating = uiState.isMutating,
      onDismiss = { pendingReview = null },
      onConfirm = { notes ->
        onReview(app.id, decision, notes) { ok ->
          if (ok) pendingReview = null
        }
      },
    )
  }
}

@Composable
private fun OnboardingApplicationCard(
  app: AdminOnboardingAppDto,
  isMutating: Boolean,
  onApprove: () -> Unit,
  onRequestInfo: () -> Unit,
  onReject: () -> Unit,
) {
  val (bg, fg) = when (app.status) {
    "APPROVED" -> BfcSuccessSoft to BfcSuccess
    "REJECTED" -> BfcRedSoft to BfcRed
    "INFO_REQUESTED" -> BfcInfoBlueSoft to BfcInfoBlue
    else -> BfcOrangeSoft to BfcOrange
  }

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier.fillMaxWidth().testTag("admin_onboarding_card_${app.id}"),
  ) {
    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        Text(app.kitchenName, style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        Box(modifier = Modifier.clip(RoundedCornerShape(999.dp)).background(bg).padding(horizontal = 10.dp, vertical = 4.dp)) {
          Text(app.status.replace("_", " "), style = MaterialTheme.typography.labelSmall, color = fg, fontWeight = FontWeight.Bold)
        }
      }

      Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(Icons.Filled.LocationOn, contentDescription = null, tint = BfcMutedText, modifier = Modifier.size(16.dp))
        Text("${app.areaName}, ${app.city} • ${app.address}", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
      }
      Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(Icons.Filled.Phone, contentDescription = null, tint = BfcMutedText, modifier = Modifier.size(16.dp))
        Text(app.contactPhone, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
      }
      if (app.notes.isNotBlank()) {
        Text("Applicant notes: ${app.notes}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      }
      if (!app.adminNotes.isNullOrBlank()) {
        Text("Admin notes: ${app.adminNotes}", style = MaterialTheme.typography.bodySmall, color = BfcInfoBlue, fontWeight = FontWeight.Medium)
      }

      if (app.approvalHistory.isNotEmpty()) {
        HorizontalDivider(color = BfcBorder)
        Text("Review History", style = MaterialTheme.typography.labelSmall, color = BfcMutedText, fontWeight = FontWeight.Bold)
        app.approvalHistory.takeLast(4).forEach { entry ->
          Text(
            text = "• ${entry.decision.replace("_", " ")} (${entry.at.take(10)}): ${entry.notes.ifBlank { "No note" }}",
            style = MaterialTheme.typography.labelSmall,
            color = BfcCharcoal,
          )
        }
      }

      if (app.status == "PENDING" || app.status == "UNDER_REVIEW" || app.status == "INFO_REQUESTED") {
        HorizontalDivider(color = BfcBorder)
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          Button(
            onClick = onApprove,
            enabled = !isMutating,
            colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
            contentPadding = PaddingValues(horizontal = 10.dp),
            modifier = Modifier.weight(1f).height(48.dp),
          ) {
            Icon(Icons.Filled.CheckCircle, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcWhite)
            Spacer(Modifier.width(4.dp))
            Text("Approve", color = BfcWhite, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
          }
          OutlinedButton(
            onClick = onRequestInfo,
            enabled = !isMutating,
            contentPadding = PaddingValues(horizontal = 8.dp),
            modifier = Modifier.weight(1f).height(48.dp),
          ) {
            Icon(Icons.Filled.HelpOutline, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcInfoBlue)
            Spacer(Modifier.width(4.dp))
            Text("Info", color = BfcInfoBlue, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
          }
          OutlinedButton(
            onClick = onReject,
            enabled = !isMutating,
            border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.5f)),
            contentPadding = PaddingValues(horizontal = 8.dp),
            modifier = Modifier.weight(1f).height(48.dp),
          ) {
            Icon(Icons.Filled.Close, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcRed)
            Spacer(Modifier.width(4.dp))
            Text("Reject", color = BfcRed, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
          }
        }
      }
    }
  }
}

internal fun merchantStatusColors(status: String): Triple<Color, Color, String> = when (status.uppercase()) {
  "ACTIVE" -> Triple(BfcSuccessSoft, BfcSuccess, "ACTIVE")
  "SUSPENDED" -> Triple(BfcOrangeSoft, BfcOrange, "SUSPENDED")
  "DEACTIVATED" -> Triple(BfcRedSoft, BfcRed, "ARCHIVED")
  else -> Triple(BfcBackground, BfcMutedText, status.uppercase())
}
