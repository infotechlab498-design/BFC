package com.example

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.unit.dp
import android.content.Intent
import com.example.data.supabase.AdminSection
import com.example.data.supabase.RpcAdminAddReviewNoteRequest
import com.example.data.supabase.RpcAdminIssueMerchantInstructionRequest
import com.example.data.supabase.RpcAdminListReviewsRequest
import com.example.data.supabase.RpcAdminUpdateReviewStatusRequest
import com.example.data.supabase.RpcMerchantRespondInstructionRequest
import com.example.data.supabase.RpcReviewIdRequest
import com.example.data.supabase.RpcSubmitCustomerReviewRequest
import com.example.data.supabase.SupabaseApiService
import com.example.data.supabase.toDomain
import com.example.notifications.BfcNotificationHelper
import com.example.notifications.NotificationDeepLink
import com.example.presentation.state.BfcViewModel
import com.example.domain.model.AdminCustomerReviewRow
import com.example.domain.model.CustomerAccount
import com.example.domain.model.CustomerReviewItem
import com.example.domain.model.InstructionStatus
import com.example.domain.model.MerchantImprovementInstruction
import com.example.domain.model.ReviewCategory
import com.example.domain.model.ReviewStatus
import com.example.domain.model.ReviewableMerchant
import com.example.domain.model.UserRole
import com.example.presentation.screens.CustomerReviewsScreen
import com.example.presentation.screens.HomeScreen
import com.example.presentation.screens.MerchantFeedbackTab
import com.example.presentation.screens.ProfileScreen
import com.example.presentation.screens.superadmin.SuperAdminCustomerReviewsContent
import com.example.presentation.state.BfcUiState
import com.example.ui.theme.BfcTheme
import com.squareup.moshi.Moshi
import com.squareup.moshi.kotlin.reflect.KotlinJsonAdapterFactory
import java.io.File
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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
class BfcPrivateCustomerReviewsTest {

  @get:Rule
  val composeTestRule = createComposeRule()

  private lateinit var mockWebServer: MockWebServer
  private lateinit var api: SupabaseApiService

  @Before
  fun setUp() {
    mockWebServer = MockWebServer()
    mockWebServer.start()
    val moshi = Moshi.Builder().addLast(KotlinJsonAdapterFactory()).build()
    api = Retrofit.Builder()
      .baseUrl(mockWebServer.url("/"))
      .addConverterFactory(MoshiConverterFactory.create(moshi))
      .build()
      .create(SupabaseApiService::class.java)
  }

  @After
  fun tearDown() {
    mockWebServer.shutdown()
  }

  // ---- Privacy Model & Field Isolation Tests ----

  @Test
  fun domainModels_enforceStrictPrivacyBoundaries() {
    val customerFields = CustomerReviewItem::class.java.declaredFields.map { it.name.lowercase() }
    assertFalse(customerFields.any { it.contains("note") })
    assertFalse(customerFields.any { it.contains("instruction") })
    assertFalse(customerFields.any { it.contains("admin") })

    val merchantFields = MerchantImprovementInstruction::class.java.declaredFields.map { it.name.lowercase() }
    assertFalse(merchantFields.any { it.contains("customer") })
    assertFalse(merchantFields.any { it.contains("phone") })
    assertFalse(merchantFields.any { it.contains("email") && it != "issuedbyemail" })
    assertFalse(merchantFields.any { it.contains("note") })
    assertFalse(merchantFields.any { it.contains("score") })
  }

  // ---- SQL Migration 015 RLS & Trigger Security Contract Tests ----

