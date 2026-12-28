package com.example.presentation.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ExitToApp
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.Inventory2
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material.icons.filled.ReceiptLong
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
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
import com.example.domain.model.CustomerOrder
import com.example.domain.model.MerchantProductPrice
import com.example.domain.model.OrderStatus
import com.example.domain.model.PktAvailabilityHelper
import com.example.domain.model.formatPkr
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

@Composable
fun MerchantDashboardScreen(
  uiState: BfcUiState,
  onRefresh: () -> Unit,
  onToggleOpen: (Boolean) -> Unit,
  onOrderAction: (orderUuid: String, action: String) -> Unit,
  onSubmitSupplyPrice: (productId: String, standardPkr: Int?, halfPkr: Int?, fullPkr: Int?, outOfStock: Boolean?) -> Unit,
  onLogout: () -> Unit,
  onOpenNotifications: () -> Unit = {},
  onOpenAvailability: () -> Unit = {},
  modifier: Modifier = Modifier,
) {
  val resp = currentResponsive()
  var selectedTab by remember { mutableIntStateOf(0) } // 0=Orders, 1=Menu Prices, 2=Payouts
  var editingItem by remember { mutableStateOf<MerchantProductPrice?>(null) }
  val profile = uiState.merchantProfile
  val avail = uiState.merchantAvailability
  val unackOrders = remember(uiState.merchantOrders) {
    uiState.merchantOrders.filter { it.status == OrderStatus.PLACED }
  }

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground)
      .navigationBarsPadding(),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    Surface(color = BfcWhite, shadowElevation = 2.dp, modifier = Modifier.fillMaxWidth()) {
      Row(
        modifier = Modifier
          .fillMaxWidth()
          .padding(horizontal = resp.horizontalPadding, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
      ) {
        Box(
          modifier = Modifier
            .size(40.dp)
            .clip(CircleShape)
            .background(BfcRedSoft),
          contentAlignment = Alignment.Center,
        ) {
          Icon(Icons.Filled.Storefront, contentDescription = null, tint = BfcRed, modifier = Modifier.size(22.dp))
        }
        Column(modifier = Modifier.weight(1f)) {
          Text(
            text = profile?.publicDisplayLabel ?: "Merchant Portal",
            style = MaterialTheme.typography.titleMedium,
            color = BfcCharcoal,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
          )
          Text(
            text = profile?.name ?: uiState.customerAccount?.fullName ?: "BFC Partner Kitchen",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
            maxLines = 1,
          )
        }
        IconButton(
          onClick = onOpenNotifications,
          modifier = Modifier.testTag("merchant_notifications_button"),
        ) {
          BadgedBox(
            badge = {
              if (uiState.unreadNotificationCount > 0) {
                Badge(containerColor = BfcRed, contentColor = BfcWhite) {
                  Text(uiState.unreadNotificationCount.toString())
                }
              }
            }
          ) {
            Icon(
              imageVector = if (uiState.urgentNotificationCount > 0) {
                Icons.Filled.NotificationsActive
              } else {
                Icons.Filled.Notifications
              },
              contentDescription = "Notifications",
              tint = if (uiState.urgentNotificationCount > 0) BfcRed else BfcCharcoal,
            )
          }
        }
        IconButton(onClick = onRefresh, modifier = Modifier.testTag("merchant_refresh_button")) {
          Icon(Icons.Filled.Refresh, contentDescription = "Refresh", tint = BfcCharcoal)
        }
        IconButton(onClick = onLogout, modifier = Modifier.testTag("merchant_logout_button")) {
          Icon(Icons.AutoMirrored.Filled.ExitToApp, contentDescription = "Sign Out", tint = BfcRed)
        }
      }
    }

    if (uiState.isRoleBusy) {
      LinearProgressIndicator(
        modifier = Modifier.fillMaxWidth(),
        color = BfcRed,
        trackColor = BfcRedSoft,
      )
    }

    Column(
      modifier = Modifier
        .weight(1f)
        .fillMaxWidth()
        .then(if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp) else Modifier),
    ) {
      // Live Availability & Shop Timings Card
      val eval = avail?.evaluation
      val isLiveOpen = eval?.isAvailable ?: (profile?.isOpenNow ?: false)
      val statusHeadline = if (eval != null && avail != null) {
        PktAvailabilityHelper.formatAvailabilityStatusLabel(eval, avail.scheduleConfigured)
      } else if (profile?.scheduleConfigured == false) {
        "Schedule Not Configured"
      } else if (isLiveOpen) {
        "Accepting Orders"
      } else {
        "Kitchen Closed"
      }

      Surface(
        shape = RoundedCornerShape(16.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, BfcBorder),
        modifier = Modifier
          .fillMaxWidth()
          .padding(horizontal = resp.horizontalPadding, vertical = 10.dp),
      ) {
        Column(modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Row(verticalAlignment = Alignment.CenterVertically) {
            Column(modifier = Modifier.weight(1f)) {
              Text(
                text = statusHeadline,
                style = MaterialTheme.typography.titleMedium,
                color = if (isLiveOpen) BfcSuccess else BfcRed,
                fontWeight = FontWeight.Bold,
              )
              Text(
                text = eval?.availabilityReason?.takeIf { it.isNotBlank() }
                  ?: "Avg prep: ${profile?.avgPrepMinutes ?: 25} min • ${uiState.merchantOrders.count { it.isActive }} active orders",
                style = MaterialTheme.typography.bodySmall,
                color = BfcMutedText,
              )
            }
            Switch(
              checked = avail?.acceptingOrders ?: (profile?.acceptingOrders ?: true),
              onCheckedChange = onToggleOpen,
              colors = SwitchDefaults.colors(checkedThumbColor = BfcWhite, checkedTrackColor = BfcSuccess),
              modifier = Modifier.testTag("merchant_open_switch"),
            )
          }
          OutlinedButton(
            onClick = onOpenAvailability,
            modifier = Modifier
              .fillMaxWidth()
              .height(48.dp)
              .testTag("merchant_open_availability_button"),
          ) {
            Icon(Icons.Filled.AccessTime, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcRed)
            Spacer(Modifier.width(8.dp))
            Text("Shop Timings, Holidays & Pause Controls", color = BfcRed, fontWeight = FontWeight.SemiBold)
          }
        }
      }

      // Urgent Unacknowledged Orders Alert Banner
      if (unackOrders.isNotEmpty()) {
        val newest = unackOrders.first()
        Surface(
          shape = RoundedCornerShape(14.dp),
          color = BfcRedSoft,
          border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.45f)),
          modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = resp.horizontalPadding, vertical = 4.dp)
            .testTag("merchant_urgent_order_banner"),
        ) {
          Row(
            modifier = Modifier.padding(12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
          ) {
            Icon(Icons.Filled.NotificationsActive, contentDescription = null, tint = BfcRed)
            Column(modifier = Modifier.weight(1f)) {
              Text(
                text = "${unackOrders.size} New Dispatched Order(s) Awaiting Acceptance",
                style = MaterialTheme.typography.labelLarge,
                color = BfcRed,
                fontWeight = FontWeight.Bold,
              )
              Text(
                text = "Tap Accept on #${newest.orderId} immediately to begin preparation.",
                style = MaterialTheme.typography.bodySmall,
                color = BfcCharcoal,
              )
            }
            newest.dbOrderUuid?.let { uuid ->
              Button(
                onClick = { onOrderAction(uuid, "ACCEPT") },
                colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                modifier = Modifier.height(48.dp),
              ) {
                Text("Accept", color = BfcWhite, fontWeight = FontWeight.Bold)
              }
            }
          }
        }
      }

      // Segmented Tabs
      Surface(
        shape = RoundedCornerShape(14.dp),
        color = BfcBorder.copy(alpha = 0.6f),
        modifier = Modifier
          .fillMaxWidth()
          .padding(horizontal = resp.horizontalPadding),
      ) {
        Row(modifier = Modifier.padding(4.dp)) {
          listOf(
            0 to "Orders",
            1 to "Supply",
            2 to "Payouts",
          ).forEach { (idx, label) ->
            val selected = selectedTab == idx
            Surface(
              shape = RoundedCornerShape(10.dp),
              color = if (selected) BfcRed else Color.Transparent,
              modifier = Modifier
                .weight(1f)
                .height(48.dp)
                .clip(RoundedCornerShape(10.dp))
                .clickable { selectedTab = idx }
                .testTag("merchant_tab_${label.lowercase()}"),
            ) {
              Box(contentAlignment = Alignment.Center) {
                Text(label, style = MaterialTheme.typography.labelLarge, color = if (selected) BfcWhite else BfcCharcoal)
              }
            }
          }
        }
      }

      Spacer(Modifier.height(10.dp))

      when (selectedTab) {
        0 -> MerchantOrdersList(
          orders = uiState.merchantOrders,
          horizontalPadding = resp.horizontalPadding,
          onOrderAction = onOrderAction,
        )
        1 -> MerchantSupplyList(
          items = uiState.merchantProducts,
          horizontalPadding = resp.horizontalPadding,
          onEditPrice = { editingItem = it },
          onToggleStock = { item ->
            onSubmitSupplyPrice(item.productId, null, null, null, !item.isOutOfStockToday)
          },
        )
        else -> MerchantPayoutsList(
          payouts = uiState.merchantPayouts,
          horizontalPadding = resp.horizontalPadding,
        )
      }
    }
  }

  editingItem?.let { item ->
    SupplyPriceProposalDialog(
      item = item,
      onDismiss = { editingItem = null },
      onSubmit = { std, half, full ->
        editingItem = null
        onSubmitSupplyPrice(item.productId, std, half, full, null)
      },
    )
  }
}

