package com.example

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.example.data.supabase.SupabaseBfcRepository
import com.example.notifications.BfcNotificationHelper
import com.example.notifications.NotificationDeepLink
import com.example.presentation.components.BfcBottomNavBar
import com.example.presentation.components.BfcNavigationRail
import com.example.presentation.screens.AuthScreen
import com.example.presentation.screens.BlueprintInfoDialog
import com.example.presentation.screens.CartScreen
import com.example.presentation.screens.CategoriesScreen
import com.example.presentation.screens.CheckoutScreen
import com.example.presentation.screens.CustomerReviewsScreen
import com.example.presentation.screens.HomeScreen
import com.example.presentation.screens.LocationPickerDialog
import com.example.presentation.screens.MerchantAvailabilityScreen
import com.example.presentation.screens.NotificationCenterDialog
import com.example.presentation.screens.OfferDetailScreen
import com.example.presentation.screens.OrderConfirmationScreen
import com.example.presentation.screens.OrderTrackingScreen
import com.example.presentation.screens.OrdersScreen
import com.example.presentation.screens.ProductDetailScreen
import com.example.presentation.screens.ProductListingScreen
import com.example.presentation.screens.ProfileScreen
import com.example.presentation.screens.SpecialOffersScreen
import com.example.domain.model.UserRole
import com.example.presentation.screens.MerchantDashboardScreen
import com.example.presentation.screens.RiderDashboardScreen
import com.example.presentation.screens.SplashScreen
import com.example.data.supabase.AdminSection
import com.example.data.supabase.SuperAdminRepository
import com.example.presentation.screens.superadmin.SuperAdminShellScreen
import com.example.presentation.state.BfcRoute
import com.example.presentation.state.BfcViewModel
import com.example.presentation.state.BottomNavTab
import com.example.presentation.state.SuperAdminOpsViewModel
import com.example.presentation.state.SuperAdminViewModel
import com.example.presentation.state.toBottomTab
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcTheme
import com.example.ui.theme.LocalBfcResponsive
import com.example.ui.theme.computeResponsiveSpec

class MainActivity : ComponentActivity() {
  private var pendingDeepLinkState by mutableStateOf<NotificationDeepLink?>(null)

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    BfcNotificationHelper.ensureChannels(this)
    pendingDeepLinkState = BfcNotificationHelper.parseDeepLink(intent)
    BfcNotificationHelper.clearDeepLinkExtras(intent)
    enableEdgeToEdge()
    setContent {
      BfcTheme {
        BfcCustomerApp(
          pendingDeepLink = pendingDeepLinkState,
          onDeepLinkConsumed = { pendingDeepLinkState = null },
        )
      }
    }
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    pendingDeepLinkState = BfcNotificationHelper.parseDeepLink(intent)
    BfcNotificationHelper.clearDeepLinkExtras(intent)
  }
}

internal fun resolveAdminDeepLinkSection(
  screen: String?,
  type: String? = null,
  category: String? = null,
): AdminSection {
  val normScreen = screen?.trim()?.uppercase()
  val normType = type?.trim()?.uppercase()
  val normCategory = category?.trim()?.uppercase()
  return when {
    normScreen == "ADMIN_CUSTOMER_REVIEWS" ||
      normType in setOf("CUSTOMER_REVIEW", "MERCHANT_INSTRUCTION", "REVIEW_STATUS_UPDATE") ||
      normCategory in setOf("CUSTOMER_REVIEW", "MERCHANT_INSTRUCTION", "REVIEW_STATUS_UPDATE") ->
      AdminSection.CUSTOMER_REVIEWS
    normScreen == "SUPER_ADMIN_PAYMENT_MANAGEMENT" ||
      normType == "PAYMENT_PROOF_SUBMITTED" ->
      AdminSection.PAYMENT_MANAGEMENT
    normScreen == "SUPER_ADMIN_PLATFORM_PRICING" ->
      AdminSection.PLATFORM_PRICING
    normScreen == "DEAL_APPROVAL" || normType == "DEAL_APPROVAL" ->
      AdminSection.DEAL_APPROVALS
    normScreen == "PRICE_APPROVAL" || normType == "PRICE_APPROVAL" ->
      AdminSection.PRICE_APPROVALS
    else -> AdminSection.ORDERS
  }
}

