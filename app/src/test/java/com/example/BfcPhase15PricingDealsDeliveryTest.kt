package com.example

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import com.example.data.supabase.EdgeRouteDistanceProvider
import com.example.data.supabase.MerchantDealItemInputDto
import com.example.data.supabase.PublicPromotionDealDto
import com.example.data.supabase.RouteDistanceResult
import com.example.data.supabase.RpcAdminUpdatePlatformMarkupRequest
import com.example.data.supabase.RpcGetLocationPromotionsRequest
import com.example.data.supabase.RpcMerchantUpsertDealRequest
import com.example.data.supabase.RpcValidateCheckoutRequest
import com.example.data.supabase.SupabaseApiService
import com.example.data.supabase.SupabaseBfcRepository
import com.example.domain.model.CartItem
import com.example.domain.model.DealItemSummary
import com.example.domain.model.DeliveryFeeCalculator
import com.example.domain.model.DeliveryFeeStatus
import com.example.domain.model.LocationPromotionDeal
import com.example.domain.model.MerchantDeal
import com.example.domain.model.PlatformPricingHistoryEntry
import com.example.domain.model.PlatformPricingSettings
import com.example.domain.model.PricingCalculator
import com.example.domain.model.ProductSizeOption
import com.example.domain.model.ProductVisualKind
import com.example.presentation.screens.DealDetailScreen
import com.example.presentation.screens.HomeScreen
import com.example.presentation.screens.MerchantDealsTab
import com.example.presentation.screens.superadmin.SuperAdminPlatformPricingContent
import com.example.presentation.state.BfcUiState
import com.example.ui.theme.BfcTheme
import com.squareup.moshi.Moshi
import com.squareup.moshi.kotlin.reflect.KotlinJsonAdapterFactory
import java.math.BigDecimal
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
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import retrofit2.Retrofit
import retrofit2.converter.moshi.MoshiConverterFactory

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class BfcPhase15PricingDealsDeliveryTest {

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

  // ---- Dynamic Platform Markup Math Tests ----

  @Test
  fun dynamicMarkup_calculatesExactValuesAt10_15_20Percent() {
    val base = BigDecimal("1000.00")

    assertEquals(BigDecimal("100.00"), PricingCalculator.calculateMarkupAmount(base, BigDecimal("10")))
    assertEquals(BigDecimal("1100.00"), PricingCalculator.calculateCustomerPrice(base, BigDecimal("10")))

    assertEquals(BigDecimal("150.00"), PricingCalculator.calculateMarkupAmount(base, BigDecimal("15")))
    assertEquals(BigDecimal("1150.00"), PricingCalculator.calculateCustomerPrice(base, BigDecimal("15")))

    assertEquals(BigDecimal("200.00"), PricingCalculator.calculateMarkupAmount(base, BigDecimal("20")))
    assertEquals(BigDecimal("1200.00"), PricingCalculator.calculateCustomerPrice(base, BigDecimal("20")))
  }

  @Test
  fun dynamicMarkup_roundsHalfUpWithDecimalsAndZeroPercent() {
    val base = BigDecimal("199.50")
    val pct = BigDecimal("12.50")
    assertEquals(BigDecimal("24.94"), PricingCalculator.calculateMarkupAmount(base, pct))
    assertEquals(BigDecimal("224.44"), PricingCalculator.calculateCustomerPrice(base, pct))
    assertEquals(BigDecimal("199.50"), PricingCalculator.calculateCustomerPrice(base, BigDecimal.ZERO))
  }

  @Test(expected = IllegalArgumentException::class)
  fun dynamicMarkup_rejectsNegativeBasePrice() {
    PricingCalculator.calculateCustomerPrice(BigDecimal("-10.00"), BigDecimal("15"))
  }

  // ---- Configurable Delivery Fee Table & Precedence Tests ----

  @Test
  fun deliveryFee_matchesExactRequiredTableAt2KmFreeAnd15PerExtraKm() {
    val freeRadius = BigDecimal("2.00")
    val rate = BigDecimal("15.00")
    val cases = listOf(
      "1.0" to "0.00",
      "2.0" to "0.00",
      "2.1" to "15.00",
      "3.0" to "15.00",
      "3.1" to "30.00",
      "4.0" to "30.00",
      "4.1" to "45.00",
      "5.0" to "45.00",
    )
    cases.forEach { (dist, expectedFee) ->
      val res = DeliveryFeeCalculator.calculateFee(
        routeDistanceKm = BigDecimal(dist),
        freeRadiusKm = freeRadius,
        ratePerExtraKmPkr = rate,
      )
      assertEquals("Status for $dist km", DeliveryFeeStatus.CALCULATED, res.status)
      assertEquals("Fee mismatch for $dist km", BigDecimal(expectedFee), res.deliveryFeePkr)
    }
  }

  @Test
  fun deliveryFee_handlesCustomRatesClampsFreeOverrideAndMissingDistance() {
    val clamped = DeliveryFeeCalculator.calculateFee(
      routeDistanceKm = BigDecimal("10.0"),
      freeRadiusKm = BigDecimal("2.0"),
      ratePerExtraKmPkr = BigDecimal("25.0"),
      minFeePkr = BigDecimal("40.0"),
      maxFeePkr = BigDecimal("120.0"),
    )
    assertEquals(BigDecimal("120.00"), clamped.deliveryFeePkr)

    val minClamped = DeliveryFeeCalculator.calculateFee(
      routeDistanceKm = BigDecimal("2.2"),
      freeRadiusKm = BigDecimal("2.0"),
      ratePerExtraKmPkr = BigDecimal("15.0"),
      minFeePkr = BigDecimal("40.0"),
      maxFeePkr = BigDecimal("120.0"),
    )
    assertEquals(BigDecimal("40.00"), minClamped.deliveryFeePkr)

    val freePromo = DeliveryFeeCalculator.calculateFee(
      routeDistanceKm = BigDecimal("8.0"),
      freeRadiusKm = BigDecimal("2.0"),
      ratePerExtraKmPkr = BigDecimal("15.0"),
      isFreeOverride = true,
    )
    assertEquals(DeliveryFeeStatus.CALCULATED_PROMO_FREE, freePromo.status)
    assertEquals(BigDecimal("0.00"), freePromo.deliveryFeePkr)

    val missingDist = DeliveryFeeCalculator.calculateFee(
      routeDistanceKm = null,
      freeRadiusKm = BigDecimal("2.0"),
      ratePerExtraKmPkr = BigDecimal("15.0"),
    )
    assertEquals(DeliveryFeeStatus.ROUTE_DISTANCE_REQUIRED, missingDist.status)
    assertNull(missingDist.deliveryFeePkr)
  }

  // ---- Retrofit + Moshi Serialization & Privacy Tests ----

  @Test
  fun publicPromotionDto_excludesMerchantBasePriceAndMarkupFields() {
    val fieldNames = PublicPromotionDealDto::class.java.declaredFields.map { it.name.lowercase() }
    assertFalse(fieldNames.any { it.contains("merchantdealprice") || it.contains("supply") })
    assertFalse(fieldNames.any { it.contains("markup") })
  }

  @Test
  fun apiContracts_serializePromotionsMarkupDealsAndUnconfiguredRouteProvider() = runBlocking {
    mockWebServer.enqueue(
      MockResponse().setBody(
        """[{"deal_id":"deal-1","title":"Family Feast","merchant_display_label":"BFC Partner Kitchen","customer_deal_price_pkr":2300.0,"reference_original_price_pkr":2800.0,"savings_pkr":500.0,"is_featured":true,"badge_label":"FEATURED","items":[{"product_id":"p1","product_name":"Chicken Tikka Pizza","size":"FULL","quantity":1}]}]""",
      ),
    )
    val promos = api.getLocationPromotions(RpcGetLocationPromotionsRequest(areaId = "area-rwp-sat"))
    assertEquals(1, promos.size)
    assertEquals("deal-1", promos.first().dealId)
    assertEquals(2300.0, promos.first().customerDealPricePkr, 0.001)
    assertTrue(mockWebServer.takeRequest().body.readUtf8().contains("area-rwp-sat"))

    mockWebServer.enqueue(MockResponse().setBody("""{"ok":true}"""))
    api.adminUpdatePlatformMarkup(RpcAdminUpdatePlatformMarkupRequest(markupPercent = 18.5, reason = "Seasonal update"))
    val markupBody = mockWebServer.takeRequest().body.readUtf8()
    assertTrue(markupBody.contains("18.5"))
    assertTrue(markupBody.contains("Seasonal update"))

    mockWebServer.enqueue(MockResponse().setBody("""{"deal_id":"d2"}"""))
    api.merchantUpsertDeal(
      RpcMerchantUpsertDealRequest(
        title = "Combo Box",
        description = "Two burgers + fries",
        categoryId = "DEALS",
        merchantDealPricePkr = 1000.0,
        startsAtIso = "2026-12-01T00:00:00Z",
        endsAtIso = "2026-12-31T23:59:59Z",
        items = listOf(MerchantDealItemInputDto("burger-zinger", "STANDARD", 2)),
      ),
    )
    val dealBody = mockWebServer.takeRequest().body.readUtf8()
    assertTrue(dealBody.contains("p_merchant_deal_price_pkr"))
    assertTrue(dealBody.contains("burger-zinger"))

    mockWebServer.enqueue(
      MockResponse().setResponseCode(503).setBody(
        """{"ok":false,"status":"ROUTE_PROVIDER_NOT_CONFIGURED","route_distance_km":null}""",
      ),
    )
    val routeRes = EdgeRouteDistanceProvider(api).calculateRoadDistance(33.6, 73.0, 33.7, 73.1)
    assertTrue(routeRes is RouteDistanceResult.Unconfigured)
  }

  // ---- Robolectric Compose UI Tests ----

  @Test
  fun merchantDealsTab_rendersDealPricesAndCreateButton() {
    val sampleDeal = MerchantDeal(
      id = "deal-m1",
      merchantId = "m1",
      title = "Zinger Duo",
      description = "2 Zingers + Fries",
      coverImageUrl = null,
      imageKey = "DEAL_COMBO",
      categoryId = "DEALS",
      termsAndConditions = "Valid daily",
      merchantDealPricePkr = BigDecimal("1000.00"),
      markupPercent = BigDecimal("15.00"),
      markupAmountPkr = BigDecimal("150.00"),
      customerDealPricePkr = BigDecimal("1150.00"),
      referenceItemsTotalPkr = BigDecimal("1400.00"),
      startsAtIso = "2026-12-01T00:00:00Z",
      endsAtIso = "2026-12-31T23:59:59Z",
      dailyStartTime = null,
      dailyEndTime = null,
      stockLimit = 25,
      stockRedeemed = 4,
      isPaused = false,
      isSuspended = false,
      isFeatured = false,
      promoPriority = 0,
      approvalStatus = "APPROVED",
      hasPendingRevision = true,
      rejectionReason = null,
      dealVersion = 1,
      updatedLabel = "2026-12-28 10:00",
    )
    composeTestRule.setContent {
      BfcTheme {
        MerchantDealsTab(
          deals = listOf(sampleDeal),
          catalogProducts = emptyList(),
          isBusy = false,
          onUpsertDeal = { _, _ -> },
          onTogglePause = { _, _ -> },
          onRefresh = {},
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("merchant_create_deal_button").assertIsDisplayed()
    composeTestRule.onNodeWithText("Zinger Duo").assertIsDisplayed()
    composeTestRule.onNodeWithText("Rs. 1,000").assertIsDisplayed()
    composeTestRule.onNodeWithText("Rs. 1,150").assertIsDisplayed()
  }

  @Test
  fun superAdminPlatformPricing_rendersDynamicMarkupAndHistory() {
    val cfg = PlatformPricingSettings(
      markupPercent = BigDecimal("20.00"),
      version = 3,
      effectiveFromIso = "2026-12-28T00:00:00Z",
      updatedByEmail = "admin@bfcpak.com",
      reason = "New platform rate",
      routeDistanceProvider = "UNCONFIGURED",
      routeDistanceConfigured = false,
      history = listOf(
        PlatformPricingHistoryEntry(
          id = "h1",
          oldMarkupPercent = BigDecimal("15.00"),
          newMarkupPercent = BigDecimal("20.00"),
          oldVersion = 2,
          newVersion = 3,
          changedByEmail = "admin@bfcpak.com",
          reason = "New platform rate",
          effectiveFromIso = "2026-12-28T00:00:00Z",
          createdLabel = "2026-12-28 11:00",
        ),
      ),
    )
    composeTestRule.setContent {
      BfcTheme {
        SuperAdminPlatformPricingContent(
          settings = cfg,
          isBusy = false,
          onUpdateMarkup = { _, _, _ -> },
          onRefresh = {},
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithText("20%").assertIsDisplayed()
    composeTestRule.onNodeWithText("Example: Rs. 1,000 → Rs. 1,200 (v3)").assertIsDisplayed()
    composeTestRule.onNodeWithTag("admin_edit_markup_button").assertIsDisplayed()
  }

  @Test
  fun dealDetailScreen_displaysCustomerOnlyPriceAndSavings() {
    val deal = LocationPromotionDeal(
      dealId = "deal-pub-1",
      title = "Weekend Pizza Feast",
      description = "Hot & fresh bundle",
      coverImageUrl = null,
      imageKey = "DEAL_COMBO",
      categoryId = "DEALS",
      merchantId = "m1",
      merchantDisplayLabel = "BFC Partner Kitchen",
      customerDealPricePkr = BigDecimal("1150.00"),
      referenceOriginalPricePkr = BigDecimal("1500.00"),
      savingsPkr = BigDecimal("350.00"),
      isFeatured = true,
      promoPriority = 10,
      validUntilLabel = "31 Dec 2026, 11:59 PM PKT",
      badgeLabel = "FEATURED",
      termsAndConditions = "Valid for delivery only",
      items = listOf(DealItemSummary("p1", "Tikka Pizza", "FULL", 1)),
    )
    composeTestRule.setContent {
      BfcTheme {
        DealDetailScreen(
          deal = deal,
          isLoading = false,
          onBack = {},
          onAddDealToCart = {},
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithText("Weekend Pizza Feast").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithText("Rs. 1,150").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithText("Save Rs. 350").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithTag("deal_detail_add_to_cart").performScrollTo().assertIsDisplayed()
  }

  @Test
  fun homeScreen_showsDynamicEmptyStateWhenLiveWithoutAreaDeals() {
    composeTestRule.setContent {
      BfcTheme {
        HomeScreen(
          uiState = BfcUiState(
            isSupabaseLive = true,
            isLoadingPromotions = false,
            locationPromotions = emptyList(),
            selectedLocation = "Satellite Town, Rawalpindi",
          ),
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
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("home_promotions_empty").assertIsDisplayed()
  }

  // ---- Migration 016: Merchant Deal Cart Serialization Tests ----

  @Test
  fun toRpcCartItem_distinguishesProductLegacyOfferAndMerchantDeal() = runBlocking {
    val repo = SupabaseBfcRepository(
      context = RuntimeEnvironment.getApplication(),
      apiOverride = api,
      configuredOverride = true,
    )

    val ordinaryProduct = CartItem(
      key = "prod-1_FULL",
      productId = "prod-1",
      name = "Tikka Pizza",
      visualKind = ProductVisualKind.PIZZA_TIKKA,
      size = ProductSizeOption.FULL,
      unitPricePkr = 1400,
      quantity = 1,
    )
    val legacyOffer = CartItem(
      key = "offer_off-42",
      productId = "prod-2",
      name = "Weekend Bundle",
      visualKind = ProductVisualKind.DEAL_COMBO,
      size = ProductSizeOption.STANDARD,
      unitPricePkr = 950,
      quantity = 2,
      isOfferBundle = true,
    )
    val merchantDeal = CartItem(
      key = "deal_uuid-9001",
      productId = "prod-3",
      name = "Zinger Duo",
      visualKind = ProductVisualKind.DEAL_COMBO,
      size = ProductSizeOption.STANDARD,
      unitPricePkr = 1150,
      quantity = 1,
      isOfferBundle = false,
      dealId = "uuid-9001",
      isMerchantDeal = true,
    )
    // Edge case: caller sets isOfferBundle = true with deal_ prefix
    val dealPrefixGuard = CartItem(
      key = "deal_uuid-9002",
      productId = "prod-4",
      name = "Family Combo",
      visualKind = ProductVisualKind.DEAL_COMBO,
      size = ProductSizeOption.STANDARD,
      unitPricePkr = 2200,
      quantity = 1,
      isOfferBundle = true,
    )

    val payloadProduct = repo.toRpcCartItem(ordinaryProduct)
    assertFalse(payloadProduct.isOfferBundle)
    assertNull(payloadProduct.offerId)
    assertFalse(payloadProduct.isMerchantDeal)
    assertNull(payloadProduct.dealId)

    val payloadOffer = repo.toRpcCartItem(legacyOffer)
    assertTrue(payloadOffer.isOfferBundle)
    assertEquals("off-42", payloadOffer.offerId)
    assertFalse(payloadOffer.isMerchantDeal)
    assertNull(payloadOffer.dealId)

    val payloadDeal = repo.toRpcCartItem(merchantDeal)
    assertFalse(payloadDeal.isOfferBundle)
    assertNull(payloadDeal.offerId)
    assertTrue(payloadDeal.isMerchantDeal)
    assertEquals("uuid-9001", payloadDeal.dealId)

    val payloadGuard = repo.toRpcCartItem(dealPrefixGuard)
    assertFalse(payloadGuard.isOfferBundle)
    assertNull(payloadGuard.offerId)
    assertTrue(payloadGuard.isMerchantDeal)
    assertEquals("uuid-9002", payloadGuard.dealId)

    mockWebServer.enqueue(
      MockResponse().setBody(
        """{"eligible":true,"subtotal_pkr":5700,"delivery_fee_pkr":30,"discount_pkr":0,"total_pkr":5730}""",
      ),
    )
    api.validateCheckout(
      RpcValidateCheckoutRequest(
        areaId = "area-rwp-sat",
        lat = 33.649,
        lng = 73.068,
        items = listOf(payloadProduct, payloadOffer, payloadDeal),
      ),
    )
    val reqBody = mockWebServer.takeRequest().body.readUtf8()
    assertTrue(reqBody.contains("\"is_merchant_deal\":true"))
    assertTrue(reqBody.contains("\"deal_id\":\"uuid-9001\""))
    assertTrue(reqBody.contains("\"offer_id\":\"off-42\""))
    assertFalse(reqBody.contains("\"offer_id\":\"deal_"))
  }
}
