package com.example.presentation.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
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
import androidx.compose.material.icons.filled.AdminPanelSettings
import androidx.compose.material.icons.filled.DeliveryDining
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Payments
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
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
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.example.domain.model.CustomerOrder
import com.example.domain.model.OrderStatus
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
fun RiderDashboardScreen(
  uiState: BfcUiState,
  onRefresh: () -> Unit,
  onToggleOnline: (Boolean) -> Unit,
  onAcceptOffer: (String) -> Unit,
  onDeclineOffer: (String) -> Unit,
  onOrderAction: (orderUuid: String, action: String, codCollectedPkr: Int?) -> Unit,
  onLogout: () -> Unit,
  onRecordCodCollection: (orderUuid: String, amountCollectedPkr: Int, outcome: String, notes: String) -> Unit = { _, _, _, _ -> },
  onOpenCustomerChat: (orderUuid: String) -> Unit = {},
  modifier: Modifier = Modifier,
) {
  val resp = currentResponsive()
  val profile = uiState.riderProfile
  var codConfirmOrder by remember { mutableStateOf<CustomerOrder?>(null) }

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
          Icon(Icons.Filled.DeliveryDining, contentDescription = null, tint = BfcRed, modifier = Modifier.size(22.dp))
        }
        Column(modifier = Modifier.weight(1f)) {
          Text(
            text = profile?.fullName ?: uiState.customerAccount?.fullName ?: "BFC Rider",
            style = MaterialTheme.typography.titleMedium,
            color = BfcCharcoal,
            fontWeight = FontWeight.Bold,
          )
          Text(
            text = "${profile?.riderCode ?: "RIDER"} • ${profile?.vehicleType ?: "BIKE"}",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
        }
        IconButton(onClick = onRefresh, modifier = Modifier.testTag("rider_refresh_button")) {
          Icon(Icons.Filled.Refresh, contentDescription = "Refresh", tint = BfcCharcoal)
        }
        IconButton(onClick = onLogout, modifier = Modifier.testTag("rider_logout_button")) {
          Icon(Icons.AutoMirrored.Filled.ExitToApp, contentDescription = "Sign Out", tint = BfcRed)
        }
      }
    }

    if (uiState.isRoleBusy) {
      LinearProgressIndicator(modifier = Modifier.fillMaxWidth(), color = BfcRed, trackColor = BfcRedSoft)
    }

    LazyColumn(
      modifier = Modifier
        .weight(1f)
        .fillMaxWidth()
        .then(if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp) else Modifier),
      contentPadding = PaddingValues(resp.horizontalPadding),
      verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
      // Online / Availability Card
      item {
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
          ) {
            Column(modifier = Modifier.weight(1f)) {
              Text(
                text = if (profile?.isOnline == true) "Online & Ready" else "Offline",
                style = MaterialTheme.typography.titleMedium,
                color = if (profile?.isOnline == true) BfcSuccess else BfcMutedText,
                fontWeight = FontWeight.Bold,
              )
              Text(
                text = if (profile?.activeOrderId != null) {
                  "Active delivery in progress (complete before going offline)"
                } else {
                  "Toggle online to receive nearby delivery offers"
                },
                style = MaterialTheme.typography.bodySmall,
                color = BfcMutedText,
              )
            }
            Switch(
              checked = profile?.isOnline == true,
              onCheckedChange = onToggleOnline,
              colors = SwitchDefaults.colors(checkedThumbColor = BfcWhite, checkedTrackColor = BfcSuccess),
              modifier = Modifier.testTag("rider_online_switch"),
            )
          }
        }
      }

      // Incoming Delivery Offers
      if (uiState.riderOffers.isNotEmpty()) {
        item {
          Text("Incoming Delivery Offers", style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
        }
        items(uiState.riderOffers, key = { it.offerId }) { offer ->
          Surface(
            shape = RoundedCornerShape(16.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcOrange.copy(alpha = 0.5f)),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text("#${offer.orderCode}", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                val isPrepaidOffer = offer.codAmountPkr <= 0
                Box(
                  modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .background(if (isPrepaidOffer) BfcSuccessSoft else BfcOrangeSoft)
                    .padding(horizontal = 10.dp, vertical = 4.dp),
                ) {
                  Text(
                    text = if (isPrepaidOffer) "PREPAID • Collect Rs. 0" else "COD ${formatPkr(offer.codAmountPkr)}",
                    style = MaterialTheme.typography.labelSmall,
                    color = if (isPrepaidOffer) BfcSuccess else BfcOrange,
                    fontWeight = FontWeight.Bold,
                  )
                }
              }
              Text("Pickup: ${offer.pickupLabel}", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal)
              Text("Dropoff: ${offer.dropoffShortAddress}, ${offer.dropoffArea}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                OutlinedButton(
                  onClick = { onDeclineOffer(offer.offerId) },
                  modifier = Modifier.weight(1f).height(48.dp),
                ) { Text("Decline", color = BfcRed) }
                Button(
                  onClick = { onAcceptOffer(offer.offerId) },
                  colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                  modifier = Modifier.weight(1f).height(48.dp),
                ) { Text("Accept", color = BfcWhite) }
              }
            }
          }
        }
      }

      // Assigned Deliveries
      item {
        Text("My Deliveries", style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
      }
      if (uiState.riderOrders.isEmpty()) {
        item {
          EmptyRoleCard(
            icon = Icons.Filled.DeliveryDining,
            title = "No assigned deliveries",
            body = "Accepted offers will show pickup and dropoff steps here.",
          )
        }
      } else {
        items(uiState.riderOrders, key = { it.dbOrderUuid ?: it.orderId }) { order ->
          Surface(
            shape = RoundedCornerShape(16.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text("#${order.orderId}", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                Box(
                  modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .background(if (order.isActive) BfcRedSoft else BfcSuccessSoft)
                    .padding(horizontal = 10.dp, vertical = 4.dp),
                ) {
                  Text(
                    order.status.label,
                    style = MaterialTheme.typography.labelSmall,
                    color = if (order.isActive) BfcRed else BfcSuccess,
                    fontWeight = FontWeight.Bold,
                  )
                }
              }
              Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.LocationOn, contentDescription = null, tint = BfcRed, modifier = Modifier.size(16.dp))
                Text(order.deliveryAddress, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
              }
              Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Payments, contentDescription = null, tint = BfcSuccess, modifier = Modifier.size(16.dp))
                Text(
                  "${order.paymentMethod}: ${formatPkr(order.totalPkr)} • ${order.paymentStatus.replace("_", " ")} • ${order.contactPhone}",
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcMutedText,
                )
              }

              val uuid = order.dbOrderUuid
              if (uuid != null && order.isActive) {
                when (order.status) {
                  OrderStatus.RIDER_ASSIGNED -> Button(
                    onClick = { onOrderAction(uuid, "PICKED_UP", null) },
                    colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
                    modifier = Modifier.fillMaxWidth().height(48.dp),
                  ) { Text("Confirm Picked Up", color = BfcWhite) }
                  OrderStatus.PICKED_UP -> Button(
                    onClick = { onOrderAction(uuid, "ON_THE_WAY", null) },
                    colors = ButtonDefaults.buttonColors(containerColor = BfcOrange),
                    modifier = Modifier.fillMaxWidth().height(48.dp),
                  ) { Text("Start Delivery (On the Way)", color = BfcWhite) }
                  OrderStatus.ON_THE_WAY -> Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                  ) {
                    OutlinedButton(
                      onClick = { onOpenCustomerChat(uuid) },
                      modifier = Modifier.weight(1f).height(48.dp).testTag("rider_chat_customer_btn"),
                    ) { Text("Chat", color = BfcRed, fontWeight = FontWeight.Bold) }
                    Button(
                      onClick = { onOrderAction(uuid, "DELIVERED", null) },
                      colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                      modifier = Modifier.weight(1.6f).height(48.dp).testTag("rider_mark_delivered_btn"),
                    ) { Text("Mark Delivered", color = BfcWhite) }
                  }
                  else -> Unit
                }
              } else if (
                uuid != null &&
                order.status == OrderStatus.DELIVERED &&
                order.paymentMethod == "Cash on Delivery" &&
                order.paymentStatus in setOf("PENDING", "PARTIAL", "FAILED", "DISPUTED")
              ) {
                Button(
                  onClick = { codConfirmOrder = order },
                  colors = ButtonDefaults.buttonColors(containerColor = BfcOrange),
                  modifier = Modifier.fillMaxWidth().height(48.dp).testTag("rider_record_cod_btn"),
                ) { Text("Record COD Cash Collection", color = BfcWhite, fontWeight = FontWeight.Bold) }
              }
            }
          }
        }
      }
    }
  }

  codConfirmOrder?.let { order ->
    var codInput by remember(order.orderId) { mutableStateOf("") }
    var outcome by remember(order.orderId) { mutableStateOf("FULL") }
    var notes by remember(order.orderId) { mutableStateOf("") }
    AlertDialog(
      onDismissRequest = { codConfirmOrder = null },
      title = { Text("Record COD Cash Outcome") },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Text(
            "Order #${order.orderId}\nExpected: ${formatPkr(order.totalPkr)}. Enter actual cash received (never assumed automatically).",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
          Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
            listOf("FULL", "PARTIAL", "NONE", "DISPUTED").forEach { opt ->
              OutlinedButton(
                onClick = {
                  outcome = opt
                  if (opt == "NONE") codInput = "0"
                },
                border = BorderStroke(1.dp, if (outcome == opt) BfcRed else BfcBorder),
                modifier = Modifier.weight(1f).height(48.dp),
              ) {
                Text(opt.take(4), style = MaterialTheme.typography.labelSmall, color = if (outcome == opt) BfcRed else BfcCharcoal)
              }
            }
          }
          OutlinedTextField(
            value = codInput,
            onValueChange = { codInput = it.filter(Char::isDigit) },
            label = { Text("Actual Cash Collected (PKR)") },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
          )
          OutlinedTextField(
            value = notes,
            onValueChange = { notes = it },
            label = { Text("Notes (optional)") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth(),
          )
        }
      },
      confirmButton = {
        val parsed = codInput.toIntOrNull()
        TextButton(
          enabled = parsed != null && parsed >= 0,
          onClick = {
            val amount = parsed ?: return@TextButton
            val uuid = order.dbOrderUuid
            codConfirmOrder = null
            if (uuid != null) {
              onRecordCodCollection(uuid, amount, outcome, notes.trim())
            }
          },
        ) {
          Text("Save Cash Record", color = BfcSuccess, fontWeight = FontWeight.Bold)
        }
      },
      dismissButton = {
        TextButton(onClick = { codConfirmOrder = null }) { Text("Cancel") }
      },
    )
  }
}

