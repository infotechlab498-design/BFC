package com.example.presentation.screens

import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Storefront
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.unit.dp
import com.example.domain.model.CustomerReviewItem
import com.example.domain.model.ReviewCategory
import com.example.domain.model.ReviewStatus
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
fun CustomerReviewsScreen(
  uiState: BfcUiState,
  onBack: () -> Unit,
  onLoginClick: () -> Unit,
  onRefresh: () -> Unit,
  onSubmitReview: (
    merchantId: String,
    category: ReviewCategory,
    description: String,
    orderId: String?,
    internalScore: Int?,
    onDone: (Boolean) -> Unit,
  ) -> Unit,
  onClearFeedback: () -> Unit = {},
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()
  var selectedTab by remember { mutableIntStateOf(0) } // 0 = Submit, 1 = History

  var selectedMerchantId by remember { mutableStateOf("") }
  var selectedCategory by remember { mutableStateOf(ReviewCategory.FOOD_QUALITY) }
  var selectedOrderUuid by remember { mutableStateOf<String?>(null) }
  var description by remember { mutableStateOf("") }
  var internalScore by remember { mutableStateOf<Int?>(null) }
  var validationError by remember { mutableStateOf<String?>(null) }

  var showMerchantPicker by remember { mutableStateOf(false) }
  var showOrderPicker by remember { mutableStateOf(false) }

  LaunchedEffect(uiState.reviewableMerchants) {
    if (selectedMerchantId.isBlank() && uiState.reviewableMerchants.isNotEmpty()) {
      selectedMerchantId = uiState.reviewableMerchants.first().id
    }
  }

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground)
      .navigationBarsPadding()
      .imePadding()
      .testTag("customer_reviews_screen"),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(title = "Customer Reviews", onBack = onBack)

    if (!uiState.isLoggedIn) {
      Column(
        modifier = Modifier
          .fillMaxWidth()
          .padding(resp.horizontalPadding)
          .then(if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 600.dp) else Modifier),
        verticalArrangement = Arrangement.spacedBy(12.dp),
      ) {
        EmptyRoleCard(
          icon = Icons.Filled.Lock,
          title = "Sign in to send private feedback",
          body = "Customer reviews are strictly private and visible only to you and BFC Super Admin.",
        )
        BfcPrimaryButton(
          text = "Sign In",
          onClick = onLoginClick,
          modifier = Modifier.fillMaxWidth(),
          testTag = "reviews_signin_button",
        )
      }
      return@Column
    }

    LazyColumn(
      modifier = Modifier
        .weight(1f)
        .fillMaxWidth()
        .then(if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp) else Modifier),
      contentPadding = PaddingValues(resp.horizontalPadding),
      verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
      item {
        Surface(
          shape = RoundedCornerShape(12.dp),
          color = BfcInfoBlueSoft,
          border = BorderStroke(1.dp, BfcInfoBlue.copy(alpha = 0.35f)),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            modifier = Modifier.padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
          ) {
            Icon(Icons.Filled.Lock, contentDescription = null, tint = BfcInfoBlue, modifier = Modifier.size(20.dp))
            Text(
              text = "Private feedback system: your review is sent securely to BFC Super Admin to improve kitchen quality. Reviews are never displayed publicly.",
              style = MaterialTheme.typography.bodySmall,
              color = BfcCharcoal,
            )
          }
        }
      }

      item {
        Surface(
          shape = RoundedCornerShape(14.dp),
          color = BfcBorder.copy(alpha = 0.6f),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(modifier = Modifier.padding(4.dp)) {
            listOf(
              0 to "Submit Feedback",
              1 to "My Reviews (${uiState.myCustomerReviews.size})",
            ).forEach { (idx, label) ->
              val selected = selectedTab == idx
              Surface(
                shape = RoundedCornerShape(10.dp),
                color = if (selected) BfcRed else Color.Transparent,
                modifier = Modifier
                  .weight(1f)
                  .heightIn(min = 48.dp)
                  .clip(RoundedCornerShape(10.dp))
                  .clickable { selectedTab = idx }
                  .testTag("customer_reviews_tab_$idx"),
              ) {
                Box(contentAlignment = Alignment.Center) {
                  Text(
                    text = label,
                    style = MaterialTheme.typography.labelLarge,
                    color = if (selected) BfcWhite else BfcCharcoal,
                    fontWeight = FontWeight.Bold,
                  )
                }
              }
            }
          }
        }
      }

      if (uiState.reviewSuccessMessage != null) {
        item {
          Surface(
            shape = RoundedCornerShape(12.dp),
            color = BfcSuccessSoft,
            border = BorderStroke(1.dp, BfcSuccess.copy(alpha = 0.4f)),
            modifier = Modifier.fillMaxWidth().testTag("review_success_banner"),
          ) {
            Row(
              modifier = Modifier.padding(12.dp),
              horizontalArrangement = Arrangement.spacedBy(8.dp),
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = BfcSuccess, modifier = Modifier.size(20.dp))
              Text(uiState.reviewSuccessMessage, style = MaterialTheme.typography.bodySmall, color = BfcSuccess, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
              TextButton(onClick = onClearFeedback) { Text("OK", color = BfcSuccess) }
            }
          }
        }
      }

      val activeError = validationError ?: uiState.reviewErrorMessage
      if (!activeError.isNullOrBlank()) {
        item {
          Surface(
            shape = RoundedCornerShape(12.dp),
            color = BfcRedSoft,
            border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.4f)),
            modifier = Modifier.fillMaxWidth().testTag("review_error_banner"),
          ) {
            Text(activeError, style = MaterialTheme.typography.bodySmall, color = BfcRed, modifier = Modifier.padding(12.dp))
          }
        }
      }

      if (selectedTab == 0) {
        item {
          val selectedMerchantLabel = uiState.reviewableMerchants
            .firstOrNull { it.id == selectedMerchantId }?.publicDisplayLabel
            ?: "Select a kitchen"
          val linkedOrder = uiState.orders.firstOrNull { it.dbOrderUuid == selectedOrderUuid }

          Surface(
            shape = RoundedCornerShape(16.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
              Text("Merchant", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              OutlinedButton(
                onClick = { showMerchantPicker = true },
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("review_merchant_picker_button"),
              ) {
                Icon(Icons.Filled.Storefront, contentDescription = null, tint = BfcRed, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text(selectedMerchantLabel, color = BfcCharcoal, modifier = Modifier.weight(1f))
              }

              Text("Review Category", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              Row(
                modifier = Modifier.horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
              ) {
                ReviewCategory.entries.forEach { cat ->
                  FilterChip(
                    selected = selectedCategory == cat,
                    onClick = { selectedCategory = cat },
                    label = { Text(cat.label) },
                    modifier = Modifier.heightIn(min = 48.dp).testTag("review_category_${cat.code.lowercase()}"),
                  )
                }
              }

              Text("Link Order (optional)", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
              OutlinedButton(
                onClick = { showOrderPicker = true },
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("review_order_picker_button"),
              ) {
                Text(
                  text = linkedOrder?.let { "Order #${it.orderId} (${it.totalPkr} PKR)" } ?: "No order linked (general feedback)",
                  color = BfcCharcoal,
                  modifier = Modifier.weight(1f),
                )
              }

              Text(
                "Overall Experience Score (optional, internal admin use only)",
                style = MaterialTheme.typography.labelLarge,
                color = BfcCharcoal,
                fontWeight = FontWeight.Bold,
              )
              Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                (1..5).forEach { score ->
                  FilterChip(
                    selected = internalScore == score,
                    onClick = { internalScore = if (internalScore == score) null else score },
                    label = { Text(score.toString()) },
                    modifier = Modifier.heightIn(min = 48.dp).testTag("review_score_$score"),
                  )
                }
              }

              OutlinedTextField(
                value = description,
                onValueChange = {
                  description = it.take(3000)
                  validationError = null
                },
                label = { Text("Feedback Description (required)") },
                placeholder = { Text("Share details so BFC can help improve quality or service…") },
                minLines = 4,
                maxLines = 8,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth().testTag("review_description_input"),
              )
              Text(
                text = "${description.trim().length}/3000 characters (minimum 5)",
                style = MaterialTheme.typography.labelSmall,
                color = BfcMutedText,
              )

              BfcPrimaryButton(
                text = if (uiState.isSubmittingReview) "Submitting…" else "Submit Private Feedback",
                enabled = !uiState.isSubmittingReview,
                onClick = {
                  validationError = when {
                    selectedMerchantId.isBlank() -> "Please select a merchant first."
                    description.trim().length < 5 -> "Please enter at least 5 characters describing your feedback."
                    else -> null
                  }
                  if (validationError == null) {
                    onSubmitReview(
                      selectedMerchantId,
                      selectedCategory,
                      description.trim(),
                      selectedOrderUuid,
                      internalScore,
                    ) { ok ->
                      if (ok) {
                        description = ""
                        selectedOrderUuid = null
                        internalScore = null
                        selectedTab = 1
                      }
                    }
                  }
                },
                modifier = Modifier.fillMaxWidth(),
                testTag = "submit_review_button",
              )
            }
          }
        }
      } else {
        if (uiState.isLoadingReviews) {
          item {
            Box(modifier = Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
              CircularProgressIndicator(color = BfcRed)
            }
          }
        } else if (uiState.myCustomerReviews.isEmpty()) {
          item {
            EmptyRoleCard(
              icon = Icons.Filled.Feedback,
              title = "No reviews submitted yet",
              body = "Your private feedback history and status updates will appear here.",
            )
          }
        } else {
          items(uiState.myCustomerReviews, key = { it.id }) { item ->
            CustomerReviewHistoryCard(item)
          }
        }
        item {
          OutlinedButton(
            onClick = onRefresh,
            enabled = !uiState.isLoadingReviews,
            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
          ) {
            Text("Refresh My Reviews", color = BfcRed, fontWeight = FontWeight.Bold)
          }
        }
      }
    }
  }

  if (showMerchantPicker) {
    AlertDialog(
      onDismissRequest = { showMerchantPicker = false },
      title = { Text("Select Kitchen", fontWeight = FontWeight.Bold) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
          if (uiState.reviewableMerchants.isEmpty()) {
            Text("No active kitchens loaded yet. Tap Refresh or check connection.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
          } else {
            uiState.reviewableMerchants.forEach { merchant ->
              Surface(
                shape = RoundedCornerShape(10.dp),
                color = if (merchant.id == selectedMerchantId) BfcRedSoft else BfcBackground,
                modifier = Modifier
                  .fillMaxWidth()
                  .clip(RoundedCornerShape(10.dp))
                  .clickable {
                    selectedMerchantId = merchant.id
                    showMerchantPicker = false
                  },
              ) {
                Text(
                  text = merchant.publicDisplayLabel,
                  style = MaterialTheme.typography.bodyMedium,
                  color = BfcCharcoal,
                  fontWeight = if (merchant.id == selectedMerchantId) FontWeight.Bold else FontWeight.Normal,
                  modifier = Modifier.padding(14.dp),
                )
              }
            }
          }
        }
      },
      confirmButton = {
        TextButton(onClick = { showMerchantPicker = false }) { Text("Close", color = BfcRed) }
      },
    )
  }

  if (showOrderPicker) {
    val liveOrders = uiState.orders.filter { !it.dbOrderUuid.isNullOrBlank() }
    AlertDialog(
      onDismissRequest = { showOrderPicker = false },
      title = { Text("Link an Order (Optional)", fontWeight = FontWeight.Bold) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
          Surface(
            shape = RoundedCornerShape(10.dp),
            color = if (selectedOrderUuid == null) BfcRedSoft else BfcBackground,
            modifier = Modifier
              .fillMaxWidth()
              .clip(RoundedCornerShape(10.dp))
              .clickable {
                selectedOrderUuid = null
                showOrderPicker = false
              },
          ) {
            Text("No order linked", style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal, modifier = Modifier.padding(14.dp))
          }
          if (liveOrders.isEmpty()) {
            Text("No synced orders available to link.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
          } else {
            liveOrders.take(10).forEach { order ->
              Surface(
                shape = RoundedCornerShape(10.dp),
                color = if (order.dbOrderUuid == selectedOrderUuid) BfcRedSoft else BfcBackground,
                modifier = Modifier
                  .fillMaxWidth()
                  .clip(RoundedCornerShape(10.dp))
                  .clickable {
                    selectedOrderUuid = order.dbOrderUuid
                    showOrderPicker = false
                  },
              ) {
                Text(
                  text = "#${order.orderId} • ${order.assignedKitchenLabel} (${order.totalPkr} PKR)",
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcCharcoal,
                  modifier = Modifier.padding(14.dp),
                )
              }
            }
          }
        }
      },
      confirmButton = {
        TextButton(onClick = { showOrderPicker = false }) { Text("Close", color = BfcRed) }
      },
    )
  }
}

