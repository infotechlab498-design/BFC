package com.example.presentation.state

import android.content.Context
import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.example.data.BfcRepository
import com.example.data.DemoBfcRepository
import com.example.data.supabase.BusinessDayScheduleDto
import com.example.data.supabase.CustomerLoyaltySummaryDto
import com.example.data.supabase.MerchantAvailabilityStateDto
import com.example.data.supabase.OrderChatStateDto
import com.example.data.supabase.PublicServiceAvailabilityDto
import com.example.data.supabase.SupabaseBfcRepository
import com.example.data.supabase.SupabaseDeliveryAreaDto
import com.example.data.supabase.SupabaseRealtimeClient
import com.example.data.supabase.toDomain
import com.example.notifications.BfcNotificationHelper
import com.example.notifications.NotificationDeepLink
import com.example.domain.model.AppNotification
import com.example.domain.model.CartItem
import com.example.domain.model.CategoryId
import com.example.domain.model.CustomerAccount
import com.example.domain.model.CustomerOrder
import com.example.domain.model.FoodCategory
import com.example.domain.model.MerchantOnboardingRequest
import com.example.domain.model.MerchantPayoutSummary
import com.example.domain.model.MerchantProductPrice
import com.example.domain.model.MerchantProfile
import com.example.domain.model.OrderStatus
import com.example.domain.model.Product
import com.example.domain.model.ProductSizeOption
import com.example.domain.model.RiderDeliveryOffer
import com.example.domain.model.RiderProfile
import com.example.domain.model.SavedAddress
import com.example.domain.model.SpecialOffer
import com.example.domain.model.UserRole
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private const val STANDARD_DELIVERY_FEE_PKR = 100
private const val FREE_DELIVERY_THRESHOLD_PKR = 1500

@Immutable
data class BfcUiState(
  val backStack: List<BfcRoute> = listOf(BfcRoute.Splash),
  val selectedLocation: String = "Satellite Town, Rawalpindi",
  val availableLocations: List<String> = emptyList(),
  val categories: List<FoodCategory> = emptyList(),
  val products: List<Product> = emptyList(),
  val specialOffers: List<SpecialOffer> = emptyList(),
  val notifications: List<AppNotification> = emptyList(),
  val cartItems: List<CartItem> = emptyList(),
  val appliedOfferId: String? = null,
  val customerAccount: CustomerAccount? = null,
  val pendingCheckoutAfterAuth: Boolean = false,
  val savedAddresses: List<SavedAddress> = emptyList(),
  val selectedAddressId: String? = null,
  val gpsPinConfirmed: Boolean = true,
  val deliveryInstructions: String = "",
  val orders: List<CustomerOrder> = emptyList(),
  val showLocationSheet: Boolean = false,
  val showNotificationsSheet: Boolean = false,
  val showBlueprintDialog: Boolean = false,
  val snackbarMessage: String? = null,
  val deliveryAreas: List<SupabaseDeliveryAreaDto> = emptyList(),
  val isSupabaseLive: Boolean = false,
  val backendStatusLabel: String = "Offline demo • Add SUPABASE_ANON_KEY in Secrets",
  val isAuthBusy: Boolean = false,
  val isPlacingOrder: Boolean = false,
  val isRoleBusy: Boolean = false,
  val authErrorMessage: String? = null,
  val authNoticeMessage: String? = null,
  val merchantProfile: MerchantProfile? = null,
  val merchantOrders: List<CustomerOrder> = emptyList(),
  val merchantProducts: List<MerchantProductPrice> = emptyList(),
  val merchantPayouts: List<MerchantPayoutSummary> = emptyList(),
  val onboardingRequests: List<MerchantOnboardingRequest> = emptyList(),
  val riderProfile: RiderProfile? = null,
  val riderOffers: List<RiderDeliveryOffer> = emptyList(),
  val riderOrders: List<CustomerOrder> = emptyList(),
  // Prompt 09: Backend-verified loyalty, COD eligibility & rider-only order chat
  val loyaltySummary: CustomerLoyaltySummaryDto? = null,
  val selectedPaymentMethod: String = "PREPAID",
  val appliedRewardCode: String? = null,
  val orderChatState: OrderChatStateDto? = null,
  val isChatBusy: Boolean = false,
  val validatedDeliveryFeePkr: Int? = null,
  val validatedDiscountPkr: Int? = null,
  // Prompt 12: Real-time notifications, public availability & merchant timetable controls
  val notificationCenterUnreadCount: Int = 0,
  val urgentNotificationCount: Int = 0,
  val notificationCategoryFilter: String = "ALL",
  val notificationUnreadOnly: Boolean = false,
  val isLoadingNotifications: Boolean = false,
  val serviceAvailability: PublicServiceAvailabilityDto? = null,
  val checkoutAvailabilityError: String? = null,
  val checkoutNextAvailableAt: String? = null,
  val merchantAvailability: MerchantAvailabilityStateDto? = null,
  val isAvailabilityBusy: Boolean = false,
  val showMerchantAvailabilityScreen: Boolean = false,
  // Phase 15: Dynamic location promotions, merchant deals & delivery pricing breakdown
  val locationPromotions: List<com.example.domain.model.LocationPromotionDeal> = emptyList(),
  val isLoadingPromotions: Boolean = false,
  val promotionsError: String? = null,
  val selectedDealDetail: com.example.domain.model.LocationPromotionDeal? = null,
  val isLoadingDealDetail: Boolean = false,
  val merchantDeals: List<com.example.domain.model.MerchantDeal> = emptyList(),
  val isMerchantDealsBusy: Boolean = false,
  val checkoutDistanceStatus: String? = null,
  val checkoutRouteDistanceKm: java.math.BigDecimal? = null,
  val checkoutFreeRadiusKm: java.math.BigDecimal? = null,
  val checkoutChargeableKm: java.math.BigDecimal? = null,
  val checkoutRatePerKmPkr: java.math.BigDecimal? = null,
  val checkoutDeliveryRuleId: String? = null,
  val checkoutDeliveryRuleVersion: Int? = null,
  val checkoutDeliveryPricingMessage: String? = null,
  // Phase 15 Extension: Enabled BFC receiving accounts & manual prepaid proof submission
  val enabledPaymentAccounts: List<com.example.domain.model.PublicPaymentAccount> = emptyList(),
  val selectedPaymentProvider: String? = null,
  val paymentTxnRefDraft: String = "",
  val paymentEvidencePathDraft: String = "",
  val isSubmittingPaymentProof: Boolean = false,
  val isUploadingPaymentEvidence: Boolean = false,
  val paymentEvidenceLocalLabel: String? = null,
  val paymentEvidenceUploadError: String? = null,
  val paymentProofSubmittedForOrderIds: Set<String> = emptySet(),
  val merchantSelectedTab: Int = 0,
  // Private Customer Review & Merchant Improvement System
  val reviewableMerchants: List<com.example.domain.model.ReviewableMerchant> = emptyList(),
  val myCustomerReviews: List<com.example.domain.model.CustomerReviewItem> = emptyList(),
  val isLoadingReviews: Boolean = false,
  val isSubmittingReview: Boolean = false,
  val reviewErrorMessage: String? = null,
  val reviewSuccessMessage: String? = null,
  val merchantInstructions: List<com.example.domain.model.MerchantImprovementInstruction> = emptyList(),
  val isLoadingMerchantInstructions: Boolean = false,
  val merchantInstructionsError: String? = null,
  // Phase 17: Support WhatsApp contact & Merchant pricing modes/variants
  val supportContact: com.example.domain.model.PublicSupportContact? = null,
  val merchantPricingCatalog: List<com.example.domain.model.MerchantProductPricingItem> = emptyList(),
  val isMerchantPricingBusy: Boolean = false,
  // Phase 18: Product Gallery Config & Configurable Category Relationships
  val galleryConfig: com.example.domain.model.ProductGalleryStyleConfig =
    com.example.domain.model.ProductGalleryStyleConfig(),
  val categoryRelationships: List<com.example.domain.model.CategoryRelationshipRule> = emptyList(),
) {
  val currentRoute: BfcRoute
    get() = backStack.lastOrNull() ?: BfcRoute.Home

  val isLoggedIn: Boolean
    get() = customerAccount != null

  val totalCartCount: Int
    get() = cartItems.sumOf { it.quantity }

  val subtotalPkr: Int
    get() = cartItems.sumOf { it.lineTotalPkr }

  val deliveryFeePkr: Int
    get() = when {
      cartItems.isEmpty() -> 0
      validatedDeliveryFeePkr != null -> validatedDeliveryFeePkr
      subtotalPkr >= FREE_DELIVERY_THRESHOLD_PKR -> 0
      else -> STANDARD_DELIVERY_FEE_PKR
    }

  val appliedOffer: SpecialOffer?
    get() = specialOffers.firstOrNull { it.id == appliedOfferId }

  val discountPkr: Int
    get() {
      if (cartItems.isEmpty()) return 0
      if (validatedDiscountPkr != null) return validatedDiscountPkr.coerceAtMost(subtotalPkr)
      if (!appliedRewardCode.isNullOrBlank()) {
        val productMap = products.associateBy { it.id }
        val bestEligibleUnitPrice = cartItems.mapNotNull { item ->
          if (item.unitPricePkr <= 0 || item.quantity <= 0) return@mapNotNull null
          val product = productMap[item.productId]
          val isFullPizza = product?.categoryId == CategoryId.PIZZA &&
            item.size == ProductSizeOption.FULL &&
            !item.isOfferBundle &&
            !item.isMerchantDeal
          val isEligibleDeal = (item.isOfferBundle || item.isMerchantDeal || product?.categoryId == CategoryId.DEALS) &&
            item.unitPricePkr < 1500
          if (isFullPizza || isEligibleDeal) item.unitPricePkr else null
        }.maxOrNull() ?: 0
        if (bestEligibleUnitPrice <= 0) return 0
        val singleUnitDiscount = kotlin.math.round(bestEligibleUnitPrice * 0.70).toInt()
          .coerceAtMost(bestEligibleUnitPrice)
        return singleUnitDiscount.coerceAtMost(subtotalPkr)
      }
      val offer = appliedOffer ?: return 0
      return offer.savingsPkr.coerceAtMost((subtotalPkr * 0.45).toInt())
    }

  val finalTotalPkr: Int
    get() = (subtotalPkr + deliveryFeePkr - discountPkr).coerceAtLeast(0)

  val unreadNotificationCount: Int
    get() = maxOf(notificationCenterUnreadCount, notifications.count { it.isUnread })

  val selectedAddress: SavedAddress?
    get() = savedAddresses.firstOrNull { it.id == selectedAddressId } ?: savedAddresses.firstOrNull()

  val freeDeliveryRemainingPkr: Int
    get() = (FREE_DELIVERY_THRESHOLD_PKR - subtotalPkr).coerceAtLeast(0)
}