  @Test
  fun migration015_enforcesRlsNoDeleteAndSafeNotifications() {
    val sqlFile = File("../supabase/migrations/015_bfc_private_customer_reviews.sql")
      .takeIf { it.exists() }
      ?: File("supabase/migrations/015_bfc_private_customer_reviews.sql")
    assertTrue("Migration 015 SQL file must exist", sqlFile.exists())
    val sql = sqlFile.readText()

    // RLS enabled on all 5 dedicated tables
    listOf(
      "public.customer_reviews",
      "public.customer_review_status_history",
      "public.customer_review_internal_notes",
      "public.merchant_improvement_instructions",
      "public.merchant_improvement_responses",
    ).forEach { table ->
      assertTrue(
        "RLS must be enabled on $table",
        sql.contains("ALTER TABLE $table ENABLE ROW LEVEL SECURITY"),
      )
    }

    // No-delete immutability guard
    assertTrue(sql.contains("_prevent_review_delete"))
    assertTrue(sql.contains("_prevent_review_history_mutation"))

    // Additive notification CHECK constraints + safe helper reuse
    assertTrue(sql.contains("CUSTOMER_REVIEW"))
    assertTrue(sql.contains("MERCHANT_INSTRUCTION"))
    assertTrue(sql.contains("REVIEW_STATUS_UPDATE"))
    assertTrue(sql.contains("_emit_bfc_notification"))

    // Zero-trust RPC grants: revoked from PUBLIC and anon
    assertTrue(sql.contains("REVOKE ALL ON FUNCTION public.submit_customer_review"))
    assertTrue(sql.contains("REVOKE ALL ON FUNCTION public.admin_list_customer_reviews"))
    assertTrue(sql.contains("REVOKE ALL ON FUNCTION public.admin_add_customer_review_note"))
    assertTrue(sql.contains("REVOKE ALL ON FUNCTION public.admin_issue_merchant_instruction"))
    assertTrue(sql.contains("REVOKE ALL ON FUNCTION public.merchant_list_my_improvement_instructions"))
    assertTrue(sql.contains("REVOKE ALL ON FUNCTION public.merchant_respond_to_instruction"))

    // Customer isolation & no merchant direct SELECT policy on customer_reviews
    assertTrue(sql.contains("customer_id = auth.uid()"))
    assertFalse(sql.contains("merchant_read_customer_reviews"))

    // Internal notes strictly admin-only
    assertTrue(sql.contains("review_internal_notes_admin_select"))
    assertTrue(sql.contains("review_internal_notes_admin_insert"))
    assertFalse(sql.contains("customer_read_review_internal_notes"))
    assertFalse(sql.contains("merchant_read_review_internal_notes"))
  }

  // ---- MockWebServer RPC Contract Tests ----

  @Test
  fun rpcContracts_customerFlow_serializesCorrectPayloads() = runBlocking {
    mockWebServer.enqueue(
      MockResponse().setBody("""[{"id":"m-1","public_display_label":"BFC Partner Kitchen #1"}]""")
    )
    val merchants = api.getReviewableMerchants().map { it.toDomain() }
    val req1 = mockWebServer.takeRequest()
    assertEquals("/rest/v1/rpc/get_reviewable_merchants", req1.path)
    assertEquals(1, merchants.size)
    assertEquals("BFC Partner Kitchen #1", merchants.first().publicDisplayLabel)

    mockWebServer.enqueue(MockResponse().setBody("""{"id":"rev-1","status":"NEW"}"""))
    api.submitCustomerReview(
      RpcSubmitCustomerReviewRequest(
        merchantId = "m-1",
        category = ReviewCategory.FOOD_QUALITY.code,
        description = "Food arrived cold after waiting 45 minutes.",
        orderId = "ord-uuid-1",
        internalScore = 2,
      )
    )
    val req2 = mockWebServer.takeRequest()
    assertEquals("/rest/v1/rpc/submit_customer_review", req2.path)
    val body2 = req2.body.readUtf8()
    assertTrue(body2.contains("\"p_merchant_id\":\"m-1\""))
    assertTrue(body2.contains("\"p_category\":\"FOOD_QUALITY\""))
    assertTrue(body2.contains("\"p_order_id\":\"ord-uuid-1\""))
    assertTrue(body2.contains("\"p_internal_score\":2"))

    mockWebServer.enqueue(
      MockResponse().setBody(
        """[{
          "id":"rev-1",
          "merchant_id":"m-1",
          "merchant_display_label":"BFC Partner Kitchen #1",
          "order_code":"BFC-104",
          "category":"PACKAGING",
          "description":"Box seal was loose.",
          "internal_experience_score":3,
          "status":"UNDER_REVIEW",
          "created_label":"2026-12-28 14:00",
          "updated_label":"2026-12-28 14:15"
        }]"""
      )
    )
    val myReviews = api.listMyCustomerReviews().map { it.toDomain() }
    val req3 = mockWebServer.takeRequest()
    assertEquals("/rest/v1/rpc/list_my_customer_reviews", req3.path)
    assertEquals(ReviewCategory.PACKAGING, myReviews.first().category)
    assertEquals(ReviewStatus.UNDER_REVIEW, myReviews.first().status)
    assertEquals("BFC-104", myReviews.first().orderCode)
  }

