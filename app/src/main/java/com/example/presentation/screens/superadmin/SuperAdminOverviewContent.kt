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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.ErrorOutline
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.PendingActions
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DateRangePicker
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDateRangePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminDashboardMetricsDto
import com.example.data.supabase.AdminDateFilter
import com.example.data.supabase.AdminSection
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

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SuperAdminOverviewContent(
  uiState: SuperAdminUiState,
  isWideLayout: Boolean,
  onSelectFilter: (AdminDateFilter) -> Unit,
  onApplyCustomRange: (startMillis: Long, endMillis: Long) -> Unit,
  onRetry: () -> Unit,
  onNavigateSection: (AdminSection) -> Unit,
) {
  var showDatePicker by remember { mutableStateOf(false) }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    // Date filter strip
    item {
      Row(
        modifier = Modifier
          .fillMaxWidth()
          .horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        AdminDateFilter.entries.forEach { filter ->
          val selected = uiState.dateFilter == filter
          val label = if (filter == AdminDateFilter.CUSTOM && uiState.customStartDateLabel.isNotBlank()) {
            "${uiState.customStartDateLabel} – ${uiState.customEndDateLabel}"
          } else {
            filter.label
          }
          FilterChip(
            selected = selected,
            onClick = {
              if (filter == AdminDateFilter.CUSTOM) {
                showDatePicker = true
              } else {
                onSelectFilter(filter)
              }
            },
            label = { Text(label, style = MaterialTheme.typography.labelMedium) },
            leadingIcon = if (filter == AdminDateFilter.CUSTOM) {
              { Icon(Icons.Filled.DateRange, contentDescription = null, modifier = Modifier.size(16.dp)) }
            } else {
              null
            },
            colors = FilterChipDefaults.filterChipColors(
              selectedContainerColor = BfcRed,
              selectedLabelColor = BfcWhite,
              selectedLeadingIconColor = BfcWhite,
            ),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }

    // Error state banner (never falls back to fake values!)
    uiState.errorMessage?.let { err ->
      item {
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcRedSoft,
          border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.35f)),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
              Icon(Icons.Filled.ErrorOutline, contentDescription = null, tint = BfcRed)
              Text("Live Metrics Unavailable", style = MaterialTheme.typography.titleMedium, color = BfcRed, fontWeight = FontWeight.Bold)
            }
            Text(err, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            Button(
              onClick = onRetry,
              colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
              modifier = Modifier.height(48.dp),
            ) { Text("Retry Live Query", color = BfcWhite) }
          }
        }
      }
    }

    val m = uiState.metrics
    if (m != null) {
      // Pending approvals quick-action strip
      val totalPending = m.pendingApplications + m.pendingPriceApprovals + m.openComplaints
      if (totalPending > 0) {
        item {
          Surface(
            shape = RoundedCornerShape(14.dp),
            color = BfcOrangeSoft,
            border = BorderStroke(1.dp, BfcOrange.copy(alpha = 0.35f)),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Row(
              modifier = Modifier.padding(12.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
              Icon(Icons.Filled.PendingActions, contentDescription = null, tint = BfcOrange)
              Column(modifier = Modifier.weight(1f)) {
                Text("Action Required ($totalPending)", style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                Text(
                  "${m.pendingApplications} merchant apps • ${m.pendingPriceApprovals} price approvals • ${m.openComplaints} complaints",
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcCharcoal,
                )
              }
            }
          }
        }
      }

      // Honest Financial Breakdown
      item {
        SectionLabel("Financial Snapshot (Real Ledger Records)")
        Spacer(Modifier.height(6.dp))
        Surface(
          shape = RoundedCornerShape(12.dp),
          color = BfcInfoBlueSoft,
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            modifier = Modifier.padding(10.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
          ) {
            Icon(Icons.Filled.Info, contentDescription = null, tint = BfcInfoBlue, modifier = Modifier.size(18.dp))
            Text(
              "GMV is total customer merchandise value, NOT BFC profit. Net BFC profit reflects finalized product contribution minus BFC-funded promos and delivery/ops costs.",
              style = MaterialTheme.typography.bodySmall,
              color = BfcCharcoal,
            )
          }
        }
      }
      item {
        KpiGrid(
          isWide = isWideLayout,
          cards = listOf(
            KpiSpec("Gross Order Value (GMV)", formatPkrLong(m.grossOrderValuePkr), BfcCharcoal),
            KpiSpec("BFC Commission Revenue", formatPkrLong(m.bfcCommissionRevenuePkr), BfcInfoBlue),
            KpiSpec("Delivery Revenue", formatPkrLong(m.deliveryRevenuePkr), BfcCharcoal),
            KpiSpec("Operational Expenses", formatPkrLong(m.operationalExpensesPkr), BfcOrange),
            KpiSpec("Net BFC Profit", formatPkrLong(m.netBfcProfitPkr), BfcSuccess),
            KpiSpec("Outstanding Settlements", formatPkrLong(m.outstandingMerchantSettlementsPkr), BfcRed),
          ),
        )
      }

      // Marketplace & Fleet KPIs
      item { SectionLabel("Marketplace & Fleet") }
      item {
        KpiGrid(
          isWide = isWideLayout,
          cards = listOf(
            KpiSpec("Total Merchants", m.totalMerchants.toString(), BfcCharcoal),
            KpiSpec("Active Merchants", m.activeMerchants.toString(), BfcSuccess),
            KpiSpec("Suspended Merchants", m.suspendedMerchants.toString(), BfcRed),
            KpiSpec("Pending Applications", m.pendingApplications.toString(), BfcOrange) {
              onNavigateSection(AdminSection.MERCHANT_APPROVALS)
            },
            KpiSpec("Total Customers", m.totalCustomers.toString(), BfcInfoBlue),
            KpiSpec("Total Riders", m.totalRiders.toString(), BfcCharcoal),
            KpiSpec("Active (Online) Riders", m.activeRiders.toString(), BfcSuccess),
          ),
        )
      }

      // Orders KPIs
      item { SectionLabel("Orders Breakdown") }
      item {
        KpiGrid(
          isWide = isWideLayout,
          cards = listOf(
            KpiSpec("Total Orders", m.totalOrders.toString(), BfcCharcoal),
            KpiSpec("New (Placed)", m.newOrders.toString(), BfcInfoBlue),
            KpiSpec("Processing", m.processingOrders.toString(), BfcOrange),
            KpiSpec("Out for Delivery", m.outForDeliveryOrders.toString(), BfcRed),
            KpiSpec("Delivered", m.deliveredOrders.toString(), BfcSuccess),
            KpiSpec("Cancelled / Rejected", m.cancelledOrders.toString(), BfcMutedText),
          ),
        )
      }

      // Charts
      item {
        if (isWideLayout) {
          Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            AdminSalesProfitChart(m.dailyTrends, modifier = Modifier.weight(1f))
            AdminOrdersBarChart(m.dailyTrends, modifier = Modifier.weight(1f))
          }
        } else {
          Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            AdminSalesProfitChart(m.dailyTrends)
            AdminOrdersBarChart(m.dailyTrends)
          }
        }
      }

      // Rankings: Merchants, Products, Riders
      item {
        RankingsSection(metrics = m, isWide = isWideLayout)
      }

      // Recent Orders
      item {
        RecentOrdersCard(metrics = m)
      }

      // Recent Complaints
      item {
        RecentComplaintsCard(metrics = m)
      }
    } else if (!uiState.isLoadingMetrics && uiState.errorMessage == null) {
      item {
        EmptyRoleCard(
          icon = Icons.Filled.Info,
          title = "No metrics loaded",
          body = "Tap refresh to query live Supabase analytics.",
        )
      }
    }
  }

  if (showDatePicker) {
    val pickerState = rememberDateRangePickerState()
    DatePickerDialog(
      onDismissRequest = { showDatePicker = false },
      confirmButton = {
        TextButton(onClick = {
          val s = pickerState.selectedStartDateMillis
          val e = pickerState.selectedEndDateMillis ?: s
          showDatePicker = false
          if (s != null && e != null) {
            onApplyCustomRange(s, e)
          }
        }) { Text("Apply", color = BfcRed, fontWeight = FontWeight.Bold) }
      },
      dismissButton = {
        TextButton(onClick = { showDatePicker = false }) { Text("Cancel") }
      },
    ) {
      DateRangePicker(state = pickerState, modifier = Modifier.height(420.dp))
    }
  }
}

