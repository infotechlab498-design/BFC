package com.example.data.supabase

import android.content.Context
import com.example.R
import com.example.data.BfcRepository
import com.example.data.DemoBfcRepository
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
import com.example.domain.model.ProductVisualKind
import com.example.domain.model.RiderDeliveryOffer
import com.example.domain.model.RiderProfile
import com.example.domain.model.SavedAddress
import com.example.domain.model.SpecialOffer
import com.example.domain.model.UserRole
import com.example.notifications.BfcNotificationHelper
import kotlinx.coroutines.CancellationException
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import retrofit2.HttpException
import java.util.UUID

data class NotificationCenterResult(
  val unreadCount: Int,
  val urgentUnreadCount: Int,
  val notifications: List<AppNotification>,
  val unacknowledgedOrdersCount: Int = 0,
  val availabilityHoldsCount: Int = 0,
  val awaitingPaymentCount: Int = 0,
  val awaitingApprovalCount: Int = 0,
)

data class RemoteCatalogSnapshot(
  val categories: List<FoodCategory>,
  val products: List<Product>,
  val offers: List<SpecialOffer>,
  val deliveryAreas: List<SupabaseDeliveryAreaDto>,
)

/**
 * Real Supabase repository connected to project cweyhahqcggeeujvxbwd.
 * Falls back cleanly to DemoBfcRepository only when SUPABASE_ANON_KEY is not yet
 * configured in the AI Studio Secrets panel.
 */
