package com.example.presentation.screens.superadmin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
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
import androidx.compose.material.icons.filled.AddComment
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminDateFilter
import com.example.domain.model.AdminCustomerReviewDetail
import com.example.domain.model.AdminCustomerReviewRow
import com.example.domain.model.ReviewCategory
import com.example.domain.model.ReviewStatus
import com.example.presentation.screens.EmptyRoleCard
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
fun SuperAdminCustomerReviewsContent(
  reviews: List<AdminCustomerReviewRow>,
  merchantOptions: List<Pair<String, String>>,
  selectedMerchantId: String,
  selectedCategory: String,
  selectedStatus: String,
  selectedDateFilter: AdminDateFilter?,
  activeDetail: AdminCustomerReviewDetail?,
  isBusy: Boolean,
  onFilterChange: (merchantId: String, category: String, status: String, dateFilter: AdminDateFilter?) -> Unit,
  onOpenDetail: (String) -> Unit,
  onCloseDetail: () -> Unit,
  onUpdateStatus: (reviewId: String, newStatus: String, reason: String, (Boolean) -> Unit) -> Unit,
  onAddInternalNote: (reviewId: String, noteText: String, (Boolean) -> Unit) -> Unit,
  onIssueInstruction: (reviewId: String, title: String, body: String, sharedExcerpt: String, (Boolean) -> Unit) -> Unit,
  onRefresh: () -> Unit,
) {
  val groupedByMerchant = remember(reviews) {
    reviews.groupBy { it.merchantId to it.merchantName }
  }
  val distinctMerchants = remember(merchantOptions, reviews) {
    val map = linkedMapOf<String, String>()
    merchantOptions.forEach { (id, name) -> map[id] = name }
    reviews.forEach { r -> if (!map.containsKey(r.merchantId)) map[r.merchantId] = r.merchantName }
    map.toList()
  }

  LazyColumn(
    modifier = Modifier
      .fillMaxSize()
      .testTag("admin_customer_reviews_screen"),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    item {
      Surface(
        shape = RoundedCornerShape(12.dp),
        color = BfcOrangeSoft,
        border = BorderStroke(1.dp, BfcOrange.copy(alpha = 0.4f)),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Row(
          modifier = Modifier.padding(12.dp),
          horizontalArrangement = Arrangement.spacedBy(8.dp),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          Icon(Icons.Filled.Lock, contentDescription = null, tint = BfcOrange, modifier = Modifier.size(18.dp))
          Text(
            text = "Private Customer Reviews — organized by merchant profile. Records cannot be deleted. Internal notes are never visible to customers or merchants.",
            style = MaterialTheme.typography.bodySmall,
            color = BfcCharcoal,
          )
        }
      }
    }

    // Merchant filter
    item {
      Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text("Filter by Merchant", style = MaterialTheme.typography.labelMedium, color = BfcMutedText, fontWeight = FontWeight.Bold)
        Row(
          modifier = Modifier.horizontalScroll(rememberScrollState()),
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          FilterChip(
            selected = selectedMerchantId == "ALL",
            onClick = { onFilterChange("ALL", selectedCategory, selectedStatus, selectedDateFilter) },
            label = { Text("All Merchants") },
            modifier = Modifier.heightIn(min = 48.dp).testTag("admin_review_merchant_all"),
          )
          distinctMerchants.forEach { (id, name) ->
            FilterChip(
              selected = selectedMerchantId == id,
              onClick = { onFilterChange(id, selectedCategory, selectedStatus, selectedDateFilter) },
              label = { Text(name) },
              modifier = Modifier.heightIn(min = 48.dp).testTag("admin_review_merchant_$id"),
            )
          }
        }
      }
    }

    // Status filter
    item {
      Row(
        modifier = Modifier.horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        FilterChip(
          selected = selectedStatus == "ALL",
          onClick = { onFilterChange(selectedMerchantId, selectedCategory, "ALL", selectedDateFilter) },
          label = { Text("All Statuses") },
          modifier = Modifier.heightIn(min = 48.dp),
        )
        ReviewStatus.entries.forEach { st ->
          FilterChip(
            selected = selectedStatus == st.code,
            onClick = { onFilterChange(selectedMerchantId, selectedCategory, st.code, selectedDateFilter) },
            label = { Text(st.label) },
            modifier = Modifier.heightIn(min = 48.dp).testTag("admin_review_status_${st.code.lowercase()}"),
          )
        }
      }
    }

    // Category & Date filter
    item {
      Row(
        modifier = Modifier.horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        FilterChip(
          selected = selectedCategory == "ALL",
          onClick = { onFilterChange(selectedMerchantId, "ALL", selectedStatus, selectedDateFilter) },
          label = { Text("All Categories") },
          modifier = Modifier.heightIn(min = 48.dp),
        )
        ReviewCategory.entries.forEach { cat ->
          FilterChip(
            selected = selectedCategory == cat.code,
            onClick = { onFilterChange(selectedMerchantId, cat.code, selectedStatus, selectedDateFilter) },
            label = { Text(cat.label) },
            modifier = Modifier.heightIn(min = 48.dp),
          )
        }
      }
      Row(
        modifier = Modifier.horizontalScroll(rememberScrollState()).padding(top = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        FilterChip(
          selected = selectedDateFilter == null,
          onClick = { onFilterChange(selectedMerchantId, selectedCategory, selectedStatus, null) },
          label = { Text("All Dates") },
          modifier = Modifier.heightIn(min = 48.dp),
        )
        listOf(AdminDateFilter.TODAY, AdminDateFilter.LAST_7_DAYS, AdminDateFilter.LAST_30_DAYS).forEach { df ->
          FilterChip(
            selected = selectedDateFilter == df,
            onClick = { onFilterChange(selectedMerchantId, selectedCategory, selectedStatus, df) },
            label = { Text(df.label) },
            modifier = Modifier.heightIn(min = 48.dp),
          )
        }
      }
    }

    if (reviews.isEmpty() && !isBusy) {
      item {
        EmptyRoleCard(
          icon = Icons.Filled.Feedback,
          title = "No matching customer reviews",
          body = "Private feedback submitted by customers will appear here grouped by merchant profile.",
        )
      }
    } else {
      groupedByMerchant.forEach { (merchantPair, merchantReviews) ->
        item(key = "merchant_hdr_${merchantPair.first}") {
          Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.padding(top = 4.dp),
          ) {
            Icon(Icons.Filled.Storefront, contentDescription = null, tint = BfcRed, modifier = Modifier.size(18.dp))
            Text(
              text = "${merchantPair.second} (${merchantReviews.size})",
              style = MaterialTheme.typography.titleMedium,
              color = BfcCharcoal,
              fontWeight = FontWeight.Bold,
            )
          }
        }
        items(merchantReviews, key = { it.id }) { row ->
          AdminReviewSummaryCard(row = row, onManage = { onOpenDetail(row.id) })
        }
      }
    }

    item {
      OutlinedButton(
        onClick = onRefresh,
        enabled = !isBusy,
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
      ) {
        Text("Refresh Customer Reviews", color = BfcRed, fontWeight = FontWeight.Bold)
      }
    }
  }

  activeDetail?.let { detail ->
    AdminReviewDetailDialog(
      detail = detail,
      isBusy = isBusy,
      onDismiss = onCloseDetail,
      onUpdateStatus = { status, reason -> onUpdateStatus(detail.id, status, reason) {} },
      onAddInternalNote = { note -> onAddInternalNote(detail.id, note) {} },
      onIssueInstruction = { title, body, excerpt ->
        onIssueInstruction(detail.id, title, body, excerpt) {}
      },
    )
  }
}

