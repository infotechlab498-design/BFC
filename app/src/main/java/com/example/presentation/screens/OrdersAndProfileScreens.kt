package com.example.presentation.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ExitToApp
import androidx.compose.material.icons.filled.Architecture
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.DeliveryDining
import androidx.compose.material.icons.filled.HelpOutline
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Phone
import androidx.compose.material.icons.filled.ReceiptLong
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.WarningAmber
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.domain.model.CustomerOrder
import com.example.domain.model.OrderStatus
import com.example.domain.model.PublicPaymentAccount
import com.example.domain.model.PublicSupportContact
import com.example.domain.model.formatPkr
import com.example.presentation.components.BfcPrimaryButton
import com.example.presentation.components.BfcTopAppBar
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
fun OrderConfirmationScreen(
  order: CustomerOrder,
  onViewOrderTracking: () -> Unit,
  onBackToHome: () -> Unit,
  onShareLocation: () -> Unit,
  enabledPaymentAccounts: List<PublicPaymentAccount> = emptyList(),
  selectedPaymentProvider: String? = null,
  paymentTxnRefDraft: String = "",
  paymentEvidencePathDraft: String = "",
  isSubmittingPaymentProof: Boolean = false,
  isUploadingPaymentEvidence: Boolean = false,
  paymentEvidenceLocalLabel: String? = null,
  paymentEvidenceUploadError: String? = null,
  paymentProofSubmitted: Boolean = false,
  onSelectPaymentProvider: (String) -> Unit = {},
  onUpdateTxnRef: (String) -> Unit = {},
  onUpdateEvidencePath: (String) -> Unit = {},
  onUploadEvidence: (orderUuid: String, bytes: ByteArray, mimeType: String, displayName: String) -> Unit = { _, _, _, _ -> },
  onClearEvidence: () -> Unit = {},
  onSubmitPaymentProof: (orderUuid: String) -> Unit = {},
  supportContact: PublicSupportContact? = null,
  onActionFeedback: (String) -> Unit = {},
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBackToHome)
  val resp = currentResponsive()
  val _unusedEvidencePathCb = onUpdateEvidencePath

  LazyColumn(
    modifier = modifier
      .fillMaxSize()
      .background(BfcWhite)
      .navigationBarsPadding(),
    contentPadding = PaddingValues(horizontal = resp.horizontalPadding, vertical = 16.dp),
    horizontalAlignment = Alignment.CenterHorizontally,
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    item {
      Column(
        modifier = Modifier
          .fillMaxWidth()
          .then(if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 600.dp) else Modifier),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(10.dp),
      ) {
        val isAwaitingPayment = order.status == OrderStatus.AWAITING_PAYMENT
        val isAwaitingApproval = order.status == OrderStatus.AWAITING_ADMIN_APPROVAL
        val badgeBg = when {
          isAwaitingPayment -> BfcOrangeSoft
          isAwaitingApproval -> BfcInfoBlueSoft
          else -> BfcSuccessSoft
        }
        val badgeTint = when {
          isAwaitingPayment -> BfcOrange
          isAwaitingApproval -> BfcInfoBlue
          else -> BfcSuccess
        }
        Box(
          modifier = Modifier
            .size(72.dp)
            .clip(CircleShape)
            .background(badgeBg),
          contentAlignment = Alignment.Center,
        ) {
          Icon(
            imageVector = if (isAwaitingPayment || isAwaitingApproval) Icons.Filled.ReceiptLong else Icons.Filled.CheckCircle,
            contentDescription = order.status.label,
            tint = badgeTint,
            modifier = Modifier.size(50.dp),
          )
        }
        Text(
          text = when {
            isAwaitingPayment -> "Payment Verification Pending"
            isAwaitingApproval -> "Awaiting Admin Approval"
            else -> "Order Placed!"
          },
          style = MaterialTheme.typography.headlineLarge,
          color = BfcCharcoal,
          textAlign = TextAlign.Center,
        )
        Text(
          text = when {
            isAwaitingPayment -> "Your order #${order.orderId} is created in Awaiting Payment. It will proceed to BFC Admin approval and partner kitchen dispatch once payment is verified."
            isAwaitingApproval -> "Your order #${order.orderId} is queued for BFC Admin review before dispatch to a partner kitchen."
            else -> "Your order #${order.orderId} has been placed successfully."
          },
          style = MaterialTheme.typography.bodyLarge,
          color = BfcMutedText,
          textAlign = TextAlign.Center,
        )

        // Partner Kitchen Assignment (No supply prices!)
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcInfoBlueSoft,
          border = BorderStroke(1.dp, BfcInfoBlue.copy(alpha = 0.25f)),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            modifier = Modifier.padding(14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
          ) {
            Icon(Icons.Filled.Storefront, contentDescription = null, tint = BfcInfoBlue)
            Column(modifier = Modifier.weight(1f)) {
              Text(
                text = when {
                  isAwaitingPayment -> "Pending Payment Verification"
                  isAwaitingApproval -> "Pending Admin Dispatch"
                  else -> "Merchant Assignment Confirmed"
                },
                style = MaterialTheme.typography.titleMedium,
                color = BfcInfoBlue,
              )
              Text(
                text = if (isAwaitingPayment || isAwaitingApproval) {
                  "Kitchen dispatch happens after approval • Est. ${order.estimatedDelivery}"
                } else {
                  "${order.assignedKitchenLabel} • ETA ${order.estimatedDelivery}"
                },
                style = MaterialTheme.typography.bodySmall,
                color = BfcCharcoal,
              )
            }
          }
        }

        // Order summary
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcBackground,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
          ) {
            Text("Order Summary", style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
            order.items.forEach { item ->
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                val itemLabel = when {
                  item.isOfferBundle -> "${item.quantity}× ${item.name} (Bundle)"
                  item.isMerchantDeal -> "${item.quantity}× ${item.name} (Deal)"
                  else -> "${item.quantity}× ${item.name} (${item.optionDisplayLabel})"
                }
                Text(itemLabel, style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, modifier = Modifier.weight(1f))
                Text(formatPkr(item.lineTotalPkr), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
              }
            }
            HorizontalDivider(color = BfcBorder, modifier = Modifier.padding(vertical = 4.dp))
            PriceSummaryRow("Payment", order.paymentMethod)
            PriceSummaryRow("Total", formatPkr(order.totalPkr), BfcRed)
          }
        }

        if (isAwaitingPayment && !order.dbOrderUuid.isNullOrBlank()) {
          PrepaidPaymentProofSection(
            order = order,
            enabledPaymentAccounts = enabledPaymentAccounts,
            selectedPaymentProvider = selectedPaymentProvider,
            supportContact = supportContact,
            paymentTxnRefDraft = paymentTxnRefDraft,
            paymentEvidencePathDraft = paymentEvidencePathDraft,
            isSubmittingPaymentProof = isSubmittingPaymentProof,
            isUploadingPaymentEvidence = isUploadingPaymentEvidence,
            paymentEvidenceLocalLabel = paymentEvidenceLocalLabel,
            paymentEvidenceUploadError = paymentEvidenceUploadError,
            paymentProofSubmitted = paymentProofSubmitted,
            onSelectPaymentProvider = onSelectPaymentProvider,
            onUpdateTxnRef = onUpdateTxnRef,
            onUploadEvidence = onUploadEvidence,
            onClearEvidence = onClearEvidence,
            onSubmitPaymentProof = onSubmitPaymentProof,
            onActionFeedback = onActionFeedback,
          )
        }

        BfcPrimaryButton(
          text = "View Order Details & Track",
          onClick = onViewOrderTracking,
          showArrow = true,
          modifier = Modifier.fillMaxWidth(),
          testTag = "track_order_button",
        )

        OutlinedButton(
          onClick = onBackToHome,
          shape = RoundedCornerShape(14.dp),
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth().height(50.dp),
        ) {
          Text("Back to Home", color = BfcCharcoal, fontWeight = FontWeight.SemiBold)
        }

        // Delivery address card (honest confirmation on live orders; demo share only for offline demo)
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcRedSoft.copy(alpha = 0.7f),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            modifier = Modifier.padding(14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
          ) {
            Icon(Icons.Filled.LocationOn, contentDescription = null, tint = BfcRed, modifier = Modifier.size(28.dp))
            Column(modifier = Modifier.weight(1f)) {
              Text(
                text = if (order.dbOrderUuid != null) "Delivery Address Confirmed" else "Share Your Location",
                style = MaterialTheme.typography.titleMedium,
                color = BfcCharcoal,
              )
              Text(
                text = if (order.dbOrderUuid != null) {
                  order.deliveryAddress
                } else {
                  "Help your rider reach faster with an exact pin."
                },
                style = MaterialTheme.typography.bodySmall,
                color = BfcMutedText,
              )
            }
            if (order.dbOrderUuid == null) {
              Surface(
                shape = RoundedCornerShape(999.dp),
                color = BfcRed,
                modifier = Modifier
                  .clip(RoundedCornerShape(999.dp))
                  .clickable(onClick = onShareLocation)
                  .padding(horizontal = 12.dp, vertical = 8.dp),
              ) {
                Text("Share", style = MaterialTheme.typography.labelMedium, color = BfcWhite)
              }
            }
          }
        }
      }
    }
  }
}

