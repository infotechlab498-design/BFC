package com.example.presentation.screens.superadmin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.data.supabase.RpcAdminUpsertDeliveryPricingRuleRequest
import com.example.domain.model.DeliveryPricingHistoryEntry
import com.example.domain.model.DeliveryPricingRule
import com.example.domain.model.FinancialBreakdown
import com.example.domain.model.MerchantDeal
import com.example.domain.model.PlatformPricingSettings
import com.example.domain.model.PricingCalculator
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcWhite
import java.math.BigDecimal

@Composable
fun SuperAdminPlatformPricingContent(
  settings: PlatformPricingSettings?,
  isBusy: Boolean,
  onUpdateMarkup: (Double, String, (Boolean) -> Unit) -> Unit,
  onRefresh: () -> Unit,
) {
  var showEditDialog by remember { mutableStateOf(false) }

  LazyColumn(
    modifier = Modifier.testTag("admin_platform_pricing_screen"),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    item {
      Surface(
        shape = RoundedCornerShape(16.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, BfcBorder),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text("Dynamic Platform Markup", style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold), color = BfcCharcoal)
          Text(
            text = settings?.let { PricingCalculator.formatPercent(it.markupPercent) } ?: "Loading...",
            style = MaterialTheme.typography.displaySmall.copy(fontWeight = FontWeight.ExtraBold),
            color = BfcRed,
          )
          Text(
            text = "Formula: Customer Price = Merchant Base Price × (1 + markup / 100)",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
          if (settings != null) {
            val exampleBase = BigDecimal("1000.00")
            val exampleCust = PricingCalculator.calculateCustomerPrice(exampleBase, settings.markupPercent)
            Text(
              text = "Example: Rs. 1,000 → ${PricingCalculator.formatPkr(exampleCust)} (v${settings.version})",
              style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold),
              color = BfcCharcoal,
            )
            Text(
              text = "Last updated by: ${settings.updatedByEmail.ifBlank { "system-seed" }}",
              style = MaterialTheme.typography.labelSmall,
              color = BfcMutedText,
            )
            Surface(
              shape = RoundedCornerShape(8.dp),
              color = if (settings.routeDistanceConfigured) Color(0xFFE7F7ED) else Color(0xFFFFF4E5),
            ) {
              Text(
                text = if (settings.routeDistanceConfigured) {
                  "Route Distance Provider: ${settings.routeDistanceProvider} (Active)"
                } else {
                  "Route Distance Provider: Unconfigured (no fabricated distances used)"
                },
                style = MaterialTheme.typography.labelSmall,
                color = if (settings.routeDistanceConfigured) BfcSuccess else Color(0xFF9A6700),
                modifier = Modifier.padding(horizontal = 8.dp, vertical = 5.dp),
              )
            }
          }
          Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(
              onClick = { showEditDialog = true },
              enabled = !isBusy && settings != null,
              colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
              modifier = Modifier.heightIn(min = 48.dp).testTag("admin_edit_markup_button"),
            ) {
              Text("Update Markup")
            }
            OutlinedButton(
              onClick = onRefresh,
              enabled = !isBusy,
              modifier = Modifier.heightIn(min = 48.dp),
            ) {
              Text("Refresh")
            }
          }
          Text(
            "Changing markup applies ONLY to newly approved prices and deals. Historical orders and already-approved prices keep their immutable snapshots.",
            style = MaterialTheme.typography.labelSmall,
            color = BfcMutedText,
          )
        }
      }
    }

    item {
      Text("Markup Audit History", style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold), color = BfcCharcoal)
    }

    val history = settings?.history ?: emptyList()
    if (history.isEmpty()) {
      item {
        Text("No markup changes recorded yet.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      }
    } else {
      items(history, key = { it.id }) { entry ->
        Surface(
          shape = RoundedCornerShape(12.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
              text = "${entry.oldMarkupPercent?.let { PricingCalculator.formatPercent(it) } ?: "—"} → ${PricingCalculator.formatPercent(entry.newMarkupPercent)} (v${entry.newVersion})",
              fontWeight = FontWeight.Bold,
              color = BfcCharcoal,
            )
            Text(entry.reason, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            Text("${entry.changedByEmail} • ${entry.createdLabel}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
          }
        }
      }
    }
  }

  if (showEditDialog && settings != null) {
    var percentText by remember { mutableStateOf(settings.markupPercent.toPlainString()) }
    var reason by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }

    AlertDialog(
      onDismissRequest = { showEditDialog = false },
      title = { Text("Confirm Platform Markup Change") },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(
            value = percentText,
            onValueChange = { percentText = it },
            label = { Text("New Markup % (0–200)") },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
            singleLine = true,
            modifier = Modifier.fillMaxWidth().testTag("admin_markup_percent_input"),
          )
          val previewPct = PricingCalculator.parseDecimal(percentText)
          if (previewPct != null && previewPct >= BigDecimal.ZERO) {
            val sample = PricingCalculator.calculateCustomerPrice(BigDecimal("1000.00"), previewPct)
            Text(
              "Preview: Rs. 1,000 base → ${PricingCalculator.formatPkr(sample)} customer",
              style = MaterialTheme.typography.bodySmall,
              color = BfcSuccess,
            )
          }
          OutlinedTextField(
            value = reason,
            onValueChange = { reason = it },
            label = { Text("Audit Reason *") },
            modifier = Modifier.fillMaxWidth().testTag("admin_markup_reason_input"),
          )
          if (!error.isNullOrBlank()) {
            Text(error!!, color = BfcRed, style = MaterialTheme.typography.bodySmall)
          }
        }
      },
      confirmButton = {
        Button(
          onClick = {
            val pct = PricingCalculator.parseDecimal(percentText)
            when {
              pct == null || pct < BigDecimal.ZERO || pct > BigDecimal("200") ->
                error = "Enter a valid percentage between 0 and 200."
              reason.trim().length < 3 ->
                error = "Audit reason must be at least 3 characters."
              else -> {
                error = null
                onUpdateMarkup(pct.toDouble(), reason.trim()) { ok ->
                  if (ok) showEditDialog = false
                }
              }
            }
          },
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.heightIn(min = 48.dp).testTag("admin_markup_confirm_button"),
        ) {
          Text("Apply Change")
        }
      },
      dismissButton = {
        TextButton(onClick = { showEditDialog = false }, modifier = Modifier.heightIn(min = 48.dp)) {
          Text("Cancel")
        }
      },
    )
  }
}

