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
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Percent
import androidx.compose.material.icons.filled.WarningAmber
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
import androidx.compose.material3.Switch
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
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.data.supabase.RpcAdminUpsertPaymentAccountRequest
import com.example.domain.model.AdminPaymentAccount
import com.example.domain.model.MerchantPlatformChargeHistoryEntry
import com.example.domain.model.MerchantPlatformChargeRow
import com.example.domain.model.PaymentAccountHistoryEntry
import com.example.domain.model.PrepaidPaymentSubmission
import com.example.domain.model.PricingCalculator
import com.example.presentation.screens.EmptyRoleCard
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
import java.math.BigDecimal

@Composable
fun SuperAdminPaymentManagementContent(
  accounts: List<AdminPaymentAccount>,
  accountHistory: List<PaymentAccountHistoryEntry>,
  submissions: List<PrepaidPaymentSubmission>,
  submissionFilter: String,
  isBusy: Boolean,
  onFilterChange: (String) -> Unit,
  onUpsertAccount: (RpcAdminUpsertPaymentAccountRequest, (Boolean) -> Unit) -> Unit,
  onVerifySubmission: (orderId: String, txRef: String, amountPkr: Int, notes: String, (Boolean) -> Unit) -> Unit,
  onRejectSubmission: (orderId: String, reason: String, (Boolean) -> Unit) -> Unit,
  onRefresh: () -> Unit,
) {
  var selectedTab by remember { mutableStateOf(0) } // 0 = Accounts, 1 = Verifications
  var editingAccount by remember { mutableStateOf<AdminPaymentAccount?>(null) }
  var verifyingSubmission by remember { mutableStateOf<PrepaidPaymentSubmission?>(null) }
  var rejectingSubmission by remember { mutableStateOf<PrepaidPaymentSubmission?>(null) }

  LazyColumn(
    modifier = Modifier
      .fillMaxSize()
      .testTag("admin_payment_management_screen"),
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
          horizontalArrangement = Arrangement.spacedBy(10.dp),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          Icon(Icons.Filled.WarningAmber, contentDescription = null, tint = BfcOrange, modifier = Modifier.size(20.dp))
          Text(
            text = "Platform-owned accounts only (JazzCash, Easypaisa, NayaPay, UBL, Meezan Bank). Customer payment references require manual Super Admin verification before dispatch. Never enter PINs, OTPs, or banking passwords.",
            style = MaterialTheme.typography.bodySmall,
            color = BfcCharcoal,
          )
        }
      }
    }

    item {
      Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        FilterChip(
          selected = selectedTab == 0,
          onClick = { selectedTab = 0 },
          label = { Text("Receiving Accounts (${accounts.size})") },
          modifier = Modifier.heightIn(min = 48.dp).testTag("payment_tab_accounts"),
        )
        FilterChip(
          selected = selectedTab == 1,
          onClick = { selectedTab = 1 },
          label = { Text("Verifications (${submissions.size})") },
          modifier = Modifier.heightIn(min = 48.dp).testTag("payment_tab_verifications"),
        )
      }
    }

    if (selectedTab == 0) {
      if (accounts.isEmpty() && !isBusy) {
        item {
          EmptyRoleCard(
            icon = Icons.Filled.AccountBalanceWallet,
            title = "No payment accounts loaded",
            body = "Apply migration 014 to seed JazzCash, Easypaisa, and NayaPay receiving accounts.",
          )
        }
      } else {
        items(accounts, key = { it.id }) { account ->
          PaymentAccountCard(
            account = account,
            isBusy = isBusy,
            onEdit = { editingAccount = account },
          )
        }
      }

      if (accountHistory.isNotEmpty()) {
        item {
          Spacer(Modifier.height(4.dp))
          Text(
            "Configuration History",
            style = MaterialTheme.typography.titleMedium,
            color = BfcCharcoal,
            fontWeight = FontWeight.Bold,
          )
        }
        items(accountHistory.take(12), key = { it.id }) { entry ->
          Surface(
            shape = RoundedCornerShape(12.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text("${entry.accountId} • v${entry.accountVersion}", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                Text(entry.createdLabel, style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
              }
              Text("By: ${entry.changedByEmail.ifBlank { "system" }}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              if (entry.reason.isNotBlank()) {
                Text("Reason: ${entry.reason}", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
              }
            }
          }
        }
      }
    } else {
      item {
        Row(
          modifier = Modifier.horizontalScroll(rememberScrollState()),
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          listOf(
            "PENDING_VERIFICATION" to "Pending",
            "PREPAID_VERIFIED" to "Verified",
            "VERIFICATION_REJECTED" to "Rejected",
            "ALL" to "All",
          ).forEach { (code, label) ->
            FilterChip(
              selected = submissionFilter == code,
              onClick = { onFilterChange(code) },
              label = { Text(label) },
              modifier = Modifier.heightIn(min = 48.dp).testTag("submission_filter_${code.lowercase()}"),
            )
          }
        }
      }

      if (submissions.isEmpty() && !isBusy) {
        item {
          EmptyRoleCard(
            icon = Icons.Filled.CheckCircle,
            title = "No payment submissions",
            body = "Submitted customer JazzCash, Easypaisa, NayaPay, UBL, and Meezan Bank references appear here for manual verification.",
          )
        }
      } else {
        items(submissions, key = { it.paymentId.ifBlank { it.orderId } }) { sub ->
          PrepaidSubmissionCard(
            submission = sub,
            isBusy = isBusy,
            onVerify = { verifyingSubmission = sub },
            onReject = { rejectingSubmission = sub },
          )
        }
      }
    }

    item {
      OutlinedButton(
        onClick = onRefresh,
        enabled = !isBusy,
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
      ) {
        Text("Refresh Payment Management", color = BfcRed, fontWeight = FontWeight.Bold)
      }
    }
  }

  editingAccount?.let { account ->
    EditPaymentAccountDialog(
      account = account,
      isBusy = isBusy,
      onDismiss = { editingAccount = null },
      onSave = { req ->
        onUpsertAccount(req) { ok -> if (ok) editingAccount = null }
      },
    )
  }

  verifyingSubmission?.let { sub ->
    VerifySubmissionDialog(
      submission = sub,
      isBusy = isBusy,
      onDismiss = { verifyingSubmission = null },
      onConfirm = { txRef, amountPkr, notes ->
        onVerifySubmission(sub.orderId, txRef, amountPkr, notes) { ok ->
          if (ok) verifyingSubmission = null
        }
      },
    )
  }

  rejectingSubmission?.let { sub ->
    RejectSubmissionDialog(
      submission = sub,
      isBusy = isBusy,
      onDismiss = { rejectingSubmission = null },
      onConfirm = { reason ->
        onRejectSubmission(sub.orderId, reason) { ok ->
          if (ok) rejectingSubmission = null
        }
      },
    )
  }
}