@Composable
private fun AdminReviewSummaryCard(
  row: AdminCustomerReviewRow,
  onManage: () -> Unit,
) {
  val statusBg = when (row.status) {
    ReviewStatus.RESOLVED, ReviewStatus.CLOSED -> BfcSuccessSoft
    ReviewStatus.INSTRUCTION_ISSUED, ReviewStatus.MERCHANT_RESPONDED -> BfcInfoBlueSoft
    ReviewStatus.UNDER_REVIEW -> BfcOrangeSoft
    ReviewStatus.NEW -> BfcRedSoft
  }
  val statusFg = when (row.status) {
    ReviewStatus.RESOLVED, ReviewStatus.CLOSED -> BfcSuccess
    ReviewStatus.INSTRUCTION_ISSUED, ReviewStatus.MERCHANT_RESPONDED -> BfcInfoBlue
    ReviewStatus.UNDER_REVIEW -> BfcOrange
    ReviewStatus.NEW -> BfcRed
  }

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier
      .fillMaxWidth()
      .testTag("admin_review_card_${row.id}"),
  ) {
    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        Text(row.category.label, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        Surface(shape = RoundedCornerShape(8.dp), color = statusBg) {
          Text(row.status.label, style = MaterialTheme.typography.labelSmall, color = statusFg, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp))
        }
      }
      Text(
        text = buildString {
          append("${row.customerName} • ${row.customerPhone.ifBlank { row.customerEmail }}")
          row.orderCode?.let { append(" • Order #$it") }
        },
        style = MaterialTheme.typography.bodySmall,
        color = BfcMutedText,
      )
      Text(row.description, style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, maxLines = 3)
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(
          text = buildString {
            row.internalExperienceScore?.let { append("Internal Score: $it/5 • ") }
            append("Notes: ${row.notesCount} • Instructions: ${row.instructionsCount}")
          },
          style = MaterialTheme.typography.labelSmall,
          color = BfcMutedText,
        )
        Text(row.createdLabel, style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
      }
      OutlinedButton(
        onClick = onManage,
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("manage_review_${row.id}"),
      ) {
        Text("Manage Review & Instructions", color = BfcRed, fontWeight = FontWeight.Bold)
      }
    }
  }
}