@Composable
fun OrdersScreen(
  uiState: BfcUiState,
  onBack: () -> Unit,
  onOpenTracking: (String) -> Unit,
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()
  var showActiveTab by remember { mutableStateOf(true) }
  val filtered = uiState.orders.filter { if (showActiveTab) it.isActive else !it.isActive }

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(title = "My Orders", onBack = onBack)

    Column(
      modifier = Modifier
        .fillMaxSize()
        .then(if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp) else Modifier),
    ) {
      // Active / Previous toggle
      Surface(
        shape = RoundedCornerShape(14.dp),
        color = BfcBorder.copy(alpha = 0.6f),
        modifier = Modifier
          .fillMaxWidth()
          .padding(horizontal = resp.horizontalPadding, vertical = 12.dp),
      ) {
        Row(modifier = Modifier.padding(4.dp)) {
          listOf(true to "Active Orders", false to "Previous Orders").forEach { (activeTab, label) ->
            val selected = showActiveTab == activeTab
            Surface(
              shape = RoundedCornerShape(10.dp),
              color = if (selected) BfcRed else Color.Transparent,
              modifier = Modifier
                .weight(1f)
                .height(48.dp)
                .clip(RoundedCornerShape(10.dp))
                .clickable { showActiveTab = activeTab },
            ) {
              Box(contentAlignment = Alignment.Center) {
                Text(label, style = MaterialTheme.typography.labelLarge, color = if (selected) BfcWhite else BfcCharcoal)
              }
            }
          }
        }
      }

      if (filtered.isEmpty()) {
        Box(modifier = Modifier.fillMaxSize().padding(32.dp), contentAlignment = Alignment.Center) {
          Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Filled.ReceiptLong, contentDescription = null, tint = BfcMutedText, modifier = Modifier.size(48.dp))
            Text(
              text = if (showActiveTab) "No active orders" else "No previous orders yet",
              style = MaterialTheme.typography.titleLarge,
              color = BfcCharcoal,
            )
            Text(
              text = "Your BFC orders and live status tracking appear here.",
              style = MaterialTheme.typography.bodyMedium,
              color = BfcMutedText,
            )
          }
        }
      } else {
        LazyColumn(
          contentPadding = PaddingValues(horizontal = resp.horizontalPadding, vertical = 6.dp),
          verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
          items(filtered, key = { it.orderId }) { order ->
            Surface(
              shape = RoundedCornerShape(16.dp),
              color = BfcWhite,
              border = BorderStroke(1.dp, BfcBorder),
              modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(16.dp))
                .clickable { onOpenTracking(order.orderId) }
                .testTag("order_card_${order.orderId}"),
            ) {
              Column(
                modifier = Modifier.padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
              ) {
                Row(
                  modifier = Modifier.fillMaxWidth(),
                  horizontalArrangement = Arrangement.SpaceBetween,
                  verticalAlignment = Alignment.CenterVertically,
                ) {
                  Text("#${order.orderId}", style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
                  Box(
                    modifier = Modifier
                      .clip(RoundedCornerShape(999.dp))
                      .background(if (order.isActive) BfcOrangeSoft else BfcSuccessSoft)
                      .padding(horizontal = 10.dp, vertical = 4.dp),
                  ) {
                    Text(
                      order.status.label,
                      style = MaterialTheme.typography.labelSmall,
                      color = if (order.isActive) BfcOrange else BfcSuccess,
                      fontWeight = FontWeight.Bold,
                    )
                  }
                }
                Text(order.createdAtLabel, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
                Text(
                  order.items.joinToString(", ") { "${it.quantity}× ${it.name}" },
                  style = MaterialTheme.typography.bodyMedium,
                  color = BfcCharcoal,
                )
                HorizontalDivider(color = BfcBorder)
                Row(
                  modifier = Modifier.fillMaxWidth(),
                  horizontalArrangement = Arrangement.SpaceBetween,
                  verticalAlignment = Alignment.CenterVertically,
                ) {
                  Text(formatPkr(order.totalPkr), style = MaterialTheme.typography.titleMedium, color = BfcRed, fontWeight = FontWeight.Bold)
                  Text("View Details >", style = MaterialTheme.typography.labelMedium, color = BfcRed, fontWeight = FontWeight.Bold)
                }
              }
            }
          }
        }
      }
    }
  }
}