class BfcViewModel(
  private val repository: BfcRepository = DemoBfcRepository(),
  private val supabaseRepository: SupabaseBfcRepository? = repository as? SupabaseBfcRepository,
) : ViewModel() {

  private val _uiState = MutableStateFlow(
    run {
      val locations = repository.getSavedLocations()
      val addresses = repository.getDefaultAddresses()
      val configured = supabaseRepository?.isSupabaseConfigured == true
      BfcUiState(
        selectedLocation = locations.first(),
        availableLocations = locations,
        categories = repository.getCategories(),
        products = repository.getProducts(),
        specialOffers = repository.getSpecialOffers(),
        notifications = repository.getNotifications(),
        savedAddresses = addresses,
        selectedAddressId = addresses.firstOrNull()?.id,
        orders = repository.getSeedOrders(),
        categoryRelationships = repository.getCategoryRelationships(),
        isSupabaseLive = false,
        backendStatusLabel = if (configured) {
          "Connecting to Supabase (cweyhahqcggeeujvxbwd)…"
        } else {
          "Offline demo • Add SUPABASE_ANON_KEY in Secrets"
        },
      )
    }
  )
  val uiState: StateFlow<BfcUiState> = _uiState.asStateFlow()

  private var nextOrderNumber = 1025
  private var realtimeClient: SupabaseRealtimeClient? = null
  private var onAdminRealtimeSignal: (() -> Unit)? = null
  private var experienceConfigJob: kotlinx.coroutines.Job? = null
  private var catalogPricingJob: kotlinx.coroutines.Job? = null

  init {
    bootstrapSupabase()
  }

  override fun onCleared() {
    realtimeClient?.stop()
    realtimeClient = null
    super.onCleared()
  }

  fun attachAdminRealtimeCallback(callback: (() -> Unit)?) {
    onAdminRealtimeSignal = callback
  }

  private fun bootstrapSupabase() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return

    viewModelScope.launch {
      supa.fetchLiveCatalog().onSuccess { snapshot ->
        val areaLabels = snapshot.deliveryAreas.map { it.displayLabel }.ifEmpty { _uiState.value.availableLocations }
        _uiState.update { state ->
          state.copy(
            categories = snapshot.categories.ifEmpty { state.categories },
            products = snapshot.products.ifEmpty { state.products },
            specialOffers = snapshot.offers.ifEmpty { state.specialOffers },
            deliveryAreas = snapshot.deliveryAreas,
            availableLocations = areaLabels,
            selectedLocation = if (areaLabels.contains(state.selectedLocation)) state.selectedLocation else areaLabels.first(),
            isSupabaseLive = true,
            backendStatusLabel = "Live Supabase • cweyhahqcggeeujvxbwd",
          )
        }
        refreshServiceAvailability()
        refreshPublicCatalogPricing()
        refreshProductExperienceConfig()
        refreshLocationPromotions()
        refreshEnabledPaymentAccounts()
        refreshPublicSupportContact()
      }.onFailure { err ->
        _uiState.update {
          it.copy(
            isSupabaseLive = false,
            backendStatusLabel = "Supabase unreachable (using cached demo): ${err.message?.take(48) ?: "network"}",
          )
        }
      }

      val restored = supa.restoreActiveSession()
      if (restored != null) {
        _uiState.update { it.copy(customerAccount = restored) }
        refreshDataForRole(supa, restored)
      }
    }
  }

  private fun startRealtimeForSession(supa: SupabaseBfcRepository, account: CustomerAccount) {
    val session = supa.sessionStore.currentSession() ?: return
    val client = realtimeClient ?: SupabaseRealtimeClient(
      sessionStore = supa.sessionStore,
      onNotificationChange = {
        viewModelScope.launch {
          refreshNotificationsCenter()
          if (_uiState.value.customerAccount?.role == UserRole.SUPER_ADMIN) {
            onAdminRealtimeSignal?.invoke()
          }
        }
      },
      onOrderChange = {
        viewModelScope.launch {
          when (_uiState.value.customerAccount?.role) {
            UserRole.MERCHANT -> refreshMerchantDashboard()
            UserRole.RIDER -> refreshRiderDashboard()
            UserRole.SUPER_ADMIN -> onAdminRealtimeSignal?.invoke()
            UserRole.CUSTOMER -> refreshLiveOrdersQuiet()
            null -> Unit
          }
        }
      },
    ).also { realtimeClient = it }
    client.start(session.userId, account.role.name)
  }

  private fun refreshDataForRole(supa: SupabaseBfcRepository, account: CustomerAccount) {
    startRealtimeForSession(supa, account)
    refreshNotificationsCenter()
    when (account.role) {
      UserRole.CUSTOMER -> refreshAuthenticatedCustomerData(supa)
      UserRole.MERCHANT -> refreshMerchantDashboard()
      UserRole.RIDER -> refreshRiderDashboard()
      UserRole.SUPER_ADMIN -> Unit
    }
  }

  private fun refreshAuthenticatedCustomerData(supa: SupabaseBfcRepository) {
    viewModelScope.launch {
      supa.fetchMyAddresses().onSuccess { addrs ->
        if (addrs.isNotEmpty()) {
          val defaultAddr = addrs.firstOrNull { it.isDefault } ?: addrs.first()
          _uiState.update { it.copy(savedAddresses = addrs, selectedAddressId = defaultAddr.id) }
        }
      }
      supa.fetchMyOrders().onSuccess { orders ->
        _uiState.update { it.copy(orders = orders) }
      }
      supa.fetchMyNotifications().onSuccess { notifs ->
        if (notifs.isNotEmpty()) {
          _uiState.update { it.copy(notifications = notifs) }
        }
      }
      supa.fetchMyOnboardingRequests().onSuccess { reqs ->
        _uiState.update { it.copy(onboardingRequests = reqs) }
      }
      supa.fetchMyLoyaltySummary().onSuccess { loyalty ->
        _uiState.update { state ->
          val nextMethod = if (state.selectedPaymentMethod == "COD" && (!loyalty.isCodVerified || loyalty.codBlocked)) {
            "PREPAID"
          } else {
            state.selectedPaymentMethod
          }
          state.copy(loyaltySummary = loyalty, selectedPaymentMethod = nextMethod)
        }
      }
    }
  }

  fun finishSplash() {
    _uiState.update { state ->
      if (state.currentRoute == BfcRoute.Splash) {
        state.copy(backStack = listOf(BfcRoute.Home))
      } else {
        state
      }
    }
  }

  fun navigateTo(route: BfcRoute) {
    _uiState.update { state ->
      if (state.currentRoute == route) return@update state
      state.copy(backStack = state.backStack + route)
    }
  }

  fun selectBottomTab(tab: BottomNavTab) {
    val target = when (tab) {
      BottomNavTab.HOME -> BfcRoute.Home
      BottomNavTab.CATEGORIES -> BfcRoute.Categories
      BottomNavTab.OFFERS -> BfcRoute.SpecialOffers
      BottomNavTab.ORDERS -> BfcRoute.Orders
      BottomNavTab.PROFILE -> BfcRoute.Profile
    }
    _uiState.update { state ->
      val stack = if (target == BfcRoute.Home) {
        listOf(BfcRoute.Home)
      } else {
        listOf(BfcRoute.Home, target)
      }
      state.copy(backStack = stack)
    }
  }

  fun navigateBack() {
    _uiState.update { state ->
      if (state.backStack.size > 1) {
        state.copy(backStack = state.backStack.dropLast(1))
      } else {
        state
      }
    }
  }

  fun openProductListing(categoryId: CategoryId? = null, initialQuery: String = "") {
    navigateTo(BfcRoute.ProductListing(categoryId = categoryId, initialQuery = initialQuery))
  }

  fun openProductDetail(productId: String) {
    navigateTo(BfcRoute.ProductDetail(productId))
  }

  fun openOfferDetail(offerId: String) {
    navigateTo(BfcRoute.OfferDetail(offerId))
  }

  fun openCart() {
    navigateTo(BfcRoute.Cart)
  }

  fun addProductToCart(
    product: Product,
    size: ProductSizeOption = product.defaultSize,
    quantity: Int = 1,
    showToast: Boolean = true,
  ) {
    if (product.hasActiveVariants) {
      addProductToCart(
        product = product,
        variant = product.activeVariants.first(),
        quantity = quantity,
        showToast = showToast,
      )
      return
    }
    val unitPrice = product.priceForSize(size)
    val key = "${product.id}_${size.name}"
    val label = if (product.supportsHalfAndFull) product.labelForSize(size) else null
    _uiState.update { state ->
      val existing = state.cartItems.firstOrNull { it.key == key }
      val updated = if (existing != null) {
        state.cartItems.map {
          if (it.key == key) it.copy(quantity = it.quantity + quantity) else it
        }
      } else {
        state.cartItems + CartItem(
          key = key,
          productId = product.id,
          name = product.name,
          visualKind = product.visualKind,
          size = size,
          unitPricePkr = unitPrice,
          quantity = quantity,
          pricingMode = product.pricingMode,
          variantLabel = label,
        )
      }
      state.copy(
        cartItems = updated,
        validatedDeliveryFeePkr = null,
        validatedDiscountPkr = null,
        snackbarMessage = if (showToast) "Added ${product.name} to cart" else state.snackbarMessage,
      )
    }
    supabaseRepository?.resetCheckoutIdempotencyKey()
    val syncedItem = _uiState.value.cartItems.firstOrNull { it.key == key }
    if (syncedItem != null && _uiState.value.isLoggedIn && supabaseRepository?.isSupabaseConfigured == true) {
      viewModelScope.launch { supabaseRepository.syncCartItemUpsert(syncedItem) }
    }
  }

  fun addProductToCart(
    product: Product,
    variant: com.example.domain.model.ProductVariantOption,
    quantity: Int = 1,
    showToast: Boolean = true,
  ) {
    val key = "${product.id}_var_${variant.variantId}"
    val unitPrice = variant.customerPriceIntPkr.coerceAtLeast(1)
    _uiState.update { state ->
      val existing = state.cartItems.firstOrNull { it.key == key }
      val updated = if (existing != null) {
        state.cartItems.map {
          if (it.key == key) it.copy(quantity = it.quantity + quantity) else it
        }
      } else {
        state.cartItems + CartItem(
          key = key,
          productId = product.id,
          name = product.name,
          visualKind = product.visualKind,
          size = ProductSizeOption.STANDARD,
          unitPricePkr = unitPrice,
          quantity = quantity,
          pricingMode = com.example.domain.model.PricingMode.VARIANT,
          variantId = variant.variantId,
          variantLabel = variant.displayName,
          sizeMeasurement = variant.sizeMeasurement.takeIf { it.isNotBlank() },
        )
      }
      state.copy(
        cartItems = updated,
        validatedDeliveryFeePkr = null,
        validatedDiscountPkr = null,
        snackbarMessage = if (showToast) "Added ${product.name} (${variant.displayName}) to cart" else state.snackbarMessage,
      )
    }
    supabaseRepository?.resetCheckoutIdempotencyKey()
    val syncedItem = _uiState.value.cartItems.firstOrNull { it.key == key }
    if (syncedItem != null && _uiState.value.isLoggedIn && supabaseRepository?.isSupabaseConfigured == true) {
      viewModelScope.launch { supabaseRepository.syncCartItemUpsert(syncedItem) }
    }
  }

  fun addSpecialOfferToCart(offer: SpecialOffer) {
    val key = "offer_${offer.id}"
    _uiState.update { state ->
      val existing = state.cartItems.firstOrNull { it.key == key }
      val updated = if (existing != null) {
        state.cartItems.map {
          if (it.key == key) it.copy(quantity = it.quantity + 1) else it
        }
      } else {
        state.cartItems + CartItem(
          key = key,
          productId = offer.linkedProductId ?: offer.id,
          name = offer.title,
          visualKind = offer.visualKind,
          size = ProductSizeOption.STANDARD,
          unitPricePkr = offer.discountedPricePkr,
          quantity = 1,
          isOfferBundle = true,
        )
      }
      state.copy(
        cartItems = updated,
        appliedOfferId = null,
        validatedDeliveryFeePkr = null,
        validatedDiscountPkr = null,
        snackbarMessage = "Deal added: ${offer.highlightBadge} applied!",
      )
    }
    supabaseRepository?.resetCheckoutIdempotencyKey()
    val syncedItem = _uiState.value.cartItems.firstOrNull { it.key == key }
    if (syncedItem != null && _uiState.value.isLoggedIn && supabaseRepository?.isSupabaseConfigured == true) {
      viewModelScope.launch { supabaseRepository.syncCartItemUpsert(syncedItem) }
    }
  }

  fun updateCartItemQuantity(key: String, delta: Int) {
    _uiState.update { state ->
      val updated = state.cartItems.mapNotNull { item ->
        if (item.key != key) {
          item
        } else {
          val next = item.quantity + delta
          if (next <= 0) null else item.copy(quantity = next)
        }
      }
      state.copy(
        cartItems = updated,
        appliedOfferId = if (updated.isEmpty()) null else state.appliedOfferId,
        validatedDeliveryFeePkr = null,
        validatedDiscountPkr = null,
      )
    }
    supabaseRepository?.resetCheckoutIdempotencyKey()
    if (_uiState.value.isLoggedIn && supabaseRepository?.isSupabaseConfigured == true) {
      val item = _uiState.value.cartItems.firstOrNull { it.key == key }
      viewModelScope.launch {
        if (item != null) supabaseRepository.syncCartItemUpsert(item)
        else supabaseRepository.syncCartItemDelete(key)
      }
    }
  }

  fun removeCartItem(key: String) {
    _uiState.update { state ->
      val updated = state.cartItems.filterNot { it.key == key }
      state.copy(
        cartItems = updated,
        appliedOfferId = if (updated.isEmpty()) null else state.appliedOfferId,
        validatedDeliveryFeePkr = null,
        validatedDiscountPkr = null,
      )
    }
    supabaseRepository?.resetCheckoutIdempotencyKey()
    if (_uiState.value.isLoggedIn && supabaseRepository?.isSupabaseConfigured == true) {
      viewModelScope.launch { supabaseRepository.syncCartItemDelete(key) }
    }
  }

  fun clearCart() {
    _uiState.update {
      it.copy(
        cartItems = emptyList(),
        appliedOfferId = null,
        appliedRewardCode = null,
        validatedDeliveryFeePkr = null,
        validatedDiscountPkr = null,
        snackbarMessage = "Cart cleared",
      )
    }
    supabaseRepository?.resetCheckoutIdempotencyKey()
    if (_uiState.value.isLoggedIn && supabaseRepository?.isSupabaseConfigured == true) {
      viewModelScope.launch { supabaseRepository.syncCartClear() }
    }
  }

  fun proceedToCheckoutFromCart() {
    val state = _uiState.value
    if (state.cartItems.isEmpty()) {
      _uiState.update { it.copy(snackbarMessage = "Your cart is empty") }
      return
    }
    if (state.isLoggedIn) {
      validateCurrentCheckout()
      navigateTo(BfcRoute.Checkout)
    } else {
      _uiState.update {
        it.copy(
          pendingCheckoutAfterAuth = true,
          backStack = it.backStack + BfcRoute.Login,
          snackbarMessage = "Please sign in or create an account to place your order",
        )
      }
    }
  }

  fun loginCustomer(email: String, password: String) {
    val supa = supabaseRepository
    if (supa != null && supa.isSupabaseConfigured) {
      if (_uiState.value.isAuthBusy) return
      _uiState.update { it.copy(isAuthBusy = true, authErrorMessage = null, authNoticeMessage = null) }
      viewModelScope.launch {
        supa.signIn(email, password)
          .onSuccess { account ->
            if (account.role == UserRole.CUSTOMER) {
              val guestItems = _uiState.value.cartItems
              if (guestItems.isNotEmpty()) {
                supa.mergeGuestCart(guestItems)
              }
            }
            _uiState.update { it.copy(isAuthBusy = false, authErrorMessage = null) }
            completeAuth(account, "Welcome back, ${account.fullName}!")
            refreshDataForRole(supa, account)
          }
          .onFailure { err ->
            val msg = err.message ?: "Unable to sign in. Please try again."
            _uiState.update {
              it.copy(
                isAuthBusy = false,
                authErrorMessage = msg,
                snackbarMessage = msg,
              )
            }
          }
      }
      return
    }

    val displayName = email.substringBefore("@")
      .replace(".", " ")
      .replace("_", " ")
      .split(" ")
      .filter { it.isNotBlank() }
      .joinToString(" ") { part -> part.replaceFirstChar { it.uppercase() } }
      .ifBlank { "BFC Customer" }

    val account = CustomerAccount(
      fullName = displayName,
      email = email.trim(),
      phone = "0300-1234567",
    )
    completeAuth(account, "Welcome back, $displayName! (demo)")
  }

  fun signupCustomer(fullName: String, email: String, phone: String, password: String = "") {
    val supa = supabaseRepository
    if (supa != null && supa.isSupabaseConfigured) {
      if (_uiState.value.isAuthBusy) return
      _uiState.update { it.copy(isAuthBusy = true, authErrorMessage = null, authNoticeMessage = null) }
      viewModelScope.launch {
        supa.signUp(fullName, email, phone, password)
          .onSuccess { account ->
            val guestItems = _uiState.value.cartItems
            if (guestItems.isNotEmpty()) {
              supa.mergeGuestCart(guestItems)
            }
            _uiState.update { it.copy(isAuthBusy = false, authErrorMessage = null) }
            completeAuth(account, "Account created! Welcome to BFC.")
            refreshDataForRole(supa, account)
          }
          .onFailure { err ->
            val msg = err.message ?: "Unable to create account."
            val isConfirmNotice = msg.contains("check your email", ignoreCase = true)
            _uiState.update {
              it.copy(
                isAuthBusy = false,
                authErrorMessage = if (isConfirmNotice) null else msg,
                authNoticeMessage = if (isConfirmNotice) msg else null,
                snackbarMessage = msg,
              )
            }
          }
      }
      return
    }

    val account = CustomerAccount(
      fullName = fullName.trim(),
      email = email.trim(),
      phone = phone.trim(),
    )
    completeAuth(account, "Account created! Welcome to BFC. (demo)")
  }

  fun requestPasswordReset(email: String) {
    val trimmed = email.trim()
    if (trimmed.isBlank()) {
      showMessage("Please enter your email address first.")
      return
    }
    val supa = supabaseRepository
    if (supa != null && supa.isSupabaseConfigured) {
      _uiState.update { it.copy(isAuthBusy = true, authErrorMessage = null) }
      viewModelScope.launch {
        supa.requestPasswordReset(trimmed)
          .onSuccess {
            val msg = "Password reset link sent to $trimmed."
            _uiState.update { it.copy(isAuthBusy = false, authNoticeMessage = msg, snackbarMessage = msg) }
          }
          .onFailure { err ->
            val msg = err.message ?: "Could not send reset email."
            _uiState.update { it.copy(isAuthBusy = false, authErrorMessage = msg, snackbarMessage = msg) }
          }
      }
    } else {
      showMessage("Demo mode: reset instructions would be sent to $trimmed.")
    }
  }

  fun clearAuthFeedback() {
    _uiState.update { it.copy(authErrorMessage = null, authNoticeMessage = null) }
  }

  private fun completeAuth(account: CustomerAccount, welcomeMessage: String) {
    _uiState.update { state ->
      val nextStack = if (account.role == UserRole.CUSTOMER) {
        if (state.pendingCheckoutAfterAuth) {
          val cleaned = state.backStack.filterNot { it == BfcRoute.Login || it == BfcRoute.Signup }
          cleaned + BfcRoute.Checkout
        } else {
          state.backStack.filterNot { it == BfcRoute.Login || it == BfcRoute.Signup }
            .ifEmpty { listOf(BfcRoute.Home) }
        }
      } else {
        listOf(BfcRoute.Home)
      }
      state.copy(
        customerAccount = account,
        pendingCheckoutAfterAuth = false,
        authErrorMessage = null,
        authNoticeMessage = null,
        backStack = nextStack,
        snackbarMessage = welcomeMessage,
      )
    }
  }

  fun logout() {
    realtimeClient?.stop()
    val supa = supabaseRepository
    if (supa != null && supa.isSupabaseConfigured) {
      viewModelScope.launch { supa.signOut() }
    }
    val baselineAddresses = repository.getDefaultAddresses()
    _uiState.update {
      it.copy(
        customerAccount = null,
        pendingCheckoutAfterAuth = false,
        authErrorMessage = null,
        authNoticeMessage = null,
        savedAddresses = baselineAddresses,
        selectedAddressId = baselineAddresses.firstOrNull()?.id,
        orders = if (it.isSupabaseLive) emptyList() else repository.getSeedOrders(),
        notifications = if (it.isSupabaseLive) emptyList() else repository.getNotifications(),
        notificationCenterUnreadCount = 0,
        urgentNotificationCount = 0,
        merchantProfile = null,
        merchantOrders = emptyList(),
        merchantProducts = emptyList(),
        merchantPayouts = emptyList(),
        merchantAvailability = null,
        showMerchantAvailabilityScreen = false,
        onboardingRequests = emptyList(),
        riderProfile = null,
        riderOffers = emptyList(),
        riderOrders = emptyList(),
        loyaltySummary = null,
        selectedPaymentMethod = "PREPAID",
        appliedRewardCode = null,
        orderChatState = null,
        validatedDeliveryFeePkr = null,
        validatedDiscountPkr = null,
        checkoutAvailabilityError = null,
        checkoutNextAvailableAt = null,
        reviewableMerchants = emptyList(),
        myCustomerReviews = emptyList(),
        reviewErrorMessage = null,
        reviewSuccessMessage = null,
        merchantInstructions = emptyList(),
        merchantInstructionsError = null,
        merchantPricingCatalog = emptyList(),
        isMerchantPricingBusy = false,
        backStack = listOf(BfcRoute.Home),
        snackbarMessage = "Signed out successfully",
      )
    }
  }

  fun selectAddress(addressId: String) {
    _uiState.update { it.copy(selectedAddressId = addressId) }
    val addr = _uiState.value.savedAddresses.firstOrNull { it.id == addressId }
    if (addr != null) {
      refreshLocationPromotions()
      validateCurrentCheckout()
    }
  }

  fun confirmGpsLocation() {
    _uiState.update {
      it.copy(
        gpsPinConfirmed = true,
        snackbarMessage = "GPS pin confirmed for ${it.selectedLocation}",
      )
    }
  }

  fun updateDeliveryInstructions(text: String) {
    _uiState.update { it.copy(deliveryInstructions = text) }
  }

  fun addSavedAddress(label: String, fullAddress: String) {
    val state = _uiState.value
    val supa = supabaseRepository
    if (supa != null && supa.isSupabaseConfigured && supa.sessionStore.currentSession() != null) {
      val matchedArea = state.deliveryAreas.firstOrNull {
        it.displayLabel.equals(state.selectedLocation, ignoreCase = true) ||
          state.selectedLocation.contains(it.name, ignoreCase = true)
      } ?: state.deliveryAreas.firstOrNull()
      viewModelScope.launch {
        supa.saveAddress(label, fullAddress, matchedArea, state.selectedLocation)
          .onSuccess { saved ->
            _uiState.update {
              it.copy(
                savedAddresses = listOf(saved) + it.savedAddresses.filterNot { a -> a.id == saved.id },
                selectedAddressId = saved.id,
                snackbarMessage = "Address saved to your account",
              )
            }
          }
          .onFailure { err ->
            showMessage(err.message ?: "Could not save address.")
          }
      }
      return
    }

    val newAddr = SavedAddress(
      id = "addr_${System.currentTimeMillis()}",
      label = label.trim().ifBlank { "Other" },
      fullAddress = fullAddress.trim(),
      area = state.selectedLocation,
      gpsConfirmed = true,
    )
    _uiState.update {
      it.copy(
        savedAddresses = listOf(newAddr) + it.savedAddresses,
        selectedAddressId = newAddr.id,
        snackbarMessage = "Address saved",
      )
    }
  }

  fun deleteSavedAddress(addressId: String) {
    val supa = supabaseRepository
    if (supa != null && supa.isSupabaseConfigured && supa.sessionStore.currentSession() != null) {
      viewModelScope.launch {
        supa.deleteAddress(addressId)
          .onSuccess {
            _uiState.update { st ->
              val remaining = st.savedAddresses.filterNot { it.id == addressId }
              st.copy(
                savedAddresses = remaining,
                selectedAddressId = if (st.selectedAddressId == addressId) remaining.firstOrNull()?.id else st.selectedAddressId,
                snackbarMessage = "Address removed",
              )
            }
          }
          .onFailure { err -> showMessage(err.message ?: "Could not delete address.") }
      }
      return
    }
    _uiState.update { st ->
      val remaining = st.savedAddresses.filterNot { it.id == addressId }
      st.copy(
        savedAddresses = remaining,
        selectedAddressId = if (st.selectedAddressId == addressId) remaining.firstOrNull()?.id else st.selectedAddressId,
        snackbarMessage = "Address removed",
      )
    }
  }

  fun setDefaultAddress(addressId: String) {
    val supa = supabaseRepository
    if (supa != null && supa.isSupabaseConfigured && supa.sessionStore.currentSession() != null) {
      viewModelScope.launch {
        supa.setDefaultAddress(addressId)
          .onSuccess {
            _uiState.update { st ->
              st.copy(
                savedAddresses = st.savedAddresses.map { it.copy(isDefault = it.id == addressId) },
                selectedAddressId = addressId,
                snackbarMessage = "Default address updated",
              )
            }
          }
          .onFailure { err -> showMessage(err.message ?: "Could not set default address.") }
      }
      return
    }
    _uiState.update { st ->
      st.copy(
        savedAddresses = st.savedAddresses.map { it.copy(isDefault = it.id == addressId) },
        selectedAddressId = addressId,
        snackbarMessage = "Default address updated",
      )
    }
  }

  fun updateCustomerProfile(fullName: String, phone: String) {
    val trimmedName = fullName.trim()
    val trimmedPhone = phone.trim()
    if (trimmedName.length < 3) {
      showMessage("Name must be at least 3 characters.")
      return
    }
    val supa = supabaseRepository
    if (supa != null && supa.isSupabaseConfigured && supa.sessionStore.currentSession() != null) {
      viewModelScope.launch {
        supa.updateProfile(trimmedName, trimmedPhone)
          .onSuccess { updated ->
            _uiState.update {
              it.copy(customerAccount = updated, snackbarMessage = "Profile updated")
            }
          }
          .onFailure { err -> showMessage(err.message ?: "Could not update profile.") }
      }
      return
    }
    _uiState.update { st ->
      val updated = st.customerAccount?.copy(fullName = trimmedName, phone = trimmedPhone)
      st.copy(customerAccount = updated, snackbarMessage = "Profile updated (demo)")
    }
  }

  fun submitMerchantOnboarding(
    kitchenName: String,
    city: String,
    areaName: String,
    address: String,
    contactPhone: String,
    notes: String,
  ) {
    val supa = supabaseRepository
    if (supa == null || !supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null) {
      showMessage("Sign in with Supabase configured to submit a partner application.")
      return
    }
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.submitMerchantOnboarding(kitchenName, city, areaName, address, contactPhone, notes)
        .onSuccess { created ->
          _uiState.update {
            it.copy(
              isRoleBusy = false,
              onboardingRequests = listOf(created) + it.onboardingRequests,
              snackbarMessage = "Partner application submitted for review!",
            )
          }
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "Could not submit application.")
          }
        }
    }
  }

  // ---- Merchant Role Dashboard Actions ----

  fun refreshMerchantDashboard() {
    val supa = supabaseRepository ?: return
    val merchantId = _uiState.value.customerAccount?.merchantId ?: return
    if (!supa.isSupabaseConfigured) return
    _uiState.update { it.copy(isRoleBusy = true) }
    val nameMap = _uiState.value.products.associate { it.id to it.name }
    viewModelScope.launch {
      supa.fetchMerchantProfile(merchantId).onSuccess { prof ->
        _uiState.update { it.copy(merchantProfile = prof) }
      }
      supa.fetchMerchantOrders(merchantId).onSuccess { orders ->
        _uiState.update { it.copy(merchantOrders = orders) }
      }
      supa.fetchMerchantProducts(merchantId, nameMap).onSuccess { items ->
        _uiState.update { it.copy(merchantProducts = items) }
      }
      supa.fetchMerchantPayouts().onSuccess { payouts ->
        _uiState.update { it.copy(merchantPayouts = payouts) }
      }
      supa.fetchMerchantAvailabilityState().onSuccess { avail ->
        _uiState.update { it.copy(merchantAvailability = avail) }
      }
      supa.merchantListMyDeals().onSuccess { deals ->
        _uiState.update { it.copy(merchantDeals = deals) }
      }
      supa.merchantListMyImprovementInstructions().onSuccess { instructions ->
        _uiState.update { it.copy(merchantInstructions = instructions, merchantInstructionsError = null) }
      }
      supa.merchantGetMyPricingCatalog().onSuccess { catalog ->
        _uiState.update { it.copy(merchantPricingCatalog = catalog) }
      }
      _uiState.update { it.copy(isRoleBusy = false) }
    }
  }

  fun performMerchantOrderAction(orderUuid: String, action: String) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.merchantOrderAction(orderUuid, action)
        .onSuccess {
          showMessage("Order updated: ${action.replace('_', ' ')}")
          refreshMerchantDashboard()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "Action failed.") }
        }
    }
  }

  fun toggleMerchantOpen(isOpen: Boolean) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.toggleMerchantOpen(isOpen)
        .onSuccess {
          _uiState.update { st ->
            st.copy(
              isRoleBusy = false,
              merchantProfile = st.merchantProfile?.copy(isOpenNow = isOpen),
              snackbarMessage = if (isOpen) "Kitchen is now OPEN" else "Kitchen is now CLOSED",
            )
          }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "Could not update status.") }
        }
    }
  }

  fun submitMerchantSupplyPrice(
    productId: String,
    standardPkr: Int?,
    halfPkr: Int?,
    fullPkr: Int?,
    outOfStock: Boolean?,
  ) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.submitSupplyPrice(productId, standardPkr, halfPkr, fullPkr, outOfStock)
        .onSuccess {
          showMessage("Supply update submitted")
          refreshMerchantDashboard()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "Update failed.") }
        }
    }
  }

  // ---- Phase 15: Merchant Deals & Location Promotions Actions ----

  fun submitMerchantBasePriceDecimal(
    productId: String,
    standardPkr: Double?,
    halfPkr: Double?,
    fullPkr: Double?,
    outOfStock: Boolean?,
  ) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.submitMerchantBasePriceDecimal(productId, standardPkr, halfPkr, fullPkr, outOfStock)
        .onSuccess {
          showMessage("Base price submitted for Super Admin review")
          refreshMerchantDashboard()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "Update failed.") }
        }
    }
  }

  fun refreshMerchantPricingCatalog() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return
    _uiState.update { it.copy(isMerchantPricingBusy = true) }
    viewModelScope.launch {
      supa.merchantGetMyPricingCatalog()
        .onSuccess { catalog ->
          _uiState.update { it.copy(merchantPricingCatalog = catalog, isMerchantPricingBusy = false) }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMerchantPricingBusy = false, snackbarMessage = err.message ?: "Could not load pricing catalog.") }
        }
    }
  }

  fun submitMerchantProductPricing(
    request: com.example.data.supabase.RpcMerchantSubmitProductPricingRequest,
    onDone: (Boolean) -> Unit = {},
  ) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isMerchantPricingBusy = true) }
    viewModelScope.launch {
      supa.merchantSubmitProductPricing(request)
        .onSuccess {
          val msg = if (request.submitForApproval) {
            "Product pricing submitted for Super Admin review"
          } else {
            "Draft product pricing saved"
          }
          _uiState.update { it.copy(isMerchantPricingBusy = false, snackbarMessage = msg) }
          refreshMerchantDashboard()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMerchantPricingBusy = false, snackbarMessage = err.message ?: "Could not save product pricing.") }
          onDone(false)
        }
    }
  }

  fun toggleMerchantVariantActive(variantId: String, isActive: Boolean) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isMerchantPricingBusy = true) }
    viewModelScope.launch {
      supa.merchantToggleVariantActive(variantId, isActive)
        .onSuccess {
          _uiState.update {
            it.copy(
              isMerchantPricingBusy = false,
              snackbarMessage = if (isActive) "Variant activated" else "Variant deactivated",
            )
          }
          refreshMerchantPricingCatalog()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMerchantPricingBusy = false, snackbarMessage = err.message ?: "Could not update variant status.") }
        }
    }
  }

  fun reorderMerchantVariants(productId: String, variantIds: List<String>) {
    val supa = supabaseRepository ?: return
    if (variantIds.isEmpty()) return
    _uiState.update { it.copy(isMerchantPricingBusy = true) }
    viewModelScope.launch {
      supa.merchantReorderVariants(productId, variantIds)
        .onSuccess {
          _uiState.update { it.copy(isMerchantPricingBusy = false, snackbarMessage = "Variant order updated") }
          refreshMerchantPricingCatalog()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMerchantPricingBusy = false, snackbarMessage = err.message ?: "Could not reorder variants.") }
        }
    }
  }

  fun deleteDraftMerchantVariant(variantId: String, onDone: (Boolean) -> Unit = {}) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isMerchantPricingBusy = true) }
    viewModelScope.launch {
      supa.merchantDeleteDraftVariant(variantId)
        .onSuccess {
          _uiState.update { it.copy(isMerchantPricingBusy = false, snackbarMessage = "Draft variant removed") }
          refreshMerchantPricingCatalog()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMerchantPricingBusy = false, snackbarMessage = err.message ?: "Could not remove draft variant.") }
          onDone(false)
        }
    }
  }

  fun refreshMerchantDeals() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return
    _uiState.update { it.copy(isMerchantDealsBusy = true) }
    viewModelScope.launch {
      supa.merchantListMyDeals()
        .onSuccess { list ->
          _uiState.update { it.copy(merchantDeals = list, isMerchantDealsBusy = false) }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMerchantDealsBusy = false, snackbarMessage = err.message ?: "Could not load deals.") }
        }
    }
  }

  fun upsertMerchantDeal(
    request: com.example.data.supabase.RpcMerchantUpsertDealRequest,
    onDone: (Boolean) -> Unit = {},
  ) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isMerchantDealsBusy = true) }
    viewModelScope.launch {
      supa.merchantUpsertDeal(request)
        .onSuccess {
          _uiState.update { it.copy(isMerchantDealsBusy = false, snackbarMessage = "Deal submitted for Super Admin review.") }
          refreshMerchantDeals()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMerchantDealsBusy = false, snackbarMessage = err.message ?: "Could not save deal.") }
          onDone(false)
        }
    }
  }

  fun toggleMerchantDealPause(dealId: String, paused: Boolean) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isMerchantDealsBusy = true) }
    viewModelScope.launch {
      supa.merchantToggleDealPause(dealId, paused)
        .onSuccess {
          _uiState.update {
            it.copy(
              isMerchantDealsBusy = false,
              snackbarMessage = if (paused) "Deal paused" else "Deal resumed",
            )
          }
          refreshMerchantDeals()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMerchantDealsBusy = false, snackbarMessage = err.message ?: "Could not update deal.") }
        }
    }
  }

  fun refreshLocationPromotions(areaIdOverride: String? = null) {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return
    val state = _uiState.value
    val areaId = areaIdOverride ?: state.deliveryAreas.firstOrNull {
      it.displayLabel.equals(state.selectedLocation, ignoreCase = true) ||
        state.selectedLocation.contains(it.name, ignoreCase = true)
    }?.id ?: state.deliveryAreas.firstOrNull()?.id ?: return

    _uiState.update { it.copy(isLoadingPromotions = true, promotionsError = null) }
    viewModelScope.launch {
      supa.getLocationPromotions(areaId = areaId, limit = 20)
        .onSuccess { deals ->
          _uiState.update {
            it.copy(
              locationPromotions = deals,
              isLoadingPromotions = false,
              promotionsError = null,
            )
          }
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isLoadingPromotions = false,
              promotionsError = err.message ?: "Unable to load area deals.",
            )
          }
        }
    }
  }

  fun openDealDetail(dealId: String) {
    val state = _uiState.value
    val cached = state.locationPromotions.firstOrNull { it.dealId == dealId }
    _uiState.update {
      it.copy(
        selectedDealDetail = cached,
        isLoadingDealDetail = cached == null,
      )
    }
    navigateTo(BfcRoute.DealDetail(dealId))
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) {
      _uiState.update { it.copy(isLoadingDealDetail = false) }
      return
    }
    val areaId = state.deliveryAreas.firstOrNull {
      it.displayLabel.equals(state.selectedLocation, ignoreCase = true) ||
        state.selectedLocation.contains(it.name, ignoreCase = true)
    }?.id
    viewModelScope.launch {
      supa.getPublicDealDetail(dealId = dealId, areaId = areaId)
        .onSuccess { detail ->
          _uiState.update {
            it.copy(
              selectedDealDetail = detail ?: it.selectedDealDetail,
              isLoadingDealDetail = false,
            )
          }
        }
        .onFailure {
          _uiState.update { it.copy(isLoadingDealDetail = false) }
        }
    }
  }

  fun addMerchantDealToCart(deal: com.example.domain.model.LocationPromotionDeal) {
    val unitPriceInt = deal.customerDealPricePkr.setScale(0, java.math.RoundingMode.HALF_UP).toInt().coerceAtLeast(1)
    val itemKey = "deal_${deal.dealId}"
    val productId = deal.items.firstOrNull()?.productId ?: deal.dealId
    _uiState.update { st ->
      val existing = st.cartItems.firstOrNull { it.key == itemKey }
      val updated = if (existing != null) {
        st.cartItems.map { if (it.key == itemKey) it.copy(quantity = it.quantity + 1) else it }
      } else {
        st.cartItems + CartItem(
          key = itemKey,
          productId = productId,
          name = deal.title,
          visualKind = com.example.domain.model.ProductVisualKind.DEAL_COMBO,
          size = ProductSizeOption.STANDARD,
          unitPricePkr = unitPriceInt,
          quantity = 1,
          isOfferBundle = false,
          dealId = deal.dealId,
          isMerchantDeal = true,
        )
      }
      st.copy(
        cartItems = updated,
        snackbarMessage = "${deal.title} added to cart",
      )
    }
  }

  // ---- Rider Role Dashboard Actions ----

  fun refreshRiderDashboard() {
    val supa = supabaseRepository ?: return
    val riderId = _uiState.value.customerAccount?.riderId ?: return
    if (!supa.isSupabaseConfigured) return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.fetchRiderProfile(riderId).onSuccess { prof ->
        _uiState.update { it.copy(riderProfile = prof) }
      }
      supa.fetchPendingRiderOffers().onSuccess { offers ->
        _uiState.update { it.copy(riderOffers = offers) }
      }
      supa.fetchRiderOrders(riderId).onSuccess { orders ->
        _uiState.update { it.copy(riderOrders = orders) }
      }
      _uiState.update { it.copy(isRoleBusy = false) }
    }
  }

  fun toggleRiderOnline(isOnline: Boolean) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.toggleRiderOnline(isOnline)
        .onSuccess {
          _uiState.update { st ->
            st.copy(
              isRoleBusy = false,
              riderProfile = st.riderProfile?.copy(isOnline = isOnline),
              snackbarMessage = if (isOnline) "You are now ONLINE" else "You are now OFFLINE",
            )
          }
          if (isOnline) refreshRiderDashboard()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "Could not toggle status.") }
        }
    }
  }

  fun acceptRiderOffer(offerId: String) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.acceptRiderOffer(offerId)
        .onSuccess {
          showMessage("Delivery offer accepted!")
          refreshRiderDashboard()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "Offer unavailable.") }
        }
    }
  }

  fun declineRiderOffer(offerId: String) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.declineRiderOffer(offerId)
        .onSuccess {
          showMessage("Offer declined")
          refreshRiderDashboard()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "Could not decline offer.") }
        }
    }
  }

  fun performRiderOrderAction(orderUuid: String, action: String, codCollectedPkr: Int? = null) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.riderOrderAction(orderUuid, action, codCollectedPkr)
        .onSuccess {
          val msg = if (action == "DELIVERED") {
            "Order marked Delivered. Record COD cash collection separately if applicable."
          } else {
            "Delivery updated: ${action.replace('_', ' ')}"
          }
          showMessage(msg)
          refreshRiderDashboard()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "Update failed.") }
        }
    }
  }

  fun recordRiderCodCollection(orderUuid: String, amountCollectedPkr: Int, outcome: String, notes: String = "") {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isRoleBusy = true) }
    viewModelScope.launch {
      supa.riderRecordCodCollection(orderUuid, amountCollectedPkr, outcome, notes)
        .onSuccess {
          showMessage("COD cash outcome ($outcome) recorded: Rs. $amountCollectedPkr")
          refreshRiderDashboard()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isRoleBusy = false, snackbarMessage = err.message ?: "COD collection failed.") }
        }
    }
  }

  fun selectPaymentMethod(method: String) {
    val loyalty = _uiState.value.loyaltySummary
    if (method == "COD" && (loyalty == null || !loyalty.isCodVerified || loyalty.codBlocked)) {
      showMessage("COD requires 5 verified delivered orders in a month (PKT). Prepaid is required for now.")
      return
    }
    _uiState.update { it.copy(selectedPaymentMethod = method) }
  }

  fun applyRewardCode(code: String?) {
    val trimmed = code?.trim()?.uppercase()?.ifBlank { null }
    _uiState.update {
      it.copy(
        appliedRewardCode = trimmed,
        appliedOfferId = if (trimmed != null) null else it.appliedOfferId,
        validatedDiscountPkr = null,
        validatedDeliveryFeePkr = null,
      )
    }
    if (trimmed != null) {
      validateCurrentCheckout(trimmed)
    }
  }

  fun refreshEnabledPaymentAccounts() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return
    viewModelScope.launch {
      supa.getEnabledPaymentAccounts().onSuccess { accounts ->
        _uiState.update { st ->
          val nextProvider = when {
            st.selectedPaymentProvider != null && accounts.any { it.provider == st.selectedPaymentProvider } ->
              st.selectedPaymentProvider
            else -> accounts.firstOrNull()?.provider
          }
          st.copy(
            enabledPaymentAccounts = accounts,
            selectedPaymentProvider = nextProvider,
          )
        }
      }
    }
  }

  fun refreshPublicSupportContact() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return
    viewModelScope.launch {
      supa.getPublicSupportContact().onSuccess { contact ->
        _uiState.update { it.copy(supportContact = contact) }
      }
    }
  }

  fun refreshProductExperienceConfig() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return
    experienceConfigJob?.cancel()
    experienceConfigJob = viewModelScope.launch {
      supa.fetchProductExperienceConfig().onSuccess { cfg ->
        val rules = cfg.categoryRelationships.mapNotNull { it.toDomainOrNull() }
        _uiState.update { st ->
          st.copy(
            galleryConfig = cfg.galleryConfig.toDomain(),
            categoryRelationships = rules,
          )
        }
      }
    }
  }

  fun refreshPublicCatalogPricing(areaIdOverride: String? = null) {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return
    val state = _uiState.value
    val areaId = areaIdOverride ?: state.deliveryAreas.firstOrNull {
      it.displayLabel.equals(state.selectedLocation, ignoreCase = true) ||
        state.selectedLocation.contains(it.name, ignoreCase = true)
    }?.id ?: state.deliveryAreas.firstOrNull()?.id
    catalogPricingJob?.cancel()
    catalogPricingJob = viewModelScope.launch {
      supa.fetchPublicCatalogPricing(areaId).onSuccess { pricingList ->
        val pricingMap = pricingList.associateBy { it.productId }
        _uiState.update { st ->
          st.copy(
            products = st.products.map { product ->
              val p = pricingMap[product.id] ?: return@map product
              product.copy(
                basePricePkr = p.standardPricePkr ?: product.basePricePkr,
                halfPricePkr = p.halfPricePkr,
                fullPricePkr = p.fullPricePkr,
                pricingMode = com.example.domain.model.PricingMode.fromWire(p.pricingMode),
                halfLabel = p.halfLabel.ifBlank { "Half" },
                fullLabel = p.fullLabel.ifBlank { "Full" },
                isHalfActive = p.isHalfActive,
                isFullActive = p.isFullActive,
                variants = p.variants.map { it.toDomain() },
                primaryImageUrl = p.primaryImageUrl ?: product.primaryImageUrl,
                galleryImages = if (p.galleryImages.isNotEmpty()) {
                  p.galleryImages.map { it.toDomain(product.visualKind.drawableRes) }
                } else {
                  product.galleryImages
                },
                hasApprovedMerchantInArea = p.hasApprovedMerchantInArea,
                merchantCohortKey = p.merchantCohortKey,
              )
            },
          )
        }
      }
    }
  }

  fun selectPaymentProvider(provider: String) {
    _uiState.update { it.copy(selectedPaymentProvider = provider.uppercase()) }
  }

  fun updatePaymentTxnRef(value: String) {
    _uiState.update { it.copy(paymentTxnRefDraft = value.take(80)) }
  }

  fun updatePaymentEvidencePath(value: String) {
    _uiState.update { it.copy(paymentEvidencePathDraft = value.take(240), paymentEvidenceUploadError = null) }
  }

  fun uploadPaymentEvidence(
    orderUuid: String,
    bytes: ByteArray,
    mimeType: String,
    displayName: String,
    onDone: (Boolean) -> Unit = {},
  ) {
    val supa = supabaseRepository ?: run {
      _uiState.update {
        it.copy(paymentEvidenceUploadError = "Live Supabase session required to upload a receipt image.")
      }
      onDone(false)
      return
    }
    if (_uiState.value.isUploadingPaymentEvidence) return
    _uiState.update {
      it.copy(
        isUploadingPaymentEvidence = true,
        paymentEvidenceUploadError = null,
      )
    }
    viewModelScope.launch {
      supa.uploadPaymentEvidence(
        orderId = orderUuid,
        bytes = bytes,
        mimeType = mimeType,
      ).onSuccess { objectPath ->
        _uiState.update {
          it.copy(
            isUploadingPaymentEvidence = false,
            paymentEvidencePathDraft = objectPath,
            paymentEvidenceLocalLabel = displayName.ifBlank { "Receipt image attached" },
            paymentEvidenceUploadError = null,
            snackbarMessage = "Payment receipt uploaded securely.",
          )
        }
        onDone(true)
      }.onFailure { err ->
        _uiState.update {
          it.copy(
            isUploadingPaymentEvidence = false,
            paymentEvidenceUploadError = err.message ?: "Could not upload receipt image.",
          )
        }
        onDone(false)
      }
    }
  }

  fun clearPaymentEvidence() {
    _uiState.update {
      it.copy(
        paymentEvidencePathDraft = "",
        paymentEvidenceLocalLabel = null,
        paymentEvidenceUploadError = null,
      )
    }
  }

  fun submitPaymentProof(
    orderUuid: String,
    provider: String? = _uiState.value.selectedPaymentProvider,
    txnRef: String = _uiState.value.paymentTxnRefDraft,
    evidencePath: String? = _uiState.value.paymentEvidencePathDraft,
    onDone: (Boolean) -> Unit = {},
  ) {
    val current = _uiState.value
    if (current.isSubmittingPaymentProof) return
    if (current.isUploadingPaymentEvidence) {
      showMessage("Please wait for the receipt upload to finish before submitting.")
      onDone(false)
      return
    }
    val supa = supabaseRepository ?: run {
      showMessage("Live Supabase session required to submit payment proof.")
      onDone(false)
      return
    }
    val chosenProvider = provider?.trim()?.uppercase()?.takeIf { it.isNotBlank() }
    val cleanedRef = txnRef.trim()
    if (chosenProvider == null) {
      showMessage("Select a BFC payment method first.")
      onDone(false)
      return
    }
    if (cleanedRef.length < 4) {
      showMessage("Enter a valid transaction / reference ID (at least 4 characters).")
      onDone(false)
      return
    }
    _uiState.update { it.copy(isSubmittingPaymentProof = true) }
    viewModelScope.launch {
      supa.submitCustomerPaymentProof(
        orderId = orderUuid,
        provider = chosenProvider,
        transactionReference = cleanedRef,
        evidencePath = evidencePath?.trim()?.ifBlank { null },
      ).onSuccess {
        _uiState.update {
          it.copy(
            isSubmittingPaymentProof = false,
            paymentTxnRefDraft = "",
            paymentEvidencePathDraft = "",
            paymentEvidenceLocalLabel = null,
            paymentEvidenceUploadError = null,
            paymentProofSubmittedForOrderIds = it.paymentProofSubmittedForOrderIds + orderUuid,
            snackbarMessage = "Payment proof submitted (Pending Verification). An admin must verify it before dispatch.",
          )
        }
        refreshLiveOrdersQuiet()
        onDone(true)
      }.onFailure { err ->
        _uiState.update {
          it.copy(
            isSubmittingPaymentProof = false,
            // Preserve paymentEvidencePathDraft & label so retry doesn't force re-upload.
            snackbarMessage = err.message ?: "Could not submit payment proof.",
          )
        }
        onDone(false)
      }
    }
  }

  fun validateCurrentCheckout(rewardOverride: String? = _uiState.value.appliedRewardCode) {
    val state = _uiState.value
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null || state.cartItems.isEmpty()) return
    val matchedArea = state.deliveryAreas.firstOrNull {
      it.displayLabel.equals(state.selectedLocation, ignoreCase = true) ||
        state.selectedLocation.contains(it.name, ignoreCase = true)
    } ?: state.deliveryAreas.firstOrNull() ?: return

    viewModelScope.launch {
      supa.validateCheckout(
        area = matchedArea,
        items = state.cartItems,
        promoCode = if (rewardOverride == null) state.appliedOffer?.promoCode else null,
        rewardCode = rewardOverride,
      ).onSuccess { resp ->
        if (resp.eligible) {
          _uiState.update {
            it.copy(
              validatedDeliveryFeePkr = resp.deliveryFeePkr,
              validatedDiscountPkr = resp.discountPkr,
              checkoutAvailabilityError = null,
              checkoutNextAvailableAt = null,
              checkoutDistanceStatus = resp.deliveryDistanceStatus,
              checkoutRouteDistanceKm = resp.deliveryRouteDistanceKm?.let { d -> java.math.BigDecimal.valueOf(d).setScale(2, java.math.RoundingMode.HALF_UP) },
              checkoutFreeRadiusKm = resp.deliveryFreeRadiusKm?.let { d -> java.math.BigDecimal.valueOf(d).setScale(2, java.math.RoundingMode.HALF_UP) },
              checkoutChargeableKm = resp.deliveryChargeableKm?.let { d -> java.math.BigDecimal.valueOf(d).setScale(2, java.math.RoundingMode.HALF_UP) },
              checkoutRatePerKmPkr = resp.deliveryRatePerKmPkr?.let { d -> java.math.BigDecimal.valueOf(d).setScale(2, java.math.RoundingMode.HALF_UP) },
              checkoutDeliveryRuleId = resp.deliveryPricingRuleId,
              checkoutDeliveryRuleVersion = resp.deliveryPricingRuleVersion,
              checkoutDeliveryPricingMessage = resp.deliveryPricingMessage,
              snackbarMessage = if (!rewardOverride.isNullOrBlank() && resp.discountPkr > 0) {
                "Reward applied: -Rs. ${resp.discountPkr}"
              } else {
                it.snackbarMessage
              },
            )
          }
        } else if (resp.reason == "SERVICE_UNAVAILABLE") {
          _uiState.update {
            it.copy(
              checkoutAvailabilityError = resp.message ?: "All BFC kitchens for this area are currently closed.",
              checkoutNextAvailableAt = resp.nextAvailableAt,
            )
          }
          refreshServiceAvailability(matchedArea.id)
        } else if (!rewardOverride.isNullOrBlank()) {
          _uiState.update {
            it.copy(
              appliedRewardCode = null,
              validatedDiscountPkr = null,
              snackbarMessage = resp.reason ?: "Reward code is not eligible for this cart.",
            )
          }
        }
      }.onFailure { err ->
        if (!rewardOverride.isNullOrBlank()) {
          _uiState.update {
            it.copy(
              appliedRewardCode = null,
              validatedDiscountPkr = null,
              snackbarMessage = err.message ?: "Reward validation failed.",
            )
          }
        }
      }
    }
  }

  fun refreshLiveOrders() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null) return
    viewModelScope.launch {
      supa.fetchMyOrders().onSuccess { orders ->
        _uiState.update { it.copy(orders = orders, snackbarMessage = "Order status refreshed") }
      }.onFailure { err ->
        showMessage(err.message ?: "Could not refresh orders.")
      }
      supa.fetchMyLoyaltySummary().onSuccess { loyalty ->
        _uiState.update { it.copy(loyaltySummary = loyalty) }
      }
    }
  }

  private fun refreshLiveOrdersQuiet() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null) return
    viewModelScope.launch {
      supa.fetchMyOrders().onSuccess { orders ->
        _uiState.update { it.copy(orders = orders) }
      }
    }
  }

  fun openOrderChat(orderUuid: String) {
    val supa = supabaseRepository ?: run {
      showMessage("Live order chat requires a Supabase session.")
      return
    }
    _uiState.update { it.copy(isChatBusy = true) }
    viewModelScope.launch {
      supa.getOrderChatMessages(orderUuid)
        .onSuccess { chat -> _uiState.update { it.copy(orderChatState = chat, isChatBusy = false) } }
        .onFailure { err ->
          _uiState.update { it.copy(isChatBusy = false, snackbarMessage = err.message ?: "Chat unavailable.") }
        }
    }
  }

  fun closeOrderChat() {
    _uiState.update { it.copy(orderChatState = null, isChatBusy = false) }
  }

  fun sendOrderChatMessage(orderUuid: String, body: String) {
    val supa = supabaseRepository ?: return
    val text = body.trim()
    if (text.isEmpty()) return
    _uiState.update { it.copy(isChatBusy = true) }
    viewModelScope.launch {
      supa.sendOrderChatMessage(orderUuid, text)
        .onSuccess {
          supa.getOrderChatMessages(orderUuid)
            .onSuccess { chat -> _uiState.update { it.copy(orderChatState = chat, isChatBusy = false) } }
            .onFailure { _uiState.update { it.copy(isChatBusy = false) } }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isChatBusy = false, snackbarMessage = err.message ?: "Could not send message.") }
        }
    }
  }

  fun placeOrder(contactPhone: String) {
    val state = _uiState.value
    if (state.cartItems.isEmpty() || state.isPlacingOrder) return
    val addressText = state.selectedAddress?.fullAddress ?: state.selectedLocation

    val supa = supabaseRepository
    val matchedArea = state.deliveryAreas.firstOrNull {
      it.displayLabel.equals(state.selectedLocation, ignoreCase = true) ||
        state.selectedLocation.contains(it.name, ignoreCase = true)
    } ?: state.deliveryAreas.firstOrNull()

    if (supa != null && supa.isSupabaseConfigured && supa.sessionStore.currentSession() != null && matchedArea != null) {
      val useCod = state.selectedPaymentMethod == "COD" &&
        state.loyaltySummary?.isCodVerified == true &&
        state.loyaltySummary.codBlocked.not()
      _uiState.update { it.copy(isPlacingOrder = true) }
      viewModelScope.launch {
        val result = if (useCod) {
          supa.placeCodOrder(
            area = matchedArea,
            fullAddress = addressText,
            contactPhone = contactPhone.trim().ifBlank { state.customerAccount?.phone.orEmpty() },
            instructions = state.deliveryInstructions,
            items = state.cartItems,
            promoCode = if (state.appliedRewardCode == null) state.appliedOffer?.promoCode else null,
            rewardCode = state.appliedRewardCode,
          )
        } else {
          supa.placePrepaidOrder(
            area = matchedArea,
            fullAddress = addressText,
            contactPhone = contactPhone.trim().ifBlank { state.customerAccount?.phone.orEmpty() },
            instructions = state.deliveryInstructions,
            items = state.cartItems,
            promoCode = if (state.appliedRewardCode == null) state.appliedOffer?.promoCode else null,
            rewardCode = state.appliedRewardCode,
          )
        }
        result.onSuccess { createdOrder ->
          _uiState.update {
            it.copy(
              isPlacingOrder = false,
              orders = listOf(createdOrder) + it.orders,
              cartItems = emptyList(),
              appliedOfferId = null,
              appliedRewardCode = null,
              validatedDeliveryFeePkr = null,
              validatedDiscountPkr = null,
              deliveryInstructions = "",
              backStack = listOf(BfcRoute.Home, BfcRoute.OrderConfirmation(createdOrder.orderId)),
              snackbarMessage = if (useCod) {
                "COD order submitted for BFC Admin approval."
              } else {
                "Prepaid order created — awaiting payment verification before dispatch."
              },
            )
          }
          refreshAuthenticatedCustomerData(supa)
        }.onFailure { err ->
          _uiState.update {
            it.copy(
              isPlacingOrder = false,
              snackbarMessage = err.message ?: "Order could not be placed. Please check coverage.",
            )
          }
        }
      }
      return
    }

    val orderId = "BFC-${nextOrderNumber++}"
    val timestamp = SimpleDateFormat("h:mm a", Locale.getDefault()).format(Date())
    val fullAddress = state.selectedAddress?.let { "${it.fullAddress}, ${it.area}" }
      ?: state.selectedLocation

    // Note: Customer only sees the assigned kitchen confirmation, NEVER supply cost/margin!
    val assignedKitchen = when {
      state.selectedLocation.contains("Islamabad") -> "BFC Partner Kitchen #07 (F-10 Markaz)"
      state.selectedLocation.contains("Lahore") -> "BFC Partner Kitchen #11 (Gulberg III)"
      state.selectedLocation.contains("Karachi") -> "BFC Partner Kitchen #15 (DHA Phase 5)"
      else -> "BFC Partner Kitchen #04 (Satellite Town)"
    }

    val newOrder = CustomerOrder(
      orderId = orderId,
      createdAtLabel = "Today • $timestamp",
      items = state.cartItems,
      subtotalPkr = state.subtotalPkr,
      deliveryFeePkr = state.deliveryFeePkr,
      discountPkr = state.discountPkr,
      totalPkr = state.finalTotalPkr,
      deliveryAddress = fullAddress,
      contactPhone = contactPhone.trim().ifBlank { state.customerAccount?.phone ?: "0300-1234567" },
      paymentMethod = "Cash on Delivery",
      status = OrderStatus.PREPARING,
      assignedKitchenLabel = assignedKitchen,
      estimatedDelivery = "25-35 min",
      riderName = "Ali Raza",
      riderCode = "RDR-102",
    )

    _uiState.update {
      it.copy(
        orders = listOf(newOrder) + it.orders,
        cartItems = emptyList(),
        appliedOfferId = null,
        appliedRewardCode = null,
        validatedDeliveryFeePkr = null,
        validatedDiscountPkr = null,
        deliveryInstructions = "",
        backStack = listOf(BfcRoute.Home, BfcRoute.OrderConfirmation(orderId)),
      )
    }
  }

  fun advanceDemoOrderStatus(orderId: String) {
    val target = _uiState.value.orders.firstOrNull { it.orderId == orderId }
    if (target?.dbOrderUuid != null) {
      refreshLiveOrders()
      return
    }
    _uiState.update { state ->
      val updated = state.orders.map { order ->
        if (order.orderId != orderId || order.dbOrderUuid != null) {
          order
        } else {
          val nextStatus = when (order.status) {
            OrderStatus.AWAITING_PAYMENT -> OrderStatus.AWAITING_ADMIN_APPROVAL
            OrderStatus.AWAITING_ADMIN_APPROVAL -> OrderStatus.PLACED
            OrderStatus.PLACED -> OrderStatus.MERCHANT_ACCEPTED
            OrderStatus.MERCHANT_ACCEPTED -> OrderStatus.PREPARING
            OrderStatus.PREPARING -> OrderStatus.READY_FOR_PICKUP
            OrderStatus.READY_FOR_PICKUP,
            OrderStatus.RIDER_OFFERED,
            OrderStatus.RIDER_ASSIGNED,
            OrderStatus.NO_RIDER_AVAILABLE -> OrderStatus.PICKED_UP
            OrderStatus.PICKED_UP -> OrderStatus.ON_THE_WAY
            OrderStatus.ON_THE_WAY -> OrderStatus.DELIVERED
            OrderStatus.DELIVERED,
            OrderStatus.CANCELLED,
            OrderStatus.REJECTED -> order.status
          }
          order.copy(status = nextStatus)
        }
      }
      state.copy(orders = updated)
    }
  }

  fun setLocationSheetVisible(visible: Boolean) {
    _uiState.update { it.copy(showLocationSheet = visible) }
  }

  fun selectLocation(location: String) {
    _uiState.update {
      it.copy(
        selectedLocation = location,
        showLocationSheet = false,
        validatedDeliveryFeePkr = null,
        validatedDiscountPkr = null,
        checkoutAvailabilityError = null,
        checkoutNextAvailableAt = null,
        checkoutDistanceStatus = null,
        checkoutRouteDistanceKm = null,
        checkoutChargeableKm = null,
        snackbarMessage = "Delivery area updated to $location",
      )
    }
    refreshServiceAvailability()
    refreshPublicCatalogPricing()
    refreshLocationPromotions()
    validateCurrentCheckout()
  }

  fun refreshServiceAvailability(areaIdOverride: String? = null) {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return
    val state = _uiState.value
    val areaId = areaIdOverride ?: state.deliveryAreas.firstOrNull {
      it.displayLabel.equals(state.selectedLocation, ignoreCase = true) ||
        state.selectedLocation.contains(it.name, ignoreCase = true)
    }?.id ?: state.deliveryAreas.firstOrNull()?.id ?: return

    viewModelScope.launch {
      supa.fetchPublicServiceAvailability(areaId).onSuccess { avail ->
        _uiState.update {
          it.copy(
            serviceAvailability = avail,
            checkoutAvailabilityError = if (avail.isServiceAvailable) null else avail.message,
            checkoutNextAvailableAt = if (avail.isServiceAvailable) null else avail.nextAvailableAt,
          )
        }
      }
    }
  }

  fun syncPushToken(context: Context) {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null) return
    viewModelScope.launch {
      val token = BfcNotificationHelper.fetchFcmTokenOrNull(context) ?: return@launch
      val deviceId = BfcNotificationHelper.getOrCreateDeviceId(context)
      supa.registerDevicePushToken(token, deviceId)
    }
  }

  fun onAppForegrounded(context: Context) {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured) return
    refreshServiceAvailability()
    val account = _uiState.value.customerAccount ?: return
    startRealtimeForSession(supa, account)
    refreshNotificationsCenter()
    syncPushToken(context)
    when (account.role) {
      UserRole.CUSTOMER -> refreshLiveOrdersQuiet()
      UserRole.MERCHANT -> refreshMerchantDashboard()
      UserRole.RIDER -> refreshRiderDashboard()
      UserRole.SUPER_ADMIN -> onAdminRealtimeSignal?.invoke()
    }
  }

  fun setNotificationsSheetVisible(visible: Boolean) {
    _uiState.update { it.copy(showNotificationsSheet = visible) }
    if (visible) {
      refreshNotificationsCenter()
    }
  }

  fun refreshNotificationsCenter() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null) return
    val state = _uiState.value
    _uiState.update { it.copy(isLoadingNotifications = true) }
    viewModelScope.launch {
      supa.fetchNotificationCenter(
        category = state.notificationCategoryFilter,
        unreadOnly = state.notificationUnreadOnly,
      ).onSuccess { res ->
        _uiState.update {
          it.copy(
            isLoadingNotifications = false,
            notifications = res.notifications,
            notificationCenterUnreadCount = res.unreadCount,
            urgentNotificationCount = res.urgentUnreadCount,
          )
        }
      }.onFailure {
        _uiState.update { it.copy(isLoadingNotifications = false) }
      }
    }
  }

  fun selectNotificationCategory(category: String) {
    _uiState.update { it.copy(notificationCategoryFilter = category) }
    refreshNotificationsCenter()
  }

  fun toggleNotificationUnreadOnly(unreadOnly: Boolean) {
    _uiState.update { it.copy(notificationUnreadOnly = unreadOnly) }
    refreshNotificationsCenter()
  }

  fun markSingleNotificationRead(notificationId: String) {
    val supa = supabaseRepository ?: return
    _uiState.update { st ->
      val updated = st.notifications.map { if (it.id == notificationId) it.copy(isUnread = false) else it }
      st.copy(
        notifications = updated,
        notificationCenterUnreadCount = (st.notificationCenterUnreadCount - 1).coerceAtLeast(0),
      )
    }
    if (supa.isSupabaseConfigured && supa.sessionStore.currentSession() != null) {
      viewModelScope.launch {
        supa.markNotificationRead(notificationId)
        refreshNotificationsCenter()
      }
    }
  }

  fun markAllNotificationsRead() {
    val supa = supabaseRepository ?: return
    val category = _uiState.value.notificationCategoryFilter
    if (supa.isSupabaseConfigured && supa.sessionStore.currentSession() != null) {
      viewModelScope.launch {
        supa.markAllNotificationsRead(category)
        refreshNotificationsCenter()
      }
    } else {
      _uiState.update { st ->
        st.copy(
          notifications = st.notifications.map { it.copy(isUnread = false) },
          notificationCenterUnreadCount = 0,
        )
      }
    }
  }

  fun handleNotificationTap(notification: AppNotification) {
    markSingleNotificationRead(notification.id)
    handleNotificationDeepLink(
      NotificationDeepLink(
        notificationId = notification.id,
        screen = notification.actionScreen,
        orderId = notification.relatedOrderId,
        orderCode = notification.actionOrderCode,
      )
    )
    _uiState.update { it.copy(showNotificationsSheet = false) }
  }

  fun selectMerchantTab(tabIndex: Int) {
    val safeIndex = tabIndex.coerceIn(0, 4)
    _uiState.update { it.copy(merchantSelectedTab = safeIndex) }
  }

  fun handleNotificationDeepLink(link: NotificationDeepLink) {
    if (!link.notificationId.isNullOrBlank()) {
      markSingleNotificationRead(link.notificationId)
    }
    val role = _uiState.value.customerAccount?.role
    when (role) {
      UserRole.CUSTOMER -> {
        if (link.screen == "CUSTOMER_REVIEWS") {
          openCustomerReviews()
        } else {
          val code = link.orderCode
          if (!code.isNullOrBlank()) {
            refreshLiveOrdersQuiet()
            navigateTo(BfcRoute.OrderTracking(code))
          } else {
            refreshLiveOrdersQuiet()
            navigateTo(BfcRoute.Orders)
          }
        }
      }
      UserRole.MERCHANT -> {
        when (link.screen) {
          "MERCHANT_FEEDBACK" -> {
            _uiState.update {
              it.copy(
                showMerchantAvailabilityScreen = false,
                showNotificationsSheet = false,
                merchantSelectedTab = 4,
              )
            }
            refreshMerchantInstructions()
            refreshMerchantDashboard()
          }
          "MERCHANT_DASHBOARD" -> {
            _uiState.update {
              it.copy(
                showMerchantAvailabilityScreen = false,
                showNotificationsSheet = false,
                merchantSelectedTab = 0,
              )
            }
            refreshMerchantDashboard()
          }
          else -> {
            _uiState.update { it.copy(showMerchantAvailabilityScreen = false, showNotificationsSheet = false) }
            refreshMerchantDashboard()
          }
        }
      }
      UserRole.RIDER -> refreshRiderDashboard()
      UserRole.SUPER_ADMIN -> onAdminRealtimeSignal?.invoke()
      null -> Unit
    }
  }

  // ---- Private Customer Review & Merchant Improvement Instructions ----

  fun openCustomerReviews() {
    navigateTo(BfcRoute.CustomerReviews)
    _uiState.update { it.copy(reviewErrorMessage = null, reviewSuccessMessage = null) }
    refreshCustomerReviews()
  }

  fun refreshCustomerReviews() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null) return
    _uiState.update { it.copy(isLoadingReviews = true, reviewErrorMessage = null) }
    viewModelScope.launch {
      supa.getReviewableMerchants().onSuccess { merchants ->
        _uiState.update { it.copy(reviewableMerchants = merchants) }
      }
      val res = supa.listMyCustomerReviews()
      res.onSuccess { reviews ->
        _uiState.update { it.copy(myCustomerReviews = reviews, isLoadingReviews = false, reviewErrorMessage = null) }
      }.onFailure { err ->
        _uiState.update { it.copy(isLoadingReviews = false, reviewErrorMessage = err.message ?: "Unable to load your reviews.") }
      }
    }
  }

  fun submitCustomerReview(
    merchantId: String,
    category: com.example.domain.model.ReviewCategory,
    description: String,
    orderId: String? = null,
    internalScore: Int? = null,
    onDone: (Boolean) -> Unit = {},
  ) {
    val supa = supabaseRepository ?: run {
      _uiState.update { it.copy(reviewErrorMessage = "Live Supabase session is required to submit private feedback.") }
      onDone(false)
      return
    }
    if (!supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null) {
      _uiState.update { it.copy(reviewErrorMessage = "Please sign in to submit private feedback.") }
      onDone(false)
      return
    }
    if (merchantId.isBlank()) {
      _uiState.update { it.copy(reviewErrorMessage = "Please select a merchant.") }
      onDone(false)
      return
    }
    if (description.trim().length < 5) {
      _uiState.update { it.copy(reviewErrorMessage = "Please enter at least 5 characters of feedback.") }
      onDone(false)
      return
    }
    _uiState.update { it.copy(isSubmittingReview = true, reviewErrorMessage = null, reviewSuccessMessage = null) }
    viewModelScope.launch {
      supa.submitCustomerReview(
        merchantId = merchantId,
        category = category.code,
        description = description,
        orderId = orderId,
        internalScore = internalScore,
      ).onSuccess {
        _uiState.update {
          it.copy(
            isSubmittingReview = false,
            reviewSuccessMessage = "Your private feedback has been submitted securely to BFC.",
            snackbarMessage = "Private feedback submitted.",
          )
        }
        refreshCustomerReviews()
        onDone(true)
      }.onFailure { err ->
        _uiState.update {
          it.copy(
            isSubmittingReview = false,
            reviewErrorMessage = err.message ?: "Could not submit feedback.",
          )
        }
        onDone(false)
      }
    }
  }

  fun clearReviewFeedback() {
    _uiState.update { it.copy(reviewErrorMessage = null, reviewSuccessMessage = null) }
  }

  fun refreshMerchantInstructions() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null) return
    _uiState.update { it.copy(isLoadingMerchantInstructions = true, merchantInstructionsError = null) }
    viewModelScope.launch {
      supa.merchantListMyImprovementInstructions()
        .onSuccess { list ->
          _uiState.update {
            it.copy(
              merchantInstructions = list,
              isLoadingMerchantInstructions = false,
              merchantInstructionsError = null,
            )
          }
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isLoadingMerchantInstructions = false,
              merchantInstructionsError = err.message ?: "Unable to load improvement instructions.",
            )
          }
        }
    }
  }

  fun respondToMerchantInstruction(
    instructionId: String,
    status: com.example.domain.model.InstructionStatus,
    correctiveAction: String,
    onDone: (Boolean) -> Unit = {},
  ) {
    val supa = supabaseRepository ?: return
    if (correctiveAction.trim().length < 5) {
      showMessage("Please explain the corrective action taken (at least 5 characters).")
      onDone(false)
      return
    }
    _uiState.update { it.copy(isLoadingMerchantInstructions = true) }
    viewModelScope.launch {
      supa.merchantRespondToInstruction(
        instructionId = instructionId,
        status = status.code,
        correctiveAction = correctiveAction,
      ).onSuccess {
        _uiState.update {
          it.copy(
            isLoadingMerchantInstructions = false,
            snackbarMessage = "Response submitted (${status.label}).",
          )
        }
        refreshMerchantInstructions()
        onDone(true)
      }.onFailure { err ->
        _uiState.update {
          it.copy(
            isLoadingMerchantInstructions = false,
            snackbarMessage = err.message ?: "Could not submit response.",
          )
        }
        onDone(false)
      }
    }
  }

  // ---- Merchant Availability & Timetable Management ----

  fun openMerchantAvailabilityScreen(visible: Boolean) {
    _uiState.update { it.copy(showMerchantAvailabilityScreen = visible) }
    if (visible) {
      refreshMerchantAvailability()
    }
  }

  fun refreshMerchantAvailability() {
    val supa = supabaseRepository ?: return
    if (!supa.isSupabaseConfigured || supa.sessionStore.currentSession() == null) return
    _uiState.update { it.copy(isAvailabilityBusy = true) }
    viewModelScope.launch {
      supa.fetchMerchantAvailabilityState()
        .onSuccess { avail ->
          _uiState.update { st ->
            st.copy(
              isAvailabilityBusy = false,
              merchantAvailability = avail,
              merchantProfile = st.merchantProfile?.copy(
                isOpenNow = avail.evaluation.isAvailable,
                acceptingOrders = avail.acceptingOrders,
                scheduleConfigured = avail.scheduleConfigured,
                pausedUntil = avail.pausedUntil,
                pauseReason = avail.pauseReason,
              ),
            )
          }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isAvailabilityBusy = false, snackbarMessage = err.message ?: "Failed to load shop timings.") }
        }
    }
  }

  fun saveMerchantWeeklySchedule(days: List<BusinessDayScheduleDto>, onDone: (Boolean) -> Unit = {}) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isAvailabilityBusy = true) }
    viewModelScope.launch {
      supa.saveMerchantWeeklySchedule(days)
        .onSuccess { avail ->
          applyMerchantAvailabilityUpdate(avail, "Weekly shop timings saved (Asia/Karachi).")
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isAvailabilityBusy = false, snackbarMessage = err.message ?: "Could not save schedule.") }
          onDone(false)
        }
    }
  }

  fun copyMerchantDaySchedule(sourceDay: Int, targetDays: List<Int>, onDone: (Boolean) -> Unit = {}) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isAvailabilityBusy = true) }
    viewModelScope.launch {
      supa.copyMerchantDaySchedule(sourceDay, targetDays)
        .onSuccess { avail ->
          applyMerchantAvailabilityUpdate(avail, "Copied schedule to selected days.")
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isAvailabilityBusy = false, snackbarMessage = err.message ?: "Could not copy day schedule.") }
          onDone(false)
        }
    }
  }

  fun setMerchantAcceptingOrders(accepting: Boolean) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isAvailabilityBusy = true) }
    viewModelScope.launch {
      supa.setMerchantAcceptingOrders(accepting)
        .onSuccess { avail ->
          applyMerchantAvailabilityUpdate(
            avail,
            if (accepting) "Kitchen is accepting orders according to schedule." else "New incoming orders paused.",
          )
        }
        .onFailure { err ->
          _uiState.update { it.copy(isAvailabilityBusy = false, snackbarMessage = err.message ?: "Toggle failed.") }
        }
    }
  }

  fun pauseMerchantOrders(pauseMinutes: Int, reason: String = "High kitchen volume", onDone: (Boolean) -> Unit = {}) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isAvailabilityBusy = true) }
    viewModelScope.launch {
      supa.setMerchantTemporaryPause(pauseMinutes = pauseMinutes, reason = reason, resume = false)
        .onSuccess { avail ->
          applyMerchantAvailabilityUpdate(avail, "Kitchen paused for $pauseMinutes minutes.")
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isAvailabilityBusy = false, snackbarMessage = err.message ?: "Could not pause kitchen.") }
          onDone(false)
        }
    }
  }

  fun resumeMerchantOrders() {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isAvailabilityBusy = true) }
    viewModelScope.launch {
      supa.setMerchantTemporaryPause(resume = true)
        .onSuccess { avail ->
          applyMerchantAvailabilityUpdate(avail, "Kitchen pause cleared; schedule restored.")
        }
        .onFailure { err ->
          _uiState.update { it.copy(isAvailabilityBusy = false, snackbarMessage = err.message ?: "Could not resume kitchen.") }
        }
    }
  }

  fun upsertMerchantSpecialHours(
    specialDate: String,
    isClosed: Boolean,
    opensAt: String? = null,
    closesAt: String? = null,
    isOvernight: Boolean = false,
    label: String = "",
    onDone: (Boolean) -> Unit = {},
  ) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isAvailabilityBusy = true) }
    viewModelScope.launch {
      supa.upsertMerchantSpecialHours(specialDate, isClosed, opensAt, closesAt, isOvernight, label)
        .onSuccess { avail ->
          applyMerchantAvailabilityUpdate(avail, "Special hours saved for $specialDate.")
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isAvailabilityBusy = false, snackbarMessage = err.message ?: "Could not save special hours.") }
          onDone(false)
        }
    }
  }

  fun deleteMerchantSpecialHours(specialId: String) {
    val supa = supabaseRepository ?: return
    _uiState.update { it.copy(isAvailabilityBusy = true) }
    viewModelScope.launch {
      supa.deleteMerchantSpecialHours(specialId)
        .onSuccess { avail ->
          applyMerchantAvailabilityUpdate(avail, "Special date override removed.")
        }
        .onFailure { err ->
          _uiState.update { it.copy(isAvailabilityBusy = false, snackbarMessage = err.message ?: "Delete failed.") }
        }
    }
  }

  private fun applyMerchantAvailabilityUpdate(avail: MerchantAvailabilityStateDto, message: String) {
    _uiState.update { st ->
      st.copy(
        isAvailabilityBusy = false,
        merchantAvailability = avail,
        merchantProfile = st.merchantProfile?.copy(
          isOpenNow = avail.evaluation.isAvailable,
          acceptingOrders = avail.acceptingOrders,
          scheduleConfigured = avail.scheduleConfigured,
          pausedUntil = avail.pausedUntil,
          pauseReason = avail.pauseReason,
        ),
        snackbarMessage = message,
      )
    }
  }

  fun setBlueprintDialogVisible(visible: Boolean) {
    _uiState.update { it.copy(showBlueprintDialog = visible) }
  }

  fun clearSnackbar() {
    _uiState.update { it.copy(snackbarMessage = null) }
  }

  fun showMessage(msg: String) {
    _uiState.update { it.copy(snackbarMessage = msg) }
  }
}
