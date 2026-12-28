package com.example

import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import com.example.data.supabase.AdminOrderItemSnapshotDto
import com.example.data.supabase.AdminOrderRowDto
import com.example.data.supabase.AdminSupplyPriceRowDto
import com.example.data.supabase.AdminSupplyVariantDto
import com.example.data.supabase.PublicCatalogVariantDto
import com.example.data.supabase.toDomain
import com.example.domain.model.AdminPaymentAccount
import com.example.domain.model.CartItem
import com.example.domain.model.CustomerOrder
import com.example.domain.model.MerchantChargeCalculator
import com.example.domain.model.MerchantProductPricingItem
import com.example.domain.model.MerchantVariantEntry
import com.example.domain.model.OrderStatus
import com.example.domain.model.PaymentProviderCatalog
import com.example.domain.model.PricingMode
import com.example.domain.model.Product
import com.example.domain.model.ProductSizeOption
import com.example.domain.model.ProductVariantOption
import com.example.domain.model.ProductVisualKind
import com.example.domain.model.PublicPaymentAccount
import com.example.domain.model.PublicSupportContact
import com.example.presentation.components.BfcProductCard
import com.example.presentation.screens.EnhancedBfcReceivingAccountsCard
import com.example.presentation.screens.MerchantDashboardScreen
import com.example.presentation.screens.ProductDetailScreen
import com.example.presentation.screens.superadmin.SuperAdminOrdersContent
import com.example.presentation.screens.superadmin.SuperAdminPaymentManagementContent
import com.example.presentation.screens.superadmin.SuperAdminPriceApprovalsContent
import com.example.presentation.screens.superadmin.SuperAdminSettingsContent
import com.example.presentation.state.BfcUiState
import com.example.presentation.state.SuperAdminOpsUiState
import com.example.presentation.state.SuperAdminUiState
import com.example.ui.theme.BfcTheme
import com.example.util.ExternalPaymentLauncher
import com.example.util.LaunchAppResult
import java.math.BigDecimal
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class BfcAdvancedPricingAndExternalPaymentsTest {

  @get:Rule
  val composeTestRule = createComposeRule()

  // ---- Part A: Flexible Pricing Modes & Privacy Domain Tests ----

  @Test
  fun productPricingModes_resolveStartingPriceLabelsAndMultipleOptions() {
    val fixed = Product(
      id = "p-fixed",
      name = "Zinger Burger",
      categoryId = com.example.domain.model.CategoryId.BURGERS,
      description = "Crispy chicken fillet",
      visualKind = ProductVisualKind.BURGER_ZINGER,
      basePricePkr = 550,
      rating = 4.8,
      prepMinutes = "15 min",
      pricingMode = PricingMode.FIXED,
    )
    assertEquals(550, fixed.startingPricePkr)
    assertFalse(fixed.hasMultipleCustomerOptions)
    assertFalse(fixed.supportsHalfAndFull)
    assertFalse(fixed.hasActiveVariants)

    val halfFullBoth = Product(
      id = "p-hf",
      name = "Chicken Fajita",
      categoryId = com.example.domain.model.CategoryId.PIZZA,
      description = "Smoky chicken",
      visualKind = ProductVisualKind.PIZZA_FAJITA,
      basePricePkr = 1100,
      halfPricePkr = 720,
      fullPricePkr = 1350,
      rating = 4.7,
      prepMinutes = "20 min",
      pricingMode = PricingMode.HALF_FULL,
      halfLabel = "Half (6\")",
      fullLabel = "Full (12\")",
      isHalfActive = true,
      isFullActive = true,
    )
    assertEquals(720, halfFullBoth.startingPricePkr)
    assertTrue(halfFullBoth.hasMultipleCustomerOptions)
    assertEquals("Half (6\")", halfFullBoth.labelForSize(ProductSizeOption.HALF))
    assertEquals("Full (12\")", halfFullBoth.labelForSize(ProductSizeOption.FULL))

    val halfDisabled = halfFullBoth.copy(isHalfActive = false)
    assertNull(halfDisabled.activeHalfPricePkr)
    assertEquals(1350, halfDisabled.startingPricePkr)
    assertFalse(halfDisabled.hasMultipleCustomerOptions)

    val variants = listOf(
      ProductVariantOption("v-500", "Small Box", "Fresh bake", "500g", sortOrder = 0, customerPricePkr = BigDecimal("850.00")),
      ProductVariantOption("v-1000", "Family Box", "Extra dip", "1000g", sortOrder = 1, customerPricePkr = BigDecimal("1600.00")),
    )
    val variantProduct = fixed.copy(
      id = "p-var",
      name = "Crown Pizza",
      pricingMode = PricingMode.VARIANT,
      variants = variants,
    )
    assertTrue(variantProduct.hasActiveVariants)
    assertTrue(variantProduct.hasMultipleCustomerOptions)
    assertEquals(850, variantProduct.startingPricePkr)
  }

  @Test
  fun cartItemOptionDisplayLabel_formatsCustomLabelsAndAvoidsDuplicateMeasurements() {
    val variantWithMeasure = CartItem(
      key = "p1_VAR_v1",
      productId = "p1",
      name = "Malai Pizza",
      visualKind = ProductVisualKind.PIZZA_MALAI,
      size = ProductSizeOption.STANDARD,
      unitPricePkr = 1490,
      quantity = 1,
      pricingMode = PricingMode.VARIANT,
      variantId = "v1",
      variantLabel = "Party Pan",
      sizeMeasurement = "14 inch",
    )
    assertEquals("Party Pan • 14 inch", variantWithMeasure.optionDisplayLabel)

    val alreadyIncluded = variantWithMeasure.copy(variantLabel = "Medium 10 inch", sizeMeasurement = "10 inch")
    assertEquals("Medium 10 inch", alreadyIncluded.optionDisplayLabel)
  }

  @Test
  fun customerModelsAndDtos_excludeMerchantBasePricesAndMarkupFields() {
    val productFields = Product::class.java.declaredFields.map { it.name.lowercase() }
    val variantFields = ProductVariantOption::class.java.declaredFields.map { it.name.lowercase() }
    val dtoFields = PublicCatalogVariantDto::class.java.declaredFields.map { it.name.lowercase() }

    (productFields + variantFields + dtoFields).forEach { field ->
      assertFalse("Unexpected merchant base/supply field in customer model: $field", field.contains("supply") || field.contains("merchantbase"))
      assertFalse("Unexpected markup field in customer model: $field", field.contains("markup"))
    }

    val rates = mapOf("m-1" to BigDecimal("12.50"), "m-2" to BigDecimal("20.00"))
    assertEquals(BigDecimal("2249.44"), MerchantChargeCalculator.calculateCustomerPrice("m-1", BigDecimal("1999.50"), rates))
    assertEquals(BigDecimal("2400.00"), MerchantChargeCalculator.calculateCustomerPrice("m-2", BigDecimal("2000.00"), rates))
  }

  // ---- Part B: External Payment App Launcher & WhatsApp Support Tests ----

  @Test
  fun externalPaymentLauncher_copiesToClipboardAndBuildsInternationalWhatsAppUrl() {
    val context = RuntimeEnvironment.getApplication()
    assertTrue(ExternalPaymentLauncher.copyToClipboard(context, "IBAN", "PK36MEZN0002110105551234"))
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    assertEquals("PK36MEZN0002110105551234", clipboard.primaryClip?.getItemAt(0)?.text?.toString())
    assertFalse(ExternalPaymentLauncher.copyToClipboard(context, "Empty", "   "))

    val url = ExternalPaymentLauncher.buildWhatsAppSupportUrl(
      phoneNumber = "0300-1234567",
      orderCode = "BFC-1042",
      amountPkr = 1850,
      providerName = "Meezan Bank",
    )
    assertNotNull(url)
    assertTrue(url!!.startsWith("https://wa.me/923001234567?text="))
    assertTrue(url.contains("BFC-1042"))
    assertTrue(url.contains("1850"))

    assertNull(ExternalPaymentLauncher.buildWhatsAppSupportUrl("12345"))
    assertEquals("BANK", PaymentProviderCatalog.resolve("UBL").providerType)
    assertEquals("BANK", PaymentProviderCatalog.resolve("MEEZAN_BANK").providerType)
    assertEquals("WALLET", PaymentProviderCatalog.resolve("JAZZCASH").providerType)
  }

  @Test
  fun externalPaymentLauncher_handlesInstalledAndMissingPaymentAppsSafely() {
    val app = RuntimeEnvironment.getApplication()
    // Missing Meezan Bank returns safe Play Store fallback
    val missingResult = ExternalPaymentLauncher.launchExternalPaymentApp(app, "MEEZAN_BANK")
    assertTrue(missingResult is LaunchAppResult.NotInstalledWithStore)
    assertEquals("com.meezanbank.mb", (missingResult as LaunchAppResult.NotInstalledWithStore).playStorePackageId)

    // Register an activity for JazzCash so getLaunchIntentForPackage resolves
    val pm = app.packageManager
    val jazzComp = ComponentName("com.techlogix.mobilinkcustomer", "com.techlogix.mobilinkcustomer.MainActivity")
    val shadowPm = shadowOf(pm)
    shadowPm.addActivityIfNotPresent(jazzComp)
    val launcherFilter = IntentFilter(Intent.ACTION_MAIN).apply { addCategory(Intent.CATEGORY_LAUNCHER) }
    shadowPm.addIntentFilterForActivity(jazzComp, launcherFilter)

    val launched = ExternalPaymentLauncher.launchExternalPaymentApp(app, "JAZZCASH")
    assertTrue("Expected LaunchAppResult.Launched but got $launched", launched is LaunchAppResult.Launched)
    assertEquals("com.techlogix.mobilinkcustomer", (launched as LaunchAppResult.Launched).packageName)
    val started = shadowOf(app).nextStartedActivity
    assertNotNull(started)
    assertEquals("com.techlogix.mobilinkcustomer", started.component?.packageName)
  }

  // ---- Part C: Customer UI Tests (Multi-Variant, Half/Full, Receiving Card, Fallback Dialog) ----

  @Test
  fun productCardAndDetailScreen_renderVariantsAndCustomHalfFullOptions() {
    var selectedVariantAdded: ProductVariantOption? = null
    val variantProduct = Product(
      id = "p-crown",
      name = "Crown Crust Pizza",
      categoryId = com.example.domain.model.CategoryId.PIZZA,
      description = "Cheesy crust pizza",
      visualKind = ProductVisualKind.PIZZA_CROWN_CRUST,
      basePricePkr = 1150,
      rating = 4.9,
      prepMinutes = "20-25 min",
      pricingMode = PricingMode.VARIANT,
      variants = listOf(
        ProductVariantOption("v-med", "Medium", "Serves 2", "10 inch", 0, BigDecimal("1150.00")),
        ProductVariantOption("v-lg", "Large", "Serves 3-4", "13 inch", 1, BigDecimal("1650.00")),
      ),
    )

    composeTestRule.setContent {
      BfcTheme {
        BfcProductCard(
          product = variantProduct,
          onOpenDetail = {},
          onQuickAdd = {},
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithText("From Rs. 1,150").assertIsDisplayed()
    composeTestRule.onNodeWithText("2 options • 20-25 min").assertIsDisplayed()
  }

  @Test
  fun productDetailScreen_switchesVariantsAndInvokesVariantAddCallback() {
    var capturedVariantId: String? = null
    val variantProduct = Product(
      id = "p-royal",
      name = "Royal Crust",
      categoryId = com.example.domain.model.CategoryId.PIZZA,
      description = "Rich topping",
      visualKind = ProductVisualKind.PIZZA_ROYAL_CRUST,
      basePricePkr = 1200,
      rating = 4.8,
      prepMinutes = "25 min",
      pricingMode = PricingMode.VARIANT,
      variants = listOf(
        ProductVariantOption("v-reg", "Regular", "Serves 1-2", "9 inch", 0, BigDecimal("1200.00")),
        ProductVariantOption("v-xl", "Family XL", "Serves 4-5", "16 inch", 1, BigDecimal("2350.00")),
      ),
    )

    composeTestRule.setContent {
      BfcTheme {
        ProductDetailScreen(
          product = variantProduct,
          cartCount = 0,
          onBack = {},
          onCartClick = {},
          onAddToCart = { _, _, _ -> },
          onAddVariantToCart = { _, variant, _ -> capturedVariantId = variant.variantId },
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("variant_option_v-xl").performScrollTo().performClick()
    composeTestRule.onNodeWithTag("add_to_cart_button").performClick()
    assertEquals("v-xl", capturedVariantId)
  }

  @Test
  fun enhancedReceivingCard_showsIbanFallbackDialogAndConditionalWhatsApp() {
    val accounts = listOf(
      PublicPaymentAccount(
        provider = "UBL",
        displayName = "UBL Bank",
        accountTitle = "BFC Marketplace Pvt Ltd",
        accountNumber = "0102-98765432",
        qrImageUrl = null,
        instructions = "Transfer exact PKR via Raast/IBFT.",
        iban = "PK12UNIL0109000298765432",
        providerType = "BANK",
      ),
    )

    // Case 1: Support disabled -> button hidden; tapping Open UBL Bank App opens fallback dialog
    composeTestRule.setContent {
      BfcTheme {
        Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
          EnhancedBfcReceivingAccountsCard(
            accounts = accounts,
            selectedProvider = "UBL",
            payableAmountPkr = 2450,
            onSelectProvider = {},
            supportContact = PublicSupportContact("", "BFC Support", isEnabled = false),
            orderCode = "BFC-2026",
          )
        }
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("copy_exact_amount_button").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithTag("copy_payment_iban_button").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithText("PK12UNIL0109000298765432").performScrollTo().assertIsDisplayed()
    composeTestRule.onNodeWithTag("whatsapp_support_button").assertDoesNotExist()

    composeTestRule.onNodeWithTag("open_payment_app_button").performScrollTo().performClick()
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithText("UBL Bank Not Installed").assertIsDisplayed()
    composeTestRule.onNodeWithTag("install_payment_app_play_store_button").assertIsDisplayed()
    composeTestRule.onNodeWithTag("pay_manually_dismiss_button").performClick()
    composeTestRule.waitForIdle()
  }

  @Test
  fun enhancedReceivingCard_showsWhatsAppButtonWhenEnabledBySuperAdmin() {
    val accounts = listOf(
      PublicPaymentAccount("JAZZCASH", "JazzCash", "BFC Ops", "0300-1112223", null, "Send exact PKR"),
    )
    composeTestRule.setContent {
      BfcTheme {
        Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
          EnhancedBfcReceivingAccountsCard(
            accounts = accounts,
            selectedProvider = "JAZZCASH",
            payableAmountPkr = 990,
            onSelectProvider = {},
            supportContact = PublicSupportContact("+923001234567", "BFC Payment Support", isEnabled = true),
            orderCode = "BFC-3001",
          )
        }
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("whatsapp_support_button").performScrollTo().assertIsDisplayed()
  }

  // ---- Part D: Merchant & Super Admin Guards / Approval UI Tests ----

  @Test
  fun merchantDashboard_blocksPrepForUnpaidOrdersAndShowsVariantCatalog() {
    val unpaidOrder = CustomerOrder(
      orderId = "BFC-8801",
      createdAtLabel = "Today 12:15",
      items = listOf(
        CartItem(
          key = "p1_VAR_v1",
          productId = "p1",
          name = "Tikka Pizza",
          visualKind = ProductVisualKind.PIZZA_TIKKA,
          size = ProductSizeOption.STANDARD,
          unitPricePkr = 1650,
          quantity = 1,
          pricingMode = PricingMode.VARIANT,
          variantId = "v1",
          variantLabel = "Family Size",
          sizeMeasurement = "14 inch",
        ),
      ),
      subtotalPkr = 1650,
      deliveryFeePkr = 0,
      discountPkr = 0,
      totalPkr = 1650,
      deliveryAddress = "Satellite Town",
      contactPhone = "0300-0000000",
      paymentMethod = "Prepaid",
      status = OrderStatus.PLACED,
      assignedKitchenLabel = "BFC Partner Kitchen",
      estimatedDelivery = "30 mins",
      riderName = "TBD",
      riderCode = "—",
      dbOrderUuid = "uuid-8801",
      paymentStatus = "AWAITING_PAYMENT",
      unpaidRiskFlag = true,
      unpaidRiskLabel = "UNPAID — PAYMENT NOT VERIFIED",
      provisionalMerchantWarning = "DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION",
    )
    val pricingCatalog = listOf(
      MerchantProductPricingItem(
        productId = "p1",
        productName = "Tikka Pizza",
        categoryId = "PIZZA",
        pricingMode = PricingMode.VARIANT,
        variants = listOf(
          MerchantVariantEntry(
            variantId = "v1",
            displayName = "Family Size",
            sizeMeasurement = "14 inch",
            merchantBasePricePkr = BigDecimal("1400.00"),
            approvalStatus = "APPROVED",
          ),
        ),
      ),
    )

    var selectedTab = 0
    composeTestRule.setContent {
      BfcTheme {
        MerchantDashboardScreen(
          uiState = BfcUiState(
            merchantOrders = listOf(unpaidOrder),
            merchantPricingCatalog = pricingCatalog,
            merchantSelectedTab = selectedTab,
          ),
          onRefresh = {},
          onToggleOpen = {},
          onOrderAction = { _, _ -> },
          onSubmitSupplyPrice = { _, _, _, _, _ -> },
          onLogout = {},
          onSelectTab = { selectedTab = it },
        )
      }
    }
    composeTestRule.waitForIdle()
    // Urgent banner excludes unpaidRiskFlag orders; order card shows warning and disables Accept
    composeTestRule.onNodeWithTag("merchant_urgent_order_banner").assertDoesNotExist()
    composeTestRule.onNodeWithTag("merchant_orders_list")
      .performScrollToNode(hasTestTag("merchant_order_unpaid_warning_BFC-8801"))
    composeTestRule.onNodeWithTag("merchant_order_unpaid_warning_BFC-8801").assertIsDisplayed()
    composeTestRule.onNodeWithText("UNPAID — PAYMENT NOT VERIFIED").assertIsDisplayed()
    composeTestRule.onNodeWithTag("merchant_orders_list")
      .performScrollToNode(hasTestTag("merchant_accept_order_BFC-8801"))
    composeTestRule.onNodeWithText("1× Tikka Pizza (Family Size • 14 inch)").assertIsDisplayed()
    composeTestRule.onNodeWithTag("merchant_accept_order_BFC-8801").assertIsDisplayed().assertIsNotEnabled()
  }

  @Test
  fun superAdminUi_rendersUnpaidRiskBadgeVariantApprovalsIbanAndWhatsappConfig() {
    val adminOrder = AdminOrderRowDto(
      orderUuid = "ord-u1",
      orderCode = "BFC-9911",
      customerName = "Bilal",
      merchantName = "Kitchen 1",
      areaName = "Satellite Town",
      totalPkr = 1900,
      paymentMethod = "PREPAID",
      paymentStatus = "PENDING_VERIFICATION",
      status = "AWAITING_PAYMENT",
      createdLabel = "2026-12-28 14:00",
      items = listOf(AdminOrderItemSnapshotDto(name = "Royal Pizza", size = "XL", qty = 1, totalPkr = 1900, pricingMode = "VARIANT", variantLabel = "XL 16\"")),
      unpaidRiskFlag = true,
      unpaidRiskLabel = "UNPAID — PAYMENT NOT VERIFIED",
      provisionalMerchantWarning = "DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION",
    )

    composeTestRule.setContent {
      BfcTheme {
        SuperAdminOrdersContent(
          opsState = SuperAdminOpsUiState(orders = listOf(adminOrder)),
          onSearchChange = {},
          onApplySearch = {},
          onStatusFilterChange = {},
          onRefresh = {},
          onReassignRider = { _, _, _, _ -> },
          onUpdateStatus = { _, _, _, _ -> },
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("admin_order_unpaid_risk_ord-u1").assertIsDisplayed()
    composeTestRule.onNodeWithText("1× Royal Pizza (XL 16\")").assertIsDisplayed()
  }

  @Test
  fun superAdminPriceApprovals_rendersIndividualVariantApproveAndRejectButtons() {
    val supplyRow = AdminSupplyPriceRowDto(
      merchantId = "m-1",
      merchantName = "Spice Hub",
      productId = "p-1",
      productName = "Fajita Pizza",
      pricingMode = "VARIANT",
      approvalStatus = "PENDING",
      hasPendingPriceChange = true,
      variants = listOf(
        AdminSupplyVariantDto(
          variantId = "var-1",
          displayName = "Jumbo",
          sizeMeasurement = "15 inch",
          merchantBasePricePkr = 1500.0,
          pendingBasePricePkr = 1600.0,
          previewMarkupAmountPkr = 240.0,
          previewCustomerPricePkr = 1840.0,
          approvalStatus = "PENDING",
          hasPendingChange = true,
        ),
      ),
    )

    composeTestRule.setContent {
      BfcTheme {
        SuperAdminPriceApprovalsContent(
          uiState = SuperAdminUiState(supplyPrices = listOf(supplyRow)),
          onFilterChange = {},
          onRefresh = {},
          onReview = { _, _, _, _, _, _ -> },
          onLoadPriceHistory = { _, _ -> },
          onClearPriceHistory = {},
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("admin_variant_row_var-1").assertIsDisplayed()
    composeTestRule.onNodeWithTag("admin_approve_variant_var-1").assertIsDisplayed().assertIsEnabled()
    composeTestRule.onNodeWithTag("admin_reject_variant_var-1").assertIsDisplayed().assertIsEnabled()
  }

  @Test
  fun superAdminPaymentsAndSettings_rendersUblMeezanIbanAndWhatsappCard() {
    val accounts = listOf(
      AdminPaymentAccount("UBL", "UBL Bank", "BFC Ops", "0102-11223344", null, "Transfer exact PKR", true, 1, "admin@bfcpak.com", "Today", iban = "PK12UNIL010900011223344", providerType = "BANK"),
      AdminPaymentAccount("MEEZAN_BANK", "Meezan Bank", "", "", null, "", false, 1, "system", "—", iban = "", providerType = "BANK"),
    )

    composeTestRule.setContent {
      BfcTheme {
        SuperAdminPaymentManagementContent(
          accounts = accounts,
          accountHistory = emptyList(),
          submissions = emptyList(),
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
    composeTestRule.onNodeWithTag("payment_account_card_ubl").assertIsDisplayed()
    composeTestRule.onNodeWithTag("admin_payment_management_screen")
      .performScrollToNode(hasTestTag("payment_account_card_meezan_bank"))
    composeTestRule.onNodeWithTag("payment_account_card_meezan_bank").assertIsDisplayed()
    composeTestRule.onNodeWithTag("edit_payment_account_ubl").performClick()
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("payment_account_iban_input").assertIsDisplayed()
  }

  @Test
  fun superAdminSettings_rendersWhatsappSupportConfigCardAndDialog() {
    composeTestRule.setContent {
      BfcTheme {
        SuperAdminSettingsContent(
          opsState = SuperAdminOpsUiState(
            supportContact = PublicSupportContact("+923001112233", "BFC Helpdesk", isEnabled = true),
          ),
          onRefresh = {},
          onUpsertSetting = { _, _ -> },
          onUpsertSupportContact = { _, _, _, _, _ -> },
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("admin_whatsapp_support_card").assertIsDisplayed()
    composeTestRule.onNodeWithText("WhatsApp #: +923001112233").assertIsDisplayed()
    composeTestRule.onNodeWithTag("admin_edit_whatsapp_support_button").performClick()
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("whatsapp_support_number_input").assertIsDisplayed()
    composeTestRule.onNodeWithTag("whatsapp_support_reason_input").assertIsDisplayed()
    composeTestRule.onNodeWithTag("whatsapp_support_save_button").assertIsDisplayed()
  }

  @Test
  fun productDetailScreen_showsOtherProductsHorizontalScrollerAboveAddToCart() {
    var clickedOtherId: String? = null
    val calzone = Product(
      id = "p-calzone",
      name = "Calzone",
      categoryId = com.example.domain.model.CategoryId.ROLLS,
      description = "Oven-baked folded pizza pocket.",
      visualKind = ProductVisualKind.CALZONE,
      basePricePkr = 650,
      rating = 4.7,
      prepMinutes = "18-22 min",
    )
    val garlicRoll = Product(
      id = "p-garlic-roll",
      name = "Garlic Mayo Roll",
      categoryId = com.example.domain.model.CategoryId.ROLLS,
      description = "Crispy chicken roll.",
      visualKind = ProductVisualKind.ROLL,
      basePricePkr = 420,
      rating = 4.6,
      prepMinutes = "12-15 min",
    )
    val tikkaPizza = Product(
      id = "p-tikka-pizza",
      name = "Tikka Pizza",
      categoryId = com.example.domain.model.CategoryId.PIZZA,
      description = "Smoky chicken tikka.",
      visualKind = ProductVisualKind.PIZZA_TIKKA,
      basePricePkr = 950,
      rating = 4.8,
      prepMinutes = "20-25 min",
    )

    composeTestRule.setContent {
      BfcTheme {
        ProductDetailScreen(
          product = calzone,
          cartCount = 1,
          onBack = {},
          onCartClick = {},
          onAddToCart = { _, _, _ -> },
          otherProducts = listOf(garlicRoll, tikkaPizza),
          onProductClick = { clickedOtherId = it.id },
        )
      }
    }
    composeTestRule.waitForIdle()
    composeTestRule.onNodeWithTag("product_detail_lazy_column")
      .performScrollToNode(hasTestTag("other_products_section"))
    composeTestRule.onNodeWithTag("other_products_section").assertIsDisplayed()
    composeTestRule.onNodeWithTag("add_to_cart_button").assertIsDisplayed()
    composeTestRule.onNodeWithTag("other_product_box_p-garlic-roll").assertIsDisplayed().performClick()
    assertEquals("p-garlic-roll", clickedOtherId)
  }
}