  @Test
  fun rpcContracts_superAdminAndMerchantFlows_serializeCorrectPayloads() = runBlocking {
    mockWebServer.enqueue(
      MockResponse().setBody(
        """[{
          "id":"rev-9",
          "merchant_id":"m-2",
          "merchant_name":"Kitchen Beta",
          "merchant_display_label":"BFC Partner Kitchen #2",
          "customer_id":"cust-a",
          "customer_name":"Ali Raza",
          "customer_phone":"03001234567",
          "customer_email":"ali@example.com",
          "category":"SERVICE_BEHAVIOUR",
          "description":"Staff was unhelpful.",
          "internal_experience_score":1,
          "status":"NEW",
          "notes_count":1,
          "instructions_count":0,
          "created_label":"2026-12-28 12:00",
          "updated_label":"2026-12-28 12:00"
        }]"""
      )
    )
    val adminRows = api.adminListCustomerReviews(
      RpcAdminListReviewsRequest(
        merchantId = "m-2",
        category = "SERVICE_BEHAVIOUR",
        status = "NEW",
        startIso = "2026-12-01T00:00:00Z",
        endIso = "2026-12-31T23:59:59Z",
      )
    ).map { it.toDomain() }
    val listReq = mockWebServer.takeRequest()
    assertEquals("/rest/v1/rpc/admin_list_customer_reviews", listReq.path)
    val listBody = listReq.body.readUtf8()
    assertTrue(listBody.contains("\"p_merchant_id\":\"m-2\""))
    assertTrue(listBody.contains("\"p_category\":\"SERVICE_BEHAVIOUR\""))
    assertEquals("Kitchen Beta", adminRows.first().merchantName)

    mockWebServer.enqueue(
      MockResponse().setBody(
        """{
          "id":"rev-9",
          "merchant_id":"m-2",
          "merchant_name":"Kitchen Beta",
          "merchant_display_label":"BFC Partner Kitchen #2",
          "customer_id":"cust-a",
          "customer_name":"Ali Raza",
          "category":"SERVICE_BEHAVIOUR",
          "description":"Staff was unhelpful.",
          "status":"UNDER_REVIEW",
          "internal_notes":[{"id":"n-1","author_email":"admin@bfcpak.com","note_text":"Verify shift log.","created_label":"2026-12-28 12:30"}],
          "status_history":[{"id":"h-1","old_status":"NEW","new_status":"UNDER_REVIEW","changed_by_role":"SUPER_ADMIN","changed_by_email":"admin@bfcpak.com","reason":"Review started","created_label":"2026-12-28 12:20"}],
          "instructions":[]
        }"""
      )
    )
    val detail = api.adminGetCustomerReviewDetail(RpcReviewIdRequest("rev-9")).toDomain()
    assertEquals("/rest/v1/rpc/admin_get_customer_review_detail", mockWebServer.takeRequest().path)
    assertEquals("Verify shift log.", detail.internalNotes.single().noteText)
    assertEquals("UNDER_REVIEW", detail.statusHistory.single().newStatus)

    mockWebServer.enqueue(MockResponse().setBody("""{"status":"UNDER_REVIEW"}"""))
    api.adminUpdateCustomerReviewStatus(
      RpcAdminUpdateReviewStatusRequest("rev-9", "UNDER_REVIEW", "Investigating complaint")
    )
    val stReq = mockWebServer.takeRequest()
    assertEquals("/rest/v1/rpc/admin_update_customer_review_status", stReq.path)
    assertTrue(stReq.body.readUtf8().contains("\"p_new_status\":\"UNDER_REVIEW\""))

    mockWebServer.enqueue(MockResponse().setBody("""{"id":"n-2"}"""))
    api.adminAddCustomerReviewNote(RpcAdminAddReviewNoteRequest("rev-9", "Internal follow-up required."))
    val noteReq = mockWebServer.takeRequest()
    assertEquals("/rest/v1/rpc/admin_add_customer_review_note", noteReq.path)
    assertTrue(noteReq.body.readUtf8().contains("Internal follow-up required."))

    mockWebServer.enqueue(MockResponse().setBody("""{"id":"inst-1"}"""))
    api.adminIssueMerchantInstruction(
      RpcAdminIssueMerchantInstructionRequest(
        reviewId = "rev-9",
        title = "Service Etiquette Coaching",
        body = "Conduct briefing with front-counter staff.",
        sharedFeedbackExcerpt = "Customer reported unhelpful counter interaction.",
      )
    )
    val instReq = mockWebServer.takeRequest()
    assertEquals("/rest/v1/rpc/admin_issue_merchant_instruction", instReq.path)
    assertTrue(instReq.body.readUtf8().contains("\"p_shared_feedback_excerpt\""))

    mockWebServer.enqueue(
      MockResponse().setBody(
        """[{
          "id":"inst-1",
          "instruction_title":"Service Etiquette Coaching",
          "instruction_body":"Conduct briefing with front-counter staff.",
          "shared_feedback_excerpt":"Customer reported unhelpful counter interaction.",
          "category":"SERVICE_BEHAVIOUR",
          "status":"ISSUED",
          "issued_by_email":"admin@bfcpak.com",
          "issued_label":"2026-12-28 13:00",
          "responses":[]
        }]"""
      )
    )
    val merchantInstructions = api.merchantListMyImprovementInstructions().map { it.toDomain() }
    assertEquals("/rest/v1/rpc/merchant_list_my_improvement_instructions", mockWebServer.takeRequest().path)
    assertEquals(InstructionStatus.ISSUED, merchantInstructions.single().status)
    assertNull(merchantInstructions.single().orderCode)

    mockWebServer.enqueue(MockResponse().setBody("""{"status":"COMPLETED"}"""))
    api.merchantRespondToInstruction(
      RpcMerchantRespondInstructionRequest("inst-1", "COMPLETED", "Staff briefing completed on 28 Dec.")
    )
    val respReq = mockWebServer.takeRequest()
    assertEquals("/rest/v1/rpc/merchant_respond_to_instruction", respReq.path)
    assertTrue(respReq.body.readUtf8().contains("\"p_status\":\"COMPLETED\""))
  }