@Composable
fun OrderTrackingScreen(
  order: CustomerOrder,
  onBack: () -> Unit,
  onAdvanceDemoStatus: () -> Unit,
  onCallRider: () -> Unit,
  onOpenRiderChat: () -> Unit = {},
  onRefreshLiveOrder: () -> Unit = {},
  supportContact: PublicSupportContact? = null,
  enabledPaymentAccounts: List<PublicPaymentAccount> = emptyList(),
  selectedPaymentProvider: String? = null,
  paymentTxnRefDraft: String = "",
  paymentEvidencePathDraft: String = "",
  isSubmittingPaymentProof: Boolean = false,
  isUploadingPaymentEvidence: Boolean = false,
  paymentEvidenceLocalLabel: String? = null,
  paymentEvidenceUploadError: String? = null,
  paymentProofSubmitted: Boolean = false,
  onSelectPaymentProvider: (String) -> Unit = {},
  onUpdateTxnRef: (String) -> Unit = {},
  onUploadEvidence: (orderUuid: String, bytes: ByteArray, mimeType: String, displayName: String) -> Unit = { _, _, _, _ -> },
  onClearEvidence: () -> Unit = {},
  onSubmitPaymentProof: (orderUuid: String) -> Unit = {},
  onActionFeedback: (String) -> Unit = {},
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()
  val isLiveOrder = order.dbOrderUuid != null

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(title = "Track Order #${order.orderId}", onBack = onBack)

    LazyColumn(
      modifier = Modifier
        .fillMaxSize()
        .then(if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp) else Modifier),
      contentPadding = PaddingValues(resp.horizontalPadding),
      verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
      // Stylized Route Map Card (demo illustration)
      item {
        Surface(
          shape = RoundedCornerShape(18.dp),
          color = Color(0xFFEFF3F6),
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier
            .fillMaxWidth()
            .height(156.dp),
        ) {
          Box(modifier = Modifier.fillMaxSize()) {
            Canvas(modifier = Modifier.fillMaxSize()) {
              // Subtle city grid roads
              val road = Color.White
              drawLine(road, Offset(0f, size.height * 0.35f), Offset(size.width, size.height * 0.42f), strokeWidth = 14f)
              drawLine(road, Offset(0f, size.height * 0.72f), Offset(size.width, size.height * 0.65f), strokeWidth = 12f)
              drawLine(road, Offset(size.width * 0.25f, 0f), Offset(size.width * 0.32f, size.height), strokeWidth = 12f)
              drawLine(road, Offset(size.width * 0.72f, 0f), Offset(size.width * 0.66f, size.height), strokeWidth = 14f)

              // Route path from kitchen to home
              val path = Path().apply {
                moveTo(size.width * 0.16f, size.height * 0.72f)
                lineTo(size.width * 0.38f, size.height * 0.44f)
                lineTo(size.width * 0.60f, size.height * 0.48f)
                lineTo(size.width * 0.84f, size.height * 0.28f)
              }
              drawPath(
                path,
                color = BfcRed,
                style = Stroke(
                  width = 8f,
                  cap = StrokeCap.Round,
                  pathEffect = PathEffect.dashPathEffect(floatArrayOf(18f, 10f)),
                ),
              )
              // Origin & destination pins
              drawCircle(BfcCharcoal, radius = 14f, center = Offset(size.width * 0.16f, size.height * 0.72f))
              drawCircle(BfcWhite, radius = 6f, center = Offset(size.width * 0.16f, size.height * 0.72f))
              drawCircle(BfcRed, radius = 18f, center = Offset(size.width * 0.84f, size.height * 0.28f))
              drawCircle(BfcWhite, radius = 7f, center = Offset(size.width * 0.84f, size.height * 0.28f))
            }
            Box(
              modifier = Modifier
                .align(Alignment.TopStart)
                .padding(12.dp)
                .clip(RoundedCornerShape(999.dp))
                .background(BfcWhite.copy(alpha = 0.94f))
                .padding(horizontal = 10.dp, vertical = 4.dp),
            ) {
              val bannerLabel = if (isLiveOrder) {
                "LIVE ORDER TRACKING • ETA ${order.estimatedDelivery}"
              } else {
                "DEMO ROUTE PREVIEW • ETA ${order.estimatedDelivery}"
              }
              Text(bannerLabel, style = MaterialTheme.typography.labelSmall, color = BfcCharcoal)
            }
          }
        }
      }

      // Status banner + 4-step progress tracker
      item {
        Surface(
          shape = RoundedCornerShape(18.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
          ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
              Box(
                modifier = Modifier
                  .size(44.dp)
                  .clip(CircleShape)
                  .background(BfcSuccessSoft),
                contentAlignment = Alignment.Center,
              ) {
                Icon(Icons.Filled.DeliveryDining, contentDescription = null, tint = BfcSuccess)
              }
              Column(modifier = Modifier.weight(1f)) {
                Text(order.status.label, style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
                Text(order.status.subtitle, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
                Text(
                  text = "Payment: ${order.paymentMethod} • ${order.paymentStatus.replace("_", " ")}",
                  style = MaterialTheme.typography.labelSmall,
                  color = BfcRed,
                  fontWeight = FontWeight.Bold,
                )
              }
            }

            // 4-step timeline
            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
              OrderStatus.customerSteps.forEachIndexed { idx, step ->
                val done = idx <= order.status.stepIndex
                Column(
                  horizontalAlignment = Alignment.CenterHorizontally,
                  modifier = Modifier.weight(1f),
                  verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                  Box(
                    modifier = Modifier
                      .size(26.dp)
                      .clip(CircleShape)
                      .background(if (done) BfcRed else BfcBorder),
                    contentAlignment = Alignment.Center,
                  ) {
                    if (done) {
                      Icon(Icons.Filled.Check, contentDescription = null, tint = BfcWhite, modifier = Modifier.size(16.dp))
                    }
                  }
                  Text(
                    text = step.label,
                    style = MaterialTheme.typography.labelSmall,
                    color = if (done) BfcCharcoal else BfcMutedText,
                    textAlign = TextAlign.Center,
                    maxLines = 1,
                  )
                }
              }
            }

            if (order.isActive) {
              if (isLiveOrder) {
                OutlinedButton(
                  onClick = onRefreshLiveOrder,
                  shape = RoundedCornerShape(12.dp),
                  border = BorderStroke(1.dp, BfcInfoBlue.copy(alpha = 0.4f)),
                  modifier = Modifier.fillMaxWidth().height(48.dp).testTag("refresh_live_order_button"),
                ) {
                  Text("Refresh Live Status", color = BfcInfoBlue, fontWeight = FontWeight.SemiBold)
                }
              } else {
                OutlinedButton(
                  onClick = onAdvanceDemoStatus,
                  shape = RoundedCornerShape(12.dp),
                  border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.4f)),
                  modifier = Modifier.fillMaxWidth().height(48.dp),
                ) {
                  Text("Simulate Next Delivery Stage (Demo)", color = BfcRed, fontWeight = FontWeight.SemiBold)
                }
              }
            }
          }
        }
      }

      // Prepaid Payment Verification Center (or temporary unpaid warning) on active awaiting orders
      if (order.isWaitingForPaymentVerification && !order.dbOrderUuid.isNullOrBlank()) {
        item {
          Surface(
            shape = RoundedCornerShape(16.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Box(modifier = Modifier.padding(14.dp)) {
              PrepaidPaymentProofSection(
                order = order,
                enabledPaymentAccounts = enabledPaymentAccounts,
                selectedPaymentProvider = selectedPaymentProvider,
                supportContact = supportContact,
                paymentTxnRefDraft = paymentTxnRefDraft,
                paymentEvidencePathDraft = paymentEvidencePathDraft,
                isSubmittingPaymentProof = isSubmittingPaymentProof,
                isUploadingPaymentEvidence = isUploadingPaymentEvidence,
                paymentEvidenceLocalLabel = paymentEvidenceLocalLabel,
                paymentEvidenceUploadError = paymentEvidenceUploadError,
                paymentProofSubmitted = paymentProofSubmitted,
                onSelectPaymentProvider = onSelectPaymentProvider,
                onUpdateTxnRef = onUpdateTxnRef,
                onUploadEvidence = onUploadEvidence,
                onClearEvidence = onClearEvidence,
                onSubmitPaymentProof = onSubmitPaymentProof,
                onActionFeedback = onActionFeedback,
              )
            }
          }
        }
      } else if (order.unpaidRiskFlag) {
        item {
          Surface(
            shape = RoundedCornerShape(14.dp),
            color = BfcRedSoft,
            border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.45f)),
            modifier = Modifier.fillMaxWidth().testTag("customer_unpaid_risk_banner"),
          ) {
            Row(
              modifier = Modifier.padding(12.dp),
              horizontalArrangement = Arrangement.spacedBy(10.dp),
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Icon(Icons.Filled.WarningAmber, contentDescription = null, tint = BfcRed)
              Text(
                text = order.unpaidRiskLabel ?: "UNPAID — PAYMENT NOT VERIFIED",
                style = MaterialTheme.typography.labelLarge,
                color = BfcRed,
                fontWeight = FontWeight.Bold,
              )
            }
          }
        }
      }

      // Rider Info Card
      item {
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            modifier = Modifier.padding(14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
          ) {
            Box(
              modifier = Modifier
                .size(48.dp)
                .clip(CircleShape)
                .background(BfcRedSoft),
              contentAlignment = Alignment.Center,
            ) {
              Icon(Icons.Filled.Person, contentDescription = null, tint = BfcRed)
            }
            Column(modifier = Modifier.weight(1f)) {
              Text(order.riderName, style = MaterialTheme.typography.titleMedium, color = BfcCharcoal)
              Text("Rider #${order.riderCode} • ${order.assignedKitchenLabel}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
            }
            if (order.canChatWithRider) {
              TextButton(
                onClick = onOpenRiderChat,
                modifier = Modifier.testTag("order_tracking_chat_rider_btn"),
              ) {
                Text("Chat", color = BfcRed, fontWeight = FontWeight.Bold)
              }
            }
            if (!isLiveOrder) {
              IconButton(onClick = onCallRider) {
                Icon(Icons.Filled.Phone, contentDescription = "Call Rider", tint = BfcSuccess)
              }
            }
          }
        }
      }

      // Receipt Summary
      item {
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Order Receipt", style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
            order.items.forEach { item ->
              Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                val itemLabel = when {
                  item.isOfferBundle -> "${item.quantity}× ${item.name} (Bundle)"
                  item.isMerchantDeal -> "${item.quantity}× ${item.name} (Deal)"
                  else -> "${item.quantity}× ${item.name} (${item.optionDisplayLabel})"
                }
                Text(itemLabel, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                Text(formatPkr(item.lineTotalPkr), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
              }
            }
            HorizontalDivider(color = BfcBorder, modifier = Modifier.padding(vertical = 4.dp))
            PriceSummaryRow("Subtotal", formatPkr(order.subtotalPkr))
            PriceSummaryRow("Delivery Fee", if (order.deliveryFeePkr == 0) "FREE" else formatPkr(order.deliveryFeePkr))
            if (order.discountPkr > 0) {
              PriceSummaryRow("Discount", "- ${formatPkr(order.discountPkr)}", BfcSuccess)
            }
            PriceSummaryRow("Total (${order.paymentMethod})", formatPkr(order.totalPkr), BfcRed)
          }
        }
      }
    }
  }
}

