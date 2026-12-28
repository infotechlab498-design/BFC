package com.example

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import com.example.data.supabase.AdminSettlementRowDto
import com.example.data.supabase.CustomerLoyaltySummaryDto
import com.example.data.supabase.LoyaltyRewardDto
import com.example.domain.model.CartItem
import com.example.domain.model.CustomerOrder
import com.example.domain.model.OrderStatus
import com.example.domain.model.ProductSizeOption
import com.example.domain.model.ProductVisualKind
import com.example.domain.model.RiderDeliveryOffer
import com.example.domain.model.RiderProfile
import com.example.domain.model.SavedAddress
import com.example.presentation.screens.CheckoutScreen
import com.example.presentation.screens.OrderConfirmationScreen
import com.example.presentation.screens.OrderTrackingScreen
import com.example.presentation.screens.RiderDashboardScreen
import com.example.presentation.screens.superadmin.SuperAdminSettlementsContent
import com.example.presentation.state.BfcUiState
import com.example.presentation.state.SuperAdminOpsUiState
import com.example.ui.theme.BfcTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class BfcComposeWorkflowTest {

  @get:Rule
  val composeTestRule = createComposeRule()

  private val sampleCartItem = CartItem(
    key = "pizza_tikka_FULL",
    productId = "pizza_tikka",
    name = "Chicken Tikka Pizza",
    visualKind = ProductVisualKind.PIZZA_TIKKA,
    size = ProductSizeOption.FULL,
    unitPricePkr = 1800,
    quantity = 1,
  )

  private val baseOrder = CustomerOrder(
    orderId = "BFC-7701",
    createdAtLabel = "Today",
    items = listOf(sampleCartItem),
    subtotalPkr = 1800,
    deliveryFeePkr = 0,
    discountPkr = 0,
    totalPkr = 1800,
    deliveryAddress = "House 12, F-10 Markaz, Islamabad",
    contactPhone = "0300-1234567",
    paymentMethod = "Prepaid",
    status = OrderStatus.AWAITING_PAYMENT,
    assignedKitchenLabel = "Pending Payment Verification",
    estimatedDelivery = "30-40 min",
    riderName = "Assigning after approval",
    riderCode = "PENDING",
    dbOrderUuid = "uuid-live-7701",
    paymentStatus = "AWAITING_PAYMENT",
    hasAssignedRider = false,
  )

  @Test
  fun checkoutScreen_enforcesPrepaidDefaultAndShowsRewardInput() {
    val state = BfcUiState(
      cartItems = listOf(sampleCartItem),
      savedAddresses = listOf(
        SavedAddress("addr-1", "Home", "House 12", "F-10 Markaz"),
      ),
      selectedAddressId = "addr-1",
      selectedPaymentMethod = "PREPAID",
      loyaltySummary = CustomerLoyaltySummaryDto(
        isCodVerified = false,
        codBlocked = false,
        currentMonthQualifyingOrders = 2,
        monthlyThreshold = 5,
        rewards = listOf(LoyaltyRewardDto(rewardCode = "BFCPREM-99887766", status = "AVAILABLE")),
      ),
      appliedRewardCode = "BFCPREM-99887766",
    )

    composeTestRule.setContent {
      BfcTheme {
        CheckoutScreen(
          uiState = state,
          onBack = {},
          onSelectAddress = {},
          onConfirmGps = {},
          onUpdateInstructions = {},
          onPlaceOrder = {},
        )
      }
    }
    composeTestRule.waitForIdle()

    composeTestRule.onNode(hasScrollToNodeAction()).performScrollToNode(hasTestTag("checkout_payment_prepaid"))
    composeTestRule.onNodeWithTag("checkout_payment_prepaid").assertIsDisplayed()
    composeTestRule.onNodeWithText("Prepaid Order (Required Default)").assertIsDisplayed()

    composeTestRule.onNode(hasScrollToNodeAction()).performScrollToNode(hasTestTag("checkout_payment_cod"))
    composeTestRule.onNodeWithTag("checkout_payment_cod").assertIsDisplayed()
    composeTestRule.onNodeWithText("Cash on Delivery (Locked)").assertIsDisplayed()

    composeTestRule.onNode(hasScrollToNodeAction()).performScrollToNode(hasTestTag("checkout_reward_input"))
    composeTestRule.onNodeWithTag("checkout_reward_input").assertIsDisplayed()
    composeTestRule.onNodeWithText("Clear").assertIsDisplayed()
  }

  @Test
  fun orderConfirmationScreen_showsPaymentVerificationPendingForAwaitingPayment() {
    composeTestRule.setContent {
      BfcTheme {
        OrderConfirmationScreen(
          order = baseOrder,
          onViewOrderTracking = {},
          onBackToHome = {},
          onShareLocation = {},
        )
      }
    }
    composeTestRule.waitForIdle()

    composeTestRule.onNodeWithText("Payment Verification Pending").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithText("Pending Payment Verification").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithText("Delivery Address Confirmed").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithText("Order Placed!").assertDoesNotExist()
  }

  @Test
  fun orderTrackingScreen_replacesDemoButtonWithLiveRefreshOnLiveOrders() {
    var refreshed = false
    composeTestRule.setContent {
      BfcTheme {
        OrderTrackingScreen(
          order = baseOrder.copy(status = OrderStatus.ON_THE_WAY, hasAssignedRider = true, riderName = "Ali Raza", riderCode = "RDR-01"),
          onBack = {},
          onAdvanceDemoStatus = {},
          onCallRider = {},
          onOpenRiderChat = {},
          onRefreshLiveOrder = { refreshed = true },
        )
      }
    }
    composeTestRule.waitForIdle()

    composeTestRule.onNodeWithText("LIVE ORDER TRACKING • ETA 30-40 min").performScrollTo().assertIsDisplayed()
    composeTestRule.onNode(hasScrollToNodeAction()).performScrollToNode(hasTestTag("refresh_live_order_button"))
    composeTestRule.onNodeWithTag("refresh_live_order_button").assertIsDisplayed()
    composeTestRule.onNodeWithText("Simulate Next Delivery Stage (Demo)").assertDoesNotExist()

    composeTestRule.onNodeWithTag("refresh_live_order_button").performClick()
    composeTestRule.waitForIdle()
    assertTrue(refreshed)

    composeTestRule.onNode(hasScrollToNodeAction()).performScrollToNode(hasTestTag("order_tracking_chat_rider_btn"))
    composeTestRule.onNodeWithTag("order_tracking_chat_rider_btn").assertIsDisplayed()
  }

  @Test
  fun riderDashboard_displaysPrepaidZeroCollectionBadgeOnPrepaidOffer() {
    val state = BfcUiState(
      riderProfile = RiderProfile(
        id = "rider-1",
        riderCode = "RDR-101",
        fullName = "Ali Raza",
        phone = "0300-9999999",
        vehicleType = "BIKE",
        isOnline = true,
        isAvailable = true,
        activeOrderId = null,
      ),
      riderOffers = listOf(
        RiderDeliveryOffer(
          offerId = "offer-1",
          orderId = "ord-pre-1",
          orderCode = "BFC-8001",
          pickupLabel = "BFC Partner Kitchen #01",
          dropoffArea = "F-10",
          dropoffShortAddress = "Street 12",
          codAmountPkr = 0,
          expiresAtLabel = "16:30",
          status = "PENDING",
        ),
      ),
    )

    composeTestRule.setContent {
      BfcTheme {
        RiderDashboardScreen(
          uiState = state,
          onRefresh = {},
          onToggleOnline = {},
          onAcceptOffer = {},
          onDeclineOffer = {},
          onOrderAction = { _, _, _ -> },
          onLogout = {},
        )
      }
    }
    composeTestRule.waitForIdle()

    composeTestRule.onNodeWithText("PREPAID • Collect Rs. 0").performScrollTo().assertIsDisplayed()
  }

  @Test
  fun superAdminSettlements_supportsReversedFilterAndReversalConfirmationDialog() {
    var reversedId = ""
    var reversedReason = ""
    val opsState = SuperAdminOpsUiState(
      settlements = listOf(
        AdminSettlementRowDto(
          id = "settle-paid-1",
          merchantId = "m-1",
          merchantName = "BFC Kitchen #01",
          periodLabel = "Dec W4",
          grossSupplyPkr = 12000,
          promoSharePkr = 500,
          netPayoutPkr = 11500,
          status = "PAID",
        ),
      ),
    )

    composeTestRule.setContent {
      BfcTheme {
        SuperAdminSettlementsContent(
          opsState = opsState,
          merchants = emptyList(),
          onFilterChange = {},
          onRefresh = {},
          onCreateSettlement = { _, _, _, _ -> },
          onUpdateStatus = { _, _, _, _, _ -> },
          onReverse = { id, reason, onDone ->
            reversedId = id
            reversedReason = reason
            onDone(true)
          },
        )
      }
    }
    composeTestRule.waitForIdle()

    composeTestRule.onNodeWithText("REVERSED").assertIsDisplayed()
    composeTestRule.onNodeWithText("Reverse Settlement").performScrollTo().assertIsDisplayed().performClick()
    composeTestRule.waitForIdle()

    composeTestRule.onNodeWithText("Reverse Settlement Batch?").assertIsDisplayed()
    composeTestRule.onNodeWithText("Confirm Reversal").assertIsNotEnabled()
    composeTestRule.onNodeWithText("Reason (min 5 chars) *").performTextInput("Wrong payout period")
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithText("Confirm Reversal").performClick()
    composeTestRule.waitForIdle()

    assertEquals("settle-paid-1", reversedId)
    assertEquals("Wrong payout period", reversedReason)
  }
}