  // ---- Robolectric Compose UI Tests ----

  @Test
  fun profileScreen_displaysCustomerReviewsMenuRowAndTriggersCallback() {
    var clicked = false
    val state = BfcUiState(
      customerAccount = CustomerAccount("Test User", "user@bfcpak.com", "03001112222", UserRole.CUSTOMER),
    )
    composeTestRule.setContent {
      BfcTheme {
        ProfileScreen(
          uiState = state,
          onBack = {},
          onLoginClick = {},
          onOrdersClick = {},
          onCustomerReviewsClick = { clicked = true },
          onOpenLocationSheet = {},
          onOpenSupportMessage = {},
          onOpenBlueprintDialog = {},
          onLogoutClick = {},
        )
      }
    }
    composeTestRule.onNodeWithTag("profile_customer_reviews_row").performScrollTo().assertIsDisplayed().performClick()
    assertTrue(clicked)
  }

  @Test
  fun customerReviewsScreen_rendersPrivacyNoticeCategoriesAndHistoryWithoutInternalNotes() {
    val state = BfcUiState(
      customerAccount = CustomerAccount("Ali", "ali@bfcpak.com", "03001234567", UserRole.CUSTOMER),
      reviewableMerchants = listOf(ReviewableMerchant("m-1", "BFC Partner Kitchen #1")),
      myCustomerReviews = listOf(
        CustomerReviewItem(
          id = "rev-1",
          merchantId = "m-1",
          merchantDisplayLabel = "BFC Partner Kitchen #1",
          orderCode = "BFC-101",
          category = ReviewCategory.FOOD_QUALITY,
          description = "Fries were slightly soggy.",
          internalExperienceScore = 3,
          status = ReviewStatus.UNDER_REVIEW,
          createdLabel = "2026-12-28 10:00",
          updatedLabel = "2026-12-28 10:30",
        )
      ),
      reviewSuccessMessage = "Your private feedback has been submitted securely to BFC.",
    )
    composeTestRule.setContent {
      BfcTheme {
        CustomerReviewsScreen(
          uiState = state,
          onBack = {},
          onLoginClick = {},
          onRefresh = {},
          onSubmitReview = { _, _, _, _, _, _ -> },
        )
      }
    }

    composeTestRule.onNodeWithTag("customer_reviews_screen").assertIsDisplayed()
    composeTestRule.onNodeWithTag("review_success_banner").assertIsDisplayed()
    composeTestRule.onNodeWithTag("review_category_food_quality").assertIsDisplayed()
    composeTestRule.onNodeWithTag("review_category_general_suggestion").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithTag("review_description_input").performScrollTo().assertIsDisplayed()

    composeTestRule.onNode(hasScrollToIndexAction()).performScrollToIndex(0)
    composeTestRule.onNodeWithTag("customer_reviews_tab_1").performScrollTo().performClick()
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("customer_review_card_rev-1").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithText("Fries were slightly soggy.").assertIsDisplayed()
    composeTestRule.onNodeWithText("Under Review").assertIsDisplayed()
  }