@Composable
fun ProfileScreen(
  uiState: BfcUiState,
  onBack: () -> Unit,
  onLoginClick: () -> Unit,
  onOrdersClick: () -> Unit,
  onCustomerReviewsClick: () -> Unit = {},
  onOpenLocationSheet: () -> Unit,
  onOpenSupportMessage: () -> Unit,
  onOpenBlueprintDialog: () -> Unit,
  onUpdateProfile: (fullName: String, phone: String) -> Unit = { _, _ -> },
  onAddAddress: (label: String, fullAddress: String) -> Unit = { _, _ -> },
  onDeleteAddress: (String) -> Unit = {},
  onSetDefaultAddress: (String) -> Unit = {},
  onSubmitOnboarding: (kitchenName: String, city: String, areaName: String, address: String, contactPhone: String, notes: String) -> Unit = { _, _, _, _, _, _ -> },
  onLogoutClick: () -> Unit,
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()
  var showEditProfile by remember { mutableStateOf(false) }
  var showAddressesDialog by remember { mutableStateOf(false) }
  var showPartnerDialog by remember { mutableStateOf(false) }

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(title = "Profile", onBack = onBack)

    LazyColumn(
      modifier = Modifier
        .fillMaxSize()
        .then(if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp) else Modifier),
      contentPadding = PaddingValues(resp.horizontalPadding),
      verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
      item {
        Surface(
          shape = RoundedCornerShape(18.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            modifier = Modifier.padding(16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
          ) {
            Box(
              modifier = Modifier
                .size(48.dp)
                .clip(CircleShape)
                .background(BfcRedSoft),
              contentAlignment = Alignment.Center,
            ) {
              Icon(Icons.Filled.Person, contentDescription = null, tint = BfcRed, modifier = Modifier.size(26.dp))
            }
            if (uiState.customerAccount != null) {
              Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(uiState.customerAccount.fullName, style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
                Text(uiState.customerAccount.email, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
                Text(
                  "${uiState.customerAccount.phone.ifBlank { "No phone" }} • ${uiState.customerAccount.role.name}",
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcMutedText,
                )
              }
              IconButton(
                onClick = { showEditProfile = true },
                modifier = Modifier.testTag("profile_edit_button"),
              ) {
                Icon(Icons.Filled.Edit, contentDescription = "Edit Profile", tint = BfcRed)
              }
            } else {
              Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("Guest Customer", style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
                Text("Sign in when ready to place an order.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              }
              Surface(
                shape = RoundedCornerShape(10.dp),
                color = BfcRed,
                modifier = Modifier
                  .clip(RoundedCornerShape(10.dp))
                  .clickable(onClick = onLoginClick)
                  .padding(horizontal = 14.dp, vertical = 10.dp)
                  .testTag("profile_signin_button"),
              ) {
                Text("Sign In", style = MaterialTheme.typography.labelLarge, color = BfcWhite)
              }
            }
          }
        }
      }

      if (uiState.isLoggedIn) {
        item {
          val loyalty = uiState.loyaltySummary
          Surface(
            shape = RoundedCornerShape(18.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier.fillMaxWidth().testTag("profile_loyalty_card"),
          ) {
            Column(
              modifier = Modifier.padding(16.dp),
              verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
              Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
              ) {
                Text(
                  text = if (loyalty?.isPremiumCustomer == true) "BFC Premium Customer" else "BFC Coins & COD Status",
                  style = MaterialTheme.typography.titleMedium,
                  color = BfcCharcoal,
                  fontWeight = FontWeight.Bold,
                )
                Text(
                  text = "${loyalty?.totalCoins ?: 0} coins",
                  style = MaterialTheme.typography.titleMedium,
                  color = BfcRed,
                  fontWeight = FontWeight.Bold,
                )
              }
              val codLabel = when {
                loyalty == null -> "Prepaid Only (syncs when connected to Supabase)"
                loyalty.codBlocked -> "COD Blocked — Prepaid Required"
                loyalty.isCodVerified -> "Verified Customer • COD Enabled (${loyalty.currentMonthQualifyingOrders}/${loyalty.monthlyThreshold} this month)"
                else -> "Prepaid Only • ${loyalty.currentMonthQualifyingOrders}/${loyalty.monthlyThreshold} verified orders this month (PKT)"
              }
              Text(codLabel, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              if (loyalty != null) {
                val activeReward = loyalty.rewards.firstOrNull { it.status == "AVAILABLE" }
                if (activeReward != null) {
                  Text(
                    "Reward Ready: ${activeReward.rewardCode} (${activeReward.discountPercent}% off large pizza or deal < Rs. ${activeReward.maxDealPricePkr})",
                    style = MaterialTheme.typography.labelSmall,
                    color = BfcSuccess,
                    fontWeight = FontWeight.Bold,
                  )
                } else {
                  Text(
                    "${loyalty.coinsToNextReward} more coins to unlock the ${loyalty.rewardMilestoneCoins}-coin 70% reward.",
                    style = MaterialTheme.typography.labelSmall,
                    color = BfcMutedText,
                  )
                }
              }
            }
          }
        }
      }

      item {
        Surface(
          shape = RoundedCornerShape(18.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column {
            ProfileMenuRow(
              icon = Icons.Filled.LocationOn,
              title = "Saved Addresses",
              subtitle = "${uiState.savedAddresses.size} saved • ${uiState.selectedAddress?.area ?: uiState.selectedLocation}",
              onClick = {
                if (uiState.isLoggedIn) showAddressesDialog = true else onOpenLocationSheet()
              },
            )
            HorizontalDivider(color = BfcBorder, modifier = Modifier.padding(horizontal = 16.dp))
            ProfileMenuRow(
              icon = Icons.Filled.ReceiptLong,
              title = "Order History",
              subtitle = "${uiState.orders.size} orders",
              onClick = onOrdersClick,
            )
            HorizontalDivider(color = BfcBorder, modifier = Modifier.padding(horizontal = 16.dp))
            ProfileMenuRow(
              icon = Icons.Filled.Feedback,
              title = "Customer Reviews",
              subtitle = "Private feedback sent to BFC Super Admin",
              onClick = onCustomerReviewsClick,
              modifier = Modifier.testTag("profile_customer_reviews_row"),
            )
            HorizontalDivider(color = BfcBorder, modifier = Modifier.padding(horizontal = 16.dp))
            ProfileMenuRow(
              icon = Icons.Filled.HelpOutline,
              title = "Help & Support",
              subtitle = "support@bfcpak.com • BFCpak.com",
              onClick = onOpenSupportMessage,
            )
            HorizontalDivider(color = BfcBorder, modifier = Modifier.padding(horizontal = 16.dp))
            ProfileMenuRow(
              icon = Icons.Filled.Architecture,
              title = "Backend & Blueprint Info",
              subtitle = uiState.backendStatusLabel,
              onClick = onOpenBlueprintDialog,
            )
          }
        }
      }

      if (uiState.isLoggedIn) {
        item {
          Surface(
            shape = RoundedCornerShape(18.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier.fillMaxWidth(),
          ) {
            ProfileMenuRow(
              icon = Icons.Filled.Storefront,
              title = "Become a Partner Kitchen",
              subtitle = uiState.onboardingRequests.firstOrNull()?.let {
                "Latest: ${it.kitchenName} (${it.status})"
              } ?: "Apply to join BFCpak.com as a merchant",
              onClick = { showPartnerDialog = true },
            )
          }
        }
        item {
          OutlinedButton(
            onClick = onLogoutClick,
            shape = RoundedCornerShape(14.dp),
            border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.4f)),
            modifier = Modifier.fillMaxWidth().height(50.dp),
          ) {
            Icon(Icons.AutoMirrored.Filled.ExitToApp, contentDescription = null, tint = BfcRed, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
            Text("Logout", color = BfcRed, fontWeight = FontWeight.Bold)
          }
        }
      }
    }
  }

  if (showEditProfile && uiState.customerAccount != null) {
    EditProfileDialog(
      initialName = uiState.customerAccount.fullName,
      initialPhone = uiState.customerAccount.phone,
      onDismiss = { showEditProfile = false },
      onSave = { name, phone ->
        showEditProfile = false
        onUpdateProfile(name, phone)
      },
    )
  }

  if (showAddressesDialog) {
    ManageAddressesDialog(
      addresses = uiState.savedAddresses,
      areaLabel = uiState.selectedLocation,
      onDismiss = { showAddressesDialog = false },
      onAdd = onAddAddress,
      onDelete = onDeleteAddress,
      onSetDefault = onSetDefaultAddress,
    )
  }

  if (showPartnerDialog) {
    PartnerOnboardingDialog(
      initialArea = uiState.selectedLocation,
      initialPhone = uiState.customerAccount?.phone.orEmpty(),
      onDismiss = { showPartnerDialog = false },
      onSubmit = { name, city, area, addr, phone, notes ->
        showPartnerDialog = false
        onSubmitOnboarding(name, city, area, addr, phone, notes)
      },
    )
  }
}

@Composable
private fun EditProfileDialog(
  initialName: String,
  initialPhone: String,
  onDismiss: () -> Unit,
  onSave: (String, String) -> Unit,
) {
  var name by remember { mutableStateOf(initialName) }
  var phone by remember { mutableStateOf(initialPhone) }
  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Edit Profile") },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("Full Name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = phone, onValueChange = { phone = it }, label = { Text("Phone Number") }, singleLine = true, modifier = Modifier.fillMaxWidth())
      }
    },
    confirmButton = {
      TextButton(onClick = { onSave(name, phone) }) { Text("Save", color = BfcRed, fontWeight = FontWeight.Bold) }
    },
    dismissButton = {
      TextButton(onClick = onDismiss) { Text("Cancel") }
    },
  )
}