@Composable
private fun MerchantOrdersList(
  orders: List<CustomerOrder>,
  horizontalPadding: androidx.compose.ui.unit.Dp,
  onOrderAction: (orderUuid: String, action: String) -> Unit,
) {
  if (orders.isEmpty()) {
    EmptyRoleCard(
      icon = Icons.Filled.ReceiptLong,
      title = "No kitchen orders yet",
      body = "Incoming orders assigned to your kitchen will appear here.",
    )
    return
  }

  LazyColumn(
    contentPadding = PaddingValues(horizontal = horizontalPadding, vertical = 6.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    items(orders, key = { it.dbOrderUuid ?: it.orderId }) { order ->
      Surface(
        shape = RoundedCornerShape(16.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, BfcBorder),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
          ) {
            Text("#${order.orderId}", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
            Box(
              modifier = Modifier
                .clip(RoundedCornerShape(999.dp))
                .background(if (order.isActive) BfcOrangeSoft else BfcSuccessSoft)
                .padding(horizontal = 10.dp, vertical = 4.dp),
            ) {
              Text(
                text = order.status.label,
                style = MaterialTheme.typography.labelSmall,
                color = if (order.isActive) BfcOrange else BfcSuccess,
                fontWeight = FontWeight.Bold,
              )
            }
          }
          Text(
            order.items.joinToString(", ") { "${it.quantity}× ${it.name} (${it.size.label})" },
            style = MaterialTheme.typography.bodyMedium,
            color = BfcCharcoal,
          )
          Text(
            "${order.deliveryAddress} • ${order.createdAtLabel}",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )

          val uuid = order.dbOrderUuid
          if (uuid != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
              when (order.status) {
                OrderStatus.PLACED -> {
                  OutlinedButton(
                    onClick = { onOrderAction(uuid, "REJECT") },
                    modifier = Modifier.weight(1f).height(48.dp),
                    border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.5f)),
                  ) { Text("Reject", color = BfcRed) }
                  Button(
                    onClick = { onOrderAction(uuid, "ACCEPT") },
                    colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                    modifier = Modifier.weight(1f).height(48.dp),
                  ) { Text("Accept", color = BfcWhite) }
                }
                OrderStatus.MERCHANT_ACCEPTED -> {
                  OutlinedButton(
                    onClick = { onOrderAction(uuid, "REJECT") },
                    modifier = Modifier.weight(1f).height(48.dp),
                  ) { Text("Reject", color = BfcRed) }
                  Button(
                    onClick = { onOrderAction(uuid, "START_PREPARING") },
                    colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
                    modifier = Modifier.weight(1f).height(48.dp),
                  ) { Text("Start Prep", color = BfcWhite) }
                }
                OrderStatus.PREPARING -> {
                  Button(
                    onClick = { onOrderAction(uuid, "MARK_READY") },
                    colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                    modifier = Modifier.fillMaxWidth().height(48.dp),
                  ) { Text("Mark Ready & Dispatch Rider", color = BfcWhite) }
                }
                else -> Unit
              }
            }
          }
        }
      }
    }
  }
}