  @Test
  fun superAdminReviews_groupsByMerchantAndExposesFilterControls() {
    val rows = listOf(
      AdminCustomerReviewRow(
        id = "rev-1",
        merchantId = "m-1",
        merchantName = "Kitchen Alpha",
        merchantDisplayLabel = "Kitchen #1",
        customerId = "c-1",
        customerName = "Ali",
        customerPhone = "03001112222",
        customerEmail = "ali@example.com",
        orderId = null,
        orderCode = "BFC-101",
        category = ReviewCategory.PACKAGING,
        description = "Loose lid on drink.",
        internalExperienceScore = 2,
        status = ReviewStatus.NEW,
        notesCount = 1,
        instructionsCount = 0,
        latestInstructionStatus = null,
        createdLabel = "2026-12-28 09:00",
        updatedLabel = "2026-12-28 09:00",
      )
    )
    composeTestRule.setContent {
      BfcTheme {
        SuperAdminCustomerReviewsContent(
          reviews = rows,
          merchantOptions = listOf("m-1" to "Kitchen Alpha", "m-2" to "Kitchen Beta"),
          selectedMerchantId = "ALL",
          selectedCategory = "ALL",
          selectedStatus = "ALL",
          selectedDateFilter = null,
          activeDetail = null,
          isBusy = false,
          onFilterChange = { _, _, _, _ -> },
          onOpenDetail = {},
          onCloseDetail = {},
          onUpdateStatus = { _, _, _, _ -> },
          onAddInternalNote = { _, _, _ -> },
          onIssueInstruction = { _, _, _, _, _ -> },
          onRefresh = {},
        )
      }
    }

    composeTestRule.onNodeWithTag("admin_customer_reviews_screen").assertIsDisplayed()
    composeTestRule.onNodeWithTag("admin_review_merchant_m-1").assertIsDisplayed()
    composeTestRule.onNodeWithTag("admin_customer_reviews_screen")
      .performScrollToNode(hasTestTag("admin_review_card_rev-1"))
    composeTestRule.onNodeWithTag("manage_review_rev-1").assertIsDisplayed()
  }

  @Test
  fun merchantFeedbackTab_showsOwnInstructionAndRespondButtonOnly() {
    val instructions = listOf(
      MerchantImprovementInstruction(
        id = "inst-1",
        reviewId = "rev-1",
        merchantId = "m-1",
        instructionTitle = "Double-seal beverages",
        instructionBody = "Use tamper tape on all cold drink lids.",
        sharedFeedbackExcerpt = "Customer reported a loose drink lid.",
        category = ReviewCategory.PACKAGING,
        orderCode = "BFC-101",
        status = InstructionStatus.ISSUED,
        issuedByEmail = "admin@bfcpak.com",
        issuedLabel = "2026-12-28 11:00",
        updatedLabel = "2026-12-28 11:00",
        responses = emptyList(),
      )
    )
    composeTestRule.setContent {
      BfcTheme {
        MerchantFeedbackTab(
          instructions = instructions,
          isLoading = false,
          errorMessage = null,
          horizontalPadding = 16.dp,
          onRefresh = {},
          onRespond = { _, _, _, _ -> },
        )
      }
    }

    composeTestRule.onNodeWithTag("merchant_feedback_tab").assertIsDisplayed()
    composeTestRule.onNodeWithText("Double-seal beverages").assertIsDisplayed()
    composeTestRule.onNodeWithText("Customer reported a loose drink lid.").assertIsDisplayed()
    composeTestRule.onNodeWithTag("respond_instruction_button_inst-1").assertIsDisplayed()
    composeTestRule.onNodeWithText("Internal Notes").assertDoesNotExist()
  }