@Composable
private fun ManageAddressesDialog(
  addresses: List<com.example.domain.model.SavedAddress>,
  areaLabel: String,
  onDismiss: () -> Unit,
  onAdd: (label: String, fullAddress: String) -> Unit,
  onDelete: (String) -> Unit,
  onSetDefault: (String) -> Unit,
) {
  var label by remember { mutableStateOf("Home") }
  var fullAddress by remember { mutableStateOf("") }
  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Saved Addresses") },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        addresses.forEach { addr ->
          Surface(
            shape = RoundedCornerShape(10.dp),
            color = if (addr.isDefault) BfcRedSoft else BfcBackground,
            modifier = Modifier.fillMaxWidth(),
          ) {
            Row(
              modifier = Modifier.padding(8.dp),
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Column(modifier = Modifier.weight(1f)) {
                Text(
                  text = if (addr.isDefault) "${addr.label} • Default" else addr.label,
                  style = MaterialTheme.typography.labelLarge,
                  color = BfcCharcoal,
                )
                Text("${addr.fullAddress}, ${addr.area}", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              }
              if (!addr.isDefault) {
                IconButton(onClick = { onSetDefault(addr.id) }) {
                  Icon(Icons.Filled.Star, contentDescription = "Set default", tint = BfcOrange, modifier = Modifier.size(18.dp))
                }
              }
              IconButton(onClick = { onDelete(addr.id) }) {
                Icon(Icons.Filled.Delete, contentDescription = "Delete address", tint = BfcRed, modifier = Modifier.size(18.dp))
              }
            }
          }
        }
        HorizontalDivider(color = BfcBorder)
        Text("Add New ($areaLabel)", style = MaterialTheme.typography.labelMedium, color = BfcCharcoal)
        OutlinedTextField(value = label, onValueChange = { label = it }, label = { Text("Label (Home / Office)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = fullAddress, onValueChange = { fullAddress = it }, label = { Text("House, Street, Sector") }, maxLines = 2, modifier = Modifier.fillMaxWidth())
        OutlinedButton(
          onClick = {
            if (fullAddress.trim().length >= 3) {
              onAdd(label, fullAddress)
              fullAddress = ""
            }
          },
          modifier = Modifier.fillMaxWidth().height(48.dp),
        ) {
          Icon(Icons.Filled.Add, contentDescription = null, tint = BfcRed, modifier = Modifier.size(18.dp))
          Spacer(Modifier.width(6.dp))
          Text("Save Address", color = BfcRed)
        }
      }
    },
    confirmButton = {
      TextButton(onClick = onDismiss) { Text("Done", color = BfcRed) }
    },
  )
}