@Composable
private fun PaymentAccountCard(
  account: AdminPaymentAccount,
  isBusy: Boolean,
  onEdit: () -> Unit,
) {
  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, if (account.isEnabled) BfcSuccess.copy(alpha = 0.4f) else BfcBorder),
    modifier = Modifier
      .fillMaxWidth()
      .testTag("payment_account_card_${account.id.lowercase()}"),
  ) {
    Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
      ) {
        Column(modifier = Modifier.weight(1f)) {
          Text(
            text = account.displayName.ifBlank { account.id },
            style = MaterialTheme.typography.titleMedium,
            color = BfcCharcoal,
            fontWeight = FontWeight.Bold,
          )
          Text(
            text = "Provider: ${account.id} (${account.providerType}) • v${account.accountVersion}",
            style = MaterialTheme.typography.labelSmall,
            color = BfcMutedText,
          )
        }
        Surface(
          shape = RoundedCornerShape(8.dp),
          color = if (account.isEnabled) BfcSuccessSoft else BfcRedSoft,
        ) {
          Text(
            text = if (account.isEnabled) "ENABLED" else "DISABLED",
            style = MaterialTheme.typography.labelSmall,
            color = if (account.isEnabled) BfcSuccess else BfcRed,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
          )
        }
      }
      HorizontalDivider(color = BfcBorder)
      Text(
        text = "Account Title: ${account.accountTitle.ifBlank { "Not configured" }}",
        style = MaterialTheme.typography.bodyMedium,
        color = BfcCharcoal,
      )
      Text(
        text = "Account / Mobile #: ${account.accountNumber.ifBlank { "Not configured" }}",
        style = MaterialTheme.typography.bodyMedium,
        color = BfcCharcoal,
        fontWeight = FontWeight.SemiBold,
      )
      if (account.iban.isNotBlank()) {
        Text(
          text = "IBAN: ${account.iban}",
          style = MaterialTheme.typography.bodySmall,
          color = BfcCharcoal,
          fontWeight = FontWeight.SemiBold,
        )
      }
      if (!account.qrImageUrl.isNullOrBlank()) {
        Text(
          text = "QR Image: Configured",
          style = MaterialTheme.typography.labelSmall,
          color = BfcInfoBlue,
        )
      }
      if (account.instructions.isNotBlank()) {
        Text(
          text = "Instructions: ${account.instructions}",
          style = MaterialTheme.typography.bodySmall,
          color = BfcMutedText,
        )
      }
      Text(
        text = "Updated: ${account.updatedLabel.ifBlank { "—" }} • ${account.updatedByEmail.ifBlank { "system" }}",
        style = MaterialTheme.typography.labelSmall,
        color = BfcMutedText,
      )
      OutlinedButton(
        onClick = onEdit,
        enabled = !isBusy,
        modifier = Modifier
          .fillMaxWidth()
          .heightIn(min = 48.dp)
          .testTag("edit_payment_account_${account.id.lowercase()}"),
      ) {
        Icon(Icons.Filled.Edit, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcCharcoal)
        Spacer(Modifier.width(8.dp))
        Text("Edit ${account.displayName.ifBlank { account.id }}", color = BfcCharcoal, fontWeight = FontWeight.Bold)
      }
    }
  }
}

