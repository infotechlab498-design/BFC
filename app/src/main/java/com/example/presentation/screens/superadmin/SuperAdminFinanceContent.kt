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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.MoneyOff
import androidx.compose.material.icons.filled.Payments
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminCodPaymentRowDto
import com.example.data.supabase.AdminDateFilter
import com.example.data.supabase.AdminMerchantRowDto
import com.example.data.supabase.AdminSettlementRowDto
import com.example.data.supabase.RpcAdminAddExpenseRequest
import com.example.data.supabase.formatPkrLong
import com.example.presentation.screens.EmptyRoleCard
import com.example.presentation.state.SuperAdminOpsUiState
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
fun SuperAdminFinanceContent(
  opsState: SuperAdminOpsUiState,
  onSelectFilter: (AdminDateFilter) -> Unit,
  onRefresh: () -> Unit,
) {
  LazyColumn(modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    item {
      Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf(AdminDateFilter.TODAY, AdminDateFilter.LAST_7_DAYS, AdminDateFilter.LAST_30_DAYS, AdminDateFilter.THIS_MONTH, AdminDateFilter.PREVIOUS_MONTH).forEach { f ->
          FilterChip(
            selected = opsState.financeDateFilter == f,
            onClick = { onSelectFilter(f) },
            label = { Text(f.label) },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    val f = opsState.financeSummary
    if (f == null && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.AccountBalanceWallet, "No finance summary", "Tap refresh to compute P&L from finalized ledger rows.") }
    } else if (f != null) {
      item {
        Surface(shape = RoundedCornerShape(16.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Profit & Loss Ledger Breakdown", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
            FinanceRow("Gross Merchandise Value (GMV)", formatPkrLong(f.gmvPkr), BfcCharcoal)
            FinanceRow("Merchant Supply Cost", "-${formatPkrLong(f.totalSupplyCostPkr)}", BfcMutedText)
            FinanceRow("Gross Product Contribution", formatPkrLong(f.grossProductContributionPkr), BfcInfoBlue)
            FinanceRow("Delivery Revenue", formatPkrLong(f.deliveryRevenuePkr), BfcCharcoal)
            FinanceRow("Delivery Expense", "-${formatPkrLong(f.deliveryExpensePkr)}", BfcOrange)
            FinanceRow("BFC Promo Subsidies", "-${formatPkrLong(f.bfcPromoSubsidyPkr)}", BfcOrange)
            FinanceRow("Other Variable Costs", "-${formatPkrLong(f.otherVariableCostPkr)}", BfcMutedText)
            FinanceRow("Operational Expenses", "-${formatPkrLong(f.operationalExpensesPkr)}", BfcRed)
            HorizontalDivider(color = BfcBorder)
            FinanceRow("NET BFC PROFIT", formatPkrLong(f.netBfcProfitPkr), if (f.netBfcProfitPkr >= 0) BfcSuccess else BfcRed, bold = true)
          }
        }
      }
      item {
        Surface(shape = RoundedCornerShape(16.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Cash-on-Delivery (COD) Custody", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
            FinanceRow("Expected COD", formatPkrLong(f.codExpectedPkr), BfcCharcoal)
            FinanceRow("Held by Riders", formatPkrLong(f.codHeldByRidersPkr), BfcOrange)
            FinanceRow("Settled with Merchants", formatPkrLong(f.codSettledPkr), BfcSuccess)
            FinanceRow("Disputed COD", formatPkrLong(f.codDisputedPkr), BfcRed)
            HorizontalDivider(color = BfcBorder)
            FinanceRow("Unsettled Merchant Balance", formatPkrLong(f.outstandingSettlementsPkr), BfcRed, bold = true)
          }
        }
      }
      if (opsState.financialBreakdown != null) {
        item {
          SuperAdminFinancialBreakdownCard(breakdown = opsState.financialBreakdown)
        }
      }
    }
  }
}

@Composable
private fun FinanceRow(label: String, value: String, color: androidx.compose.ui.graphics.Color, bold: Boolean = false) {
  Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
    Text(label, style = if (bold) MaterialTheme.typography.titleSmall else MaterialTheme.typography.bodySmall, color = BfcCharcoal, fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal)
    Text(value, style = if (bold) MaterialTheme.typography.titleSmall else MaterialTheme.typography.bodySmall, color = color, fontWeight = FontWeight.Bold)
  }
}