@Composable
private fun PartnerOnboardingDialog(
  initialArea: String,
  initialPhone: String,
  onDismiss: () -> Unit,
  onSubmit: (kitchenName: String, city: String, areaName: String, address: String, contactPhone: String, notes: String) -> Unit,
) {
  var kitchenName by remember { mutableStateOf("") }
  var city by remember { mutableStateOf(initialArea.substringAfter(", ", "Rawalpindi")) }
  var areaName by remember { mutableStateOf(initialArea.substringBefore(", ")) }
  var address by remember { mutableStateOf("") }
  var phone by remember { mutableStateOf(initialPhone) }
  var notes by remember { mutableStateOf("") }
  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Apply as Partner Kitchen") },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedTextField(value = kitchenName, onValueChange = { kitchenName = it }, label = { Text("Kitchen Name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = city, onValueChange = { city = it }, label = { Text("City") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = areaName, onValueChange = { areaName = it }, label = { Text("Area / Sector") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = address, onValueChange = { address = it }, label = { Text("Full Kitchen Address") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = phone, onValueChange = { phone = it }, label = { Text("Contact Phone") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = notes, onValueChange = { notes = it }, label = { Text("Notes (optional)") }, maxLines = 2, modifier = Modifier.fillMaxWidth())
      }
    },
    confirmButton = {
      TextButton(onClick = {
        if (kitchenName.trim().length >= 3 && address.trim().length >= 3 && phone.trim().length >= 7) {
          onSubmit(kitchenName, city, areaName, address, phone, notes)
        }
      }) {
        Text("Submit", color = BfcRed, fontWeight = FontWeight.Bold)
      }
    },
    dismissButton = {
      TextButton(onClick = onDismiss) { Text("Cancel") }
    },
  )
}