@Composable
private fun MerchantSupplyList(
  items: List<MerchantProductPrice>,
  horizontalPadding: androidx.compose.ui.unit.Dp,
  onEditPrice: (MerchantProductPrice) -> Unit,
  onToggleStock: (MerchantProductPrice) -> Unit,
) {
  if (items.isEmpty()) {
    EmptyRoleCard(
      icon = Icons.Filled.Inventory2,
      title = "No linked products",
      body = "Your approved kitchen SKUs and supply prices will appear here.",
    )
    return
  }

  LazyColumn(
    contentPadding = PaddingValues(horizontal = horizontalPadding, vertical = 6.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    items(items, key = { it.productId }) { item ->
      Surface(
        shape = RoundedCornerShape(16.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, BfcBorder),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.weight(1f)) {
              Text(item.productName, style = MaterialTheme.typography.titleMedium, color = BfcCharcoal)
              val priceLine = buildString {
                item.approvedStandardPkr?.let { append("Std: ${formatPkr(it)}  ") }
                item.approvedHalfPkr?.let { append("Half: ${formatPkr(it)}  ") }
                item.approvedFullPkr?.let { append("Full: ${formatPkr(it)}") }
              }.ifBlank { "Awaiting approval" }
              Text(priceLine, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            }
            if (item.hasPendingPriceChange) {
              Box(
                modifier = Modifier
                  .clip(RoundedCornerShape(999.dp))
                  .background(BfcOrangeSoft)
                  .padding(horizontal = 8.dp, vertical = 4.dp),
              ) {
                Text("Review Pending", style = MaterialTheme.typography.labelSmall, color = BfcOrange, fontWeight = FontWeight.Bold)
              }
            }
          }
          Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedButton(
              onClick = { onToggleStock(item) },
              modifier = Modifier.weight(1f).height(48.dp),
            ) {
              Text(if (item.isOutOfStockToday) "Mark In Stock" else "Mark Out Today", color = if (item.isOutOfStockToday) BfcSuccess else BfcRed)
            }
            OutlinedButton(
              onClick = { onEditPrice(item) },
              modifier = Modifier.weight(1f).height(48.dp),
            ) {
              Text("Propose Price", color = BfcCharcoal)
            }
          }
        }
      }
    }
  }
}

