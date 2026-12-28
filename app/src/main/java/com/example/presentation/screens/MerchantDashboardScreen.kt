package com.example.presentation.screens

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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ExitToApp
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Inventory2
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material.icons.filled.ReceiptLong
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material.icons.filled.WarningAmber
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
import com.example.data.supabase.RpcMerchantSubmitProductPricingRequest
import com.example.domain.model.CustomerOrder
import com.example.domain.model.MerchantProductPrice
import com.example.domain.model.MerchantProductPricingItem
import com.example.domain.model.OrderStatus
import com.example.domain.model.PktAvailabilityHelper
import com.example.domain.model.PricingCalculator
import com.example.domain.model.PricingMode
import com.example.domain.model.formatPkr
import com.example.presentation.state.BfcUiState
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
  onUpsertDeal: (com.example.data.supabase.RpcMerchantUpsertDealRequest, (Boolean) -> Unit) -> Unit = { _, _ -> },
  onToggleDealPause: (String, Boolean) -> Unit = { _, _ -> },
  onRefreshDeals: () -> Unit = {},
  onRefreshInstructions: () -> Unit = {},
  onRespondToInstruction: (String, com.example.domain.model.InstructionStatus, String, (Boolean) -> Unit) -> Unit = { _, _, _, _ -> },
  onSelectTab: ((Int) -> Unit)? = null,
  onSubmitProductPricing: (RpcMerchantSubmitProductPricingRequest, (Boolean) -> Unit) -> Unit = { _, _ -> },
  onToggleVariantActive: (variantId: String, isActive: Boolean) -> Unit = { _, _ -> },
  onReorderVariants: (productId: String, variantIds: List<String>) -> Unit = { _, _ -> },
  onDeleteDraftVariant: (variantId: String, onDone: (Boolean) -> Unit) -> Unit = { _, _ -> },
  modifier: Modifier = Modifier,
) {
  val resp = currentResponsive()
  var localSelectedTab by remember { mutableIntStateOf(0) } // 0=Orders, 1=Supply, 2=Deals, 3=Payouts, 4=Feedback
  val selectedTab = if (onSelectTab != null) uiState.merchantSelectedTab else localSelectedTab
  var editingItem by remember { mutableStateOf<MerchantProductPrice?>(null) }
  var editingPricingItem by remember { mutableStateOf<MerchantProductPricingItem?>(null) }
  val profile = uiState.merchantProfile
  val avail = uiState.merchantAvailability
  val unackOrders = remember(uiState.merchantOrders) {
    uiState.merchantOrders.filter { it.status == OrderStatus.PLACED && !it.unpaidRiskFlag }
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
        Row(
          modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(4.dp),
          horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
          listOf(
            0 to "Orders",
            1 to "Supply",
            2 to "Deals",
            3 to "Payouts",
            4 to "Feedback",
          ).forEach { (idx, label) ->
            val selected = selectedTab == idx
            Surface(
              shape = RoundedCornerShape(10.dp),
              color = if (selected) BfcRed else Color.Transparent,
              modifier = Modifier
                .height(48.dp)
                .clip(RoundedCornerShape(10.dp))
                .clickable { if (onSelectTab != null) onSelectTab(idx) else localSelectedTab = idx }
                .testTag("merchant_tab_${label.lowercase()}"),
            ) {
              Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier.padding(horizontal = 14.dp),
              ) {
                Text(
                  text = label,
                  style = MaterialTheme.typography.labelLarge,
                  color = if (selected) BfcWhite else BfcCharcoal,
                  maxLines = 1,
                )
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
        1 -> if (uiState.merchantPricingCatalog.isNotEmpty()) {
          MerchantPricingCatalogList(
            items = uiState.merchantPricingCatalog,
            isBusy = uiState.isMerchantPricingBusy || uiState.isRoleBusy,
            horizontalPadding = resp.horizontalPadding,
            onConfigurePricing = { editingPricingItem = it },
            onToggleStock = { item ->
              onSubmitSupplyPrice(item.productId, null, null, null, !item.isOutOfStockToday)
            },
            onToggleVariantActive = onToggleVariantActive,
            onReorderVariants = onReorderVariants,
          )
        } else {
          MerchantSupplyList(
            items = uiState.merchantProducts,
            horizontalPadding = resp.horizontalPadding,
            onEditPrice = { editingItem = it },
            onToggleStock = { item ->
              onSubmitSupplyPrice(item.productId, null, null, null, !item.isOutOfStockToday)
            },
          )
        }
        2 -> MerchantDealsTab(
          deals = uiState.merchantDeals,
          catalogProducts = uiState.merchantProducts,
          isBusy = uiState.isMerchantDealsBusy || uiState.isRoleBusy,
          onUpsertDeal = onUpsertDeal,
          onTogglePause = onToggleDealPause,
          onRefresh = onRefreshDeals,
        )
        3 -> MerchantPayoutsList(
          payouts = uiState.merchantPayouts,
          horizontalPadding = resp.horizontalPadding,
        )
        else -> MerchantFeedbackTab(
          instructions = uiState.merchantInstructions,
          isLoading = uiState.isLoadingMerchantInstructions,
          errorMessage = uiState.merchantInstructionsError,
          horizontalPadding = resp.horizontalPadding,
          onRefresh = onRefreshInstructions,
          onRespond = onRespondToInstruction,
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

  editingPricingItem?.let { item ->
    MerchantPricingEditorDialog(
      item = item,
      isBusy = uiState.isMerchantPricingBusy || uiState.isRoleBusy,
      onDismiss = { editingPricingItem = null },
      onSubmit = { req ->
        onSubmitProductPricing(req) { ok ->
          if (ok) editingPricingItem = null
        }
      },
      onToggleVariantActive = onToggleVariantActive,
      onDeleteDraftVariant = onDeleteDraftVariant,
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
    modifier = Modifier.testTag("merchant_orders_list"),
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
          if (order.unpaidRiskFlag) {
            Surface(
              shape = RoundedCornerShape(12.dp),
              color = BfcRedSoft,
              border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.6f)),
              modifier = Modifier
                .fillMaxWidth()
                .testTag("merchant_order_unpaid_warning_${order.orderId}"),
            ) {
              Row(
                modifier = Modifier.padding(10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
              ) {
                Icon(Icons.Filled.WarningAmber, contentDescription = null, tint = BfcRed)
                Column(modifier = Modifier.weight(1f)) {
                  Text(
                    text = order.unpaidRiskLabel ?: "UNPAID — PAYMENT NOT VERIFIED",
                    style = MaterialTheme.typography.labelLarge,
                    color = BfcRed,
                    fontWeight = FontWeight.ExtraBold,
                  )
                  Text(
                    text = order.provisionalMerchantWarning
                      ?: "DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION",
                    style = MaterialTheme.typography.labelSmall,
                    color = BfcCharcoal,
                    fontWeight = FontWeight.Bold,
                  )
                }
              }
            }
          }
          Text(
            order.items.joinToString(", ") { "${it.quantity}× ${it.name} (${it.optionDisplayLabel})" },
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
            val prepBlocked = order.unpaidRiskFlag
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
                    enabled = !prepBlocked,
                    colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                    modifier = Modifier.weight(1f).height(48.dp).testTag("merchant_accept_order_${order.orderId}"),
                  ) { Text(if (prepBlocked) "Payment Pending" else "Accept", color = BfcWhite) }
                }
                OrderStatus.MERCHANT_ACCEPTED -> {
                  OutlinedButton(
                    onClick = { onOrderAction(uuid, "REJECT") },
                    modifier = Modifier.weight(1f).height(48.dp),
                  ) { Text("Reject", color = BfcRed) }
                  Button(
                    onClick = { onOrderAction(uuid, "START_PREPARING") },
                    enabled = !prepBlocked,
                    colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
                    modifier = Modifier.weight(1f).height(48.dp).testTag("merchant_start_prep_${order.orderId}"),
                  ) { Text("Start Prep", color = BfcWhite) }
                }
                OrderStatus.PREPARING -> {
                  Button(
                    onClick = { onOrderAction(uuid, "MARK_READY") },
                    enabled = !prepBlocked,
                    colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                    modifier = Modifier.fillMaxWidth().height(48.dp).testTag("merchant_mark_ready_${order.orderId}"),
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
private fun MerchantPricingCatalogList(
  items: List<MerchantProductPricingItem>,
  isBusy: Boolean,
  horizontalPadding: androidx.compose.ui.unit.Dp,
  onConfigurePricing: (MerchantProductPricingItem) -> Unit,
  onToggleStock: (MerchantProductPricingItem) -> Unit,
  onToggleVariantActive: (String, Boolean) -> Unit,
  onReorderVariants: (String, List<String>) -> Unit,
) {
  LazyColumn(
    contentPadding = PaddingValues(horizontal = horizontalPadding, vertical = 6.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    items(items, key = { it.productId }) { item ->
      Surface(
        shape = RoundedCornerShape(16.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, BfcBorder),
        modifier = Modifier.fillMaxWidth().testTag("merchant_pricing_card_${item.productId}"),
      ) {
        Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
          Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
          ) {
            Column(modifier = Modifier.weight(1f)) {
              Text(item.productName, style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(
                  modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .background(BfcInfoBlueSoft)
                    .padding(horizontal = 8.dp, vertical = 2.dp),
                ) {
                  Text(item.pricingMode.label, style = MaterialTheme.typography.labelSmall, color = BfcInfoBlue, fontWeight = FontWeight.Bold)
                }
                if (item.hasPendingPriceChange || item.approvalStatus == "PENDING") {
                  Box(
                    modifier = Modifier
                      .clip(RoundedCornerShape(8.dp))
                      .background(BfcOrangeSoft)
                      .padding(horizontal = 8.dp, vertical = 2.dp),
                  ) {
                    Text("Review Pending", style = MaterialTheme.typography.labelSmall, color = BfcOrange, fontWeight = FontWeight.Bold)
                  }
                }
              }
            }
          }

          when (item.pricingMode) {
            PricingMode.FIXED -> {
              Text(
                text = "Base Price: ${PricingCalculator.formatPkr(item.approvedBaseStdPkr)}" +
                  (item.pendingBaseStdPkr?.let { " • Pending: ${PricingCalculator.formatPkr(it)}" }.orEmpty()),
                style = MaterialTheme.typography.bodySmall,
                color = BfcCharcoal,
              )
            }
            PricingMode.HALF_FULL -> {
              val hText = "${item.halfLabel}: ${PricingCalculator.formatPkr(item.approvedBaseHalfPkr)}${if (!item.isHalfActive) " (Off)" else ""}"
              val fText = "${item.fullLabel}: ${PricingCalculator.formatPkr(item.approvedBaseFullPkr)}${if (!item.isFullActive) " (Off)" else ""}"
              Text("$hText • $fText", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            }
            PricingMode.VARIANT -> {
              val sorted = remember(item.variants) { item.variants.sortedBy { it.sortOrder } }
              if (sorted.isEmpty()) {
                Text("No variants configured yet.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              } else {
                val allSavedIds = sorted.mapNotNull { it.variantId }
                sorted.forEachIndexed { idx, v ->
                  val vId = v.variantId
                  Row(
                    modifier = Modifier
                      .fillMaxWidth()
                      .clip(RoundedCornerShape(10.dp))
                      .background(BfcBackground)
                      .padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                  ) {
                    Column(modifier = Modifier.weight(1f)) {
                      val title = (v.pendingDisplayName ?: v.displayName) +
                        v.sizeMeasurement.takeIf { it.isNotBlank() }?.let { " • $it" }.orEmpty()
                      Text(title, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = BfcCharcoal)
                      Text(
                        text = "Base: ${PricingCalculator.formatPkr(v.pendingBasePricePkr ?: v.merchantBasePricePkr)} • ${v.approvalStatus}",
                        style = MaterialTheme.typography.labelSmall,
                        color = if (v.approvalStatus == "APPROVED") BfcSuccess else BfcOrange,
                      )
                    }
                    if (vId != null && allSavedIds.size == sorted.size && sorted.size > 1) {
                      IconButton(
                        enabled = !isBusy && idx > 0,
                        onClick = {
                          val reordered = allSavedIds.toMutableList()
                          val swapped = reordered[idx - 1]
                          reordered[idx - 1] = reordered[idx]
                          reordered[idx] = swapped
                          onReorderVariants(item.productId, reordered)
                        },
                      ) {
                        Icon(Icons.Filled.ArrowUpward, contentDescription = "Move variant up", tint = BfcCharcoal)
                      }
                      IconButton(
                        enabled = !isBusy && idx < sorted.lastIndex,
                        onClick = {
                          val reordered = allSavedIds.toMutableList()
                          val swapped = reordered[idx + 1]
                          reordered[idx + 1] = reordered[idx]
                          reordered[idx] = swapped
                          onReorderVariants(item.productId, reordered)
                        },
                      ) {
                        Icon(Icons.Filled.ArrowDownward, contentDescription = "Move variant down", tint = BfcCharcoal)
                      }
                    }
                    if (vId != null) {
                      Switch(
                        checked = v.isActive,
                        enabled = !isBusy,
                        onCheckedChange = { checked -> onToggleVariantActive(vId, checked) },
                      )
                    }
                  }
                }
              }
            }
          }

          if (!item.rejectionReason.isNullOrBlank()) {
            Text("Rejected: ${item.rejectionReason}", style = MaterialTheme.typography.bodySmall, color = BfcRed)
          }

          Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedButton(
              onClick = { onToggleStock(item) },
              enabled = !isBusy,
              modifier = Modifier.weight(1f).height(48.dp),
            ) {
              Text(if (item.isOutOfStockToday) "Mark In Stock" else "Mark Out Today", color = if (item.isOutOfStockToday) BfcSuccess else BfcRed)
            }
            Button(
              onClick = { onConfigurePricing(item) },
              enabled = !isBusy,
              colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
              modifier = Modifier.weight(1f).height(48.dp).testTag("merchant_configure_pricing_${item.productId}"),
            ) {
              Text("Configure Pricing", color = BfcWhite, fontWeight = FontWeight.Bold)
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