@Composable
fun SuperAdminDealApprovalsContent(
  deals: List<MerchantDeal>,
  statusFilter: String,
  isBusy: Boolean,
  onSelectFilter: (String) -> Unit,
  onReviewDeal: (String, Boolean, String, (Boolean) -> Unit) -> Unit,
  onSetPromotion: (String, Boolean?, Int?, Boolean?, String) -> Unit,
) {
  var rejectingDealId by remember { mutableStateOf<String?>(null) }
  var rejectReason by remember { mutableStateOf("") }

  LazyColumn(
    modifier = Modifier.testTag("admin_deal_approvals_screen"),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    item {
      Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf("PENDING", "APPROVED", "SUSPENDED", "REJECTED", "ALL").forEach { status ->
          FilterChip(
            selected = statusFilter == status,
            onClick = { onSelectFilter(status) },
            label = { Text(status) },
            modifier = Modifier.heightIn(min = 48.dp),
          )
        }
      }
    }

    if (deals.isEmpty()) {
      item {
        Text("No deals match filter: $statusFilter", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      }
    } else {
      items(deals, key = { it.id }) { deal ->
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth().testTag("admin_deal_card_${deal.id}"),
        ) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("${deal.title} — ${deal.merchantName}", fontWeight = FontWeight.Bold, color = BfcCharcoal)
            Text(
              "Merchant Base: ${PricingCalculator.formatPkr(deal.merchantDealPricePkr)} • " +
                "Active Markup: ${PricingCalculator.formatPercent(deal.currentPlatformMarkupPercent ?: deal.markupPercent)} • " +
                "Preview Customer: ${PricingCalculator.formatPkr(deal.previewCustomerPricePkr ?: deal.customerDealPricePkr)}",
              style = MaterialTheme.typography.bodySmall,
              color = BfcCharcoal,
            )
            if (deal.items.isNotEmpty()) {
              Text(
                "Items: " + deal.items.joinToString(", ") { "${it.quantity}× ${it.productName}" },
                style = MaterialTheme.typography.labelSmall,
                color = BfcMutedText,
              )
            }
            if (deal.approvalStatus == "PENDING" || deal.hasPendingRevision) {
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(
                  onClick = { onReviewDeal(deal.id, true, "Approved by Super Admin") {} },
                  enabled = !isBusy,
                  colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                  modifier = Modifier.weight(1f).heightIn(min = 48.dp),
                ) {
                  Text("Approve")
                }
                OutlinedButton(
                  onClick = { rejectingDealId = deal.id; rejectReason = "" },
                  enabled = !isBusy,
                  modifier = Modifier.weight(1f).heightIn(min = 48.dp),
                ) {
                  Text("Reject", color = BfcRed)
                }
              }
            }
            if (deal.approvalStatus == "APPROVED") {
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(
                  onClick = { onSetPromotion(deal.id, !deal.isFeatured, null, null, "Toggle featured") },
                  enabled = !isBusy,
                  modifier = Modifier.weight(1f).heightIn(min = 48.dp),
                ) {
                  Text(if (deal.isFeatured) "Unfeature" else "Feature")
                }
                OutlinedButton(
                  onClick = { onSetPromotion(deal.id, null, null, !deal.isSuspended, "Toggle suspend") },
                  enabled = !isBusy,
                  modifier = Modifier.weight(1f).heightIn(min = 48.dp),
                ) {
                  Text(if (deal.isSuspended) "Reactivate" else "Suspend")
                }
              }
            }
          }
        }
      }
    }
  }

  if (rejectingDealId != null) {
    AlertDialog(
      onDismissRequest = { rejectingDealId = null },
      title = { Text("Reject Deal") },
      text = {
        OutlinedTextField(
          value = rejectReason,
          onValueChange = { rejectReason = it },
          label = { Text("Rejection reason *") },
          modifier = Modifier.fillMaxWidth(),
        )
      },
      confirmButton = {
        Button(
          onClick = {
            if (rejectReason.trim().length >= 3) {
              val id = rejectingDealId!!
              onReviewDeal(id, false, rejectReason.trim()) { ok -> if (ok) rejectingDealId = null }
            }
          },
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.heightIn(min = 48.dp),
        ) { Text("Confirm Reject") }
      },
      dismissButton = {
        TextButton(onClick = { rejectingDealId = null }, modifier = Modifier.heightIn(min = 48.dp)) { Text("Cancel") }
      },
    )
  }
}