@Composable
private fun MerchantPayoutsList(
  payouts: List<com.example.domain.model.MerchantPayoutSummary>,
  horizontalPadding: androidx.compose.ui.unit.Dp,
) {
  if (payouts.isEmpty()) {
    EmptyRoleCard(
      icon = Icons.Filled.AccountBalanceWallet,
      title = "No payout records yet",
      body = "Finalized kitchen earnings appear here after order delivery.",
    )
    return
  }

  val totalNet = payouts.sumOf { it.netMerchantPayoutPkr }
  LazyColumn(
    contentPadding = PaddingValues(horizontal = horizontalPadding, vertical = 6.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    item {
      Surface(
        shape = RoundedCornerShape(16.dp),
        color = BfcSuccessSoft,
        modifier = Modifier.fillMaxWidth(),
      ) {
        Column(modifier = Modifier.padding(16.dp)) {
          Text("Recent Payout Total", style = MaterialTheme.typography.labelMedium, color = BfcSuccess)
          Text(formatPkr(totalNet), style = MaterialTheme.typography.headlineMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        }
      }
    }
    items(payouts, key = { it.orderCode }) { p ->
      Surface(
        shape = RoundedCornerShape(16.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, BfcBorder),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
          Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text("#${p.orderCode}", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal)
            Text(formatPkr(p.netMerchantPayoutPkr), style = MaterialTheme.typography.titleMedium, color = BfcSuccess, fontWeight = FontWeight.Bold)
          }
          Text(
            "Supply: ${formatPkr(p.totalSupplyCostPkr)} • Promo Share: ${formatPkr(p.merchantPromoSharePkr)}",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
          Text("${p.commissionStatus} • ${p.createdAtLabel}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
        }
      }
    }
  }
}

@Composable
private fun SupplyPriceProposalDialog(
  item: MerchantProductPrice,
  onDismiss: () -> Unit,
  onSubmit: (std: Int?, half: Int?, full: Int?) -> Unit,
) {
  var stdText by remember { mutableStateOf(item.approvedStandardPkr?.toString().orEmpty()) }
  var halfText by remember { mutableStateOf(item.approvedHalfPkr?.toString().orEmpty()) }
  var fullText by remember { mutableStateOf(item.approvedFullPkr?.toString().orEmpty()) }

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Propose Supply Price") },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
          "${item.productName}\nYour live approved price remains active until Admin approves this update.",
          style = MaterialTheme.typography.bodySmall,
          color = BfcMutedText,
        )
        OutlinedTextField(
          value = stdText,
          onValueChange = { stdText = it.filter(Char::isDigit) },
          label = { Text("Standard Supply (PKR)") },
          keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
          singleLine = true,
          modifier = Modifier.fillMaxWidth(),
        )
        if (item.approvedHalfPkr != null || item.approvedFullPkr != null) {
          OutlinedTextField(
            value = halfText,
            onValueChange = { halfText = it.filter(Char::isDigit) },
            label = { Text("Half Supply (PKR)") },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
          )
          OutlinedTextField(
            value = fullText,
            onValueChange = { fullText = it.filter(Char::isDigit) },
            label = { Text("Full Supply (PKR)") },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
          )
        }
      }
    },
    confirmButton = {
      TextButton(onClick = {
        onSubmit(
          stdText.toIntOrNull()?.takeIf { it > 0 },
          halfText.toIntOrNull()?.takeIf { it > 0 },
          fullText.toIntOrNull()?.takeIf { it > 0 },
        )
      }) {
        Text("Submit for Review", color = BfcRed, fontWeight = FontWeight.Bold)
      }
    },
    dismissButton = {
      TextButton(onClick = onDismiss) { Text("Cancel") }
    },
  )
}

@Composable
internal fun EmptyRoleCard(
  icon: androidx.compose.ui.graphics.vector.ImageVector,
  title: String,
  body: String,
) {
  Box(
    modifier = Modifier
      .fillMaxWidth()
      .padding(24.dp),
    contentAlignment = Alignment.Center,
  ) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Icon(icon, contentDescription = null, tint = BfcMutedText, modifier = Modifier.size(44.dp))
      Text(title, style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
      Text(body, style = MaterialTheme.typography.bodyMedium, color = BfcMutedText)
    }
  }
}