@Composable
fun BfcCustomerApp(
  pendingDeepLink: NotificationDeepLink? = null,
  onDeepLinkConsumed: () -> Unit = {},
) {
  val appContext = LocalContext.current.applicationContext
  val sharedRepo = remember(appContext) { SupabaseBfcRepository(appContext) }
  val viewModel: BfcViewModel = viewModel(
    factory = remember(sharedRepo) {
      viewModelFactory {
        initializer {
          BfcViewModel(repository = sharedRepo, supabaseRepository = sharedRepo)
        }
      }
    }
  )
  val adminRepository = remember(sharedRepo) { SuperAdminRepository(sharedRepo) }
  val superAdminViewModel: SuperAdminViewModel = viewModel(
    factory = remember(adminRepository) {
      viewModelFactory {
        initializer {
          SuperAdminViewModel(repository = adminRepository)
        }
      }
    }
  )
  val superAdminOpsViewModel: SuperAdminOpsViewModel = viewModel(
    factory = remember(adminRepository) {
      viewModelFactory {
        initializer {
          SuperAdminOpsViewModel(repository = adminRepository)
        }
      }
    }
  )
  val uiState by viewModel.uiState.collectAsStateWithLifecycle()
  val adminUiState by superAdminViewModel.uiState.collectAsStateWithLifecycle()
  val opsUiState by superAdminOpsViewModel.uiState.collectAsStateWithLifecycle()
  val snackbarHostState = remember { SnackbarHostState() }
  // Preserved across push/pop navigation so Home returns to exact scroll offset
  val homeListState = rememberLazyListState()
  val lifecycleOwner = LocalLifecycleOwner.current
  var requestedNotificationPermission by remember { mutableStateOf(false) }

  val notificationPermissionLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.RequestPermission(),
  ) {
    viewModel.syncPushToken(appContext)
  }

  LaunchedEffect(Unit) {
    BfcNotificationHelper.ensureChannels(appContext)
  }

  DisposableEffect(viewModel, superAdminViewModel, superAdminOpsViewModel) {
    viewModel.attachAdminRealtimeCallback {
      superAdminViewModel.refreshAdminNotifications()
      when (superAdminViewModel.uiState.value.selectedSection) {
        AdminSection.ORDERS -> superAdminOpsViewModel.refreshOrders()
        AdminSection.MERCHANTS -> superAdminViewModel.refreshMerchants()
        AdminSection.CUSTOMER_REVIEWS -> superAdminOpsViewModel.refreshCustomerReviews()
        else -> superAdminViewModel.refreshMetrics()
      }
    }
    onDispose {
      viewModel.attachAdminRealtimeCallback(null)
    }
  }

  DisposableEffect(lifecycleOwner, viewModel, superAdminViewModel) {
    val observer = LifecycleEventObserver { _, event ->
      if (event == Lifecycle.Event.ON_RESUME) {
        viewModel.onAppForegrounded(appContext)
        if (viewModel.uiState.value.customerAccount?.role == UserRole.SUPER_ADMIN) {
          superAdminViewModel.refreshAdminNotifications()
        }
      }
    }
    lifecycleOwner.lifecycle.addObserver(observer)
    onDispose {
      lifecycleOwner.lifecycle.removeObserver(observer)
    }
  }

  LaunchedEffect(uiState.customerAccount?.email, uiState.customerAccount?.role) {
    if (uiState.customerAccount != null) {
      viewModel.syncPushToken(appContext)
      if (
        !requestedNotificationPermission &&
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
        !BfcNotificationHelper.hasPostPermission(appContext)
      ) {
        requestedNotificationPermission = true
        notificationPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
      }
      if (uiState.customerAccount?.role == UserRole.SUPER_ADMIN) {
        superAdminViewModel.refreshAdminNotifications()
      }
    }
  }

  LaunchedEffect(pendingDeepLink, uiState.customerAccount?.email) {
    val link = pendingDeepLink
    if (link != null && uiState.customerAccount != null) {
      viewModel.handleNotificationDeepLink(link)
      if (uiState.customerAccount?.role == UserRole.SUPER_ADMIN) {
        val targetSection = resolveAdminDeepLinkSection(screen = link.screen)
        superAdminViewModel.selectSection(targetSection)
        superAdminOpsViewModel.onSectionSelected(targetSection)
        link.notificationId?.let { superAdminViewModel.markAdminNotificationRead(it) }
        superAdminViewModel.setNotificationCenterVisible(false)
      }
      onDeepLinkConsumed()
    }
  }

  LaunchedEffect(uiState.snackbarMessage) {
    val msg = uiState.snackbarMessage
    if (msg != null) {
      snackbarHostState.showSnackbar(msg)
      viewModel.clearSnackbar()
    }
  }

  LaunchedEffect(adminUiState.actionMessage) {
    val msg = adminUiState.actionMessage
    if (msg != null) {
      snackbarHostState.showSnackbar(msg)
      superAdminViewModel.clearActionMessage()
    }
  }

  LaunchedEffect(opsUiState.actionMessage) {
    val msg = opsUiState.actionMessage
    if (msg != null) {
      snackbarHostState.showSnackbar(msg)
      superAdminOpsViewModel.clearActionMessage()
    }
  }

  BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
    val responsive = computeResponsiveSpec(maxWidth)
    CompositionLocalProvider(LocalBfcResponsive provides responsive) {
      val currentRoute = uiState.currentRoute
      val selectedTab = currentRoute.toBottomTab() ?: BottomNavTab.HOME
      val showPrimaryNav = currentRoute == BfcRoute.Home ||
        currentRoute == BfcRoute.Categories ||
        currentRoute == BfcRoute.SpecialOffers ||
        currentRoute == BfcRoute.Orders ||
        currentRoute == BfcRoute.Profile
      val activeOrdersCount = uiState.orders.count { it.isActive }

      val currentRole = uiState.customerAccount?.role ?: UserRole.CUSTOMER
      if (currentRoute == BfcRoute.Splash) {
        SplashScreen(onFinished = viewModel::finishSplash)
      } else if (currentRole == UserRole.MERCHANT) {
        Scaffold(
          containerColor = BfcBackground,
          contentWindowInsets = WindowInsets(0, 0, 0, 0),
          snackbarHost = { SnackbarHost(hostState = snackbarHostState) },
        ) { innerPadding ->
          Box(
            modifier = Modifier
              .fillMaxSize()
              .padding(innerPadding)
              .windowInsetsPadding(WindowInsets.statusBars),
          ) {
            if (uiState.showMerchantAvailabilityScreen) {
              MerchantAvailabilityScreen(
                uiState = uiState,
                onBack = { viewModel.openMerchantAvailabilityScreen(false) },
                onRefresh = viewModel::refreshMerchantAvailability,
                onSaveWeeklySchedule = { days -> viewModel.saveMerchantWeeklySchedule(days) },
                onCopyDaySchedule = { src, targets -> viewModel.copyMerchantDaySchedule(src, targets) },
                onSetAcceptingOrders = viewModel::setMerchantAcceptingOrders,
                onPauseOrders = { mins, reason -> viewModel.pauseMerchantOrders(mins, reason) },
                onResumeOrders = viewModel::resumeMerchantOrders,
                onUpsertSpecialHours = { date, closed, opens, closes, overnight, label ->
                  viewModel.upsertMerchantSpecialHours(date, closed, opens, closes, overnight, label)
                },
                onDeleteSpecialHours = viewModel::deleteMerchantSpecialHours,
              )
            } else {
              MerchantDashboardScreen(
                uiState = uiState,
                onRefresh = viewModel::refreshMerchantDashboard,
                onToggleOpen = viewModel::setMerchantAcceptingOrders,
                onOrderAction = viewModel::performMerchantOrderAction,
                onSubmitSupplyPrice = viewModel::submitMerchantSupplyPrice,
                onLogout = viewModel::logout,
                onOpenNotifications = { viewModel.setNotificationsSheetVisible(true) },
                onOpenAvailability = { viewModel.openMerchantAvailabilityScreen(true) },
                onUpsertDeal = { req, onDone -> viewModel.upsertMerchantDeal(req, onDone) },
                onToggleDealPause = { dealId, paused -> viewModel.toggleMerchantDealPause(dealId, paused) },
                onRefreshDeals = viewModel::refreshMerchantDeals,
                onRefreshInstructions = viewModel::refreshMerchantInstructions,
                onRespondToInstruction = viewModel::respondToMerchantInstruction,
                onSelectTab = viewModel::selectMerchantTab,
                onSubmitProductPricing = viewModel::submitMerchantProductPricing,
                onToggleVariantActive = viewModel::toggleMerchantVariantActive,
                onReorderVariants = viewModel::reorderMerchantVariants,
                onDeleteDraftVariant = viewModel::deleteDraftMerchantVariant,
              )
            }
          }
        }
      } else if (currentRole == UserRole.RIDER) {
        Scaffold(
          containerColor = BfcBackground,
          contentWindowInsets = WindowInsets(0, 0, 0, 0),
          snackbarHost = { SnackbarHost(hostState = snackbarHostState) },
        ) { innerPadding ->
          Box(
            modifier = Modifier
              .fillMaxSize()
              .padding(innerPadding)
              .windowInsetsPadding(WindowInsets.statusBars),
          ) {
            RiderDashboardScreen(
              uiState = uiState,
              onRefresh = viewModel::refreshRiderDashboard,
              onToggleOnline = viewModel::toggleRiderOnline,
              onAcceptOffer = viewModel::acceptRiderOffer,
              onDeclineOffer = viewModel::declineRiderOffer,
              onOrderAction = viewModel::performRiderOrderAction,
              onLogout = viewModel::logout,
              onRecordCodCollection = viewModel::recordRiderCodCollection,
              onOpenCustomerChat = viewModel::openOrderChat,
            )
          }
        }
        uiState.orderChatState?.let { chat ->
          val code = uiState.riderOrders.firstOrNull { it.dbOrderUuid == chat.orderId }?.orderId ?: "ORDER"
          com.example.presentation.screens.OrderChatDialog(
            orderCode = code,
            chatState = chat,
            isBusy = uiState.isChatBusy,
            onSend = { body -> viewModel.sendOrderChatMessage(chat.orderId, body) },
            onDismiss = viewModel::closeOrderChat,
          )
        }
      } else if (currentRole == UserRole.SUPER_ADMIN) {
        Scaffold(
          containerColor = BfcBackground,
          contentWindowInsets = WindowInsets(0, 0, 0, 0),
          snackbarHost = { SnackbarHost(hostState = snackbarHostState) },
        ) { innerPadding ->
          Box(
            modifier = Modifier
              .fillMaxSize()
              .padding(innerPadding)
              .windowInsetsPadding(WindowInsets.statusBars),
          ) {
            SuperAdminShellScreen(
              adminEmail = uiState.customerAccount?.email.orEmpty(),
              uiState = adminUiState,
              opsState = opsUiState,
              opsViewModel = superAdminOpsViewModel,
              onLoadInitial = superAdminViewModel::loadInitial,
              onSelectSection = { section ->
                superAdminViewModel.selectSection(section)
                superAdminOpsViewModel.onSectionSelected(section)
              },
              onSelectDateFilter = superAdminViewModel::selectDateFilter,
              onApplyCustomRange = superAdminViewModel::applyCustomDateRange,
              onRefresh = {
                val section = adminUiState.selectedSection
                if (section in setOf(
                    AdminSection.OVERVIEW,
                    AdminSection.MERCHANTS,
                    AdminSection.MERCHANT_APPROVALS,
                    AdminSection.PRODUCTS,
                    AdminSection.PRICE_APPROVALS,
                    AdminSection.AUDIT_LOGS,
                  )
                ) {
                  superAdminViewModel.refreshCurrentSection()
                } else {
                  superAdminOpsViewModel.refreshSection(section)
                }
              },
              onAuditSearchChange = superAdminViewModel::updateAuditSearch,
              onLoadMoreAuditLogs = superAdminViewModel::loadMoreAuditLogs,
              onMerchantSearchChange = { query ->
                superAdminViewModel.updateMerchantFilters(search = query, autoRefresh = false)
              },
              onApplyMerchantSearch = superAdminViewModel::refreshMerchants,
              onMerchantStatusFilterChange = { status ->
                superAdminViewModel.updateMerchantFilters(status = status)
              },
              onMerchantAreaFilterChange = { areaId ->
                superAdminViewModel.updateMerchantFilters(areaId = areaId)
              },
              onLoadMoreMerchants = superAdminViewModel::loadMoreMerchants,
              onCreateMerchant = superAdminViewModel::createMerchant,
              onUpdateMerchant = superAdminViewModel::updateMerchant,
              onSetMerchantStatus = superAdminViewModel::setMerchantStatus,
              onLoadMerchantDetailStats = superAdminViewModel::loadMerchantDetailStats,
              onClearMerchantDetailStats = superAdminViewModel::clearMerchantDetailStats,
              onResetUserPassword = superAdminViewModel::resetUserPassword,
              onOnboardingFilterChange = superAdminViewModel::setOnboardingFilter,
              onReviewOnboarding = superAdminViewModel::reviewOnboarding,
              onProductSearchChange = { query ->
                superAdminViewModel.updateProductFilters(search = query, autoRefresh = false)
              },
              onApplyProductSearch = superAdminViewModel::refreshProducts,
              onProductCategoryFilterChange = { catId ->
                superAdminViewModel.updateProductFilters(categoryId = catId)
              },
              onProductIncludeInactiveChange = { include ->
                superAdminViewModel.updateProductFilters(includeInactive = include)
              },
              onLoadMoreProducts = superAdminViewModel::loadMoreProducts,
              onUpsertCategory = superAdminViewModel::upsertCategory,
              onUpsertProduct = superAdminViewModel::upsertProduct,
              onSetAreaOverride = superAdminViewModel::setAreaRetailOverride,
              onSupplyPriceFilterChange = superAdminViewModel::setSupplyPriceFilter,
              onReviewSupplyPrice = superAdminViewModel::reviewSupplyPrice,
              onLoadPriceHistory = superAdminViewModel::loadPriceHistory,
              onClearPriceHistory = superAdminViewModel::clearPriceHistory,
              onLogout = {
                superAdminOpsViewModel.reset()
                superAdminViewModel.reset()
                viewModel.logout()
              },
              onOpenNotifications = { superAdminViewModel.setNotificationCenterVisible(true) },
              onLoadMerchantAvailability = superAdminViewModel::loadMerchantAvailability,
              onApplyMerchantOverride = superAdminViewModel::applyMerchantAvailabilityOverride,
            )
          }
        }
        if (adminUiState.showNotificationCenter) {
          NotificationCenterDialog(
            title = "Super Admin Notification Center",
            notifications = adminUiState.adminNotifications,
            unreadCount = adminUiState.notificationCenterUnreadCount,
            urgentCount = adminUiState.urgentNotificationCount,
            selectedCategory = adminUiState.notificationCategory,
            unreadOnly = adminUiState.notificationUnreadOnly,
            isLoading = adminUiState.isLoadingNotifications,
            isSuperAdmin = true,
            unacknowledgedOrdersCount = adminUiState.unacknowledgedOrdersCount,
            availabilityHoldsCount = adminUiState.availabilityHoldsCount,
            awaitingPaymentCount = opsUiState.orders.count { it.status == "AWAITING_PAYMENT" },
            awaitingApprovalCount = opsUiState.orders.count { it.status == "AWAITING_ADMIN_APPROVAL" },
            onSelectCategory = superAdminViewModel::selectNotificationCategory,
            onToggleUnreadOnly = superAdminViewModel::toggleNotificationUnreadOnly,
            onMarkAllRead = superAdminViewModel::markAllAdminNotificationsRead,
            onRunEscalationCheck = { superAdminViewModel.runUnacknowledgedEscalationCheck(5) },
            onNotificationClick = { notif ->
              superAdminViewModel.markAdminNotificationRead(notif.id)
              superAdminViewModel.setNotificationCenterVisible(false)
              val targetSection = resolveAdminDeepLinkSection(
                screen = notif.actionScreen,
                type = notif.type,
                category = notif.category,
              )
              superAdminViewModel.selectSection(targetSection)
              superAdminOpsViewModel.onSectionSelected(targetSection)
            },
            onDismiss = { superAdminViewModel.setNotificationCenterVisible(false) },
          )
        }
      } else {
        Scaffold(
          containerColor = BfcBackground,
          contentWindowInsets = WindowInsets(0, 0, 0, 0),
          snackbarHost = { SnackbarHost(hostState = snackbarHostState) },
          bottomBar = {
            if (showPrimaryNav && !responsive.useNavigationRail) {
              BfcBottomNavBar(
                selectedTab = selectedTab,
                activeOrdersCount = activeOrdersCount,
                onSelectTab = viewModel::selectBottomTab,
              )
            }
          },
        ) { innerPadding ->
          Row(
            modifier = Modifier
              .fillMaxSize()
              .padding(innerPadding)
              .windowInsetsPadding(WindowInsets.statusBars),
          ) {
            if (showPrimaryNav && responsive.useNavigationRail) {
              BfcNavigationRail(
                selectedTab = selectedTab,
                cartCount = uiState.totalCartCount,
                activeOrdersCount = activeOrdersCount,
                onSelectTab = viewModel::selectBottomTab,
                onOpenCart = viewModel::openCart,
              )
            }

            Box(modifier = Modifier.weight(1f).fillMaxSize()) {
              AnimatedContent(
                targetState = currentRoute,
                transitionSpec = {
                  val enteringDetail = targetState is BfcRoute.ProductDetail ||
                    targetState is BfcRoute.OfferDetail ||
                    targetState is BfcRoute.DealDetail ||
                    targetState is BfcRoute.ProductListing ||
                    targetState == BfcRoute.Cart ||
                    targetState == BfcRoute.Checkout ||
                    targetState == BfcRoute.Login ||
                    targetState == BfcRoute.Signup ||
                    targetState == BfcRoute.CustomerReviews ||
                    targetState is BfcRoute.OrderTracking ||
                    targetState is BfcRoute.OrderConfirmation

                  if (enteringDetail) {
                    (fadeIn(tween(210)) + slideInHorizontally(tween(220)) { it / 10 })
                      .togetherWith(fadeOut(tween(150)))
                  } else {
                    (fadeIn(tween(200)) + slideInHorizontally(tween(200)) { -it / 16 })
                      .togetherWith(fadeOut(tween(140)))
                  }
                },
                label = "bfc_route_transition",
              ) { route ->
                when (route) {
                  BfcRoute.Splash -> SplashScreen(onFinished = viewModel::finishSplash)

                  BfcRoute.Home -> HomeScreen(
                    uiState = uiState,
                    listState = homeListState,
                    onLocationClick = { viewModel.setLocationSheetVisible(true) },
                    onNotificationsClick = { viewModel.setNotificationsSheetVisible(true) },
                    onCartClick = viewModel::openCart,
                    onSearchClick = { viewModel.openProductListing(null, "") },
                    onCategoryClick = { cat -> viewModel.openProductListing(cat, "") },
                    onSeeAllCategories = { viewModel.selectBottomTab(BottomNavTab.CATEGORIES) },
                    onSeeAllOffers = { viewModel.selectBottomTab(BottomNavTab.OFFERS) },
                    onSeeAllProducts = { viewModel.openProductListing(null, "") },
                    onOfferClick = { offer -> viewModel.openOfferDetail(offer.id) },
                    onProductClick = { product -> viewModel.openProductDetail(product.id) },
                    onQuickAddProduct = { product ->
                      if (product.hasMultipleCustomerOptions) {
                        viewModel.openProductDetail(product.id)
                      } else {
                        viewModel.addProductToCart(product)
                      }
                    },
                    onDealClick = { dealId -> viewModel.openDealDetail(dealId) },
                    onRetryPromotions = { viewModel.refreshLocationPromotions() },
                  )

                  BfcRoute.Categories -> CategoriesScreen(
                    uiState = uiState,
                    onBack = { viewModel.selectBottomTab(BottomNavTab.HOME) },
                    onCartClick = viewModel::openCart,
                    onSelectCategory = { cat -> viewModel.openProductListing(cat, "") },
                  )

                  is BfcRoute.ProductListing -> ProductListingScreen(
                    uiState = uiState,
                    initialCategory = route.categoryId,
                    initialQuery = route.initialQuery,
                    onBack = viewModel::navigateBack,
                    onCartClick = viewModel::openCart,
                    onProductClick = { product -> viewModel.openProductDetail(product.id) },
                    onQuickAddProduct = { product ->
                      if (product.hasMultipleCustomerOptions) {
                        viewModel.openProductDetail(product.id)
                      } else {
                        viewModel.addProductToCart(product)
                      }
                    },
                  )

                  is BfcRoute.ProductDetail -> {
                    val product = uiState.products.firstOrNull { it.id == route.productId }
                      ?: uiState.products.first()
                    val otherProducts = remember(uiState.products, product.id, product.categoryId) {
                      val availableOthers = uiState.products.filter { it.id != product.id && it.isAvailable }
                      val sameCategory = availableOthers.filter { it.categoryId == product.categoryId }
                      val remaining = availableOthers.filter { it.categoryId != product.categoryId }
                      sameCategory + remaining
                    }
                    ProductDetailScreen(
                      product = product,
                      cartCount = uiState.totalCartCount,
                      onBack = viewModel::navigateBack,
                      onCartClick = viewModel::openCart,
                      onAddToCart = { p, size, qty ->
                        viewModel.addProductToCart(p, size, qty)
                        viewModel.navigateBack()
                      },
                      onAddVariantToCart = { p, variant, qty ->
                        viewModel.addProductToCart(p, variant, qty)
                        viewModel.navigateBack()
                      },
                      allProducts = uiState.products,
                      categoryRelationships = uiState.categoryRelationships,
                      galleryConfig = uiState.galleryConfig,
                      otherProducts = otherProducts,
                      onProductClick = { other -> viewModel.openProductDetail(other.id) },
                    )
                  }

                  BfcRoute.SpecialOffers -> SpecialOffersScreen(
                    uiState = uiState,
                    onBack = { viewModel.selectBottomTab(BottomNavTab.HOME) },
                    onCartClick = viewModel::openCart,
                    onOfferClick = { offer -> viewModel.openOfferDetail(offer.id) },
                  )

                  is BfcRoute.OfferDetail -> {
                    val offer = uiState.specialOffers.firstOrNull { it.id == route.offerId }
                      ?: uiState.specialOffers.first()
                    OfferDetailScreen(
                      offer = offer,
                      cartCount = uiState.totalCartCount,
                      onBack = viewModel::navigateBack,
                      onCartClick = viewModel::openCart,
                      onAddOfferToCart = { selected ->
                        viewModel.addSpecialOfferToCart(selected)
                        viewModel.navigateTo(BfcRoute.Cart)
                      },
                    )
                  }

                  is BfcRoute.DealDetail -> {
                    com.example.presentation.screens.DealDetailScreen(
                      deal = uiState.selectedDealDetail ?: uiState.locationPromotions.firstOrNull { it.dealId == route.dealId },
                      isLoading = uiState.isLoadingDealDetail,
                      onBack = viewModel::navigateBack,
                      onAddDealToCart = { selected ->
                        viewModel.addMerchantDealToCart(selected)
                        viewModel.navigateTo(BfcRoute.Cart)
                      },
                    )
                  }

                  BfcRoute.Cart -> CartScreen(
                    uiState = uiState,
                    onBack = viewModel::navigateBack,
                    onBrowseMenu = { viewModel.selectBottomTab(BottomNavTab.HOME) },
                    onUpdateQty = viewModel::updateCartItemQuantity,
                    onRemoveItem = viewModel::removeCartItem,
                    onClearCart = viewModel::clearCart,
                    onProceedToCheckout = viewModel::proceedToCheckoutFromCart,
                  )

                  BfcRoute.Login -> AuthScreen(
                    isSignupInitial = false,
                    pendingCheckout = uiState.pendingCheckoutAfterAuth,
                    isBusy = uiState.isAuthBusy,
                    serverErrorMessage = uiState.authErrorMessage,
                    serverNoticeMessage = uiState.authNoticeMessage,
                    onBack = viewModel::navigateBack,
                    onLoginSuccess = viewModel::loginCustomer,
                    onSignupSuccess = viewModel::signupCustomer,
                    onRequestPasswordReset = viewModel::requestPasswordReset,
                    onClearFeedback = viewModel::clearAuthFeedback,
                  )

                  BfcRoute.Signup -> AuthScreen(
                    isSignupInitial = true,
                    pendingCheckout = uiState.pendingCheckoutAfterAuth,
                    isBusy = uiState.isAuthBusy,
                    serverErrorMessage = uiState.authErrorMessage,
                    serverNoticeMessage = uiState.authNoticeMessage,
                    onBack = viewModel::navigateBack,
                    onLoginSuccess = viewModel::loginCustomer,
                    onSignupSuccess = viewModel::signupCustomer,
                    onRequestPasswordReset = viewModel::requestPasswordReset,
                    onClearFeedback = viewModel::clearAuthFeedback,
                  )

                  BfcRoute.Checkout -> CheckoutScreen(
                    uiState = uiState,
                    onBack = viewModel::navigateBack,
                    onSelectAddress = viewModel::selectAddress,
                    onConfirmGps = viewModel::confirmGpsLocation,
                    onUpdateInstructions = viewModel::updateDeliveryInstructions,
                    onPlaceOrder = viewModel::placeOrder,
                    onSelectPaymentMethod = viewModel::selectPaymentMethod,
                    onSelectPaymentProvider = viewModel::selectPaymentProvider,
                    onApplyRewardCode = viewModel::applyRewardCode,
                  )

                  is BfcRoute.OrderConfirmation -> {
                    val order = uiState.orders.firstOrNull { it.orderId == route.orderId }
                      ?: uiState.orders.first()
                    OrderConfirmationScreen(
                      order = order,
                      onViewOrderTracking = { viewModel.navigateTo(BfcRoute.OrderTracking(order.orderId)) },
                      onBackToHome = { viewModel.selectBottomTab(BottomNavTab.HOME) },
                      onShareLocation = {
                        viewModel.showMessage(
                          if (order.dbOrderUuid != null) "Delivery pin saved with order #${order.orderId}"
                          else "GPS pin shared with rider (demo)"
                        )
                      },
                      enabledPaymentAccounts = uiState.enabledPaymentAccounts,
                      selectedPaymentProvider = uiState.selectedPaymentProvider,
                      paymentTxnRefDraft = uiState.paymentTxnRefDraft,
                      paymentEvidencePathDraft = uiState.paymentEvidencePathDraft,
                      isSubmittingPaymentProof = uiState.isSubmittingPaymentProof,
                      isUploadingPaymentEvidence = uiState.isUploadingPaymentEvidence,
                      paymentEvidenceLocalLabel = uiState.paymentEvidenceLocalLabel,
                      paymentEvidenceUploadError = uiState.paymentEvidenceUploadError,
                      paymentProofSubmitted = order.dbOrderUuid != null &&
                        order.dbOrderUuid in uiState.paymentProofSubmittedForOrderIds,
                      onSelectPaymentProvider = viewModel::selectPaymentProvider,
                      onUpdateTxnRef = viewModel::updatePaymentTxnRef,
                      onUpdateEvidencePath = viewModel::updatePaymentEvidencePath,
                      onUploadEvidence = viewModel::uploadPaymentEvidence,
                      onClearEvidence = viewModel::clearPaymentEvidence,
                      onSubmitPaymentProof = { uuid -> viewModel.submitPaymentProof(uuid) },
                      supportContact = uiState.supportContact,
                      onActionFeedback = viewModel::showMessage,
                    )
                  }

                  BfcRoute.Orders -> OrdersScreen(
                    uiState = uiState,
                    onBack = { viewModel.selectBottomTab(BottomNavTab.HOME) },
                    onOpenTracking = { orderId -> viewModel.navigateTo(BfcRoute.OrderTracking(orderId)) },
                  )

                  is BfcRoute.OrderTracking -> {
                    val order = uiState.orders.firstOrNull { it.orderId == route.orderId }
                      ?: uiState.orders.first()
                    OrderTrackingScreen(
                      order = order,
                      onBack = viewModel::navigateBack,
                      onAdvanceDemoStatus = { viewModel.advanceDemoOrderStatus(order.orderId) },
                      onCallRider = { viewModel.showMessage("Calling Rider ${order.riderName} (demo)") },
                      onOpenRiderChat = { order.dbOrderUuid?.let(viewModel::openOrderChat) },
                      onRefreshLiveOrder = viewModel::refreshLiveOrders,
                      supportContact = uiState.supportContact,
                      enabledPaymentAccounts = uiState.enabledPaymentAccounts,
                      selectedPaymentProvider = uiState.selectedPaymentProvider,
                      paymentTxnRefDraft = uiState.paymentTxnRefDraft,
                      paymentEvidencePathDraft = uiState.paymentEvidencePathDraft,
                      isSubmittingPaymentProof = uiState.isSubmittingPaymentProof,
                      isUploadingPaymentEvidence = uiState.isUploadingPaymentEvidence,
                      paymentEvidenceLocalLabel = uiState.paymentEvidenceLocalLabel,
                      paymentEvidenceUploadError = uiState.paymentEvidenceUploadError,
                      paymentProofSubmitted = order.dbOrderUuid != null &&
                        order.dbOrderUuid in uiState.paymentProofSubmittedForOrderIds,
                      onSelectPaymentProvider = viewModel::selectPaymentProvider,
                      onUpdateTxnRef = viewModel::updatePaymentTxnRef,
                      onUploadEvidence = viewModel::uploadPaymentEvidence,
                      onClearEvidence = viewModel::clearPaymentEvidence,
                      onSubmitPaymentProof = { uuid -> viewModel.submitPaymentProof(uuid) },
                      onActionFeedback = viewModel::showMessage,
                    )
                    uiState.orderChatState?.let { chat ->
                      com.example.presentation.screens.OrderChatDialog(
                        orderCode = order.orderId,
                        chatState = chat,
                        isBusy = uiState.isChatBusy,
                        onSend = { body -> viewModel.sendOrderChatMessage(chat.orderId, body) },
                        onDismiss = viewModel::closeOrderChat,
                      )
                    }
                  }

                  BfcRoute.Profile -> ProfileScreen(
                    uiState = uiState,
                    onBack = { viewModel.selectBottomTab(BottomNavTab.HOME) },
                    onLoginClick = { viewModel.navigateTo(BfcRoute.Login) },
                    onOrdersClick = { viewModel.selectBottomTab(BottomNavTab.ORDERS) },
                    onCustomerReviewsClick = viewModel::openCustomerReviews,
                    onOpenLocationSheet = { viewModel.setLocationSheetVisible(true) },
                    onOpenSupportMessage = { viewModel.showMessage("Support: support@bfcpak.com • BFCpak.com") },
                    onOpenBlueprintDialog = { viewModel.setBlueprintDialogVisible(true) },
                    onUpdateProfile = viewModel::updateCustomerProfile,
                    onAddAddress = viewModel::addSavedAddress,
                    onDeleteAddress = viewModel::deleteSavedAddress,
                    onSetDefaultAddress = viewModel::setDefaultAddress,
                    onSubmitOnboarding = viewModel::submitMerchantOnboarding,
                    onLogoutClick = viewModel::logout,
                  )

                  BfcRoute.CustomerReviews -> CustomerReviewsScreen(
                    uiState = uiState,
                    onBack = viewModel::navigateBack,
                    onLoginClick = { viewModel.navigateTo(BfcRoute.Login) },
                    onRefresh = viewModel::refreshCustomerReviews,
                    onSubmitReview = viewModel::submitCustomerReview,
                    onClearFeedback = viewModel::clearReviewFeedback,
                  )
                }
              }
            }
          }
        }
      }

      if (uiState.showLocationSheet) {
        LocationPickerDialog(
          locations = uiState.availableLocations,
          selectedLocation = uiState.selectedLocation,
          onSelect = viewModel::selectLocation,
          onDismiss = { viewModel.setLocationSheetVisible(false) },
        )
      }

      if (uiState.showNotificationsSheet && currentRole != UserRole.SUPER_ADMIN) {
        NotificationCenterDialog(
          title = if (currentRole == UserRole.MERCHANT) "Kitchen Notifications" else "Notification Center",
          notifications = uiState.notifications,
          unreadCount = uiState.notificationCenterUnreadCount,
          urgentCount = uiState.urgentNotificationCount,
          selectedCategory = uiState.notificationCategoryFilter,
          unreadOnly = uiState.notificationUnreadOnly,
          isLoading = uiState.isLoadingNotifications,
          isSuperAdmin = false,
          onSelectCategory = viewModel::selectNotificationCategory,
          onToggleUnreadOnly = viewModel::toggleNotificationUnreadOnly,
          onMarkAllRead = viewModel::markAllNotificationsRead,
          onNotificationClick = viewModel::handleNotificationTap,
          onDismiss = { viewModel.setNotificationsSheetVisible(false) },
        )
      }

      if (uiState.showBlueprintDialog) {
        BlueprintInfoDialog(onDismiss = { viewModel.setBlueprintDialogVisible(false) })
      }
    }
  }
}