@Composable
private fun AdminReviewDetailDialog(
  detail: AdminCustomerReviewDetail,
  isBusy: Boolean,
  onDismiss: () -> Unit,
  onUpdateStatus: (String, String) -> Unit,
  onAddInternalNote: (String) -> Unit,
  onIssueInstruction: (String, String, String) -> Unit,
) {
  var nextStatus by remember(detail.status) { mutableStateOf(detail.status.code) }
  var statusReason by remember { mutableStateOf("") }
  var noteText by remember { mutableStateOf("") }
  var instrTitle by remember { mutableStateOf("") }
  var instrBody by remember { mutableStateOf("") }
  var sharedExcerpt by remember { mutableStateOf("") }

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("${detail.merchantName} • ${detail.category.label}", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold) },
    text = {
      Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text("Customer: ${detail.customerName} (${detail.customerPhone.ifBlank { detail.customerEmail }})", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        detail.orderCode?.let { Text("Linked Order: #$it", style = MaterialTheme.typography.bodySmall, color = BfcInfoBlue, fontWeight = FontWeight.SemiBold) }
        detail.internalExperienceScore?.let { Text("Internal Experience Score: $it / 5 (Admin only)", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal, fontWeight = FontWeight.SemiBold) }
        Surface(shape = RoundedCornerShape(10.dp), color = BfcBackground, modifier = Modifier.fillMaxWidth()) {
          Text(detail.description, style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, modifier = Modifier.padding(10.dp))
        }

        HorizontalDivider(color = BfcBorder)
        Text("Update Review Status", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
          ReviewStatus.entries.forEach { st ->
            FilterChip(
              selected = nextStatus == st.code,
              onClick = { nextStatus = st.code },
              label = { Text(st.label) },
              modifier = Modifier.heightIn(min = 48.dp),
            )
          }
        }
        OutlinedTextField(value = statusReason, onValueChange = { statusReason = it }, label = { Text("Status Change Reason (min 3 chars)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Button(
          enabled = !isBusy && statusReason.trim().length >= 3,
          onClick = { onUpdateStatus(nextStatus, statusReason.trim()); statusReason = "" },
          colors = ButtonDefaults.buttonColors(containerColor = BfcCharcoal),
          modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
        ) { Text("Save Status", color = BfcWhite) }

        HorizontalDivider(color = BfcBorder)
        Text("Private Internal Notes (Admin Only)", style = MaterialTheme.typography.labelLarge, color = BfcOrange, fontWeight = FontWeight.Bold)
        detail.internalNotes.forEach { n ->
          Surface(shape = RoundedCornerShape(8.dp), color = BfcOrangeSoft, modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(8.dp)) {
              Text("${n.authorEmail} • ${n.createdLabel}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
              Text(n.noteText, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            }
          }
        }
        OutlinedTextField(value = noteText, onValueChange = { noteText = it }, label = { Text("Add Private Note") }, minLines = 2, modifier = Modifier.fillMaxWidth().testTag("admin_internal_note_input"))
        OutlinedButton(
          enabled = !isBusy && noteText.trim().length >= 2,
          onClick = { onAddInternalNote(noteText.trim()); noteText = "" },
          modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("admin_add_note_button"),
        ) {
          Icon(Icons.Filled.AddComment, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcCharcoal)
          Spacer(Modifier.width(6.dp))
          Text("Save Internal Note", color = BfcCharcoal, fontWeight = FontWeight.Bold)
        }

        HorizontalDivider(color = BfcBorder)
        Text("Merchant Improvement Instructions", style = MaterialTheme.typography.labelLarge, color = BfcInfoBlue, fontWeight = FontWeight.Bold)
        detail.instructions.forEach { instr ->
          Surface(shape = RoundedCornerShape(10.dp), color = BfcInfoBlueSoft, modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
              Text("${instr.instructionTitle} (${instr.status.label})", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              Text("Issued by ${instr.issuedByEmail} • ${instr.issuedLabel}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
              Text(instr.instructionBody, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
              instr.responses.forEach { r ->
                Text("Merchant (${r.responseStatus.label} • ${r.createdLabel}): ${r.correctiveAction}", style = MaterialTheme.typography.bodySmall, color = BfcSuccess, fontWeight = FontWeight.SemiBold)
              }
            }
          }
        }
        OutlinedTextField(value = instrTitle, onValueChange = { instrTitle = it }, label = { Text("Instruction Title") }, singleLine = true, modifier = Modifier.fillMaxWidth().testTag("admin_instruction_title_input"))
        OutlinedTextField(value = instrBody, onValueChange = { instrBody = it }, label = { Text("Instruction Details for Merchant") }, minLines = 2, modifier = Modifier.fillMaxWidth().testTag("admin_instruction_body_input"))
        OutlinedTextField(value = sharedExcerpt, onValueChange = { sharedExcerpt = it }, label = { Text("Shared Feedback Excerpt (no PII/notes)") }, minLines = 2, modifier = Modifier.fillMaxWidth())
        Button(
          enabled = !isBusy && instrTitle.trim().length >= 3 && instrBody.trim().length >= 5,
          onClick = {
            onIssueInstruction(instrTitle.trim(), instrBody.trim(), sharedExcerpt.trim())
            instrTitle = ""
            instrBody = ""
            sharedExcerpt = ""
          },
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("admin_issue_instruction_button"),
        ) { Text("Issue Instruction to Merchant", color = BfcWhite) }

        if (detail.statusHistory.isNotEmpty()) {
          HorizontalDivider(color = BfcBorder)
          Text("Audit History", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
          detail.statusHistory.forEach { h ->
            Text(
              text = "${h.oldStatus ?: "START"} → ${h.newStatus} (${h.changedByRole} • ${h.createdLabel}): ${h.reason}",
              style = MaterialTheme.typography.labelSmall,
              color = BfcMutedText,
            )
          }
        }
      }
    },
    confirmButton = {
      TextButton(onClick = onDismiss) { Text("Close", color = BfcRed, fontWeight = FontWeight.Bold) }
    },
  )
}