@Composable
private fun ProfileMenuRow(
  icon: ImageVector,
  title: String,
  subtitle: String,
  onClick: () -> Unit,
  modifier: Modifier = Modifier,
) {
  Row(
    modifier = modifier
      .fillMaxWidth()
      .clickable(onClick = onClick)
      .padding(horizontal = 14.dp, vertical = 11.dp),
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    Box(
      modifier = Modifier
        .size(40.dp)
        .clip(RoundedCornerShape(12.dp))
        .background(BfcBackground),
      contentAlignment = Alignment.Center,
    ) {
      Icon(icon, contentDescription = null, tint = BfcRed, modifier = Modifier.size(20.dp))
    }
    Column(modifier = Modifier.weight(1f)) {
      Text(title, style = MaterialTheme.typography.titleMedium, color = BfcCharcoal)
      Text(subtitle, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
    }
    Icon(Icons.Filled.ChevronRight, contentDescription = null, tint = BfcMutedText)
  }
}

@Composable
fun LocationPickerDialog(
  locations: List<String>,
  selectedLocation: String,
  onSelect: (String) -> Unit,
  onDismiss: () -> Unit,
) {
  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Select Delivery Area") },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        locations.forEach { loc ->
          val active = loc == selectedLocation
          Surface(
            shape = RoundedCornerShape(12.dp),
            color = if (active) BfcRedSoft else BfcBackground,
            modifier = Modifier
              .fillMaxWidth()
              .clip(RoundedCornerShape(12.dp))
              .clickable { onSelect(loc) },
          ) {
            Row(
              modifier = Modifier.padding(12.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
              Icon(Icons.Filled.LocationOn, contentDescription = null, tint = if (active) BfcRed else BfcMutedText)
              Text(loc, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, modifier = Modifier.weight(1f))
              if (active) {
                Icon(Icons.Filled.Check, contentDescription = "Selected", tint = BfcRed, modifier = Modifier.size(18.dp))
              }
            }
          }
        }
      }
    },
    confirmButton = {
      TextButton(onClick = onDismiss) { Text("Close", color = BfcRed) }
    },
  )
}