@Composable
private fun PrepaidSubmissionCard(
  submission: PrepaidPaymentSubmission,
  isBusy: Boolean,
  onVerify: () -> Unit,
  onReject: () -> Unit,
) {
  val statusBg = when (submission.status) {
    "PREPAID_VERIFIED", "VERIFIED" -> BfcSuccessSoft
    "VERIFICATION_REJECTED" -> BfcRedSoft
    else -> BfcOrangeSoft
  }
  val statusFg = when (submission.status) {
    "PREPAID_VERIFIED", "VERIFIED" -> BfcSuccess
    "VERIFICATION_REJECTED" -> BfcRed
    else -> BfcOrange
  }

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier
      .fillMaxWidth()
      .testTag("prepaid_submission_card_${submission.orderCode}"),
  ) {
    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        Text("Order #${submission.orderCode}", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        Surface(shape = RoundedCornerShape(8.dp), color = statusBg) {
          Text(
            text = submission.status,
            style = MaterialTheme.typography.labelSmall,
            color = statusFg,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
          )
        }
      }
      Text("${submission.customerName} • ${submission.customerPhone.ifBlank { "No phone" }}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      Text("Provider: ${submission.provider ?: "—"} • Expected: Rs. ${submission.amountExpectedPkr}", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, fontWeight = FontWeight.SemiBold)
      if (!submission.accountNumberSnapshot.isNullOrBlank()) {
        Text("Paid To Snapshot: ${submission.accountTitleSnapshot.orEmpty()} (${submission.accountNumberSnapshot})", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      }
      if (!submission.ibanSnapshot.isNullOrBlank()) {
        Text("IBAN Snapshot: ${submission.ibanSnapshot}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      }
      Text("Submitted TID/Ref: ${submission.transactionReference.ifBlank { "—" }}", style = MaterialTheme.typography.bodyMedium, color = BfcInfoBlue, fontWeight = FontWeight.Bold)
      submission.paymentEvidencePath?.takeIf { it.isNotBlank() }?.let {
        Text("Evidence Path: $it", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
      }
      submission.rejectionReason?.let {
        Text("Rejection Reason: $it", style = MaterialTheme.typography.bodySmall, color = BfcRed)
      }
      Text("Submitted: ${submission.submittedLabel.ifBlank { "—" }}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)

      if (submission.status == "PENDING_VERIFICATION") {
        Row(
          modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          OutlinedButton(
            onClick = onReject,
            enabled = !isBusy,
            border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.5f)),
            modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("reject_submission_${submission.orderCode}"),
          ) {
            Text("Reject", color = BfcRed, fontWeight = FontWeight.Bold)
          }
          Button(
            onClick = onVerify,
            enabled = !isBusy,
            colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
            modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("verify_submission_${submission.orderCode}"),
          ) {
            Text("Verify", color = BfcWhite, fontWeight = FontWeight.Bold)
          }
        }
      }
    }
  }
}

@Composable
fun SuperAdminMerchantChargesContent(
  charges: List<MerchantPlatformChargeRow>,
  activeHistory: List<MerchantPlatformChargeHistoryEntry>,
  selectedHistoryMerchantId: String?,
  isBusy: Boolean,
  onUpsertCharge: (merchantId: String, percent: Double, reason: String, effectiveFromIso: String?, (Boolean) -> Unit) -> Unit,
  onLoadHistory: (String) -> Unit,
  onClearHistory: () -> Unit,
  onRefresh: () -> Unit,
) {
  var editingRow by remember { mutableStateOf<MerchantPlatformChargeRow?>(null) }

  LazyColumn(
    modifier = Modifier
      .fillMaxSize()
      .testTag("admin_merchant_charges_screen"),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    item {
      Surface(
        shape = RoundedCornerShape(12.dp),
        color = BfcInfoBlueSoft,
        border = BorderStroke(1.dp, BfcInfoBlue.copy(alpha = 0.35f)),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
          Text("Merchant-Specific Platform Charges", style = MaterialTheme.typography.titleSmall, color = BfcInfoBlue, fontWeight = FontWeight.Bold)
          Text(
            text = "Each merchant has an independent charge percentage applied to products and deals. The 15% default applies only to newly created merchants without an assigned rate. Updating one merchant never affects others or historical approved orders.",
            style = MaterialTheme.typography.bodySmall,
            color = BfcCharcoal,
          )
        }
      }
    }

    if (charges.isEmpty() && !isBusy) {
      item {
        EmptyRoleCard(
          icon = Icons.Filled.Percent,
          title = "No merchant charge records",
          body = "Apply migration 014 or create an active merchant to manage per-merchant platform charge percentages.",
        )
      }
    } else {
      items(charges, key = { it.merchantId }) { row ->
        val sampleCust = PricingCalculator.calculateCustomerPrice(BigDecimal("1000.00"), row.effectiveChargePercent)
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier
            .fillMaxWidth()
            .testTag("merchant_charge_card_${row.merchantId}"),
        ) {
          Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(
              modifier = Modifier.fillMaxWidth(),
              horizontalArrangement = Arrangement.SpaceBetween,
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Column(modifier = Modifier.weight(1f)) {
                Text(row.merchantName, style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                Text("${row.merchantStatus} • v${row.version} • Eff: ${row.effectiveFromLabel.ifBlank { "immediate" }}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
              }
              Surface(shape = RoundedCornerShape(10.dp), color = BfcRedSoft) {
                Text(
                  text = PricingCalculator.formatPercent(row.effectiveChargePercent),
                  style = MaterialTheme.typography.titleMedium,
                  color = BfcRed,
                  fontWeight = FontWeight.ExtraBold,
                  modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                )
              }
            }
            Text(
              text = "Rs. 1,000 base → ${PricingCalculator.formatPkr(sampleCust)} customer price",
              style = MaterialTheme.typography.bodySmall,
              color = BfcCharcoal,
              fontWeight = FontWeight.SemiBold,
            )
            Text(
              text = "Impacted: ${row.productsCount} products (${row.pendingProductsCount} pending) • ${row.dealsCount} deals (${row.pendingDealsCount} pending)",
              style = MaterialTheme.typography.bodySmall,
              color = BfcMutedText,
            )
            Text(
              text = "Updated by: ${row.updatedByEmail.ifBlank { "system-default" }}",
              style = MaterialTheme.typography.labelSmall,
              color = BfcMutedText,
            )
            Row(modifier = Modifier.fillMaxWidth().padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
              OutlinedButton(
                onClick = { onLoadHistory(row.merchantId) },
                enabled = !isBusy,
                modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("history_merchant_charge_${row.merchantId}"),
              ) {
                Icon(Icons.Filled.History, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcCharcoal)
                Spacer(Modifier.width(6.dp))
                Text("History", color = BfcCharcoal, fontWeight = FontWeight.Bold)
              }
              Button(
                onClick = { editingRow = row },
                enabled = !isBusy,
                colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
                modifier = Modifier.weight(1f).heightIn(min = 48.dp).testTag("edit_merchant_charge_${row.merchantId}"),
              ) {
                Icon(Icons.Filled.Edit, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcWhite)
                Spacer(Modifier.width(6.dp))
                Text("Edit Rate", color = BfcWhite, fontWeight = FontWeight.Bold)
              }
            }
          }
        }
      }
    }

    item {
      OutlinedButton(
        onClick = onRefresh,
        enabled = !isBusy,
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
      ) {
        Text("Refresh Merchant Charges", color = BfcRed, fontWeight = FontWeight.Bold)
      }
    }
  }

  editingRow?.let { row ->
    EditMerchantChargeDialog(
      row = row,
      isBusy = isBusy,
      onDismiss = { editingRow = null },
      onSave = { pct, reason, effectiveIso ->
        onUpsertCharge(row.merchantId, pct, reason, effectiveIso) { ok ->
          if (ok) editingRow = null
        }
      },
    )
  }

  if (selectedHistoryMerchantId != null) {
    val mName = charges.firstOrNull { it.merchantId == selectedHistoryMerchantId }?.merchantName ?: selectedHistoryMerchantId
    AlertDialog(
      onDismissRequest = onClearHistory,
      title = { Text("Charge History • $mName", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold) },
      text = {
        Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          if (activeHistory.isEmpty()) {
            Text("No rate change history recorded yet for this merchant.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
          } else {
            activeHistory.forEach { entry ->
              Surface(shape = RoundedCornerShape(10.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                  val oldText = entry.oldChargePercent?.let { PricingCalculator.formatPercent(it) } ?: "Default"
                  Text(
                    "$oldText → ${PricingCalculator.formatPercent(entry.newChargePercent)} (v${entry.newVersion})",
                    style = MaterialTheme.typography.labelLarge,
                    color = BfcCharcoal,
                    fontWeight = FontWeight.Bold,
                  )
                  Text("Effective: ${entry.effectiveFromLabel} • By: ${entry.changedByEmail.ifBlank { "system" }}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
                  if (entry.reason.isNotBlank()) {
                    Text("Reason: ${entry.reason}", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
                  }
                }
              }
            }
          }
        }
      },
      confirmButton = {
        TextButton(onClick = onClearHistory) { Text("Close", color = BfcRed, fontWeight = FontWeight.Bold) }
      },
    )
  }
}

@Composable
private fun EditPaymentAccountDialog(
  account: AdminPaymentAccount,
  isBusy: Boolean,
  onDismiss: () -> Unit,
  onSave: (RpcAdminUpsertPaymentAccountRequest) -> Unit,
) {
  var title by remember(account) { mutableStateOf(account.accountTitle) }
  var number by remember(account) { mutableStateOf(account.accountNumber) }
  var iban by remember(account) { mutableStateOf(account.iban) }
  var qrUrl by remember(account) { mutableStateOf(account.qrImageUrl.orEmpty()) }
  var instructions by remember(account) { mutableStateOf(account.instructions) }
  var enabled by remember(account) { mutableStateOf(account.isEnabled) }
  var reason by remember { mutableStateOf("") }
  val canSave = !isBusy && reason.trim().length >= 3 && (!enabled || (title.trim().length >= 2 && number.trim().length >= 5))

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Configure ${account.displayName.ifBlank { account.id }}", fontWeight = FontWeight.Bold) },
    text = {
      Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
          Text("Enable for Customer Checkout", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal)
          Switch(checked = enabled, onCheckedChange = { enabled = it })
        }
        OutlinedTextField(value = title, onValueChange = { title = it }, label = { Text("Account Holder Name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = number, onValueChange = { number = it }, label = { Text("Receiving Mobile / Account #") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(
          value = iban,
          onValueChange = { iban = it.uppercase() },
          label = { Text("IBAN (required for banks, optional for wallets)") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth().testTag("payment_account_iban_input"),
        )
        OutlinedTextField(value = qrUrl, onValueChange = { qrUrl = it }, label = { Text("QR Image URL (optional)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = instructions, onValueChange = { instructions = it }, label = { Text("Customer Payment Instructions") }, minLines = 2, maxLines = 4, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Audit Reason (required)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
      }
    },
    confirmButton = {
      Button(
        enabled = canSave,
        onClick = {
          onSave(
            RpcAdminUpsertPaymentAccountRequest(
              id = account.id,
              accountTitle = title.trim(),
              accountNumber = number.trim(),
              qrImageUrl = qrUrl.trim().ifBlank { null },
              instructions = instructions.trim(),
              isEnabled = enabled,
              reason = reason.trim(),
              iban = iban.trim(),
            )
          )
        },
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
      ) { Text("Save", color = BfcWhite) }
    },
    dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
  )
}

@Composable
private fun VerifySubmissionDialog(
  submission: PrepaidPaymentSubmission,
  isBusy: Boolean,
  onDismiss: () -> Unit,
  onConfirm: (String, Int, String) -> Unit,
) {
  var txRef by remember(submission) { mutableStateOf(submission.transactionReference) }
  var amountText by remember(submission) { mutableStateOf(submission.amountExpectedPkr.toString()) }
  var notes by remember { mutableStateOf("Verified against BFC receiving account statement") }
  val parsedAmount = amountText.trim().toIntOrNull()
  val valid = !isBusy && txRef.trim().length >= 4 && parsedAmount == submission.amountExpectedPkr

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Verify Payment • #${submission.orderCode}", fontWeight = FontWeight.Bold) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Must match exact expected payable: Rs. ${submission.amountExpectedPkr}. Uses trusted admin_verify_prepaid_payment RPC.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        OutlinedTextField(value = txRef, onValueChange = { txRef = it }, label = { Text("Transaction / Reference ID") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = amountText, onValueChange = { amountText = it }, label = { Text("Verified Amount (PKR)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = notes, onValueChange = { notes = it }, label = { Text("Verification Notes") }, minLines = 2, modifier = Modifier.fillMaxWidth())
      }
    },
    confirmButton = {
      Button(
        enabled = valid,
        onClick = { onConfirm(txRef.trim(), parsedAmount!!, notes.trim()) },
        colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
      ) { Text("Confirm Verified", color = BfcWhite) }
    },
    dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
  )
}

@Composable
private fun RejectSubmissionDialog(
  submission: PrepaidPaymentSubmission,
  isBusy: Boolean,
  onDismiss: () -> Unit,
  onConfirm: (String) -> Unit,
) {
  var reason by remember { mutableStateOf("") }
  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Reject Payment • #${submission.orderCode}", fontWeight = FontWeight.Bold) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Order stays in AWAITING_PAYMENT and cannot dispatch until a valid payment is verified.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Rejection Reason (min 3 chars)") }, minLines = 2, modifier = Modifier.fillMaxWidth())
      }
    },
    confirmButton = {
      Button(
        enabled = !isBusy && reason.trim().length >= 3,
        onClick = { onConfirm(reason.trim()) },
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
      ) { Text("Reject Payment", color = BfcWhite) }
    },
    dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
  )
}