  @Test
  fun homeScreen_exposesNoPublicCustomerReviewsOrReviewCounts() {
    composeTestRule.setContent {
      BfcTheme {
        HomeScreen(
          uiState = BfcUiState(),
          onLocationClick = {},
          onNotificationsClick = {},
          onCartClick = {},
          onSearchClick = {},
          onCategoryClick = {},
          onSeeAllCategories = {},
          onSeeAllOffers = {},
          onSeeAllProducts = {},
          onOfferClick = {},
          onProductClick = {},
          onQuickAddProduct = {},
        )
      }
    }
    composeTestRule.onNodeWithText("Customer Reviews", substring = true, ignoreCase = true).assertDoesNotExist()
    composeTestRule.onNodeWithText("Public Reviews", substring = true, ignoreCase = true).assertDoesNotExist()
    composeTestRule.onNodeWithText("Leave a Review", substring = true, ignoreCase = true).assertDoesNotExist()
  }

  // ---- Migration 016: Deep-Link & Intent Parsing Tests ----

  @Test
  fun resolveAdminDeepLinkSection_routesReviewsPaymentsPricingApprovalsAndOrders() {
    assertEquals(
      AdminSection.CUSTOMER_REVIEWS,
      resolveAdminDeepLinkSection(screen = "ADMIN_CUSTOMER_REVIEWS"),
    )
    assertEquals(
      AdminSection.CUSTOMER_REVIEWS,
      resolveAdminDeepLinkSection(screen = null, type = "CUSTOMER_REVIEW"),
    )
    assertEquals(
      AdminSection.CUSTOMER_REVIEWS,
      resolveAdminDeepLinkSection(screen = null, category = "MERCHANT_INSTRUCTION"),
    )
    assertEquals(
      AdminSection.PAYMENT_MANAGEMENT,
      resolveAdminDeepLinkSection(screen = "SUPER_ADMIN_PAYMENT_MANAGEMENT"),
    )
    assertEquals(
      AdminSection.PAYMENT_MANAGEMENT,
      resolveAdminDeepLinkSection(screen = null, type = "PAYMENT_PROOF_SUBMITTED"),
    )
    assertEquals(
      AdminSection.PLATFORM_PRICING,
      resolveAdminDeepLinkSection(screen = "SUPER_ADMIN_PLATFORM_PRICING"),
    )
    assertEquals(
      AdminSection.DEAL_APPROVALS,
      resolveAdminDeepLinkSection(screen = "DEAL_APPROVAL"),
    )
    assertEquals(
      AdminSection.PRICE_APPROVALS,
      resolveAdminDeepLinkSection(screen = "PRICE_APPROVAL"),
    )
    assertEquals(
      AdminSection.ORDERS,
      resolveAdminDeepLinkSection(screen = "SUPER_ADMIN_ORDERS"),
    )
    assertEquals(
      AdminSection.ORDERS,
      resolveAdminDeepLinkSection(screen = null, type = null, category = null),
    )
  }

  @Test
  fun parseDeepLink_extractsAndClearsExtrasForColdAndWarmStart() {
    val intent = Intent().apply {
      putExtra(BfcNotificationHelper.EXTRA_NOTIFICATION_ID, "notif-42")
      putExtra(BfcNotificationHelper.EXTRA_SCREEN, "ADMIN_CUSTOMER_REVIEWS")
      putExtra(BfcNotificationHelper.EXTRA_ORDER_ID, "ord-99")
      putExtra(BfcNotificationHelper.EXTRA_ORDER_CODE, "BFC-099")
    }
    val link = BfcNotificationHelper.parseDeepLink(intent)
    assertEquals("notif-42", link?.notificationId)
    assertEquals("ADMIN_CUSTOMER_REVIEWS", link?.screen)
    assertEquals("ord-99", link?.orderId)
    assertEquals("BFC-099", link?.orderCode)

    BfcNotificationHelper.clearDeepLinkExtras(intent)
    assertNull(BfcNotificationHelper.parseDeepLink(intent))
  }

  @Test
  fun selectMerchantTab_updatesAndClampsTabIndex() {
    val vm = BfcViewModel()
    vm.selectMerchantTab(4)
    assertEquals(4, vm.uiState.value.merchantSelectedTab)
    vm.selectMerchantTab(99)
    assertEquals(4, vm.uiState.value.merchantSelectedTab)
    vm.selectMerchantTab(-3)
    assertEquals(0, vm.uiState.value.merchantSelectedTab)
    vm.handleNotificationDeepLink(NotificationDeepLink(screen = "MERCHANT_FEEDBACK"))
    // Guest/unauthenticated user stays at 0 because role is null
    assertEquals(0, vm.uiState.value.merchantSelectedTab)
  }
}
