package com.example

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.example.data.supabase.SupabaseApiService
import com.example.data.supabase.SupabaseBfcRepository
import com.example.data.supabase.SupabaseDeliveryAreaDto
import com.example.data.supabase.SupabaseSession
import com.example.data.supabase.SuperAdminRepository
import com.example.domain.model.CartItem
import com.example.domain.model.OrderStatus
import com.example.domain.model.ProductSizeOption
import com.example.domain.model.ProductVisualKind
import com.squareup.moshi.Moshi
import com.squareup.moshi.kotlin.reflect.KotlinJsonAdapterFactory
import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import retrofit2.Retrofit
import retrofit2.converter.moshi.MoshiConverterFactory

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class SupabaseIntegrationTest {

  private lateinit var server: MockWebServer
  private lateinit var api: SupabaseApiService
  private lateinit var repo: SupabaseBfcRepository
  private lateinit var adminRepo: SuperAdminRepository

  private val sampleArea = SupabaseDeliveryAreaDto(
    id = "area-f10",
    city = "Islamabad",
    name = "F-10 Markaz",
    displayLabel = "F-10 Markaz, Islamabad",
    centerLat = 33.6938,
    centerLng = 73.0169,
  )

  private val sampleCart = listOf(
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

  @Before
  fun setUp() {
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

    val context = ApplicationProvider.getApplicationContext<Context>()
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

  @Test
  fun validateCheckoutAndPlaceCodOrder_serializeRewardCodeAndParseResponse() = runTest {
    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
          {
            "eligible": true,
            "subtotal_pkr": 1800,
            "delivery_fee_pkr": 0,
            "discount_pkr": 1260,
            "total_pkr": 540,
            "estimated_delivery_label": "25-35 min"
          }
        """.trimIndent(),
      ),
    )

    val validation = repo.validateCheckout(
      area = sampleArea,
      items = sampleCart,
      promoCode = null,
      rewardCode = "  BFCPREM-12345678  ",
    ).getOrThrow()

    assertTrue(validation.eligible)
    assertEquals(1260, validation.discountPkr)
    assertEquals(540, validation.totalPkr)
    val validateReq = server.takeRequest()
    assertEquals("/rest/v1/rpc/validate_checkout", validateReq.path)
    assertTrue(validateReq.body.readUtf8().contains("\"p_reward_code\":\"BFCPREM-12345678\""))

    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
          {
            "order_id": "ord-cod-1",
            "order_code": "BFC-5001",
            "status": "AWAITING_ADMIN_APPROVAL",
            "payment_method": "COD",
            "payment_status": "PENDING",
            "subtotal_pkr": 1800,
            "delivery_fee_pkr": 0,
            "discount_pkr": 1260,
            "total_pkr": 540,
            "merchant_display_label": "Pending Admin Approval",
            "estimated_delivery_label": "25-35 min"
          }
        """.trimIndent(),
      ),
    )

    val codOrder = repo.placeCodOrder(
      area = sampleArea,
      fullAddress = "House 14, Street 6",
      contactPhone = "0300-1234567",
      instructions = "Call at gate",
      items = sampleCart,
      promoCode = null,
      rewardCode = "BFCPREM-12345678",
    ).getOrThrow()

    assertEquals(OrderStatus.AWAITING_ADMIN_APPROVAL, codOrder.status)
    assertEquals(540, codOrder.totalPkr)
    val codReq = server.takeRequest()
    assertEquals("/rest/v1/rpc/place_cod_order", codReq.path)
    assertTrue(codReq.body.readUtf8().contains("\"p_reward_code\":\"BFCPREM-12345678\""))
  }

  @Test
  fun placePrepaidOrderAndLoyaltySummary_deserializeAwaitingPaymentAndPktHistory() = runTest {
    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
          {
            "order_id": "ord-pre-1",
            "order_code": "BFC-5002",
            "status": "AWAITING_PAYMENT",
            "payment_method": "PREPAID",
            "payment_status": "AWAITING_PAYMENT",
            "subtotal_pkr": 1800,
            "delivery_fee_pkr": 0,
            "discount_pkr": 0,
            "total_pkr": 1800,
            "merchant_display_label": "Pending Payment Verification",
            "estimated_delivery_label": "30-40 min"
          }
        """.trimIndent(),
      ),
    )

    val order = repo.placePrepaidOrder(
      area = sampleArea,
      fullAddress = "House 10",
      contactPhone = "0300-2222222",
      instructions = "",
      items = sampleCart,
    ).getOrThrow()

    assertEquals(OrderStatus.AWAITING_PAYMENT, order.status)
    assertEquals("AWAITING_PAYMENT", order.paymentStatus)
    assertEquals("Prepaid", order.paymentMethod)
    server.takeRequest()

    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
          {
            "current_month_key": "2026-12",
            "previous_month_key": "2026-11",
            "monthly_threshold": 5,
            "current_month_qualifying_orders": 3,
            "is_cod_verified": true,
            "cod_blocked": false,
            "is_premium_customer": true,
            "total_coins": 55,
            "reward_milestone_coins": 50,
            "coins_to_next_reward": 45,
            "rewards": [
              {
                "reward_code": "BFCPREM-AABB1122",
                "milestone_coins": 50,
                "discount_percent": 70,
                "max_deal_price_pkr": 1500,
                "status": "AVAILABLE"
              }
            ],
            "monthly_history": [
              {
                "month_key": "2026-11",
                "qualifying_orders_count": 5,
                "threshold_snapshot": 5,
                "is_qualified": true,
                "coins_awarded": 5
              }
            ]
          }
        """.trimIndent(),
      ),
    )

    val loyalty = repo.fetchMyLoyaltySummary().getOrThrow()
    assertTrue(loyalty.isCodVerified)
    assertTrue(loyalty.isPremiumCustomer)
    assertEquals(55, loyalty.totalCoins)
    assertEquals("BFCPREM-AABB1122", loyalty.rewards.first().rewardCode)
    assertEquals("2026-11", loyalty.monthlyHistory.first().monthKey)
    server.takeRequest()
  }

  @Test
  fun orderChatMerchantAndRiderRpcs_mapDomainErrorCodesCleanly() = runTest {
    // 1. Order chat closed error
    server.enqueue(
      MockResponse().setResponseCode(400).setBody("""{"message":"ORDER_CHAT_CLOSED"}"""),
    )
    val chatRes = repo.sendOrderChatMessage("ord-1", "Hello rider")
    assertTrue(chatRes.isFailure)
    assertEquals("Rider chat is only open while your order is on the way.", chatRes.exceptionOrNull()?.message)
    server.takeRequest()

    // 2. Merchant action before admin dispatch
    server.enqueue(
      MockResponse().setResponseCode(400).setBody("""{"message":"ORDER_NOT_DISPATCHED_TO_MERCHANT"}"""),
    )
    val merchantRes = repo.merchantOrderAction("ord-1", "ACCEPT")
    assertTrue(merchantRes.isFailure)
    assertEquals(
      "This order is awaiting payment verification and Super Admin approval.",
      merchantRes.exceptionOrNull()?.message,
    )
    server.takeRequest()

    // 3. Rider offers mask prepaid COD to 0
    server.enqueue(
      MockResponse().setResponseCode(200).setBody(
        """
          [
            {
              "id": "offer-1",
              "order_id": "ord-pre-1",
              "order_code": "BFC-5002",
              "pickup_label": "BFC Kitchen #01",
              "dropoff_area": "F-10",
              "dropoff_short_address": "Street 4",
              "cod_amount_pkr": 0,
              "expires_at": "2026-12-27T16:00:00Z",
              "status": "PENDING"
            }
          ]
        """.trimIndent(),
      ),
    )
    val offers = repo.fetchPendingRiderOffers().getOrThrow()
    assertEquals(1, offers.size)
    assertEquals(0, offers.first().codAmountPkr)
    server.takeRequest()

    // 4. Rider COD full mismatch error mapping
    server.enqueue(
      MockResponse().setResponseCode(400).setBody("""{"message":"FULL_AMOUNT_MISMATCH"}"""),
    )
    val codErr = repo.riderRecordCodCollection("ord-2", 900, "FULL", "short")
    assertTrue(codErr.isFailure)
    assertEquals("Full collection must match the exact expected PKR amount.", codErr.exceptionOrNull()?.message)
    server.takeRequest()
  }

  @Test
  fun superAdminOperations_verifyPrepaidApproveDispatchReverseSettlementAndCustomerStatusParam() = runTest {
    // 1. Verify prepaid payment + approve dispatch
    server.enqueue(MockResponse().setResponseCode(200).setBody("{}"))
    assertTrue(adminRepo.verifyPrepaidPayment("ord-pre-1", "TXN-998877", 1800, "Bank slip verified").isSuccess)
    val verifyReq = server.takeRequest()
    assertEquals("/rest/v1/rpc/admin_verify_prepaid_payment", verifyReq.path)
    assertTrue(verifyReq.body.readUtf8().contains("\"p_amount_paid_pkr\":1800"))

    server.enqueue(MockResponse().setResponseCode(200).setBody("{}"))
    assertTrue(adminRepo.approveAndDispatchOrder("ord-pre-1", "Dispatching").isSuccess)
    assertEquals("/rest/v1/rpc/admin_approve_and_dispatch_order", server.takeRequest().path)

    // 2. Reverse settlement passes p_settlement_id and p_reason
    server.enqueue(MockResponse().setResponseCode(200).setBody("{}"))
    assertTrue(adminRepo.reverseSettlement("settle-1", "Duplicate batch created").isSuccess)
    val revReq = server.takeRequest()
    assertEquals("/rest/v1/rpc/admin_reverse_settlement", revReq.path)
    val revBody = revReq.body.readUtf8()
    assertTrue(revBody.contains("\"p_settlement_id\":\"settle-1\""))
    assertTrue(revBody.contains("\"p_reason\":\"Duplicate batch created\""))

    // 3. Customer status passes p_customer_uid (Prompt 11 Defect #1 fix!)
    server.enqueue(MockResponse().setResponseCode(200).setBody("{}"))
    assertTrue(adminRepo.setCustomerStatus("cust-uid-123", "SUSPENDED", "Policy abuse").isSuccess)
    val custReq = server.takeRequest()
    assertEquals("/rest/v1/rpc/admin_set_customer_status", custReq.path)
    val custBody = custReq.body.readUtf8()
    assertTrue("Expected p_customer_uid in request JSON, got $custBody", custBody.contains("\"p_customer_uid\":\"cust-uid-123\""))
    assertFalse(custBody.contains("\"p_uid\""))

    // 4. Prepaid bypass attempt and COD reconcile on prepaid error mapping
    server.enqueue(MockResponse().setResponseCode(400).setBody("""{"message":"PREPAID_PAYMENT_NOT_VERIFIED"}"""))
    val bypassErr = adminRepo.updateOrderStatus("ord-pre-1", "PLACED", "Try bypass")
    assertTrue(bypassErr.isFailure)
    assertEquals(
      "Prepaid payment must be verified before approving or dispatching this order.",
      bypassErr.exceptionOrNull()?.message,
    )
    server.takeRequest()

    server.enqueue(MockResponse().setResponseCode(400).setBody("""{"message":"NOT_A_COD_ORDER"}"""))
    val nonCodErr = adminRepo.reconcileCodPayment("pay-1", "SETTLED_WITH_MERCHANT", 1800, "Wrong payment type")
    assertTrue(nonCodErr.isFailure)
    assertEquals("Only Cash-on-Delivery orders can be COD reconciled.", nonCodErr.exceptionOrNull()?.message)
    server.takeRequest()
  }
}