@Composable
private fun EditMerchantChargeDialog(
  row: MerchantPlatformChargeRow,
  isBusy: Boolean,
  onDismiss: () -> Unit,
  onSave: (Double, String, String?) -> Unit,
) {
  var pctText by remember(row) { mutableStateOf(row.effectiveChargePercent.stripTrailingZeros().toPlainString()) }
  var effectiveIso by remember { mutableStateOf("") }
  var reason by remember { mutableStateOf("") }
  val parsedBd = pctText.trim().toBigDecimalOrNull()
  val isValidPct = parsedBd != null && parsedBd >= BigDecimal.ZERO && parsedBd <= BigDecimal("200")
  val previewCharge = if (isValidPct) PricingCalculator.calculateMarkupAmount(BigDecimal("1000.00"), parsedBd!!) else null
  val previewCust = if (isValidPct) PricingCalculator.calculateCustomerPrice(BigDecimal("1000.00"), parsedBd!!) else null

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Edit Charge • ${row.merchantName}", fontWeight = FontWeight.Bold) },
    text = {
      Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Impacts only new/resubmitted items & deals for this merchant. Other merchants and historical orders stay unchanged.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        OutlinedTextField(
          value = pctText,
          onValueChange = { pctText = it },
          label = { Text("Platform Charge (%)") },
          keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
          singleLine = true,
          modifier = Modifier.fillMaxWidth().testTag("merchant_charge_percent_input"),
        )
        if (previewCharge != null && previewCust != null) {
          Text(
            text = "Preview: Rs. 1,000 + ${PricingCalculator.formatPkr(previewCharge)} = ${PricingCalculator.formatPkr(previewCust)}",
            style = MaterialTheme.typography.bodySmall,
            color = BfcSuccess,
            fontWeight = FontWeight.Bold,
          )
        }
        OutlinedTextField(
          value = effectiveIso,
          onValueChange = { effectiveIso = it },
          label = { Text("Effective From ISO UTC (optional)") },
          placeholder = { Text("Blank = immediate") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
          value = reason,
          onValueChange = { reason = it },
          label = { Text("Audit Reason (min 3 chars)") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth().testTag("merchant_charge_reason_input"),
        )
      }
    },
    confirmButton = {
      Button(
        enabled = !isBusy && isValidPct && reason.trim().length >= 3,
        onClick = {
          onSave(
            parsedBd!!.toDouble(),
            reason.trim(),
            effectiveIso.trim().ifBlank { null },
          )
        },
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.testTag("merchant_charge_save_button"),
      ) { Text("Save Rate", color = BfcWhite) }
    },
    dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
  )
}