@Composable
fun NotificationsDialog(
  notifications: List<com.example.domain.model.AppNotification>,
  onDismiss: () -> Unit,
) {
  AlertDialog(
    onDismissRequest = onDismiss,
    title = {
      Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(Icons.Filled.Notifications, contentDescription = null, tint = BfcRed)
        Text("Notifications")
      }
    },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        notifications.forEach { notif ->
          Surface(
            shape = RoundedCornerShape(12.dp),
            color = BfcBackground,
            modifier = Modifier.fillMaxWidth(),
          ) {
            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
              Text(notif.title, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal)
              Text(notif.body, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
              Text(notif.timeAgo, style = MaterialTheme.typography.labelSmall, color = BfcOrange)
            }
          }
        }
      }
    },
    confirmButton = {
      TextButton(onClick = onDismiss) { Text("Got it", color = BfcRed) }
    },
  )
}

@Composable
fun BlueprintInfoDialog(onDismiss: () -> Unit) {
  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("BFC Prototype & Flutter Blueprint") },
    text = {
      Text(
        "This Android app (Kotlin + Jetpack Compose) integrates with Supabase (cweyhahqcggeeujvxbwd) for Auth, catalog, cart sync, orders, and role-based routing (Customer, Merchant & Rider).\n\nWhen SUPABASE_ANON_KEY is not configured in AI Studio Secrets, it cleanly falls back to offline PKR demo data so browsing remains instant. Super Admin controls stay on a separate protected web dashboard. No merchant supply prices are ever exposed to customers.",
        style = MaterialTheme.typography.bodyMedium,
        color = BfcCharcoal,
      )
    },
    confirmButton = {
      TextButton(onClick = onDismiss) { Text("Close", color = BfcRed) }
    },
  )
}