@Composable
fun SuperAdminCodContent(
  opsState: SuperAdminOpsUiState,
  onFilterChange: (String) -> Unit,
  onRefresh: () -> Unit,
  onReconcile: (paymentId: String, status: String, collected: Int, reason: String, (Boolean) -> Unit) -> Unit,
) {
  var target by remember { mutableStateOf<AdminCodPaymentRowDto?>(null) }
  LazyColumn(modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    item {
      Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf("ALL", "PENDING", "COLLECTED_BY_RIDER", "DISPUTED", "SETTLED_WITH_MERCHANT").forEach { st ->
          FilterChip(
            selected = opsState.codStatusFilter == st,
            onClick = { onFilterChange(st) },
            label = { Text(st.replace("_", " ")) },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    if (opsState.codPayments.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.Payments, "No COD records", "Orders placed on Cash on Delivery appear here for cash custody checks.") }
    } else {
      items(opsState.codPayments, key = { it.id }) { p ->
        val (bg, fg) = when (p.status) {
          "SETTLED_WITH_MERCHANT" -> BfcSuccessSoft to BfcSuccess
          "DISPUTED" -> BfcRedSoft to BfcRed
          "COLLECTED_BY_RIDER" -> BfcOrangeSoft to BfcOrange
          else -> BfcBorder.copy(alpha = 0.4f) to BfcCharcoal
        }
        Surface(shape = RoundedCornerShape(14.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
              Text("#${p.orderCode} • ${p.merchantName}", style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              Box(modifier = Modifier.clip(RoundedCornerShape(999.dp)).background(bg).padding(horizontal = 8.dp, vertical = 3.dp)) {
                Text(p.status.replace("_", " "), style = MaterialTheme.typography.labelSmall, color = fg, fontWeight = FontWeight.Bold)
              }
            }
            Text("Rider: ${p.riderName} • Expected ${formatPkrLong(p.amountExpectedPkr.toLong())} • Collected ${formatPkrLong(p.amountCollectedPkr.toLong())}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            if (p.status != "SETTLED_WITH_MERCHANT" && p.status != "CANCELLED") {
              OutlinedButton(onClick = { target = p }, modifier = Modifier.fillMaxWidth().height(48.dp)) {
                Text("Reconcile / Dispute", color = BfcInfoBlue, fontWeight = FontWeight.Bold)
              }
            }
          }
        }
      }
    }
  }
  target?.let { p ->
    var status by remember { mutableStateOf("COLLECTED_BY_RIDER") }
    var amtText by remember { mutableStateOf((p.amountCollectedPkr.takeIf { it > 0 } ?: p.amountExpectedPkr).toString()) }
    var reason by remember { mutableStateOf("") }
    AlertDialog(
      onDismissRequest = { target = null },
      containerColor = BfcWhite,
      title = { Text("Reconcile COD #${p.orderCode}", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("COLLECTED_BY_RIDER", "SETTLED_WITH_MERCHANT", "DISPUTED").forEach { st ->
              FilterChip(selected = status == st, onClick = { status = st }, label = { Text(st.replace("_", " ")) }, modifier = Modifier.height(48.dp))
            }
          }
          OutlinedTextField(value = amtText, onValueChange = { amtText = it }, label = { Text("Collected PKR") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.fillMaxWidth())
          OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Audit Reason (min 3 chars) *") }, modifier = Modifier.fillMaxWidth())
        }
      },
      confirmButton = {
        Button(
          onClick = { onReconcile(p.id, status, amtText.toIntOrNull() ?: 0, reason.trim()) { ok -> if (ok) target = null } },
          enabled = !opsState.isMutating && reason.trim().length >= 3,
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.height(48.dp),
        ) { Text("Confirm", color = BfcWhite, fontWeight = FontWeight.Bold) }
      },
      dismissButton = { TextButton(onClick = { target = null }, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
    )
  }
}

@Composable
fun SuperAdminSettlementsContent(
  opsState: SuperAdminOpsUiState,
  merchants: List<AdminMerchantRowDto>,
  onFilterChange: (String) -> Unit,
  onRefresh: () -> Unit,
  onCreateSettlement: (merchantId: String, period: String, notes: String, (Boolean) -> Unit) -> Unit,
  onUpdateStatus: (id: String, status: String, ref: String, notes: String, (Boolean) -> Unit) -> Unit,
  onReverse: (id: String, reason: String, (Boolean) -> Unit) -> Unit = { _, _, _ -> },
) {
  var showCreate by remember { mutableStateOf(false) }
  var payTarget by remember { mutableStateOf<AdminSettlementRowDto?>(null) }
  var reverseTarget by remember { mutableStateOf<AdminSettlementRowDto?>(null) }

  LazyColumn(modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    item {
      Button(onClick = { showCreate = true }, colors = ButtonDefaults.buttonColors(containerColor = BfcRed), modifier = Modifier.fillMaxWidth().height(48.dp)) {
        Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcWhite)
        Spacer(Modifier.width(6.dp))
        Text("Create Settlement Batch", color = BfcWhite, fontWeight = FontWeight.Bold)
      }
    }
    item {
      Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        listOf("ALL", "PENDING", "APPROVED", "PAID", "REVERSED").forEach { st ->
          FilterChip(
            selected = opsState.settlementStatusFilter == st,
            onClick = { onFilterChange(st) },
            label = { Text(st) },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    if (opsState.settlements.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.Payments, "No settlement batches", "Generate batches from finalized merchant supply balances.") }
    } else {
      items(opsState.settlements, key = { it.id }) { s ->
        val statusColor = when (s.status) {
          "PAID" -> BfcSuccess
          "REVERSED" -> BfcRed
          else -> BfcOrange
        }
        Surface(shape = RoundedCornerShape(14.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
              Text("${s.merchantName} • ${s.periodLabel}", style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              Text(s.status, style = MaterialTheme.typography.labelSmall, color = statusColor, fontWeight = FontWeight.Bold)
            }
            Text("Supply ${formatPkrLong(s.grossSupplyPkr)} − Promo ${formatPkrLong(s.promoSharePkr)} = Net ${formatPkrLong(s.netPayoutPkr)}", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            if (s.paymentReference.isNotBlank()) Text("Ref: ${s.paymentReference}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
            if (s.notes.isNotBlank()) Text("Notes: ${s.notes}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
            if (s.status in setOf("PENDING", "APPROVED")) {
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (s.status == "PENDING") {
                  OutlinedButton(onClick = { onUpdateStatus(s.id, "APPROVED", "", "Approved by admin") {} }, modifier = Modifier.weight(1f).height(48.dp)) {
                    Text("Approve", color = BfcInfoBlue, fontWeight = FontWeight.Bold)
                  }
                }
                Button(onClick = { payTarget = s }, colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess), modifier = Modifier.weight(1f).height(48.dp)) {
                  Text("Mark PAID", color = BfcWhite, fontWeight = FontWeight.Bold)
                }
              }
            }
            if (s.status in setOf("PENDING", "APPROVED", "PAID")) {
              OutlinedButton(
                onClick = { reverseTarget = s },
                border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.5f)),
                modifier = Modifier.fillMaxWidth().height(48.dp),
              ) {
                Text("Reverse Settlement", color = BfcRed, fontWeight = FontWeight.Bold)
              }
            }
          }
        }
      }
    }
  }

  if (showCreate) {
    var merchantId by remember { mutableStateOf(merchants.firstOrNull()?.id.orEmpty()) }
    var period by remember { mutableStateOf("Weekly Payout") }
    var notes by remember { mutableStateOf("") }
    AlertDialog(
      onDismissRequest = { showCreate = false },
      containerColor = BfcWhite,
      title = { Text("Create Settlement Batch", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          if (merchants.isNotEmpty()) {
            Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
              merchants.forEach { m -> FilterChip(selected = merchantId == m.id, onClick = { merchantId = m.id }, label = { Text(m.name) }, modifier = Modifier.height(48.dp)) }
            }
          } else {
            OutlinedTextField(value = merchantId, onValueChange = { merchantId = it }, label = { Text("Merchant ID *") }, modifier = Modifier.fillMaxWidth())
          }
          OutlinedTextField(value = period, onValueChange = { period = it }, label = { Text("Period Label") }, modifier = Modifier.fillMaxWidth())
          OutlinedTextField(value = notes, onValueChange = { notes = it }, label = { Text("Notes") }, modifier = Modifier.fillMaxWidth())
        }
      },
      confirmButton = {
        Button(onClick = { onCreateSettlement(merchantId.trim(), period.trim(), notes.trim()) { ok -> if (ok) showCreate = false } }, enabled = !opsState.isMutating && merchantId.isNotBlank(), colors = ButtonDefaults.buttonColors(containerColor = BfcRed), modifier = Modifier.height(48.dp)) {
          Text("Generate", color = BfcWhite, fontWeight = FontWeight.Bold)
        }
      },
      dismissButton = { TextButton(onClick = { showCreate = false }, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
    )
  }

  payTarget?.let { s ->
    var ref by remember { mutableStateOf("") }
    AlertDialog(
      onDismissRequest = { payTarget = null },
      containerColor = BfcWhite,
      title = { Text("Mark Paid (${formatPkrLong(s.netPayoutPkr)})", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text("Marks finalized payments for ${s.merchantName} as SETTLED_WITH_MERCHANT.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
          OutlinedTextField(value = ref, onValueChange = { ref = it }, label = { Text("Bank / Transfer Reference *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
      },
      confirmButton = {
        Button(onClick = { onUpdateStatus(s.id, "PAID", ref.trim(), "Paid out") { ok -> if (ok) payTarget = null } }, enabled = !opsState.isMutating && ref.trim().length >= 2, colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess), modifier = Modifier.height(48.dp)) {
          Text("Confirm Paid", color = BfcWhite, fontWeight = FontWeight.Bold)
        }
      },
      dismissButton = { TextButton(onClick = { payTarget = null }, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
    )
  }

  reverseTarget?.let { s ->
    ReasonConfirmDialog(
      title = "Reverse Settlement Batch?",
      subtitle = "${s.merchantName} • ${s.periodLabel} (${formatPkrLong(s.netPayoutPkr)}). Preserves item history and re-opens eligible orders for settlement.",
      isMutating = opsState.isMutating,
      confirmLabel = "Confirm Reversal",
      isDestructive = true,
      minReasonLength = 5,
      onDismiss = { reverseTarget = null },
      onConfirm = { reason ->
        onReverse(s.id, reason) { ok -> if (ok) reverseTarget = null }
      },
    )
  }
}

@Composable
fun SuperAdminExpensesContent(
  opsState: SuperAdminOpsUiState,
  onRefresh: () -> Unit,
  onAddExpense: (RpcAdminAddExpenseRequest, (Boolean) -> Unit) -> Unit,
) {
  var showAdd by remember { mutableStateOf(false) }
  LazyColumn(modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
    item {
      Button(onClick = { showAdd = true }, colors = ButtonDefaults.buttonColors(containerColor = BfcRed), modifier = Modifier.fillMaxWidth().height(48.dp)) {
        Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcWhite)
        Spacer(Modifier.width(6.dp))
        Text("Log Operational Expense", color = BfcWhite, fontWeight = FontWeight.Bold)
      }
    }
    opsState.errorMessage?.let { err -> item { AdminInlineErrorCard(err, onRefresh) } }
    if (opsState.expenses.isEmpty() && !opsState.isLoading && opsState.errorMessage == null) {
      item { EmptyRoleCard(Icons.Filled.MoneyOff, "No expenses logged", "Track marketing, ops, packaging, infra, and refund costs here.") }
    } else {
      items(opsState.expenses, key = { it.id }) { e ->
        Surface(shape = RoundedCornerShape(14.dp), color = BfcWhite, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
          Row(modifier = Modifier.padding(12.dp), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Column(modifier = Modifier.weight(1f)) {
              Text(e.title, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              Text("${e.category} • ${e.expenseDate}" + if (e.referenceId.isNotBlank()) " • ${e.referenceId}" else "", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            }
            Text("-${formatPkrLong(e.amountPkr.toLong())}", style = MaterialTheme.typography.titleSmall, color = BfcRed, fontWeight = FontWeight.Bold)
          }
        }
      }
    }
  }
  if (showAdd) {
    var category by remember { mutableStateOf("OPS") }
    var title by remember { mutableStateOf("") }
    var amt by remember { mutableStateOf("") }
    var ref by remember { mutableStateOf("") }
    AlertDialog(
      onDismissRequest = { showAdd = false },
      containerColor = BfcWhite,
      title = { Text("Add Expense", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("MARKETING", "OPS", "INFRA", "REFUND", "PACKAGING", "OTHER").forEach { c ->
              FilterChip(selected = category == c, onClick = { category = c }, label = { Text(c) }, modifier = Modifier.height(48.dp))
            }
          }
          OutlinedTextField(value = title, onValueChange = { title = it }, label = { Text("Description *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
          OutlinedTextField(value = amt, onValueChange = { amt = it }, label = { Text("Amount PKR *") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.fillMaxWidth())
          OutlinedTextField(value = ref, onValueChange = { ref = it }, label = { Text("Invoice / Ref ID") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
      },
      confirmButton = {
        Button(
          onClick = { onAddExpense(RpcAdminAddExpenseRequest(category, title.trim(), amt.toIntOrNull() ?: 0, referenceId = ref.trim())) { ok -> if (ok) showAdd = false } },
          enabled = !opsState.isMutating && title.trim().length >= 2 && (amt.toIntOrNull() ?: -1) >= 0,
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.height(48.dp),
        ) { Text("Save", color = BfcWhite, fontWeight = FontWeight.Bold) }
      },
      dismissButton = { TextButton(onClick = { showAdd = false }, modifier = Modifier.height(48.dp)) { Text("Cancel") } },
    )
  }
}