private data class KpiSpec(
  val label: String,
  val value: String,
  val accent: Color,
  val onClick: (() -> Unit)? = null,
)

@Composable
private fun KpiGrid(isWide: Boolean, cards: List<KpiSpec>) {
  val columns = if (isWide) 3 else 2
  Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    cards.chunked(columns).forEach { rowItems ->
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        rowItems.forEach { card ->
          Surface(
            shape = RoundedCornerShape(14.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier
              .weight(1f)
              .clip(RoundedCornerShape(14.dp))
              .then(if (card.onClick != null) Modifier.clickable(onClick = card.onClick) else Modifier),
          ) {
            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
              Text(card.label, style = MaterialTheme.typography.labelSmall, color = BfcMutedText, maxLines = 1)
              Text(card.value, style = MaterialTheme.typography.titleMedium, color = card.accent, fontWeight = FontWeight.Bold, maxLines = 1)
            }
          }
        }
        repeat(columns - rowItems.size) {
          Spacer(Modifier.weight(1f))
        }
      }
    }
  }
}

@Composable
private fun RankingsSection(metrics: AdminDashboardMetricsDto, isWide: Boolean) {
  val content: @Composable () -> Unit = {
    Surface(
      shape = RoundedCornerShape(16.dp),
      color = BfcWhite,
      border = BorderStroke(1.dp, BfcBorder),
      modifier = Modifier.fillMaxWidth(),
    ) {
      Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Merchant Performance", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        if (metrics.topMerchants.isEmpty()) {
          Text("No merchant sales yet in this period.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        } else {
          metrics.topMerchants.forEach { m ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
              Column(modifier = Modifier.weight(1f)) {
                Text(m.merchantName, style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, fontWeight = FontWeight.SemiBold)
                Text("${m.ordersCount} delivered • Profit ${formatPkrLong(m.profitPkr)}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              }
              Text(formatPkrLong(m.gmvPkr), style = MaterialTheme.typography.labelLarge, color = BfcRed, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }

    Surface(
      shape = RoundedCornerShape(16.dp),
      color = BfcWhite,
      border = BorderStroke(1.dp, BfcBorder),
      modifier = Modifier.fillMaxWidth(),
    ) {
      Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Best-Selling Products", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        if (metrics.topProducts.isEmpty()) {
          Text("No delivered product lines yet.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        } else {
          metrics.topProducts.forEach { p ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
              Text("${p.productName} (${p.qtySold} sold)", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, modifier = Modifier.weight(1f))
              Text(formatPkrLong(p.revenuePkr), style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }

    Surface(
      shape = RoundedCornerShape(16.dp),
      color = BfcWhite,
      border = BorderStroke(1.dp, BfcBorder),
      modifier = Modifier.fillMaxWidth(),
    ) {
      Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Rider Delivery Performance", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        if (metrics.riderPerformance.isEmpty()) {
          Text("No riders registered yet.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        } else {
          metrics.riderPerformance.forEach { r ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
              Column(modifier = Modifier.weight(1f)) {
                Text("${r.fullName} (${r.riderCode})", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, fontWeight = FontWeight.SemiBold)
                Text("${r.deliveredCount} delivered • ${r.activeCount} active", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              }
              Text(
                text = if (r.isOnline) "ONLINE" else "OFFLINE",
                style = MaterialTheme.typography.labelSmall,
                color = if (r.isOnline) BfcSuccess else BfcMutedText,
                fontWeight = FontWeight.Bold,
              )
            }
          }
        }
      }
    }
  }

  Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    content()
  }
}

@Composable
private fun RecentOrdersCard(metrics: AdminDashboardMetricsDto) {
  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier.fillMaxWidth(),
  ) {
    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Text("Recent Orders (All Merchants)", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
      if (metrics.recentOrders.isEmpty()) {
        Text("No orders placed yet.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      } else {
        metrics.recentOrders.forEachIndexed { idx, o ->
          if (idx > 0) HorizontalDivider(color = BfcBorder)
          Row(modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp), horizontalArrangement = Arrangement.SpaceBetween) {
            Column(modifier = Modifier.weight(1f)) {
              Text("#${o.orderCode} • ${o.customerName}", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, fontWeight = FontWeight.SemiBold)
              Text("${o.merchantDisplayLabel} • ${o.createdLabel}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            }
            Column(horizontalAlignment = Alignment.End) {
              Text(formatPkrLong(o.totalPkr.toLong()), style = MaterialTheme.typography.labelLarge, color = BfcRed, fontWeight = FontWeight.Bold)
              Text(o.status, style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
            }
          }
        }
      }
    }
  }
}

@Composable
private fun RecentComplaintsCard(metrics: AdminDashboardMetricsDto) {
  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier.fillMaxWidth(),
  ) {
    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Text("Recent Complaints & Disputes", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
      if (metrics.recentComplaints.isEmpty()) {
        Text("Zero open complaints recorded.", style = MaterialTheme.typography.bodySmall, color = BfcSuccess)
      } else {
        metrics.recentComplaints.forEachIndexed { idx, c ->
          if (idx > 0) HorizontalDivider(color = BfcBorder)
          Row(modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp), horizontalArrangement = Arrangement.SpaceBetween) {
            Column(modifier = Modifier.weight(1f)) {
              Text(c.subject, style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, fontWeight = FontWeight.SemiBold)
              Text("${c.orderCode} • ${c.createdLabel}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            }
            Box(
              modifier = Modifier
                .clip(RoundedCornerShape(999.dp))
                .background(BfcBackground)
                .padding(horizontal = 8.dp, vertical = 4.dp),
            ) {
              Text("${c.severity} • ${c.status}", style = MaterialTheme.typography.labelSmall, color = BfcOrange, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }
  }
}

@Composable
private fun SectionLabel(text: String) {
  Text(text, style = MaterialTheme.typography.titleLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
}