class SupabaseBfcRepository(
  context: Context,
  private val apiOverride: SupabaseApiService? = null,
  private val configuredOverride: Boolean? = null,
) : BfcRepository {

  private val appContext = context.applicationContext
  private val demoFallback = DemoBfcRepository()
  val sessionStore = SupabaseSessionStore(appContext)
  internal val api: SupabaseApiService by lazy {
    apiOverride ?: SupabaseClientProvider.createApiService(sessionStore)
  }

  // Reused across retries of the same checkout attempt so double-taps cannot duplicate orders
  @Volatile
  private var activeCheckoutIdempotencyKey: String? = null

  val isSupabaseConfigured: Boolean
    get() = configuredOverride ?: SupabaseConfig.isConfigured

  // Synchronous baseline (used for immediate first frame before network completes)
  override fun getCategories(): List<FoodCategory> = demoFallback.getCategories()
  override fun getProducts(): List<Product> = demoFallback.getProducts()
  override fun getSpecialOffers(): List<SpecialOffer> = demoFallback.getSpecialOffers()
  override fun getSavedLocations(): List<String> = demoFallback.getSavedLocations()
  override fun getDefaultAddresses(): List<SavedAddress> = demoFallback.getDefaultAddresses()
  override fun getSeedOrders(): List<CustomerOrder> = demoFallback.getSeedOrders()
  override fun getNotifications(): List<AppNotification> = demoFallback.getNotifications()
  override fun getCategoryRelationships(): List<com.example.domain.model.CategoryRelationshipRule> =
    demoFallback.getCategoryRelationships()

  fun resetCheckoutIdempotencyKey() {
    activeCheckoutIdempotencyKey = null
  }

  // ---- Remote Catalogue (Guest-accessible via RLS) ----

  suspend fun fetchLiveCatalog(areaId: String? = null): Result<RemoteCatalogSnapshot> {
    if (!isSupabaseConfigured) {
      return Result.failure(IllegalStateException("SUPABASE_ANON_KEY not configured"))
    }
    return runSafe {
      val categoriesDto = api.getCategories()
      val productsDto = api.getProducts()
      val offersDto = api.getSpecialOffers()
      val areasDto = api.getDeliveryAreas()
      val pricingByProduct = runCatching {
        api.getPublicCatalogPricing(RpcGetPublicCatalogPricingRequest(areaId = areaId))
      }.getOrDefault(emptyList()).associateBy { it.productId }

      RemoteCatalogSnapshot(
        categories = categoriesDto.map { dto ->
          val catId = CategoryId.entries.firstOrNull { it.name.equals(dto.id, ignoreCase = true) }
            ?: CategoryId.PIZZA
          FoodCategory(
            id = catId,
            name = dto.name,
            subtitle = dto.subtitle,
            visualKind = resolveVisualKind(dto.imageKey),
            itemCount = dto.itemCount,
          )
        },
        products = productsDto.map { dto ->
          val catId = CategoryId.entries.firstOrNull { it.name.equals(dto.categoryId, ignoreCase = true) }
            ?: CategoryId.PIZZA
          val visualKind = resolveVisualKind(dto.imageKey)
          val livePricing = pricingByProduct[dto.id]
          val mode = livePricing?.let { com.example.domain.model.PricingMode.fromWire(it.pricingMode) }
            ?: com.example.domain.model.PricingMode.FIXED
          Product(
            id = dto.id,
            name = dto.name,
            categoryId = catId,
            description = dto.description,
            visualKind = visualKind,
            basePricePkr = livePricing?.standardPricePkr ?: dto.baseRetailPricePkr,
            originalPricePkr = dto.originalRetailPricePkr,
            halfPricePkr = if (livePricing != null) livePricing.halfPricePkr else dto.halfRetailPricePkr,
            fullPricePkr = if (livePricing != null) livePricing.fullPricePkr else dto.fullRetailPricePkr,
            rating = dto.rating,
            prepMinutes = dto.prepMinutesLabel,
            isAvailable = dto.isAvailable,
            isPopular = dto.isPopular,
            isRecommended = dto.isRecommended,
            isBestSeller = dto.isBestSeller,
            badgeLabel = dto.badgeLabel,
            spiceLevel = dto.spiceLevel,
            pricingMode = mode,
            halfLabel = livePricing?.halfLabel?.ifBlank { "Half" } ?: "Half",
            fullLabel = livePricing?.fullLabel?.ifBlank { "Full" } ?: "Full",
            isHalfActive = livePricing?.isHalfActive ?: true,
            isFullActive = livePricing?.isFullActive ?: true,
            variants = livePricing?.variants?.map { it.toDomain() } ?: emptyList(),
            primaryImageUrl = livePricing?.primaryImageUrl ?: dto.imageUrl,
            galleryImages = livePricing?.galleryImages?.map { it.toDomain(visualKind.drawableRes) } ?: emptyList(),
            isCatalogVisible = true,
            hasApprovedMerchantInArea = livePricing?.hasApprovedMerchantInArea ?: true,
            merchantCohortKey = livePricing?.merchantCohortKey,
          )
        },
        offers = offersDto.map { dto ->
          SpecialOffer(
            id = dto.id,
            title = dto.title,
            highlightBadge = dto.highlightBadge,
            subtitle = dto.subtitle,
            description = dto.description,
            visualKind = resolveVisualKind(dto.imageKey),
            bannerResId = resolveBannerRes(dto.bannerImageKey),
            originalPricePkr = dto.originalPricePkr,
            discountedPricePkr = dto.discountedPricePkr,
            expiryLabel = dto.expiryLabel,
            promoCode = dto.promoCode,
            includedItems = dto.includedItems,
            minOrderPkr = dto.minOrderPkr,
            linkedProductId = dto.linkedProductId,
          )
        },
        deliveryAreas = areasDto,
      )
    }
  }

  suspend fun fetchPublicCatalogPricing(areaId: String? = null): Result<List<PublicCatalogPricingDto>> {
    if (!isSupabaseConfigured) {
      return Result.failure(IllegalStateException("SUPABASE_ANON_KEY not configured"))
    }
    return runSafe {
      api.getPublicCatalogPricing(RpcGetPublicCatalogPricingRequest(areaId = areaId))
    }
  }

  suspend fun fetchProductExperienceConfig(): Result<PublicProductExperienceConfigDto> {
    if (!isSupabaseConfigured) {
      return Result.failure(IllegalStateException("SUPABASE_ANON_KEY not configured"))
    }
    return runSafe {
      api.getPublicProductExperienceConfig()
    }
  }

  suspend fun uploadPublicProductImage(
    folderSegment: String,
    bytes: ByteArray,
    mimeType: String,
  ): Result<Pair<String, String>> = runSafe {
    val safeFolder = folderSegment.trim().replace(Regex("[^A-Za-z0-9_-]"), "").ifBlank { "catalog" }
    val normalizedMime = mimeType.trim().lowercase()
    val ext = when (normalizedMime) {
      "image/jpeg", "image/jpg" -> "jpg"
      "image/png" -> "png"
      "image/webp" -> "webp"
      else -> throw IllegalArgumentException("Only JPG, PNG, or WEBP product images are allowed.")
    }
    if (bytes.isEmpty()) {
      throw IllegalArgumentException("Selected image file is empty.")
    }
    if (bytes.size > MAX_PAYMENT_EVIDENCE_BYTES) {
      throw IllegalArgumentException("Product image must be 5 MB or smaller.")
    }
    val objectPath = "$safeFolder/${UUID.randomUUID()}.$ext"
    val body = bytes.toRequestBody(normalizedMime.toMediaType())
    api.uploadPublicProductImage(
      objectPath = objectPath,
      contentType = normalizedMime,
      upsert = "true",
      body = body,
    )
    val base = SupabaseConfig.projectUrl.trimEnd('/')
    val publicUrl = "$base/storage/v1/object/public/product-images/$objectPath"
    objectPath to publicUrl
  }

  suspend fun getPublicSupportContact(): Result<com.example.domain.model.PublicSupportContact> = runSafe {
    api.getPublicSupportContact().toDomain()
  }

  // ---- Supabase Auth (GoTrue) ----

  suspend fun restoreActiveSession(): CustomerAccount? {
    if (!isSupabaseConfigured) return null
    val session = sessionStore.currentSession() ?: return null
    val nowSec = System.currentTimeMillis() / 1000L
    if (session.expiresAtEpochSec - 60L <= nowSec) {
      val refreshed = refreshCurrentSession(session)
      if (!refreshed) {
        sessionStore.clear()
        return null
      }
    }
    val current = sessionStore.currentSession() ?: return null
    // Re-verify live role & account status on startup when online
    val verifiedProfile = runCatching { api.getMyProfile("eq.${current.userId}").firstOrNull() }.getOrNull()
    if (verifiedProfile != null) {
      if (verifiedProfile.status != "ACTIVE") {
        sessionStore.clear()
        return null
      }
      val synced = current.copy(
        fullName = verifiedProfile.fullName.ifBlank { current.fullName },
        phone = verifiedProfile.phone ?: current.phone,
        role = verifiedProfile.role,
        merchantId = verifiedProfile.merchantId,
        riderId = verifiedProfile.riderId,
      )
      sessionStore.save(synced)
      return CustomerAccount(
        fullName = synced.fullName,
        email = synced.email,
        phone = synced.phone,
        role = resolveRole(synced.role),
        merchantId = synced.merchantId,
        riderId = synced.riderId,
      )
    }

    return CustomerAccount(
      fullName = current.fullName,
      email = current.email,
      phone = current.phone,
      role = resolveRole(current.role),
      merchantId = current.merchantId,
      riderId = current.riderId,
    )
  }

  suspend fun signIn(email: String, password: String): Result<CustomerAccount> {
    if (!isSupabaseConfigured) {
      return Result.failure(IllegalStateException("SUPABASE_ANON_KEY not configured"))
    }
    return runSafe {
      val resp = api.signInWithPassword(SupabaseSignInRequest(email.trim(), password))
      val token = resp.accessToken ?: error(resp.errorDescription ?: resp.msg ?: "Sign-in failed")
      val user = resp.user ?: error("User profile missing in auth response")
      persistAndFetchProfile(token, resp.refreshToken.orEmpty(), resp.expiresIn, user, email.trim())
    }
  }

  suspend fun signUp(
    fullName: String,
    email: String,
    phone: String,
    password: String,
  ): Result<CustomerAccount> {
    if (!isSupabaseConfigured) {
      return Result.failure(IllegalStateException("SUPABASE_ANON_KEY not configured"))
    }
    return runSafe {
      val resp = api.signUp(
        SupabaseSignUpRequest(
          email = email.trim(),
          password = password,
          data = mapOf(
            "full_name" to fullName.trim(),
            "phone" to phone.trim(),
          ),
        )
      )
      val token = resp.accessToken
        ?: error("Account created! Please check your email inbox to confirm, then sign in.")
      val user = resp.user ?: error("Signup response missing user")
      persistAndFetchProfile(
        token, resp.refreshToken.orEmpty(), resp.expiresIn, user, email.trim(), fullName.trim(), phone.trim()
      )
    }
  }

  suspend fun requestPasswordReset(email: String): Result<Unit> {
    if (!isSupabaseConfigured) {
      return Result.failure(IllegalStateException("SUPABASE_ANON_KEY not configured"))
    }
    return runSafe {
      api.recoverPassword(SupabaseRecoverPasswordRequest(email.trim()))
    }
  }

  suspend fun signOut() {
    if (isSupabaseConfigured && sessionStore.currentSession() != null) {
      runCatching {
        api.deactivateDevicePushToken(
          RpcDeactivatePushTokenRequest(
            fcmToken = BfcNotificationHelper.getCachedFcmToken(appContext),
            deviceId = BfcNotificationHelper.getOrCreateDeviceId(appContext),
          )
        )
      }
      runCatching { api.logout() }
    }
    activeCheckoutIdempotencyKey = null
    sessionStore.clear()
  }

  private suspend fun refreshCurrentSession(old: SupabaseSession): Boolean {
    return runCatching {
      val resp = api.refreshToken(SupabaseRefreshRequest(old.refreshToken))
      val token = resp.accessToken ?: return false
      sessionStore.save(
        old.copy(
          accessToken = token,
          refreshToken = resp.refreshToken ?: old.refreshToken,
          expiresAtEpochSec = (System.currentTimeMillis() / 1000L) + resp.expiresIn,
        )
      )
      true
    }.getOrDefault(false)
  }

  private suspend fun persistAndFetchProfile(
    accessToken: String,
    refreshToken: String,
    expiresIn: Long,
    user: SupabaseAuthUser,
    emailFallback: String,
    nameFallback: String = "BFC Customer",
    phoneFallback: String = "",
  ): CustomerAccount {
    val nowSec = System.currentTimeMillis() / 1000L
    // Store token first so the profile SELECT carries the authenticated Bearer token
    sessionStore.save(
      SupabaseSession(
        accessToken = accessToken,
        refreshToken = refreshToken,
        expiresAtEpochSec = nowSec + expiresIn,
        userId = user.id,
        email = user.email ?: emailFallback,
        fullName = nameFallback,
        phone = phoneFallback,
        role = "CUSTOMER",
      )
    )

    // Never silently downgrade a Merchant/Rider into CUSTOMER on transient profile error
    val profile = try {
      api.getMyProfile("eq.${user.id}").firstOrNull()
        ?: error("Your account profile is not initialized yet. Please try again.")
    } catch (ce: CancellationException) {
      throw ce
    } catch (e: Exception) {
      sessionStore.clear()
      throw IllegalStateException("Signed in, but could not verify your account role. Please check connection and retry.", e)
    }

    if (profile.status != "ACTIVE") {
      sessionStore.clear()
      error("Your account is currently suspended. Contact support@bfcpak.com.")
    }

    val finalName = profile.fullName.takeIf { it.isNotBlank() }
      ?: (user.userMetadata?.get("full_name") as? String)?.takeIf { it.isNotBlank() }
      ?: nameFallback.takeIf { it.isNotBlank() && it != "BFC Customer" }
      ?: emailFallback.substringBefore("@").replace(".", " ").ifBlank { "BFC Customer" }
    val finalPhone = profile.phone?.takeIf { it.isNotBlank() }
      ?: (user.userMetadata?.get("phone") as? String)?.takeIf { it.isNotBlank() }
      ?: phoneFallback
    val finalRole = profile.role

    sessionStore.save(
      SupabaseSession(
        accessToken = accessToken,
        refreshToken = refreshToken,
        expiresAtEpochSec = nowSec + expiresIn,
        userId = user.id,
        email = user.email ?: emailFallback,
        fullName = finalName,
        phone = finalPhone,
        role = finalRole,
        merchantId = profile.merchantId,
        riderId = profile.riderId,
      )
    )

    return CustomerAccount(
      fullName = finalName,
      email = user.email ?: emailFallback,
      phone = finalPhone,
      role = resolveRole(finalRole),
      merchantId = profile.merchantId,
      riderId = profile.riderId,
    )
  }

  // ---- Authenticated Customer Profile, Cart & Address Operations ----

  suspend fun updateProfile(fullName: String, phone: String): Result<CustomerAccount> {
    val session = sessionStore.currentSession()
      ?: return Result.failure(IllegalStateException("Sign in required"))
    return runSafe {
      val updated = api.updateMyProfile(
        idFilter = "eq.${session.userId}",
        body = SupabaseProfileUpdateRequest(fullName = fullName.trim(), phone = phone.trim()),
      ).firstOrNull() ?: error("Profile update failed")
      val nextSession = session.copy(
        fullName = updated.fullName,
        phone = updated.phone ?: phone.trim(),
      )
      sessionStore.save(nextSession)
      CustomerAccount(
        fullName = nextSession.fullName,
        email = nextSession.email,
        phone = nextSession.phone,
        role = resolveRole(nextSession.role),
        merchantId = nextSession.merchantId,
        riderId = nextSession.riderId,
      )
    }
  }

  suspend fun mergeGuestCart(items: List<CartItem>): Result<Unit> {
    if (!isSupabaseConfigured || sessionStore.currentSession() == null || items.isEmpty()) {
      return Result.success(Unit)
    }
    return runSafe {
      api.mergeGuestCart(RpcMergeCartRequest(items.map(::toRpcCartItem)))
    }
  }

  suspend fun syncCartItemUpsert(item: CartItem) {
    val session = sessionStore.currentSession() ?: return
    if (!isSupabaseConfigured) return
    runCatching {
      api.upsertCartItem(
        SupabaseCartItemUpsertDto(
          customerId = session.userId,
          itemKey = item.key,
          productId = item.productId,
          size = item.size.name,
          quantity = item.quantity.coerceIn(1, 50),
          isOfferBundle = item.isOfferBundle,
          offerId = if (item.isOfferBundle) item.key.removePrefix("offer_") else null,
          pricingMode = item.pricingMode.name,
          variantId = item.variantId,
          variantLabel = item.variantLabel,
          sizeMeasurement = item.sizeMeasurement,
        )
      )
    }
  }

  suspend fun syncCartItemDelete(key: String) {
    val session = sessionStore.currentSession() ?: return
    if (!isSupabaseConfigured) return
    runCatching {
      api.deleteCartItem("eq.${session.userId}", "eq.$key")
    }
  }

  suspend fun syncCartClear() {
    val session = sessionStore.currentSession() ?: return
    if (!isSupabaseConfigured) return
    runCatching {
      api.clearCartItems("eq.${session.userId}")
    }
  }

  suspend fun fetchMyAddresses(): Result<List<SavedAddress>> {
    if (!isSupabaseConfigured || sessionStore.currentSession() == null) {
      return Result.success(emptyList())
    }
    return runSafe {
      api.getMyAddresses().mapNotNull { dto ->
        val id = dto.id ?: return@mapNotNull null
        SavedAddress(
          id = id,
          label = dto.label,
          fullAddress = dto.fullAddress,
          area = dto.areaName,
          gpsConfirmed = dto.isGpsConfirmed,
          isDefault = dto.isDefault,
        )
      }
    }
  }

  suspend fun saveAddress(
    label: String,
    fullAddress: String,
    area: SupabaseDeliveryAreaDto?,
    areaLabel: String,
  ): Result<SavedAddress> {
    val session = sessionStore.currentSession()
      ?: return Result.failure(IllegalStateException("Sign in required"))
    return runSafe {
      val inserted = api.insertAddress(
        SupabaseAddressDto(
          customerId = session.userId,
          label = label.trim().ifBlank { "Home" },
          fullAddress = fullAddress.trim(),
          areaId = area?.id,
          areaName = area?.displayLabel ?: areaLabel,
          lat = area?.centerLat ?: 33.6261,
          lng = area?.centerLng ?: 73.0714,
          isGpsConfirmed = true,
        )
      ).firstOrNull() ?: error("Address could not be saved")
      SavedAddress(
        id = inserted.id ?: UUID.randomUUID().toString(),
        label = inserted.label,
        fullAddress = inserted.fullAddress,
        area = inserted.areaName,
        gpsConfirmed = inserted.isGpsConfirmed,
        isDefault = inserted.isDefault,
      )
    }
  }

  suspend fun deleteAddress(addressId: String): Result<Unit> {
    val session = sessionStore.currentSession()
      ?: return Result.failure(IllegalStateException("Sign in required"))
    return runSafe {
      api.deleteAddress("eq.$addressId", "eq.${session.userId}")
    }
  }

  suspend fun setDefaultAddress(addressId: String): Result<Unit> {
    if (!isSupabaseConfigured || sessionStore.currentSession() == null) {
      return Result.failure(IllegalStateException("Sign in required"))
    }
    return runSafe {
      api.setDefaultAddress(RpcSetDefaultAddressRequest(addressId))
    }
  }

  suspend fun validateCheckout(
    area: SupabaseDeliveryAreaDto,
    items: List<CartItem>,
    promoCode: String? = null,
    rewardCode: String? = null,
  ): Result<RpcValidateCheckoutResponse> = runSafe {
    api.validateCheckout(
      RpcValidateCheckoutRequest(
        areaId = area.id,
        lat = area.centerLat,
        lng = area.centerLng,
        items = items.map(::toRpcCartItem),
        promoCode = promoCode,
        rewardCode = rewardCode?.trim()?.ifBlank { null },
      )
    )
  }

  suspend fun placeCodOrder(
    area: SupabaseDeliveryAreaDto,
    fullAddress: String,
    contactPhone: String,
    instructions: String,
    items: List<CartItem>,
    promoCode: String? = null,
    rewardCode: String? = null,
  ): Result<CustomerOrder> = runSafe {
    val idempotencyKey = activeCheckoutIdempotencyKey ?: UUID.randomUUID().toString().also {
      activeCheckoutIdempotencyKey = it
    }
    val resp = api.placeCodOrder(
      RpcPlaceCodOrderRequest(
        idempotencyKey = idempotencyKey,
        areaId = area.id,
        lat = area.centerLat,
        lng = area.centerLng,
        fullAddress = fullAddress.trim(),
        contactPhone = contactPhone.trim(),
        instructions = instructions.trim(),
        items = items.map(::toRpcCartItem),
        promoCode = promoCode,
        rewardCode = rewardCode?.trim()?.ifBlank { null },
      )
    )
    activeCheckoutIdempotencyKey = null
    CustomerOrder(
      orderId = resp.orderCode,
      createdAtLabel = "Just now",
      items = items,
      subtotalPkr = resp.subtotalPkr,
      deliveryFeePkr = resp.deliveryFeePkr,
      discountPkr = resp.discountPkr,
      totalPkr = resp.totalPkr,
      deliveryAddress = "$fullAddress, ${area.displayLabel}",
      contactPhone = contactPhone,
      paymentMethod = "Cash on Delivery",
      status = mapOrderStatus(resp.status),
      assignedKitchenLabel = resp.merchantDisplayLabel,
      estimatedDelivery = resp.estimatedDeliveryLabel,
      riderName = "Assigning rider...",
      riderCode = "PENDING",
      dbOrderUuid = resp.orderId,
      paymentStatus = resp.paymentStatus ?: "PENDING",
      hasAssignedRider = false,
    )
  }

  suspend fun placePrepaidOrder(
    area: SupabaseDeliveryAreaDto,
    fullAddress: String,
    contactPhone: String,
    instructions: String,
    items: List<CartItem>,
    promoCode: String? = null,
    rewardCode: String? = null,
  ): Result<CustomerOrder> = runSafe {
    val idempotencyKey = activeCheckoutIdempotencyKey ?: UUID.randomUUID().toString().also {
      activeCheckoutIdempotencyKey = it
    }
    val resp = api.placePrepaidOrder(
      RpcPlacePrepaidOrderRequest(
        idempotencyKey = idempotencyKey,
        areaId = area.id,
        lat = area.centerLat,
        lng = area.centerLng,
        fullAddress = fullAddress.trim(),
        contactPhone = contactPhone.trim(),
        instructions = instructions.trim(),
        items = items.map(::toRpcCartItem),
        promoCode = promoCode,
        rewardCode = rewardCode?.trim()?.ifBlank { null },
      )
    )
    activeCheckoutIdempotencyKey = null
    CustomerOrder(
      orderId = resp.orderCode,
      createdAtLabel = "Just now",
      items = items,
      subtotalPkr = resp.subtotalPkr,
      deliveryFeePkr = resp.deliveryFeePkr,
      discountPkr = resp.discountPkr,
      totalPkr = resp.totalPkr,
      deliveryAddress = "$fullAddress, ${area.displayLabel}",
      contactPhone = contactPhone,
      paymentMethod = "Prepaid",
      status = mapOrderStatus(resp.status),
      assignedKitchenLabel = resp.merchantDisplayLabel,
      estimatedDelivery = resp.estimatedDeliveryLabel,
      riderName = "Assigning after approval",
      riderCode = "PENDING",
      dbOrderUuid = resp.orderId,
      paymentStatus = resp.paymentStatus ?: "AWAITING_PAYMENT",
      hasAssignedRider = false,
      unpaidRiskFlag = resp.unpaidRiskFlag || true,
      unpaidRiskLabel = resp.unpaidRiskLabel ?: "UNPAID — PAYMENT NOT VERIFIED",
      provisionalMerchantWarning = "DO NOT PREPARE OR DISPATCH — WAITING FOR PAYMENT VERIFICATION",
    )
  }

  suspend fun fetchMyLoyaltySummary(): Result<CustomerLoyaltySummaryDto> {
    if (!isSupabaseConfigured || sessionStore.currentSession() == null) {
      return Result.failure(IllegalStateException("Sign in to view loyalty & COD eligibility."))
    }
    return runSafe { api.getMyLoyaltySummary() }
  }

  suspend fun getOrderChatMessages(orderUuid: String): Result<OrderChatStateDto> = runSafe {
    api.getOrderChatMessages(RpcOrderChatOrderRequest(orderUuid))
  }

  suspend fun sendOrderChatMessage(orderUuid: String, body: String): Result<OrderChatMessageDto> = runSafe {
    api.sendOrderChatMessage(RpcSendOrderChatMessageRequest(orderUuid, body.trim()))
  }

  suspend fun fetchMyOrders(): Result<List<CustomerOrder>> {
    if (!isSupabaseConfigured || sessionStore.currentSession() == null) {
      return Result.success(emptyList())
    }
    return runSafe { api.getMyOrders().map(::mapOrderDto) }
  }

  suspend fun fetchMyNotifications(): Result<List<AppNotification>> {
    if (!isSupabaseConfigured || sessionStore.currentSession() == null) {
      return Result.success(emptyList())
    }
    return runSafe {
      api.getMyNotifications().map(::mapNotificationDto)
    }
  }

  suspend fun fetchNotificationCenter(
    category: String? = null,
    unreadOnly: Boolean = false,
    limit: Int = 50,
  ): Result<NotificationCenterResult> {
    if (!isSupabaseConfigured || sessionStore.currentSession() == null) {
      return Result.success(NotificationCenterResult(0, 0, emptyList()))
    }
    return runSafe {
      val resp = api.listMyNotifications(
        RpcListMyNotificationsRequest(
          category = category?.takeIf { it.isNotBlank() && !it.equals("ALL", ignoreCase = true) },
          unreadOnly = unreadOnly,
          limit = limit,
          offset = 0,
        )
      )
      NotificationCenterResult(
        unreadCount = resp.unreadCount,
        urgentUnreadCount = resp.urgentUnreadCount,
        notifications = resp.items.map(::mapNotificationDto),
        unacknowledgedOrdersCount = resp.unacknowledgedOrdersCount,
        availabilityHoldsCount = resp.availabilityHoldsCount,
        awaitingPaymentCount = resp.awaitingPaymentCount,
        awaitingApprovalCount = resp.awaitingApprovalCount,
      )
    }
  }

  suspend fun markNotificationRead(notificationId: String): Result<Boolean> = runSafe {
    api.markNotificationRead(RpcMarkNotificationReadRequest(notificationId))
  }

  suspend fun markAllNotificationsRead(category: String? = null): Result<Int> = runSafe {
    api.markAllNotificationsReadRpc(
      RpcMarkAllNotificationsReadRequest(
        category = category?.takeIf { it.isNotBlank() && !it.equals("ALL", ignoreCase = true) },
      )
    )
  }

  suspend fun markNotificationsRead() {
    val session = sessionStore.currentSession() ?: return
    if (!isSupabaseConfigured) return
    val rpcOk = runCatching { api.markAllNotificationsReadRpc(RpcMarkAllNotificationsReadRequest(null)) }.isSuccess
    if (!rpcOk) {
      val legacyRpcOk = runCatching { api.markNotificationsReadRpc() }.isSuccess
      if (!legacyRpcOk) {
        runCatching { api.markAllNotificationsRead("eq.${session.userId}") }
      }
    }
  }

  suspend fun registerDevicePushToken(
    fcmToken: String,
    deviceId: String? = BfcNotificationHelper.getOrCreateDeviceId(appContext),
    appVersion: String? = null,
  ): Result<Unit> {
    if (!isSupabaseConfigured || sessionStore.currentSession() == null || fcmToken.isBlank()) {
      return Result.success(Unit)
    }
    return runSafe {
      api.registerDevicePushToken(
        RpcRegisterPushTokenRequest(
          fcmToken = fcmToken.trim(),
          platform = "ANDROID",
          deviceId = deviceId,
          appVersion = appVersion,
        )
      )
    }
  }

  suspend fun deactivateDevicePushToken(
    fcmToken: String? = BfcNotificationHelper.getCachedFcmToken(appContext),
    deviceId: String? = BfcNotificationHelper.getOrCreateDeviceId(appContext),
  ): Result<Int> {
    if (!isSupabaseConfigured || sessionStore.currentSession() == null) {
      return Result.success(0)
    }
    return runSafe {
      api.deactivateDevicePushToken(
        RpcDeactivatePushTokenRequest(
          fcmToken = fcmToken,
          deviceId = deviceId,
        )
      )
    }
  }

  // ---- Public & Merchant Availability ----

  suspend fun fetchPublicServiceAvailability(areaId: String): Result<PublicServiceAvailabilityDto> {
    if (!isSupabaseConfigured || areaId.isBlank()) {
      return Result.failure(IllegalStateException("SUPABASE_ANON_KEY not configured"))
    }
    return runSafe {
      api.getPublicServiceAvailability(RpcPublicServiceAvailabilityRequest(areaId))
    }
  }

  suspend fun fetchMerchantAvailabilityState(merchantId: String? = null): Result<MerchantAvailabilityStateDto> =
    runSafe {
      api.getMerchantAvailabilityState(RpcGetMerchantAvailabilityRequest(merchantId))
    }

  suspend fun saveMerchantWeeklySchedule(
    days: List<BusinessDayScheduleDto>,
    merchantId: String? = null,
  ): Result<MerchantAvailabilityStateDto> = runSafe {
    api.saveMerchantWeeklySchedule(RpcSaveMerchantWeeklyScheduleRequest(days = days, merchantId = merchantId))
  }

  suspend fun copyMerchantDaySchedule(
    sourceDay: Int,
    targetDays: List<Int>,
    merchantId: String? = null,
  ): Result<MerchantAvailabilityStateDto> = runSafe {
    api.copyMerchantDaySchedule(
      RpcCopyMerchantDayScheduleRequest(
        sourceDay = sourceDay,
        targetDays = targetDays,
        merchantId = merchantId,
      )
    )
  }

  suspend fun setMerchantAcceptingOrders(
    accepting: Boolean,
    merchantId: String? = null,
  ): Result<MerchantAvailabilityStateDto> = runSafe {
    api.setMerchantAcceptingOrders(RpcSetMerchantAcceptingOrdersRequest(accepting = accepting, merchantId = merchantId))
  }

  suspend fun setMerchantTemporaryPause(
    pauseMinutes: Int? = null,
    reason: String = "",
    resume: Boolean = false,
    merchantId: String? = null,
  ): Result<MerchantAvailabilityStateDto> = runSafe {
    api.setMerchantTemporaryPause(
      RpcSetMerchantTemporaryPauseRequest(
        pauseMinutes = pauseMinutes,
        reason = reason.trim(),
        resume = resume,
        merchantId = merchantId,
      )
    )
  }

  suspend fun upsertMerchantSpecialHours(
    specialDate: String,
    isClosed: Boolean,
    opensAt: String? = null,
    closesAt: String? = null,
    isOvernight: Boolean = false,
    label: String = "",
    merchantId: String? = null,
  ): Result<MerchantAvailabilityStateDto> = runSafe {
    api.upsertMerchantSpecialHours(
      RpcUpsertMerchantSpecialHoursRequest(
        specialDate = specialDate.trim(),
        isClosed = isClosed,
        opensAt = opensAt?.trim()?.takeIf { !isClosed },
        closesAt = closesAt?.trim()?.takeIf { !isClosed },
        isOvernight = if (isClosed) false else isOvernight,
        label = label.trim(),
        merchantId = merchantId,
      )
    )
  }

  suspend fun deleteMerchantSpecialHours(specialId: String): Result<MerchantAvailabilityStateDto> = runSafe {
    api.deleteMerchantSpecialHours(RpcDeleteMerchantSpecialHoursRequest(specialId))
  }

  // ---- Merchant Operations ----

  suspend fun fetchMerchantProfile(merchantId: String): Result<MerchantProfile> = runSafe {
    val dto = api.getMerchantProfile("eq.$merchantId").firstOrNull()
      ?: error("Merchant profile not found")
    MerchantProfile(
      id = dto.id,
      name = dto.name,
      publicDisplayLabel = dto.publicDisplayLabel,
      address = dto.address,
      avgPrepMinutes = dto.avgPrepMinutes,
      isActive = dto.isActive,
      isOpenNow = dto.isOpenNow,
      acceptingOrders = dto.acceptingOrders,
      scheduleConfigured = dto.scheduleConfigured,
      pausedUntil = dto.pausedUntil,
      pauseReason = dto.pauseReason,
    )
  }

  suspend fun fetchMerchantOrders(merchantId: String): Result<List<CustomerOrder>> = runSafe {
    api.getMerchantOrders("eq.$merchantId").map(::mapOrderDto)
  }

  suspend fun fetchMerchantProducts(
    merchantId: String,
    catalogNames: Map<String, String>,
  ): Result<List<MerchantProductPrice>> = runSafe {
    api.getMerchantProducts("eq.$merchantId").map { dto ->
      MerchantProductPrice(
        productId = dto.productId,
        productName = catalogNames[dto.productId] ?: dto.productId,
        approvedStandardPkr = dto.approvedSupplyStandardPkr,
        approvedHalfPkr = dto.approvedSupplyHalfPkr,
        approvedFullPkr = dto.approvedSupplyFullPkr,
        pendingStandardPkr = dto.pendingSupplyStandardPkr,
        pendingHalfPkr = dto.pendingSupplyHalfPkr,
        pendingFullPkr = dto.pendingSupplyFullPkr,
        approvalStatus = dto.approvalStatus,
        hasPendingPriceChange = dto.hasPendingPriceChange,
        isOutOfStockToday = dto.isOutOfStockToday,
      )
    }
  }

  suspend fun fetchMerchantPayouts(): Result<List<MerchantPayoutSummary>> = runSafe {
    api.getMerchantPayouts().map { dto ->
      MerchantPayoutSummary(
        orderCode = dto.orderCode,
        totalSupplyCostPkr = dto.totalSupplyCostPkr,
        merchantPromoSharePkr = dto.merchantPromoSharePkr,
        netMerchantPayoutPkr = dto.netMerchantPayoutPkr,
        commissionStatus = dto.commissionStatus,
        paymentStatus = dto.paymentStatus,
        createdAtLabel = dto.createdAt.take(16).replace("T", " "),
      )
    }
  }

  suspend fun merchantOrderAction(orderUuid: String, action: String): Result<Unit> = runSafe {
    api.merchantOrderAction(RpcMerchantOrderActionRequest(orderId = orderUuid, action = action))
  }

  suspend fun toggleMerchantOpen(isOpen: Boolean): Result<Unit> = runSafe {
    api.toggleMerchantOpenStatus(RpcToggleMerchantOpenRequest(isOpen = isOpen))
  }

  suspend fun submitSupplyPrice(
    productId: String,
    standardPkr: Int?,
    halfPkr: Int?,
    fullPkr: Int?,
    outOfStock: Boolean?,
  ): Result<Unit> = runSafe {
    api.submitMerchantSupplyPrice(
      RpcSubmitSupplyPriceRequest(
        productId = productId,
        standardPkr = standardPkr,
        halfPkr = halfPkr,
        fullPkr = fullPkr,
        outOfStock = outOfStock,
      )
    )
  }

  suspend fun fetchMyOnboardingRequests(): Result<List<MerchantOnboardingRequest>> = runSafe {
    api.getMyOnboardingRequests().map { dto ->
      MerchantOnboardingRequest(
        id = dto.id,
        kitchenName = dto.kitchenName,
        city = dto.city,
        areaName = dto.areaName,
        status = dto.status,
        createdAtLabel = dto.createdAt.take(10),
      )
    }
  }

  suspend fun submitMerchantOnboarding(
    kitchenName: String,
    city: String,
    areaName: String,
    address: String,
    contactPhone: String,
    notes: String,
  ): Result<MerchantOnboardingRequest> {
    val session = sessionStore.currentSession()
      ?: return Result.failure(IllegalStateException("Sign in required"))
    return runSafe {
      val created = api.submitOnboardingRequest(
        SupabaseOnboardingRequestCreateDto(
          applicantUid = session.userId,
          kitchenName = kitchenName.trim(),
          city = city.trim(),
          areaName = areaName.trim(),
          address = address.trim(),
          contactPhone = contactPhone.trim(),
          notes = notes.trim(),
        )
      ).firstOrNull() ?: error("Application could not be submitted")
      MerchantOnboardingRequest(
        id = created.id,
        kitchenName = created.kitchenName,
        city = created.city,
        areaName = created.areaName,
        status = created.status,
        createdAtLabel = created.createdAt.take(10),
      )
    }
  }

  // ---- Rider Operations ----

  suspend fun fetchRiderProfile(riderId: String): Result<RiderProfile> = runSafe {
    val dto = api.getRiderProfile("eq.$riderId").firstOrNull()
      ?: error("Rider profile not found")
    RiderProfile(
      id = dto.id,
      riderCode = dto.riderCode,
      fullName = dto.fullName,
      phone = dto.phone,
      vehicleType = dto.vehicleType,
      isOnline = dto.isOnline,
      isAvailable = dto.isAvailable,
      activeOrderId = dto.activeOrderId,
    )
  }

  suspend fun fetchPendingRiderOffers(): Result<List<RiderDeliveryOffer>> = runSafe {
    api.getPendingRiderOffers().map { dto ->
      RiderDeliveryOffer(
        offerId = dto.id,
        orderId = dto.orderId,
        orderCode = dto.orderCode,
        pickupLabel = dto.pickupLabel,
        dropoffArea = dto.dropoffArea,
        dropoffShortAddress = dto.dropoffShortAddress,
        codAmountPkr = dto.codAmountPkr,
        expiresAtLabel = dto.expiresAt.take(19).replace("T", " "),
        status = dto.status,
      )
    }
  }

  suspend fun fetchRiderOrders(riderId: String): Result<List<CustomerOrder>> = runSafe {
    api.getRiderOrders("eq.$riderId").map(::mapOrderDto)
  }

  suspend fun acceptRiderOffer(offerId: String): Result<Unit> = runSafe {
    api.acceptRiderOffer(RpcRiderOfferActionRequest(offerId))
  }

  suspend fun declineRiderOffer(offerId: String): Result<Unit> = runSafe {
    api.declineRiderOffer(RpcRiderOfferActionRequest(offerId))
  }

  suspend fun riderOrderAction(orderUuid: String, action: String, codCollectedPkr: Int? = null): Result<Unit> = runSafe {
    api.riderOrderAction(RpcRiderOrderActionRequest(orderUuid, action, codCollectedPkr))
  }

  suspend fun riderRecordCodCollection(
    orderUuid: String,
    amountCollectedPkr: Int,
    outcome: String,
    notes: String = "",
  ): Result<Unit> = runSafe {
    api.riderRecordCodCollection(RpcRiderRecordCodRequest(orderUuid, amountCollectedPkr, outcome, notes.trim()))
  }

  suspend fun toggleRiderOnline(isOnline: Boolean): Result<Unit> = runSafe {
    api.toggleRiderOnlineStatus(RpcToggleRiderOnlineRequest(isOnline))
  }

  // ---- Phase 15: Dynamic Pricing, Merchant Deals, Location Promotions & Delivery Quotes ----

  suspend fun getLocationPromotions(
    areaId: String,
    categoryId: String? = null,
    merchantId: String? = null,
    limit: Int = 20,
  ): Result<List<com.example.domain.model.LocationPromotionDeal>> = runSafe {
    api.getLocationPromotions(
      RpcGetLocationPromotionsRequest(
        areaId = areaId,
        categoryId = categoryId,
        merchantId = merchantId,
        limit = limit,
      ),
    ).map { it.toDomain() }
  }

  suspend fun getPublicDealDetail(
    dealId: String,
    areaId: String? = null,
  ): Result<com.example.domain.model.LocationPromotionDeal?> = runSafe {
    api.getPublicDealDetail(
      RpcGetPublicDealDetailRequest(dealId = dealId, areaId = areaId),
    ).toDomain()
  }

  suspend fun quoteDeliveryFee(
    areaId: String,
    routeDistanceKm: Double? = null,
    promoCode: String? = null,
  ): Result<com.example.domain.model.DeliveryQuote> = runSafe {
    api.quoteDeliveryFee(
      RpcQuoteDeliveryFeeRequest(
        areaId = areaId,
        routeDistanceKm = routeDistanceKm,
        promoCode = promoCode?.takeIf { it.isNotBlank() },
      ),
    ).toDomain()
  }

  suspend fun submitMerchantBasePriceDecimal(
    productId: String,
    standardPkr: Double? = null,
    halfPkr: Double? = null,
    fullPkr: Double? = null,
    outOfStock: Boolean? = null,
  ): Result<Unit> = runSafe {
    api.submitMerchantBasePriceDecimal(
      RpcSubmitBasePriceDecimalRequest(
        productId = productId,
        standardPkr = standardPkr,
        halfPkr = halfPkr,
        fullPkr = fullPkr,
        outOfStock = outOfStock,
      ),
    )
  }

  suspend fun merchantGetMyPricingCatalog(): Result<List<com.example.domain.model.MerchantProductPricingItem>> = runSafe {
    api.merchantGetMyPricingCatalog().map { it.toDomain() }
  }

  suspend fun merchantSubmitProductPricing(
    request: RpcMerchantSubmitProductPricingRequest,
  ): Result<Unit> = runSafe {
    api.merchantSubmitProductPricing(request)
  }

  suspend fun merchantToggleVariantActive(variantId: String, isActive: Boolean): Result<Unit> = runSafe {
    api.merchantToggleVariantActive(RpcMerchantToggleVariantActiveRequest(variantId = variantId, isActive = isActive))
  }

  suspend fun merchantReorderVariants(productId: String, variantIds: List<String>): Result<Unit> = runSafe {
    api.merchantReorderVariants(RpcMerchantReorderVariantsRequest(productId = productId, variantIds = variantIds))
  }

  suspend fun merchantDeleteDraftVariant(variantId: String): Result<Unit> = runSafe {
    api.merchantDeleteDraftVariant(RpcVariantIdRequest(variantId = variantId))
  }

  suspend fun merchantListMyDeals(): Result<List<com.example.domain.model.MerchantDeal>> = runSafe {
    api.merchantListMyDeals().map { it.toDomain() }
  }

  suspend fun merchantUpsertDeal(request: RpcMerchantUpsertDealRequest): Result<Unit> = runSafe {
    api.merchantUpsertDeal(request)
  }

  suspend fun merchantToggleDealPause(dealId: String, paused: Boolean): Result<Unit> = runSafe {
    api.merchantToggleDealPause(RpcMerchantToggleDealPauseRequest(dealId = dealId, paused = paused))
  }

  suspend fun getEnabledPaymentAccounts(): Result<List<com.example.domain.model.PublicPaymentAccount>> = runSafe {
    api.getEnabledPaymentAccounts().map { it.toDomain() }
  }

  suspend fun uploadPaymentEvidence(
    orderId: String,
    bytes: ByteArray,
    mimeType: String,
    ownerUidOverride: String? = null,
  ): Result<String> = runSafe {
    val uid = ownerUidOverride?.trim()?.takeIf { it.isNotBlank() }
      ?: sessionStore.currentSession()?.userId?.trim()?.takeIf { it.isNotBlank() }
      ?: throw IllegalStateException("Please sign in to upload payment evidence.")
    if (uid.contains('/') || uid.contains("..")) {
      throw IllegalArgumentException("Invalid user directory for payment evidence.")
    }
    val safeOrderId = orderId.trim().replace(Regex("[^A-Za-z0-9_-]"), "")
    if (safeOrderId.isBlank()) {
      throw IllegalArgumentException("Valid order identifier is required.")
    }
    val normalizedMime = mimeType.trim().lowercase()
    val ext = when (normalizedMime) {
      "image/jpeg", "image/jpg" -> "jpg"
      "image/png" -> "png"
      "image/webp" -> "webp"
      else -> throw IllegalArgumentException("Only JPG, PNG, or WEBP receipt images are allowed.")
    }
    if (bytes.isEmpty()) {
      throw IllegalArgumentException("Selected receipt image is empty.")
    }
    if (bytes.size > MAX_PAYMENT_EVIDENCE_BYTES) {
      throw IllegalArgumentException("Receipt image must be 5 MB or smaller.")
    }

    val objectPath = "$uid/${safeOrderId}_${UUID.randomUUID()}.$ext"
    val body = bytes.toRequestBody(normalizedMime.toMediaType())
    api.uploadPaymentEvidence(
      objectPath = objectPath,
      contentType = normalizedMime,
      upsert = "false",
      body = body,
    )
    objectPath
  }

  suspend fun submitCustomerPaymentProof(
    orderId: String,
    provider: String,
    transactionReference: String,
    evidencePath: String? = null,
  ): Result<Unit> = runSafe {
    api.submitCustomerPaymentProof(
      RpcSubmitCustomerPaymentProofRequest(
        orderId = orderId,
        provider = provider.uppercase(),
        transactionReference = transactionReference.trim(),
        evidencePath = evidencePath?.trim()?.ifBlank { null },
      ),
    )
  }

  // ---- Private Customer Review & Merchant Improvement System ----

  suspend fun getReviewableMerchants(): Result<List<com.example.domain.model.ReviewableMerchant>> = runSafe {
    api.getReviewableMerchants().map { it.toDomain() }
  }

  suspend fun submitCustomerReview(
    merchantId: String,
    category: String,
    description: String,
    orderId: String? = null,
    internalScore: Int? = null,
  ): Result<Unit> = runSafe {
    api.submitCustomerReview(
      RpcSubmitCustomerReviewRequest(
        merchantId = merchantId.trim(),
        category = category.trim().uppercase(),
        description = description.trim(),
        orderId = orderId?.trim()?.ifBlank { null },
        internalScore = internalScore,
      ),
    )
  }

  suspend fun listMyCustomerReviews(): Result<List<com.example.domain.model.CustomerReviewItem>> = runSafe {
    api.listMyCustomerReviews().map { it.toDomain() }
  }

  suspend fun merchantListMyImprovementInstructions(): Result<List<com.example.domain.model.MerchantImprovementInstruction>> = runSafe {
    api.merchantListMyImprovementInstructions().map { it.toDomain() }
  }

  suspend fun merchantRespondToInstruction(
    instructionId: String,
    status: String,
    correctiveAction: String,
  ): Result<Unit> = runSafe {
    api.merchantRespondToInstruction(
      RpcMerchantRespondInstructionRequest(
        instructionId = instructionId.trim(),
        status = status.trim().uppercase(),
        correctiveAction = correctiveAction.trim(),
      ),
    )
  }

  // ---- Helpers ----

  private fun mapOrderDto(dto: SupabaseOrderDto): CustomerOrder {
    val addrMap = dto.deliveryAddressSnapshot
    val fullAddr = listOfNotNull(
      addrMap?.get("full_address") as? String,
      addrMap?.get("area_name") as? String,
    ).filter { it.isNotBlank() }.joinToString(", ")

    return CustomerOrder(
      orderId = dto.orderCode,
      createdAtLabel = dto.createdAt.take(16).replace("T", " "),
      items = dto.orderItems.mapIndexed { idx, line ->
        CartItem(
          key = line.id ?: "${dto.id}_$idx",
          productId = line.productId,
          name = line.productNameSnapshot,
          visualKind = resolveVisualKind(line.imageKeySnapshot),
          size = ProductSizeOption.entries.firstOrNull { it.name == line.size }
            ?: ProductSizeOption.STANDARD,
          unitPricePkr = line.unitRetailPricePkr,
          quantity = line.quantity,
          isOfferBundle = line.isOfferBundle,
          pricingMode = com.example.domain.model.PricingMode.fromWire(line.pricingMode),
          variantId = line.variantId,
          variantLabel = line.variantLabel?.takeIf { it.isNotBlank() } ?: line.sizeLabelSnapshot.takeIf { it.isNotBlank() },
          sizeMeasurement = line.sizeMeasurement?.takeIf { it.isNotBlank() },
        )
      },
      subtotalPkr = dto.subtotalPkr,
      deliveryFeePkr = dto.deliveryFeePkr,
      discountPkr = dto.discountPkr,
      totalPkr = dto.totalPkr,
      deliveryAddress = fullAddr.ifBlank { "Delivery address" },
      contactPhone = dto.customerPhone,
      paymentMethod = if (dto.paymentMethod.equals("PREPAID", ignoreCase = true)) "Prepaid" else "Cash on Delivery",
      status = mapOrderStatus(dto.status),
      assignedKitchenLabel = dto.merchantDisplayLabel,
      estimatedDelivery = dto.estimatedDeliveryLabel,
      riderName = dto.riderName ?: "Assigning rider...",
      riderCode = dto.riderCode ?: "PENDING",
      dbOrderUuid = dto.id,
      paymentStatus = dto.paymentStatus,
      hasAssignedRider = !dto.riderId.isNullOrBlank(),
      unpaidRiskFlag = dto.unpaidRiskFlag,
      unpaidRiskLabel = dto.unpaidRiskLabel?.takeIf { it.isNotBlank() },
      provisionalMerchantWarning = dto.provisionalMerchantWarning?.takeIf { it.isNotBlank() },
      unpaidRiskClearedAt = dto.unpaidRiskClearedAt?.takeIf { it.isNotBlank() },
    )
  }

  internal fun toRpcCartItem(item: CartItem): RpcCartItemPayload {
    val resolvedDealId = item.dealId?.trim()?.takeIf { it.isNotBlank() }
      ?: if (item.key.startsWith("deal_")) item.key.removePrefix("deal_").trim().takeIf { it.isNotBlank() } else null
    val isMerchantDeal = item.isMerchantDeal || resolvedDealId != null
    val isLegacyOffer = !isMerchantDeal && item.isOfferBundle
    val resolvedOfferId = if (isLegacyOffer) {
      item.key.removePrefix("offer_").trim().takeIf { it.isNotBlank() }
    } else {
      null
    }
    return RpcCartItemPayload(
      key = item.key,
      productId = item.productId,
      size = item.size.name,
      quantity = item.quantity,
      isOfferBundle = isLegacyOffer,
      offerId = resolvedOfferId,
      isMerchantDeal = isMerchantDeal,
      dealId = resolvedDealId,
      pricingMode = item.pricingMode.name,
      variantId = item.variantId,
      variantLabel = item.variantLabel,
      sizeMeasurement = item.sizeMeasurement,
    )
  }

  companion object {
    const val MAX_PAYMENT_EVIDENCE_BYTES = 5 * 1024 * 1024
  }

  private fun resolveVisualKind(key: String): ProductVisualKind =
    ProductVisualKind.entries.firstOrNull { it.name.equals(key, ignoreCase = true) }
      ?: ProductVisualKind.PIZZA_TIKKA

  private fun resolveBannerRes(key: String): Int = when (key.uppercase()) {
    "BOGO_BANNER" -> R.drawable.img_banner_bogo_burgers
    "MIDNIGHT_BANNER" -> R.drawable.img_banner_midnight_combo
    else -> R.drawable.img_deal_hero_banner
  }

  private fun resolveRole(raw: String): UserRole =
    UserRole.entries.firstOrNull { it.name.equals(raw, ignoreCase = true) } ?: UserRole.CUSTOMER

  private fun mapOrderStatus(raw: String): OrderStatus = when (raw.uppercase()) {
    "AWAITING_PAYMENT" -> OrderStatus.AWAITING_PAYMENT
    "AWAITING_ADMIN_APPROVAL" -> OrderStatus.AWAITING_ADMIN_APPROVAL
    "PLACED" -> OrderStatus.PLACED
    "MERCHANT_ACCEPTED" -> OrderStatus.MERCHANT_ACCEPTED
    "PREPARING" -> OrderStatus.PREPARING
    "READY_FOR_PICKUP" -> OrderStatus.READY_FOR_PICKUP
    "RIDER_OFFERED" -> OrderStatus.RIDER_OFFERED
    "RIDER_ASSIGNED" -> OrderStatus.RIDER_ASSIGNED
    "PICKED_UP" -> OrderStatus.PICKED_UP
    "ON_THE_WAY" -> OrderStatus.ON_THE_WAY
    "DELIVERED" -> OrderStatus.DELIVERED
    "CANCELLED" -> OrderStatus.CANCELLED
    "REJECTED" -> OrderStatus.REJECTED
    "NO_RIDER_AVAILABLE" -> OrderStatus.NO_RIDER_AVAILABLE
    else -> OrderStatus.PLACED
  }

  private suspend fun <T> runSafe(block: suspend () -> T): Result<T> {
    return try {
      Result.success(block())
    } catch (ce: CancellationException) {
      throw ce
    } catch (he: HttpException) {
      val errBody = runCatching { he.response()?.errorBody()?.string() }.getOrNull().orEmpty()
      val clean = extractFriendlyError(errBody, he.code())
      Result.failure(IllegalStateException(clean, he))
    } catch (e: Exception) {
      Result.failure(e)
    }
  }

  internal fun mapNotificationDto(dto: SupabaseNotificationDto): AppNotification {
    val payload = dto.actionPayload
    return AppNotification(
      id = dto.id,
      title = dto.title,
      body = dto.body,
      timeAgo = dto.createdLabel?.takeIf { it.isNotBlank() } ?: dto.createdAt.take(16).replace("T", " "),
      isUnread = !dto.isRead,
      type = dto.type,
      category = dto.category,
      priority = dto.priority,
      merchantId = dto.merchantId,
      relatedOrderId = dto.relatedOrderId,
      actionScreen = payload?.get("screen") as? String,
      actionOrderCode = payload?.get("order_code") as? String,
    )
  }

  private fun extractFriendlyError(raw: String, code: Int): String = when {
    raw.contains("Invalid login credentials", ignoreCase = true) -> "Invalid email or password."
    raw.contains("Email not confirmed", ignoreCase = true) -> "Please confirm your email before signing in."
    raw.contains("User already registered", ignoreCase = true) -> "An account with this email already exists."
    raw.contains("SERVICE_UNAVAILABLE", ignoreCase = true) -> "All BFC kitchens for this area are currently closed. Please check opening hours."
    raw.contains("NO_ELIGIBLE_MERCHANT", ignoreCase = true) -> "Sorry, delivery is currently unavailable in this area for your cart items."
    raw.contains("AREA_UNAVAILABLE", ignoreCase = true) -> "This delivery area is currently inactive."
    raw.contains("BELOW_MIN_ORDER", ignoreCase = true) -> "Your cart total is below the minimum order amount for this area."
    raw.contains("OFFER_EXPIRED", ignoreCase = true) -> "One of the selected offers has expired."
    raw.contains("PRODUCT_UNAVAILABLE", ignoreCase = true) -> "An item in your cart is temporarily out of stock."
    raw.contains("INVALID_ORDER_TRANSITION", ignoreCase = true) -> "That status change is no longer valid for this order."
    raw.contains("ACTIVE_DELIVERY_IN_PROGRESS", ignoreCase = true) -> "Complete your active delivery before going offline."
    raw.contains("OFFER_NO_LONGER_PENDING", ignoreCase = true) -> "This delivery offer was already taken or expired."
    raw.contains("COD_REQUIRES_VERIFIED_CUSTOMER", ignoreCase = true) -> "Cash on Delivery is unlocked after 5 verified delivered orders in a month (PKT). Please place a prepaid order."
    raw.contains("ORDER_CHAT_CLOSED", ignoreCase = true) -> "Rider chat is only open while your order is on the way."
    raw.contains("REWARD_CODE_ALREADY_USED_OR_EXPIRED", ignoreCase = true) -> "This reward code is already reserved, used, or expired."
    raw.contains("REWARD_CODE_EXPIRED", ignoreCase = true) -> "This reward code has expired."
    raw.contains("REWARD_CODE_INVALID", ignoreCase = true) -> "That reward code is invalid for your account."
    raw.contains("REWARD_NOT_ELIGIBLE_FOR_CART", ignoreCase = true) -> "Reward applies to a large pizza or eligible deal under Rs. 1,500."
    raw.contains("CANNOT_COMBINE_REWARD_AND_PROMO", ignoreCase = true) -> "Reward codes cannot be combined with another promo code."
    raw.contains("COD_ALREADY_COLLECTED", ignoreCase = true) -> "Cash collection has already been recorded for this order."
    raw.contains("FULL_AMOUNT_MISMATCH", ignoreCase = true) -> "Full collection must match the exact expected PKR amount."
    raw.contains("INVALID_PARTIAL_AMOUNT", ignoreCase = true) -> "Partial collection must be greater than Rs. 0 and less than the expected amount."
    raw.contains("NONE_REQUIRES_ZERO_AMOUNT", ignoreCase = true) -> "Failed or non-collection outcomes must record Rs. 0 collected."
    raw.contains("INVALID_COD_AMOUNT", ignoreCase = true) -> "Collected cash amount must be within valid bounds."
    raw.contains("ORDER_NOT_DELIVERED_YET", ignoreCase = true) -> "Record cash collection only after marking the order delivered."
    raw.contains("ORDER_NOT_DISPATCHED_TO_MERCHANT", ignoreCase = true) -> "This order is awaiting payment verification and Super Admin approval."
    raw.contains("ORDER_ALREADY_FINAL", ignoreCase = true) -> "This order is already in a final state and cannot be modified."
    raw.contains("INVALID_SCHEDULE_INTERVAL", ignoreCase = true) -> "Opening and closing times cannot be identical (HH:mm format required)."
    raw.contains("OVERLAPPING_SCHEDULE_INTERVALS", ignoreCase = true) -> "Schedule time slots overlap (including overnight spillover into the next day)."
    raw.contains("DAY_REQUIRES_AT_LEAST_ONE_INTERVAL", ignoreCase = true) -> "Open days must include at least one time slot."
    raw.contains("INVALID_PAUSE_DURATION_MINUTES", ignoreCase = true) -> "Temporary pause must be between 5 and 720 minutes."
    raw.contains("ADMIN_REQUIRED_FOR_FORCE_OPEN", ignoreCase = true) -> "Only Super Admin can apply a Force Open override."
    raw.contains("INVALID_SPECIAL_HOURS", ignoreCase = true) -> "Enter valid special opening and closing hours."
    raw.contains("FCM_TOKEN_REQUIRED", ignoreCase = true) -> "Push token cannot be empty."
    raw.contains("DEAL_TITLE_REQUIRED", ignoreCase = true) -> "Please enter a deal title (at least 3 characters)."
    raw.contains("INVALID_DEAL_PRICE", ignoreCase = true) -> "Merchant deal price must be greater than Rs. 0."
    raw.contains("INVALID_DEAL_DATES", ignoreCase = true) -> "Deal end date must be after start date."
    raw.contains("DEAL_ITEMS_REQUIRED", ignoreCase = true) -> "Select at least one product for this deal."
    raw.contains("DEAL_NOT_FOUND", ignoreCase = true) -> "Deal was not found for your kitchen."
    raw.contains("PAYMENT_METHOD_DISABLED", ignoreCase = true) -> "Selected payment method is currently disabled by BFC."
    raw.contains("TRANSACTION_REF_REQUIRED", ignoreCase = true) -> "Please enter a valid transaction/reference ID."
    raw.contains("PAYMENT_ALREADY_VERIFIED", ignoreCase = true) -> "This payment has already been verified."
    raw.contains("REVIEW_DESCRIPTION_REQUIRED", ignoreCase = true) -> "Please enter feedback description (at least 5 characters)."
    raw.contains("INVALID_REVIEW_CATEGORY", ignoreCase = true) -> "Please select a valid review category."
    raw.contains("ORDER_NOT_OWNED_BY_CUSTOMER", ignoreCase = true) -> "You can only link your own orders."
    raw.contains("ORDER_MERCHANT_MISMATCH", ignoreCase = true) -> "Selected order does not belong to the selected merchant."
    raw.contains("INVALID_EXPERIENCE_SCORE", ignoreCase = true) -> "Internal experience score must be between 1 and 5."
    raw.contains("INSTRUCTION_NOT_FOUND", ignoreCase = true) -> "Improvement instruction was not found for your kitchen."
    raw.contains("CORRECTIVE_ACTION_REQUIRED", ignoreCase = true) -> "Please explain the corrective action taken (at least 5 characters)."
    raw.contains("DUPLICATE_ACTIVE_VARIANT_NAME", ignoreCase = true) -> "An active variant with this name already exists for this product."
    raw.contains("ACTIVE_VARIANT_REQUIRED", ignoreCase = true) -> "Add and keep at least one active variant before submitting variant pricing."
    raw.contains("VARIANT_NAME_REQUIRED", ignoreCase = true) -> "Every variant must have a clear display name."
    raw.contains("VARIANT_NOT_FOUND", ignoreCase = true) -> "Selected variant was not found."
    raw.contains("APPROVED_VARIANT_CANNOT_BE_DELETED", ignoreCase = true) -> "Approved live variants cannot be deleted; deactivate or submit a revision instead."
    raw.contains("VARIANT_REFERENCED_IN_ORDERS", ignoreCase = true) -> "This variant has order history and cannot be deleted; deactivate it instead."
    raw.contains("HALF_FULL_REQUIRES_ACTIVE_OPTION", ignoreCase = true) -> "Enable at least Half or Full option for Half/Full pricing."
    raw.contains("HALF_FULL_ACTIVE_PRICE_REQUIRED", ignoreCase = true) -> "Every enabled Half or Full option requires a positive price."
    raw.contains("PREPAID_PAYMENT_NOT_VERIFIED", ignoreCase = true) -> "Prepaid payment has not been verified yet. Do not prepare or dispatch."
    raw.contains("TRANSACTION_REF_ALREADY_USED", ignoreCase = true) -> "This transaction reference ID was already used on another order."
    raw.contains("INVALID_WHATSAPP_NUMBER", ignoreCase = true) -> "Enter a valid WhatsApp phone number with country code."
    code == 401 -> "Session expired. Please sign in again."
    code == 403 -> "You do not have permission for this action."
    else -> raw.take(140).ifBlank { "Request failed (HTTP $code). Please try again." }
  }
}
