package com.example

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import com.example.data.supabase.RpcAdminMerchantChargeHistoryRequest
import com.example.data.supabase.RpcAdminRejectPrepaidPaymentRequest
import com.example.data.supabase.RpcAdminUpsertMerchantChargeRequest
import com.example.data.supabase.RpcAdminUpsertPaymentAccountRequest
import com.example.data.supabase.RpcSubmitCustomerPaymentProofRequest
import com.example.data.supabase.SupabaseApiService
import com.example.data.supabase.SupabaseBfcRepository
import com.example.data.supabase.toDomain
import com.example.domain.model.AdminPaymentAccount
import com.example.domain.model.CustomerOrder
import com.example.domain.model.MerchantChargeCalculator
import com.example.domain.model.MerchantPlatformChargeRow
import com.example.domain.model.OrderStatus
import com.example.domain.model.PrepaidPaymentSubmission
import com.example.domain.model.PublicPaymentAccount
import com.example.presentation.screens.BfcReceivingAccountsCard
import com.example.presentation.screens.OrderConfirmationScreen
import com.example.presentation.screens.superadmin.SuperAdminMerchantChargesContent
import com.example.presentation.screens.superadmin.SuperAdminPaymentManagementContent
import com.example.presentation.state.BfcViewModel
import com.example.ui.theme.BfcTheme
import com.squareup.moshi.Moshi
import com.squareup.moshi.kotlin.reflect.KotlinJsonAdapterFactory
import java.math.BigDecimal
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.RecordedRequest
import org.junit.Assert.assertFalse
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import retrofit2.Retrofit
import retrofit2.converter.moshi.MoshiConverterFactory

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class BfcPhase15PaymentsAndMerchantChargesTest {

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

  // ---- Merchant-Specific Platform Charge Math Tests ----

  @Test
  fun merchantCharge_supportsDistinctRatesAndNewMerchantDefault() {
    val rates = mapOf(
      "m-a" to BigDecimal("15.00"),
      "m-b" to BigDecimal("10.00"),
      "m-c" to BigDecimal("20.00"),
      "m-d" to BigDecimal("5.00"),
    )
    val base = BigDecimal("1000.00")

    assertEquals(BigDecimal("1150.00"), MerchantChargeCalculator.calculateCustomerPrice("m-a", base, rates))
    assertEquals(BigDecimal("1100.00"), MerchantChargeCalculator.calculateCustomerPrice("m-b", base, rates))
    assertEquals(BigDecimal("1200.00"), MerchantChargeCalculator.calculateCustomerPrice("m-c", base, rates))
    assertEquals(BigDecimal("1050.00"), MerchantChargeCalculator.calculateCustomerPrice("m-d", base, rates))

    // Unassigned new merchant falls back strictly to 15.00%
    assertEquals(BigDecimal("15.00"), MerchantChargeCalculator.resolveEffectivePercent("m-new", rates))
    assertEquals(BigDecimal("150.00"), MerchantChargeCalculator.calculatePlatformCharge("m-new", base, rates))
    assertEquals(BigDecimal("1150.00"), MerchantChargeCalculator.calculateCustomerPrice("m-new", base, rates))
  }

  @Test
  fun merchantCharge_changingOneMerchantLeavesOthersUnaffected() {
    val initial = mapOf(
      "m-a" to BigDecimal("15.00"),
      "m-b" to BigDecimal("10.00"),
    )
    val updated = initial + ("m-a" to BigDecimal("22.50"))

    assertEquals(BigDecimal("1225.00"), MerchantChargeCalculator.calculateCustomerPrice("m-a", BigDecimal("1000.00"), updated))
    assertEquals(BigDecimal("1100.00"), MerchantChargeCalculator.calculateCustomerPrice("m-b", BigDecimal("1000.00"), updated))
  }

  @Test
  fun merchantCharge_independentDealBaseNoDoubleMarkupAndHalfUpRounding() {
    val rates = mapOf("m-deal" to BigDecimal("12.50"))
    // Independent bundle base price (NOT sum of items)
    val dealBase = BigDecimal("1999.50")
    val charge = MerchantChargeCalculator.calculatePlatformCharge("m-deal", dealBase, rates)
    val custPrice = MerchantChargeCalculator.calculateCustomerPrice("m-deal", dealBase, rates)

    assertEquals(BigDecimal("249.94"), charge)
    assertEquals(BigDecimal("2249.44"), custPrice)
    // Verify charge + base == customer price exactly (no double markup)
    assertEquals(dealBase.add(charge), custPrice)
  }

  // ---- MockWebServer Contract Tests ----

  @Test
  fun api_getEnabledPaymentAccounts_mapsPublicFieldsOnly() = runBlocking {
    mockWebServer.enqueue(
      MockResponse().setBody(
        """
        [
          {
            "provider": "JAZZCASH",
            "display_name": "JazzCash",
            "account_title": "BFC Foods Pvt Ltd",
            "account_number": "0300-0000001",
            "qr_image_url": null,
            "instructions": "Include order code in memo."
          }
        ]
        """.trimIndent(),
      ),
    )

    val accounts = api.getEnabledPaymentAccounts().map { it.toDomain() }
    assertEquals(1, accounts.size)
    assertEquals("JAZZCASH", accounts.first().provider)
    assertEquals("BFC Foods Pvt Ltd", accounts.first().accountTitle)
    assertEquals("0300-0000001", accounts.first().accountNumber)
  }

  @Test
  fun api_submitCustomerPaymentProof_sendsExpectedRpcPayload() = runBlocking {
    mockWebServer.enqueue(MockResponse().setBody("{}"))
    api.submitCustomerPaymentProof(
      RpcSubmitCustomerPaymentProofRequest(
        orderId = "ord-123",
        provider = "EASYPAISA",
        transactionReference = "TID-99887766",
        evidencePath = "payment-evidence/u1/receipt.png",
      ),
    )
    val req = mockWebServer.takeRequest()
    val body = req.body.readUtf8()
    assertTrue(req.path!!.contains("submit_customer_payment_proof"))
    assertTrue(body.contains("\"p_order_id\":\"ord-123\""))
    assertTrue(body.contains("\"p_provider\":\"EASYPAISA\""))
    assertTrue(body.contains("\"p_transaction_reference\":\"TID-99887766\""))
    assertTrue(body.contains("\"p_evidence_path\":\"payment-evidence/u1/receipt.png\""))
  }

  @Test
  fun api_adminUpsertPaymentAccountAndRejectPrepaidPayment_contracts() = runBlocking {
    mockWebServer.enqueue(MockResponse().setBody("{}"))
    api.adminUpsertPaymentAccount(
      RpcAdminUpsertPaymentAccountRequest(
        id = "NAYAPAY",
        accountTitle = "BFC Platform",
        accountNumber = "0311-1112223",
        qrImageUrl = "https://example.com/qr.png",
        instructions = "Transfer exact PKR",
        isEnabled = true,
        reason = "Enable NayaPay receiving account",
      ),
    )
    val upsertBody = mockWebServer.takeRequest().body.readUtf8()
    assertTrue(upsertBody.contains("\"p_id\":\"NAYAPAY\""))
    assertTrue(upsertBody.contains("\"p_is_enabled\":true"))
    assertTrue(upsertBody.contains("\"p_reason\":\"Enable NayaPay receiving account\""))

    mockWebServer.enqueue(MockResponse().setBody("{}"))
    api.adminRejectPrepaidPayment(
      RpcAdminRejectPrepaidPaymentRequest(orderId = "ord-456", reason = "Reference not found in statement"),
    )
    val rejectBody = mockWebServer.takeRequest().body.readUtf8()
    assertTrue(rejectBody.contains("\"p_order_id\":\"ord-456\""))
    assertTrue(rejectBody.contains("\"p_reason\":\"Reference not found in statement\""))
  }

  @Test
  fun api_adminMerchantPlatformCharges_listUpsertHistoryContracts() = runBlocking {
    mockWebServer.enqueue(
      MockResponse().setBody(
        """
        [
          {
            "merchant_id": "m-1",
            "merchant_name": "Spice Hub",
            "merchant_status": "ACTIVE",
            "effective_charge_percent": 10.0,
            "version": 2,
            "effective_from_label": "2026-12-01 00:00",
            "updated_by_email": "admin@bfcpak.com",
            "reason": "Partner launch rate",
            "products_count": 12,
            "deals_count": 3,
            "pending_products_count": 1,
            "pending_deals_count": 1
          }
        ]
        """.trimIndent(),
      ),
    )
    val rows = api.adminListMerchantPlatformCharges().map { it.toDomain() }
    assertEquals(1, rows.size)
    assertEquals(BigDecimal("10.00"), rows.first().effectiveChargePercent)
    assertEquals(12, rows.first().productsCount)
    assertTrue(mockWebServer.takeRequest().path!!.contains("admin_list_merchant_platform_charges"))

    mockWebServer.enqueue(MockResponse().setBody("{}"))
    api.adminUpsertMerchantPlatformCharge(
      RpcAdminUpsertMerchantChargeRequest(
        merchantId = "m-1",
        chargePercent = 18.5,
        reason = "Updated tier",
        effectiveFromIso = "2027-01-01T00:00:00Z",
      ),
    )
    val upsertBody = mockWebServer.takeRequest().body.readUtf8()
    assertTrue(upsertBody.contains("\"p_merchant_id\":\"m-1\""))
    assertTrue(upsertBody.contains("\"p_charge_percent\":18.5"))

    mockWebServer.enqueue(MockResponse().setBody("[]"))
    api.adminGetMerchantPlatformChargeHistory(RpcAdminMerchantChargeHistoryRequest("m-1", 20))
    val histBody = mockWebServer.takeRequest().body.readUtf8()
    assertTrue(histBody.contains("\"p_merchant_id\":\"m-1\""))
  }

  // ---- Robolectric Compose UI Tests ----

  @Test
  fun paymentManagementUi_rendersAccountsAndVerificationsTab() {
    val accounts = listOf(
      AdminPaymentAccount("JAZZCASH", "JazzCash", "BFC Ops", "0300-1111111", null, "Send exact PKR", true, 2, "admin@bfcpak.com", "Today"),
      AdminPaymentAccount("EASYPAISA", "Easypaisa", "", "", null, "", false, 1, "system", "—"),
      AdminPaymentAccount("NAYAPAY", "NayaPay", "", "", null, "", false, 1, "system", "—"),
    )
    val subs = listOf(
      PrepaidPaymentSubmission(
        paymentId = "pay-1",
        orderId = "ord-1",
        orderCode = "BFC-9001",
        customerId = "cust-1",
        customerName = "Ayesha Khan",
        customerPhone = "0321-5550199",
        provider = "JAZZCASH",
        accountTitleSnapshot = "BFC Ops",
        accountNumberSnapshot = "0300-1111111",
        amountExpectedPkr = 1450,
        amountCollectedPkr = 0,
        transactionReference = "JC-776655",
        paymentEvidencePath = "payment-evidence/cust-1/slip.jpg",
        status = "PENDING_VERIFICATION",
        rejectionReason = null,
        submittedLabel = "2026-12-28 05:00",
      ),
    )

    composeTestRule.setContent {
      BfcTheme {
        SuperAdminPaymentManagementContent(
          accounts = accounts,
          accountHistory = emptyList(),
          submissions = subs,
          submissionFilter = "PENDING_VERIFICATION",
          isBusy = false,
          onFilterChange = {},
          onUpsertAccount = { _, _ -> },
          onVerifySubmission = { _, _, _, _, _ -> },
          onRejectSubmission = { _, _, _ -> },
          onRefresh = {},
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("payment_account_card_jazzcash").assertIsDisplayed()
    composeTestRule.onNodeWithTag("admin_payment_management_screen")
      .performScrollToNode(hasTestTag("payment_account_card_easypaisa"))
    composeTestRule.onNodeWithTag("payment_account_card_easypaisa").assertIsDisplayed()
    composeTestRule.onNodeWithTag("admin_payment_management_screen")
      .performScrollToNode(hasTestTag("payment_tab_verifications"))
    composeTestRule.onNodeWithTag("payment_tab_verifications").performClick()
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("admin_payment_management_screen")
      .performScrollToNode(hasTestTag("prepaid_submission_card_BFC-9001"))
    composeTestRule.onNodeWithText("Order #BFC-9001").assertIsDisplayed()
    composeTestRule.onNodeWithText("Submitted TID/Ref: JC-776655").assertIsDisplayed()
    composeTestRule.onNodeWithTag("verify_submission_BFC-9001").assertIsDisplayed()
    composeTestRule.onNodeWithTag("reject_submission_BFC-9001").assertIsDisplayed()
  }

  @Test
  fun merchantChargesUi_displaysIndependentMerchantRates() {
    val rows = listOf(
      MerchantPlatformChargeRow("m-a", "Kitchen Alpha", "ACTIVE", BigDecimal("10.00"), 1, "2026-12-01", "admin@bfcpak.com", "Promo tier", 8, 2, 1, 0),
      MerchantPlatformChargeRow("m-b", "Kitchen Beta", "ACTIVE", BigDecimal("20.00"), 3, "2026-12-10", "admin@bfcpak.com", "Standard tier", 15, 4, 0, 2),
    )

    composeTestRule.setContent {
      BfcTheme {
        SuperAdminMerchantChargesContent(
          charges = rows,
          activeHistory = emptyList(),
          selectedHistoryMerchantId = null,
          isBusy = false,
          onUpsertCharge = { _, _, _, _, _ -> },
          onLoadHistory = {},
          onClearHistory = {},
          onRefresh = {},
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithText("Kitchen Alpha").assertIsDisplayed()
    composeTestRule.onNodeWithText("10%").assertIsDisplayed()
    composeTestRule.onNodeWithTag("admin_merchant_charges_screen")
      .performScrollToNode(hasTestTag("merchant_charge_card_m-b"))
    composeTestRule.onNodeWithTag("merchant_charge_card_m-b").assertIsDisplayed()
    composeTestRule.onNodeWithText("20%").assertIsDisplayed()
    composeTestRule.onNodeWithTag("edit_merchant_charge_m-b").assertIsDisplayed()
  }

  @Test
  fun checkoutReceivingAccountsCard_showsEnabledDetailsAndManualVerificationNotice() {
    val enabled = listOf(
      PublicPaymentAccount(
        provider = "JAZZCASH",
        displayName = "JazzCash",
        accountTitle = "BFC Official",
        accountNumber = "0300-5551234",
        qrImageUrl = null,
        instructions = "Transfer exact PKR amount.",
      ),
    )

    composeTestRule.setContent {
      BfcTheme {
        BfcReceivingAccountsCard(
          accounts = enabled,
          selectedProvider = "JAZZCASH",
          payableAmountPkr = 1250,
          onSelectProvider = {},
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("payment_provider_chip_jazzcash").assertIsDisplayed()
    composeTestRule.onNodeWithText("Title: BFC Official").assertIsDisplayed()
    composeTestRule.onNodeWithText("0300-5551234").assertIsDisplayed()
    composeTestRule.onNodeWithTag("copy_payment_number_button").assertIsDisplayed()
    composeTestRule.onNodeWithText(
      "Manual Super Admin verification: after placing your order, submit your transaction/reference ID. Submitting a reference does NOT auto-confirm payment.",
    ).assertIsDisplayed()
  }

  // ---- Migration 016: Receipt Image Upload, Validation & Retry Tests ----

  @Test
  fun uploadPaymentEvidence_sendsUidPrefixMimeAndNoUpsertHeader() = runBlocking {
    val repo = SupabaseBfcRepository(
      context = RuntimeEnvironment.getApplication(),
      apiOverride = api,
      configuredOverride = true,
    )
    mockWebServer.enqueue(MockResponse().setResponseCode(200).setBody("""{"Key":"payment-evidence/uid-123/ok.jpg"}"""))
    val result = repo.uploadPaymentEvidence(
      orderId = "ord-abc-123",
      bytes = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xE0.toByte()),
      mimeType = "image/jpeg",
      ownerUidOverride = "uid-123",
    )
    assertTrue("Expected upload success: ${result.exceptionOrNull()}", result.isSuccess)
    val uploadedPath = result.getOrThrow()
    assertTrue(uploadedPath.startsWith("uid-123/ord-abc-123_"))
    assertTrue(uploadedPath.endsWith(".jpg"))
    assertFalse(uploadedPath.contains(".."))

    val req = mockWebServer.takeRequest()
    assertTrue(req.path!!.startsWith("/storage/v1/object/payment-evidence/uid-123/"))
    assertEquals("image/jpeg", req.getHeader("Content-Type"))
    assertEquals("false", req.getHeader("x-upsert"))
  }

  @Test
  fun uploadPaymentEvidence_rejectsInvalidMimeEmptyOversizeAndPathTraversal() = runBlocking {
    val repo = SupabaseBfcRepository(
      context = RuntimeEnvironment.getApplication(),
      apiOverride = api,
      configuredOverride = true,
    )
    val sample = byteArrayOf(1, 2, 3)

    val badMime = repo.uploadPaymentEvidence("ord-1", sample, "application/pdf", ownerUidOverride = "uid-1")
    assertTrue(badMime.isFailure)

    val emptyFile = repo.uploadPaymentEvidence("ord-1", ByteArray(0), "image/png", ownerUidOverride = "uid-1")
    assertTrue(emptyFile.isFailure)

    val oversized = ByteArray(SupabaseBfcRepository.MAX_PAYMENT_EVIDENCE_BYTES + 1)
    val tooBig = repo.uploadPaymentEvidence("ord-1", oversized, "image/webp", ownerUidOverride = "uid-1")
    assertTrue(tooBig.isFailure)

    val traversalUid = repo.uploadPaymentEvidence("ord-1", sample, "image/png", ownerUidOverride = "../admin")
    assertTrue(traversalUid.isFailure)

    // None of the invalid inputs should reach the network
    assertEquals(0, mockWebServer.requestCount)
  }

  @Test
  fun uploadPaymentEvidence_surfacesServerFailure() = runBlocking {
    val repo = SupabaseBfcRepository(
      context = RuntimeEnvironment.getApplication(),
      apiOverride = api,
      configuredOverride = true,
    )
    mockWebServer.enqueue(MockResponse().setResponseCode(403).setBody("""{"message":"Unauthorized object path"}"""))
    val res = repo.uploadPaymentEvidence("ord-1", byteArrayOf(1, 2, 3), "image/png", ownerUidOverride = "uid-1")
    assertTrue(res.isFailure)
  }

  @OptIn(ExperimentalCoroutinesApi::class)
  @Test
  fun submitPaymentProof_rpcFailurePreservesEvidencePathForRetry() = runBlocking {
    val dispatcher = kotlinx.coroutines.test.UnconfinedTestDispatcher()
    Dispatchers.setMain(dispatcher)
    var submitAttempts = 0
    val prevDispatcher = mockWebServer.dispatcher
    mockWebServer.dispatcher = object : Dispatcher() {
      override fun dispatch(request: RecordedRequest): MockResponse {
        val path = request.path.orEmpty()
        return when {
          path.contains("submit_customer_payment_proof") -> {
            submitAttempts += 1
            if (submitAttempts == 1) {
              MockResponse().setResponseCode(409).setBody("""{"message":"DUPLICATE_PAYMENT_REFERENCE"}""")
            } else {
              MockResponse().setResponseCode(200).setBody("{}")
            }
          }
          else -> MockResponse().setResponseCode(200).setBody("[]")
        }
      }
    }
    try {
      val repo = SupabaseBfcRepository(
        context = RuntimeEnvironment.getApplication(),
        apiOverride = api,
        configuredOverride = true,
      )
      val vm = BfcViewModel(repository = repo, supabaseRepository = repo)

      vm.selectPaymentProvider("JAZZCASH")
      vm.updatePaymentTxnRef("TID-55443322")
      vm.updatePaymentEvidencePath("uid-1/ord-9_receipt.jpg")

      val firstDone = kotlinx.coroutines.CompletableDeferred<Boolean>()
      vm.submitPaymentProof("ord-9") { firstDone.complete(it) }
      val firstSuccess = kotlinx.coroutines.withTimeout(5_000) { firstDone.await() }

      assertEquals(false, firstSuccess)
      // Uploaded evidence path must remain intact so user does not need to re-upload
      assertEquals("uid-1/ord-9_receipt.jpg", vm.uiState.value.paymentEvidencePathDraft)
      assertFalse(vm.uiState.value.paymentProofSubmittedForOrderIds.contains("ord-9"))

      // Now retry succeeds and clears draft + marks order submitted
      val secondDone = kotlinx.coroutines.CompletableDeferred<Boolean>()
      vm.submitPaymentProof("ord-9") { secondDone.complete(it) }
      val secondSuccess = kotlinx.coroutines.withTimeout(5_000) { secondDone.await() }

      assertEquals(true, secondSuccess)
      assertEquals("", vm.uiState.value.paymentEvidencePathDraft)
      assertTrue(vm.uiState.value.paymentProofSubmittedForOrderIds.contains("ord-9"))
      assertEquals(2, submitAttempts)
    } finally {
      mockWebServer.dispatcher = prevDispatcher
      Dispatchers.resetMain()
    }
  }

  @Test
  fun orderConfirmation_showsZeroPermissionPhotoPickerAndAttachedReceiptState() {
    val order = CustomerOrder(
      orderId = "BFC-777",
      createdAtLabel = "Now",
      items = emptyList(),
      subtotalPkr = 1200,
      deliveryFeePkr = 50,
      discountPkr = 0,
      totalPkr = 1250,
      deliveryAddress = "Satellite Town",
      contactPhone = "0300-5551234",
      paymentMethod = "Prepaid",
      status = OrderStatus.AWAITING_PAYMENT,
      assignedKitchenLabel = "Pending",
      estimatedDelivery = "35 mins",
      riderName = "TBD",
      riderCode = "—",
      dbOrderUuid = "ord-777-uuid",
    )
    val enabled = listOf(
      PublicPaymentAccount("JAZZCASH", "JazzCash", "BFC Official", "0300-5551234", null, "Transfer exact PKR"),
    )

    composeTestRule.setContent {
      BfcTheme {
        OrderConfirmationScreen(
          order = order,
          onViewOrderTracking = {},
          onBackToHome = {},
          onShareLocation = {},
          enabledPaymentAccounts = enabled,
          selectedPaymentProvider = "JAZZCASH",
          paymentTxnRefDraft = "JC-123456",
          paymentEvidencePathDraft = "",
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("pick_payment_evidence_button").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithTag("payment_proof_evidence_input").assertDoesNotExist()
  }

  @Test
  fun orderConfirmation_showsSubmittedBannerWhenPaymentProofAlreadySubmitted() {
    val order = CustomerOrder(
      orderId = "BFC-778",
      createdAtLabel = "Now",
      items = emptyList(),
      subtotalPkr = 1200,
      deliveryFeePkr = 50,
      discountPkr = 0,
      totalPkr = 1250,
      deliveryAddress = "Satellite Town",
      contactPhone = "0300-5551234",
      paymentMethod = "Prepaid",
      status = OrderStatus.AWAITING_PAYMENT,
      assignedKitchenLabel = "Pending",
      estimatedDelivery = "35 mins",
      riderName = "TBD",
      riderCode = "—",
      dbOrderUuid = "ord-778-uuid",
    )
    val enabled = listOf(
      PublicPaymentAccount("JAZZCASH", "JazzCash", "BFC Official", "0300-5551234", null, "Transfer exact PKR"),
    )

    composeTestRule.setContent {
      BfcTheme {
        OrderConfirmationScreen(
          order = order,
          onViewOrderTracking = {},
          onBackToHome = {},
          onShareLocation = {},
          enabledPaymentAccounts = enabled,
          selectedPaymentProvider = "JAZZCASH",
          paymentProofSubmitted = true,
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("payment_proof_submitted_banner").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithTag("submit_payment_proof_button").assertDoesNotExist()
  }
}