@Composable
fun SuperAdminDeliveryPricingContent(
  rules: List<DeliveryPricingRule>,
  history: List<DeliveryPricingHistoryEntry>,
  isBusy: Boolean,
  onUpsertRule: (RpcAdminUpsertDeliveryPricingRuleRequest, (Boolean) -> Unit) -> Unit,
) {
  var editingRule by remember { mutableStateOf<DeliveryPricingRule?>(null) }
  var showDialog by remember { mutableStateOf(false) }

  LazyColumn(
    modifier = Modifier.testTag("admin_delivery_pricing_screen"),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    item {
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
      ) {
        Column(modifier = Modifier.weight(1f)) {
          Text("Delivery Pricing Rules", style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold), color = BfcCharcoal)
          Text(
            "Precedence: PROMO_OVERRIDE → MERCHANT → AREA → GLOBAL_DEFAULT. Formula: CEIL(max(0, route_km - free_radius)) × rate/km",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
        }
        Spacer(Modifier.width(8.dp))
        Button(
          onClick = { editingRule = null; showDialog = true },
          enabled = !isBusy,
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.heightIn(min = 48.dp).testTag("admin_add_delivery_rule_button"),
        ) {
          Text("New Rule")
        }
      }
    }

    items(rules, key = { it.id }) { rule ->
      Surface(
        shape = RoundedCornerShape(14.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, BfcBorder),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
          Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text("${rule.title} (v${rule.ruleVersion})", fontWeight = FontWeight.Bold, color = BfcCharcoal)
            Text(rule.scopeType, style = MaterialTheme.typography.labelSmall, color = BfcRed, fontWeight = FontWeight.Bold)
          }
          Text(
            text = if (rule.isFreeOverride) {
              "FREE delivery override"
            } else {
              "Free radius: ${rule.freeRadiusKm.toPlainString()} km • Extra rate: ${PricingCalculator.formatPkr(rule.ratePerExtraKmPkr)}/km"
            },
            style = MaterialTheme.typography.bodySmall,
            color = BfcCharcoal,
          )
          OutlinedButton(
            onClick = { editingRule = rule; showDialog = true },
            enabled = !isBusy,
            modifier = Modifier.heightIn(min = 48.dp),
          ) { Text("Edit Rule") }
        }
      }
    }

    if (history.isNotEmpty()) {
      item {
        Text("Pricing Rule History", style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold), color = BfcCharcoal)
      }
      items(history.take(15), key = { it.id }) { entry ->
        Surface(
          shape = RoundedCornerShape(12.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(10.dp)) {
            Text("${entry.ruleId} (v${entry.ruleVersion}) — ${entry.scopeType}", fontWeight = FontWeight.SemiBold)
            Text("${entry.reason} • ${entry.changedByEmail} • ${entry.createdLabel}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
          }
        }
      }
    }
  }

  if (showDialog) {
    DeliveryRuleEditorDialog(
      existing = editingRule,
      onDismiss = { showDialog = false },
      onSave = { req -> onUpsertRule(req) { ok -> if (ok) showDialog = false } },
    )
  }
}