@Composable
private fun CustomerReviewHistoryCard(item: CustomerReviewItem) {
  val statusBg = when (item.status) {
    ReviewStatus.RESOLVED, ReviewStatus.CLOSED -> BfcSuccessSoft
    ReviewStatus.INSTRUCTION_ISSUED, ReviewStatus.MERCHANT_RESPONDED -> BfcInfoBlueSoft
    ReviewStatus.UNDER_REVIEW -> BfcOrangeSoft
    ReviewStatus.NEW -> BfcRedSoft
  }
  val statusFg = when (item.status) {
    ReviewStatus.RESOLVED, ReviewStatus.CLOSED -> BfcSuccess
    ReviewStatus.INSTRUCTION_ISSUED, ReviewStatus.MERCHANT_RESPONDED -> BfcInfoBlue
    ReviewStatus.UNDER_REVIEW -> BfcOrange
    ReviewStatus.NEW -> BfcRed
  }

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier.fillMaxWidth().testTag("customer_review_card_${item.id}"),
  ) {
    Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        Text(item.merchantDisplayLabel, style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        Surface(shape = RoundedCornerShape(8.dp), color = statusBg) {
          Text(
            text = item.status.label,
            style = MaterialTheme.typography.labelSmall,
            color = statusFg,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
          )
        }
      }
      Text(
        text = buildString {
          append(item.category.label)
          item.orderCode?.let { append(" • Order #$it") }
        },
        style = MaterialTheme.typography.labelMedium,
        color = BfcMutedText,
      )
      HorizontalDivider(color = BfcBorder)
      Text(item.description, style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal)
      Text("Submitted: ${item.createdLabel.ifBlank { "—" }}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
    }
  }
}
