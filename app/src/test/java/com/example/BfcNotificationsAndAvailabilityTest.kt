package com.example

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ApplicationProvider
import com.example.data.supabase.AvailabilityEvaluationDto
import com.example.data.supabase.BusinessDayScheduleDto
import com.example.data.supabase.BusinessHourIntervalDto
import com.example.data.supabase.MerchantAvailabilityStateDto
import com.example.data.supabase.PublicServiceAvailabilityDto
import com.example.data.supabase.SupabaseApiService
import com.example.data.supabase.SupabaseBfcRepository
import com.example.data.supabase.SupabaseSession
import com.example.data.supabase.SuperAdminRepository
import com.example.domain.model.AppNotification
import com.example.domain.model.CartItem
import com.example.domain.model.PktAvailabilityHelper
import com.example.domain.model.ProductSizeOption
import com.example.domain.model.ProductVisualKind
import com.example.domain.model.SavedAddress
import com.example.notifications.BfcNotificationHelper
import com.example.notifications.NotificationDeepLink
import com.example.presentation.screens.CheckoutScreen
import com.example.presentation.screens.MerchantAvailabilityScreen
import com.example.presentation.screens.NotificationCenterDialog
import com.example.presentation.state.BfcUiState
import com.example.ui.theme.BfcTheme
import com.squareup.moshi.Moshi
import com.squareup.moshi.kotlin.reflect.KotlinJsonAdapterFactory
import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import retrofit2.Retrofit
import retrofit2.converter.moshi.MoshiConverterFactory

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class BfcNotificationsAndAvailabilityTest {

  @get:Rule
  val composeTestRule = createComposeRule()

  private lateinit var context: Context
  private lateinit var server: MockWebServer
  private lateinit var api: SupabaseApiService
  private lateinit var repo: SupabaseBfcRepository
  private lateinit var adminRepo: SuperAdminRepository

  @Before
  fun setUp() {
    context = ApplicationProvider.getApplicationContext()
    server = MockWebServer()
    server.start()

    val moshi = Moshi.Builder()
      .addLast(KotlinJsonAdapterFactory())
      .build()

    api = Retrofit.Builder()
      .baseUrl(server.url("/"))
      .addConverterFactory(MoshiConverterFactory.create(moshi))
      .build()
      .create(SupabaseApiService::class.java)

    repo = SupabaseBfcRepository(context, apiOverride = api, configuredOverride = true)
    adminRepo = SuperAdminRepository(repo)

    repo.sessionStore.save(
      SupabaseSession(
        accessToken = "test-jwt",
        refreshToken = "test-refresh",
        expiresAtEpochSec = 9999999999L,
        userId = "00000000-0000-0000-0000-000000000001",
        email = "admin@bfcpak.com",
        fullName = "BFC Super Admin",
        phone = "0300-0000000",
        role = "SUPER_ADMIN",
      ),
    )
  }

  @After
  fun tearDown() {
    server.shutdown()
  }

  // ---- Pure PKT Schedule Validation & Formatting ----

  @Test
  fun validateWeeklySchedule_acceptsMultiSlotAndNonOverlappingOvernightSpillover() {
    val week = PktAvailabilityHelper.defaultEmptyWeek().map { day ->
      when (day.dayOfWeek) {
        0 -> day.copy(
          isClosed = false,
          intervals = listOf(BusinessHourIntervalDto(opensAt = "11:00", closesAt = "23:00")),
        )
        5 -> day.copy(
          isClosed = false,
          intervals = listOf(
            BusinessHourIntervalDto(opensAt = "12:00", closesAt = "15:00", sortOrder = 0),
            BusinessHourIntervalDto(opensAt = "18:00", closesAt = "23:30", sortOrder = 1),
          ),
        )
        6 -> day.copy(
          isClosed = false,
          intervals = listOf(BusinessHourIntervalDto(opensAt = "18:00", closesAt = "02:00", isOvernight = true)),
        )
        else -> day
      }
    }

    assertNull(PktAvailabilityHelper.validateWeeklySchedule(week))
  }

  @Test
  fun validateWeeklySchedule_rejectsSameDayOverlapAndSaturdaySundaySpilloverCollision() {
    val sameDayOverlap = PktAvailabilityHelper.defaultEmptyWeek().map { day ->
      if (day.dayOfWeek == 1) {
        day.copy(
          isClosed = false,
          intervals = listOf(
            BusinessHourIntervalDto(opensAt = "11:00", closesAt = "16:00", sortOrder = 0),
            BusinessHourIntervalDto(opensAt = "15:30", closesAt = "22:00", sortOrder = 1),
          ),
        )
      } else day
    }
    assertTrue(
      PktAvailabilityHelper.validateWeeklySchedule(sameDayOverlap)?.contains("overlap", ignoreCase = true) == true,
    )

    val satToSunOverlap = PktAvailabilityHelper.defaultEmptyWeek().map { day ->
      when (day.dayOfWeek) {
        6 -> day.copy(
          isClosed = false,
          intervals = listOf(BusinessHourIntervalDto(opensAt = "19:00", closesAt = "03:00", isOvernight = true)),
        )
        0 -> day.copy(
          isClosed = false,
          intervals = listOf(BusinessHourIntervalDto(opensAt = "02:00", closesAt = "10:00")),
        )
        else -> day
      }
    }
    assertTrue(
      PktAvailabilityHelper.validateWeeklySchedule(satToSunOverlap)?.contains("overlap", ignoreCase = true) == true,
    )

    val identicalTimes = PktAvailabilityHelper.defaultEmptyWeek().map { day ->
      if (day.dayOfWeek == 2) {
        day.copy(isClosed = false, intervals = listOf(BusinessHourIntervalDto(opensAt = "11:00", closesAt = "11:00")))
      } else day
    }
    assertTrue(
      PktAvailabilityHelper.validateWeeklySchedule(identicalTimes)?.contains("cannot be the same", ignoreCase = true) == true,
    )
  }

  @Test
  fun pktFormatting_renders12HourAndKarachiOffsetCorrectly() {
    val label = PktAvailabilityHelper.formatIntervalLabel(
      BusinessHourIntervalDto(opensAt = "17:30", closesAt = "01:15", isOvernight = true),
    )
    assertEquals("5:30 PM – 1:15 AM (+1 day)", label)

    val formattedPkt = PktAvailabilityHelper.formatPktTimestamp("2026-04-10T18:00:00Z")
    assertTrue("Expected PKT 11:00 PM for 18:00 UTC, got: $formattedPkt", formattedPkt.contains("11:00 PM PKT"))
  }

  // ---- Repository + MockWebServer Tests ----

  @Test
  fun pushTokenAndNotificationCenterRpcs_serializeAndParseCorrectly() = runTest {
    server.enqueue(MockResponse().setResponseCode(200).setBody("""{"id":"tok-1","is_active":true}"""))
    val regResult = repo.registerDevicePushToken("fcm-token-abc", deviceId = "dev-123")
    assertTrue(regResult.isSuccess)
    val regReq = server.takeRequest()
    assertTrue(regReq.path!!.endsWith("rpc/register_device_push_token"))
    val regBody = regReq.body.readUtf8()
    assertTrue(regBody.contains("fcm-token-abc"))
    assertTrue(regBody.contains("ANDROID"))

    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
        {
          "unread_count": 2,
          "urgent_unread_count": 1,
          "items": [
            {
              "id": "notif-1",
              "title": "New Order BFC-9001",
              "body": "Prepaid Rs. 1,800 waiting verification",
              "type": "ADMIN_NEW_ORDER",
              "category": "ORDER",
              "priority": "URGENT",
              "is_read": false,
              "related_order_id": "ord-1",
              "action_payload": {"screen": "ORDERS", "order_code": "BFC-9001"},
              "created_at": "2026-04-10T18:00:00Z"
            }
          ],
          "unacknowledged_orders_count": 1,
          "availability_holds_count": 0
        }
        """.trimIndent(),
      ),
    )
    val center = repo.fetchNotificationCenter(category = "ORDER", unreadOnly = true).getOrThrow()
    val listReq = server.takeRequest()
    assertTrue(listReq.path!!.endsWith("rpc/list_my_notifications"))
    assertEquals(2, center.unreadCount)
    assertEquals(1, center.urgentUnreadCount)
    assertEquals("BFC-9001", center.notifications.first().actionOrderCode)
    assertEquals("URGENT", center.notifications.first().priority)

    server.enqueue(MockResponse().setResponseCode(200).setBody("true"))
    assertTrue(repo.markNotificationRead("notif-1").getOrThrow())
    val readReq = server.takeRequest()
    assertTrue(readReq.path!!.endsWith("rpc/mark_notification_read"))

    server.enqueue(MockResponse().setResponseCode(200).setBody("1"))
    assertEquals(1, repo.deactivateDevicePushToken("fcm-token-abc", "dev-123").getOrThrow())
    val deactReq = server.takeRequest()
    assertTrue(deactReq.path!!.endsWith("rpc/deactivate_device_push_token"))
  }

  @Test
  fun availabilityRpcs_andAdminDispatchReassignmentAndHold_parseAccurately() = runTest {
    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
        {
          "area_id": "area-f10",
          "area_name": "F-10 Markaz",
          "is_service_available": false,
          "reason": "ALL_CLOSED",
          "next_available_at": "2026-04-11T06:00:00Z",
          "timezone": "Asia/Karachi",
          "message": "Kitchens are closed right now. Opens at 11:00 AM PKT."
        }
        """.trimIndent(),
      ),
    )
    val pubAvail = repo.fetchPublicServiceAvailability("area-f10").getOrThrow()
    val pubReq = server.takeRequest()
    assertTrue(pubReq.path!!.endsWith("rpc/get_public_service_availability"))
    assertEquals(false, pubAvail.isServiceAvailable)
    assertEquals("ALL_CLOSED", pubAvail.reason)
    assertEquals("2026-04-11T06:00:00Z", pubAvail.nextAvailableAt)

    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
        {
          "merchant_id": "m-1",
          "merchant_name": "BFC F-10 Kitchen",
          "accepting_orders": true,
          "schedule_configured": true,
          "paused_until": "2026-04-10T18:30:00Z",
          "pause_reason": "Busy dinner rush",
          "timezone": "Asia/Karachi",
          "evaluation": {
            "is_available": false,
            "current_status": "PAUSED",
            "availability_reason": "Temporarily paused: Busy dinner rush",
            "next_open_at": "2026-04-10T18:30:00Z"
          },
          "weekly_schedule": [],
          "special_hours": [],
          "active_overrides": []
        }
        """.trimIndent(),
      ),
    )
    val paused = repo.setMerchantTemporaryPause(pauseMinutes = 30, reason = "Busy dinner rush").getOrThrow()
    val pauseReq = server.takeRequest()
    assertTrue(pauseReq.path!!.endsWith("rpc/set_merchant_temporary_pause"))
    assertEquals("PAUSED", paused.evaluation.currentStatus)
    val pauseReqBody = pauseReq.body.readUtf8()
    assertTrue(pauseReqBody.contains("\"p_pause_minutes\":30"))

    // Super Admin dispatch reassigned
    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
        {
          "dispatched": true,
          "reassigned": true,
          "status": "PLACED",
          "merchant_id": "m-2",
          "merchant_label": "BFC G-11 Partner",
          "old_merchant_id": "m-1",
          "message": "Reassigned to open backup kitchen BFC G-11 Partner"
        }
        """.trimIndent(),
      ),
    )
    val reassignedRes = adminRepo.approveAndDispatchOrder("ord-1", "Verified").getOrThrow()
    val dispatchReq1 = server.takeRequest()
    assertTrue(dispatchReq1.path!!.endsWith("rpc/admin_approve_and_dispatch_order"))
    assertTrue(reassignedRes.dispatched)
    assertTrue(reassignedRes.reassigned)
    assertEquals("m-2", reassignedRes.merchantId)

    // Super Admin dispatch held because all kitchens closed
    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
        {
          "dispatched": false,
          "reassigned": false,
          "status": "AWAITING_ADMIN_APPROVAL",
          "merchant_id": "m-1",
          "availability_hold_reason": "Original kitchen paused and no backup kitchen is open.",
          "next_available_at": "2026-04-11T06:00:00Z",
          "message": "Order placed on availability hold."
        }
        """.trimIndent(),
      ),
    )
    val heldRes = adminRepo.approveAndDispatchOrder("ord-2", "Retry dispatch").getOrThrow()
    val dispatchReq2 = server.takeRequest()
    assertTrue(dispatchReq2.path!!.endsWith("rpc/admin_approve_and_dispatch_order"))
    assertEquals(false, heldRes.dispatched)
    assertEquals("AWAITING_ADMIN_APPROVAL", heldRes.status)
    assertNotNull(heldRes.availabilityHoldReason)

    // Super Admin override RPC
    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
        {
          "merchant_id": "m-1",
          "merchant_name": "BFC F-10",
          "evaluation": {
            "is_available": false,
            "current_status": "FORCE_CLOSED",
            "availability_reason": "Maintenance",
            "override_type": "FORCE_CLOSED"
          }
        }
        """.trimIndent(),
      ),
    )
    val overrideRes = adminRepo.setMerchantAvailabilityOverride("m-1", "FORCE_CLOSED", 120, "Maintenance").getOrThrow()
    val overrideReq = server.takeRequest()
    assertTrue(overrideReq.path!!.endsWith("rpc/set_merchant_availability_override"))
    assertEquals("FORCE_CLOSED", overrideRes.evaluation.currentStatus)
  }

  // ---- Notification Helper & Deep Link Tests ----

  @Test
  fun notificationHelper_handlesMissingFirebaseSafely_createsChannels_andParsesDeepLinks() {
    BfcNotificationHelper.ensureChannels(context)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      val mgr = context.getSystemService(NotificationManager::class.java)
      assertNotNull(mgr.getNotificationChannel(BfcNotificationHelper.CHANNEL_MERCHANT_ORDERS))
      assertNotNull(mgr.getNotificationChannel(BfcNotificationHelper.CHANNEL_ADMIN_ALERTS))
      assertNotNull(mgr.getNotificationChannel(BfcNotificationHelper.CHANNEL_RIDER_OFFERS))
      assertNotNull(mgr.getNotificationChannel(BfcNotificationHelper.CHANNEL_CUSTOMER_UPDATES))
    }

    val intent = Intent().apply {
      putExtra(BfcNotificationHelper.EXTRA_NOTIFICATION_ID, "n-12")
      putExtra(BfcNotificationHelper.EXTRA_SCREEN, "ORDERS")
      putExtra(BfcNotificationHelper.EXTRA_ORDER_ID, "ord-12")
      putExtra(BfcNotificationHelper.EXTRA_ORDER_CODE, "BFC-1012")
    }
    val parsed: NotificationDeepLink? = BfcNotificationHelper.parseDeepLink(intent)
    assertEquals("n-12", parsed?.notificationId)
    assertEquals("ORDERS", parsed?.screen)
    assertEquals("BFC-1012", parsed?.orderCode)
    BfcNotificationHelper.clearDeepLinkExtras(intent)
    assertNull(BfcNotificationHelper.parseDeepLink(intent))
  }

  // ---- Compose UI Tests ----

  @Test
  fun checkoutScreen_showsClosedBannerAndDisablesPlaceOrderWhenServiceUnavailable() {
    val cart = listOf(
      CartItem(
        key = "pizza_tikka_FULL",
        productId = "pizza_tikka",
        name = "Chicken Tikka Pizza",
        visualKind = ProductVisualKind.PIZZA_TIKKA,
        size = ProductSizeOption.FULL,
        unitPricePkr = 1800,
        quantity = 1,
      ),
    )
    val state = BfcUiState(
      cartItems = cart,
      savedAddresses = listOf(SavedAddress("a1", "Home", "House 1", "F-10 Markaz")),
      selectedAddressId = "a1",
      serviceAvailability = PublicServiceAvailabilityDto(
        areaId = "area-f10",
        areaName = "F-10 Markaz",
        isServiceAvailable = false,
        reason = "ALL_CLOSED",
        nextAvailableAt = "2026-04-11T06:00:00Z",
        message = "All partner kitchens in F-10 Markaz are currently closed.",
      ),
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

    composeTestRule.onNodeWithTag("checkout_service_unavailable_card").assertIsDisplayed()
    composeTestRule.onNodeWithText("Kitchens Currently Closed").assertIsDisplayed()
    composeTestRule.onNodeWithTag("place_order_button").assertIsNotEnabled()
  }

  @Test
  fun merchantAvailabilityScreen_rendersLiveStatusAndTriggersQuickPause() {
    var pausedArgs: Pair<Int, String>? = null
    val state = BfcUiState(
      merchantAvailability = MerchantAvailabilityStateDto(
        merchantId = "m-1",
        merchantName = "BFC F-10",
        acceptingOrders = true,
        scheduleConfigured = true,
        evaluation = AvailabilityEvaluationDto(
          isAvailable = true,
          currentStatus = "OPEN",
          availabilityReason = "Open until 11:00 PM PKT",
        ),
        weeklySchedule = PktAvailabilityHelper.defaultEmptyWeek(),
      ),
    )

    composeTestRule.setContent {
      BfcTheme {
        MerchantAvailabilityScreen(
          uiState = state,
          onBack = {},
          onRefresh = {},
          onSaveWeeklySchedule = {},
          onCopyDaySchedule = { _, _ -> },
          onSetAcceptingOrders = {},
          onPauseOrders = { mins, reason -> pausedArgs = mins to reason },
          onResumeOrders = {},
          onUpsertSpecialHours = { _, _, _, _, _, _ -> },
          onDeleteSpecialHours = {},
        )
      }
    }
    composeTestRule.waitForIdle()

    composeTestRule.onNodeWithTag("merchant_live_status_card").assertIsDisplayed()
    composeTestRule.onNodeWithTag("pause_15_button").performClick()
    composeTestRule.waitForIdle()

    assertEquals(15, pausedArgs?.first)
  }

  @Test
  fun notificationCenterDialog_adminEscalationCheckAndItemClickWork() {
    var escalationChecked = false
    var clickedNotifId: String? = null

    val sampleNotifs = listOf(
      AppNotification(
        id = "n-1",
        title = "Unacknowledged Dispatch #BFC-5501",
        body = "Merchant has not accepted order within 5 minutes.",
        timeAgo = "Just now",
        isUnread = true,
        type = "MERCHANT_ORDER_UNACKNOWLEDGED",
        category = "ALERT",
        priority = "URGENT",
        actionScreen = "ORDERS",
        actionOrderCode = "BFC-5501",
      ),
    )

    composeTestRule.setContent {
      BfcTheme {
        NotificationCenterDialog(
          title = "Super Admin Notification Center",
          notifications = sampleNotifs,
          unreadCount = 1,
          urgentCount = 1,
          selectedCategory = "ALL",
          unreadOnly = false,
          isLoading = false,
          isSuperAdmin = true,
          unacknowledgedOrdersCount = 1,
          availabilityHoldsCount = 0,
          awaitingPaymentCount = 2,
          awaitingApprovalCount = 1,
          onSelectCategory = {},
          onToggleUnreadOnly = {},
          onMarkAllRead = {},
          onRunEscalationCheck = { escalationChecked = true },
          onNotificationClick = { clickedNotifId = it.id },
          onDismiss = {},
        )
      }
    }
    composeTestRule.waitForIdle()

    composeTestRule.onNodeWithTag("notification_center_dialog").assertIsDisplayed()
    composeTestRule.onNodeWithTag("check_unack_orders_button").performClick()
    composeTestRule.waitForIdle()
    assertTrue(escalationChecked)

    composeTestRule.onNodeWithTag("notification_item_n-1").performClick()
    composeTestRule.waitForIdle()
    assertEquals("n-1", clickedNotifId)
  }
}