@Composable
private fun DeliveryRuleEditorDialog(
  existing: DeliveryPricingRule?,
  onDismiss: () -> Unit,
  onSave: (RpcAdminUpsertDeliveryPricingRuleRequest) -> Unit,
) {
  var id by remember { mutableStateOf(existing?.id ?: "") }
  var scopeType by remember { mutableStateOf(existing?.scopeType ?: "AREA") }
  var title by remember { mutableStateOf(existing?.title ?: "") }
  var areaId by remember { mutableStateOf(existing?.areaId ?: "") }
  var merchantId by remember { mutableStateOf(existing?.merchantId ?: "") }
  var promoCode by remember { mutableStateOf(existing?.promoCode ?: "") }
  var freeRadius by remember { mutableStateOf(existing?.freeRadiusKm?.toPlainString() ?: "2.00") }
  var ratePerKm by remember { mutableStateOf(existing?.ratePerExtraKmPkr?.toPlainString() ?: "15.00") }
  var isFreeOverride by remember { mutableStateOf(existing?.isFreeOverride ?: false) }
  var isActive by remember { mutableStateOf(existing?.isActive ?: true) }
  var reason by remember { mutableStateOf("") }
  var error by remember { mutableStateOf<String?>(null) }

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text(if (existing == null) "New Delivery Rule" else "Edit Delivery Rule") },
    text = {
      Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(value = title, onValueChange = { title = it }, label = { Text("Rule Title *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
          listOf("GLOBAL_DEFAULT", "AREA", "MERCHANT", "PROMO_OVERRIDE").take(2).forEach { s ->
            FilterChip(selected = scopeType == s, onClick = { scopeType = s }, label = { Text(s.replace("_", " ")) }, modifier = Modifier.heightIn(min = 48.dp))
          }
        }
        OutlinedTextField(value = freeRadius, onValueChange = { freeRadius = it }, label = { Text("Free Radius (km)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = ratePerKm, onValueChange = { ratePerKm = it }, label = { Text("Extra Rate (PKR/km)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), singleLine = true, modifier = Modifier.fillMaxWidth())
        if (scopeType == "AREA") OutlinedTextField(value = areaId, onValueChange = { areaId = it }, label = { Text("Area ID") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        if (scopeType == "MERCHANT") OutlinedTextField(value = merchantId, onValueChange = { merchantId = it }, label = { Text("Merchant ID") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        if (scopeType == "PROMO_OVERRIDE") OutlinedTextField(value = promoCode, onValueChange = { promoCode = it }, label = { Text("Promo Code") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
          Text("Free Delivery Override")
          Switch(checked = isFreeOverride, onCheckedChange = { isFreeOverride = it })
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
          Text("Active")
          Switch(checked = isActive, onCheckedChange = { isActive = it })
        }
        OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Audit Reason *") }, modifier = Modifier.fillMaxWidth())
        if (!error.isNullOrBlank()) Text(error!!, color = BfcRed, style = MaterialTheme.typography.bodySmall)
      }
    },
    confirmButton = {
      Button(
        onClick = {
          val radius = PricingCalculator.parseDecimal(freeRadius)
          val rate = PricingCalculator.parseDecimal(ratePerKm)
          when {
            title.trim().length < 2 -> error = "Enter a rule title."
            radius == null || rate == null -> error = "Enter valid numeric values."
            reason.trim().length < 3 -> error = "Reason must be 3+ characters."
            else -> onSave(
              RpcAdminUpsertDeliveryPricingRuleRequest(
                id = id.trim(),
                scopeType = scopeType,
                title = title.trim(),
                areaId = areaId.trim().ifBlank { null },
                merchantId = merchantId.trim().ifBlank { null },
                promoCode = promoCode.trim().ifBlank { null },
                freeRadiusKm = radius.toDouble(),
                ratePerExtraKmPkr = rate.toDouble(),
                isFreeOverride = isFreeOverride,
                isActive = isActive,
                reason = reason.trim(),
              ),
            )
          }
        },
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.heightIn(min = 48.dp),
      ) { Text("Save Rule") }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
fun SuperAdminFinancialBreakdownCard(breakdown: FinancialBreakdown?) {
  if (breakdown == null) return
  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier.fillMaxWidth().testTag("admin_financial_breakdown_card"),
  ) {
    Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
      Text(
        "Phase 15 Revenue & Markup Breakdown (Active Markup: ${PricingCalculator.formatPercent(breakdown.activePlatformMarkupPercent)})",
        fontWeight = FontWeight.Bold,
        color = BfcCharcoal,
      )
      BreakdownRow("Merchant Base (Products)", PricingCalculator.formatPkr(breakdown.merchantBaseProductRevenuePkr))
      BreakdownRow("Merchant Base (Deals)", PricingCalculator.formatPkr(breakdown.merchantBaseDealRevenuePkr))
      BreakdownRow("BFC Markup Revenue", PricingCalculator.formatPkr(breakdown.bfcMarkupRevenuePkr), BfcSuccess)
      BreakdownRow("Delivery Fees Collected", PricingCalculator.formatPkr(breakdown.deliveryFeesCollectedPkr))
      BreakdownRow("Delivery Costs", PricingCalculator.formatPkr(breakdown.deliveryCostsPkr))
      BreakdownRow("Merchant Payable", PricingCalculator.formatPkr(breakdown.merchantPayablePkr))
      BreakdownRow("COD Collected", PricingCalculator.formatPkr(breakdown.codCollectedPkr))
      BreakdownRow("Discounts (BFC / Merchant)", "${PricingCalculator.formatPkr(breakdown.bfcPromoFundingPkr)} / ${PricingCalculator.formatPkr(breakdown.merchantPromoFundingPkr)}")
      BreakdownRow("Refunds", PricingCalculator.formatPkr(breakdown.refundsPkr), BfcRed)
      Surface(shape = RoundedCornerShape(8.dp), color = BfcRedSoft, modifier = Modifier.fillMaxWidth()) {
        Row(
          modifier = Modifier.padding(10.dp),
          horizontalArrangement = Arrangement.SpaceBetween,
        ) {
          Text("Net BFC Contribution", fontWeight = FontWeight.Bold, color = BfcCharcoal)
          Text(PricingCalculator.formatPkr(breakdown.netBfcContributionPkr), fontWeight = FontWeight.ExtraBold, color = BfcRed)
        }
      }
    }
  }
}

@Composable
private fun BreakdownRow(label: String, value: String, valueColor: Color = BfcCharcoal) {
  Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
    Text(label, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
    Text(value, style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold), color = valueColor)
  }
}