@Composable
fun SuperAdminNoticeScreen(
  email: String,
  onLogout: () -> Unit,
  modifier: Modifier = Modifier,
) {
  Box(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground)
      .padding(24.dp),
    contentAlignment = Alignment.Center,
  ) {
    Surface(
      shape = RoundedCornerShape(22.dp),
      color = BfcWhite,
      border = BorderStroke(1.dp, BfcBorder),
      modifier = Modifier.widthIn(max = 460.dp),
    ) {
      Column(
        modifier = Modifier.padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp),
      ) {
        Box(
          modifier = Modifier
            .size(64.dp)
            .clip(CircleShape)
            .background(BfcRedSoft),
          contentAlignment = Alignment.Center,
        ) {
          Icon(Icons.Filled.AdminPanelSettings, contentDescription = null, tint = BfcRed, modifier = Modifier.size(34.dp))
        }
        Text("Super Admin Account", style = MaterialTheme.typography.headlineSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        Text(
          text = "Signed in as $email.\nFor security, Super Admin operations (merchant approvals, supply prices, payouts, and reports) are hosted on the separate protected web dashboard, not inside the mobile APK.",
          style = MaterialTheme.typography.bodyMedium,
          color = BfcMutedText,
          textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(4.dp))
        Button(
          onClick = onLogout,
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          shape = RoundedCornerShape(12.dp),
          modifier = Modifier.fillMaxWidth().height(48.dp).testTag("admin_notice_logout_button"),
        ) {
          Icon(Icons.AutoMirrored.Filled.ExitToApp, contentDescription = null, tint = BfcWhite, modifier = Modifier.size(18.dp))
          Spacer(Modifier.width(8.dp))
          Text("Sign Out", color = BfcWhite, fontWeight = FontWeight.Bold)
        }
      }
    }
  }
}
