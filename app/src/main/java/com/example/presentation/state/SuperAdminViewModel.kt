package com.example.presentation.state

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.example.data.supabase.AdminAuditLogDto
import com.example.data.supabase.AdminCategoryRowDto
import com.example.data.supabase.AdminDashboardMetricsDto
import com.example.data.supabase.AdminDateFilter
import com.example.data.supabase.AdminMerchantDetailStatsDto
import com.example.data.supabase.AdminMerchantRowDto
import com.example.data.supabase.AdminOnboardingAppDto
import com.example.data.supabase.AdminPriceHistoryRowDto
import com.example.data.supabase.AdminProductRowDto
import com.example.data.supabase.AdminSection
import com.example.data.supabase.AdminSupplyPriceRowDto
import com.example.data.supabase.EdgeCreateMerchantRequest
import com.example.data.supabase.MerchantAvailabilityStateDto
import com.example.data.supabase.RpcAdminSetAreaOverrideRequest
import com.example.data.supabase.RpcAdminUpdateMerchantRequest
import com.example.data.supabase.RpcAdminUpsertCategoryRequest
import com.example.data.supabase.RpcAdminUpsertProductRequest
import com.example.data.supabase.SupabaseDeliveryAreaDto
import com.example.data.supabase.SuperAdminRepository
import com.example.domain.model.AppNotification
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

@Immutable
data class SuperAdminUiState(
  val selectedSection: AdminSection = AdminSection.OVERVIEW,
  val dateFilter: AdminDateFilter = AdminDateFilter.LAST_30_DAYS,
  val customStartDateLabel: String = "",
  val customEndDateLabel: String = "",
  val metrics: AdminDashboardMetricsDto? = null,
  val auditLogs: List<AdminAuditLogDto> = emptyList(),
  val auditSearchQuery: String = "",
  val auditHasMore: Boolean = false,
  // Phase B: Merchants & Onboarding
  val merchants: List<AdminMerchantRowDto> = emptyList(),
  val merchantSearch: String = "",
  val merchantStatusFilter: String = "ALL",
  val merchantAreaFilter: String = "ALL",
  val merchantsHasMore: Boolean = false,
  val deliveryAreas: List<SupabaseDeliveryAreaDto> = emptyList(),
  val selectedMerchantStats: AdminMerchantDetailStatsDto? = null,
  val isLoadingMerchantStats: Boolean = false,
  val onboardingApps: List<AdminOnboardingAppDto> = emptyList(),
  val onboardingStatusFilter: String = "PENDING",
  // Phase C: Products, Categories & Price Approvals
  val categories: List<AdminCategoryRowDto> = emptyList(),
  val products: List<AdminProductRowDto> = emptyList(),
  val productSearch: String = "",
  val productCategoryFilter: String = "ALL",
  val productIncludeInactive: Boolean = true,
  val productsHasMore: Boolean = false,
  val supplyPrices: List<AdminSupplyPriceRowDto> = emptyList(),
  val supplyPriceFilter: String = "PENDING",
  val priceHistory: List<AdminPriceHistoryRowDto> = emptyList(),
  val isLoadingPriceHistory: Boolean = false,
  val isLoadingMetrics: Boolean = false,
  val isLoadingLogs: Boolean = false,
  val isLoadingMerchants: Boolean = false,
  val isLoadingOnboarding: Boolean = false,
  val isLoadingCatalog: Boolean = false,
  val isLoadingPrices: Boolean = false,
  val isMutating: Boolean = false,
  val errorMessage: String? = null,
  val actionMessage: String? = null,
  val lastSyncedLabel: String? = null,
  // Prompt 12: Real-time Notification Center & Merchant Availability Overrides
  val showNotificationCenter: Boolean = false,
  val notificationCenterUnreadCount: Int = 0,
  val urgentNotificationCount: Int = 0,
  val adminNotifications: List<AppNotification> = emptyList(),
  val notificationCategory: String = "ALL",
  val notificationUnreadOnly: Boolean = false,
  val isLoadingNotifications: Boolean = false,
  val unacknowledgedOrdersCount: Int = 0,
  val availabilityHoldsCount: Int = 0,
  val awaitingPaymentCount: Int = 0,
  val awaitingApprovalCount: Int = 0,
  val selectedMerchantAvailability: MerchantAvailabilityStateDto? = null,
  val isLoadingMerchantAvailability: Boolean = false,
  // Phase 18: Product Gallery & Category Relationships
  val categoryRelationships: List<com.example.data.supabase.CategoryRelationshipDto> = emptyList(),
  val isUploadingGalleryPhoto: Boolean = false,
)

class SuperAdminViewModel(
  private val repository: SuperAdminRepository,
) : ViewModel() {

  private val _uiState = MutableStateFlow(SuperAdminUiState())
  val uiState: StateFlow<SuperAdminUiState> = _uiState.asStateFlow()

  private var customStartMillis: Long? = null
  private var customEndMillis: Long? = null

  private val pktZone = TimeZone.getTimeZone("Asia/Karachi")
  private val isoUtc = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
    timeZone = TimeZone.getTimeZone("UTC")
  }
  private val dayFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = pktZone }
  private val timeFmt = SimpleDateFormat("HH:mm", Locale.getDefault())

  fun loadInitial() {
    refreshMetrics()
    refreshAdminNotifications()
  }

  fun selectSection(section: AdminSection) {
    _uiState.update { it.copy(selectedSection = section, errorMessage = null) }
    when (section) {
      AdminSection.OVERVIEW -> if (_uiState.value.metrics == null) refreshMetrics()
      AdminSection.MERCHANTS -> {
        if (_uiState.value.deliveryAreas.isEmpty()) refreshDeliveryAreas()
        if (_uiState.value.merchants.isEmpty()) refreshMerchants()
      }
      AdminSection.MERCHANT_APPROVALS -> if (_uiState.value.onboardingApps.isEmpty()) refreshOnboardingApps()
      AdminSection.PRODUCTS -> {
        if (_uiState.value.deliveryAreas.isEmpty()) refreshDeliveryAreas()
        if (_uiState.value.categories.isEmpty()) refreshCategories()
        if (_uiState.value.products.isEmpty()) refreshProducts()
        if (_uiState.value.categoryRelationships.isEmpty()) refreshCategoryRelationships()
      }
      AdminSection.PRICE_APPROVALS -> if (_uiState.value.supplyPrices.isEmpty()) refreshSupplyPrices()
      AdminSection.AUDIT_LOGS -> if (_uiState.value.auditLogs.isEmpty()) refreshAuditLogs()
      AdminSection.RIDERS, AdminSection.SETTLEMENTS -> if (_uiState.value.merchants.isEmpty()) refreshMerchants()
      else -> Unit
    }
  }

  fun refreshCurrentSection() {
    when (_uiState.value.selectedSection) {
      AdminSection.MERCHANTS -> {
        refreshDeliveryAreas()
        refreshMerchants()
      }
      AdminSection.MERCHANT_APPROVALS -> refreshOnboardingApps()
      AdminSection.PRODUCTS -> {
        refreshDeliveryAreas()
        refreshCategories()
        refreshProducts()
        refreshCategoryRelationships()
      }
      AdminSection.PRICE_APPROVALS -> refreshSupplyPrices()
      AdminSection.AUDIT_LOGS -> refreshAuditLogs()
      else -> refreshMetrics()
    }
  }

  fun clearActionMessage() {
    _uiState.update { it.copy(actionMessage = null) }
  }

  fun clearErrorMessage() {
    _uiState.update { it.copy(errorMessage = null) }
  }

  fun selectDateFilter(filter: AdminDateFilter) {
    _uiState.update { it.copy(dateFilter = filter) }
    if (filter != AdminDateFilter.CUSTOM) {
      refreshMetrics()
    }
  }

  fun applyCustomDateRange(startMillis: Long, endMillis: Long) {
    val start = minOf(startMillis, endMillis)
    val end = maxOf(startMillis, endMillis)
    customStartMillis = start
    customEndMillis = end
    _uiState.update {
      it.copy(
        dateFilter = AdminDateFilter.CUSTOM,
        customStartDateLabel = dayFmt.format(Date(start)),
        customEndDateLabel = dayFmt.format(Date(end)),
      )
    }
    refreshMetrics()
  }

  fun refreshMetrics() {
    val (startIso, endIso) = computeWindowIso(_uiState.value.dateFilter)
    _uiState.update { it.copy(isLoadingMetrics = true, errorMessage = null) }
    viewModelScope.launch {
      repository.fetchDashboardMetrics(startIso, endIso)
        .onSuccess { dto ->
          _uiState.update {
            it.copy(
              metrics = dto,
              isLoadingMetrics = false,
              errorMessage = null,
              lastSyncedLabel = "Synced ${timeFmt.format(Date())}",
            )
          }
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isLoadingMetrics = false,
              errorMessage = err.message ?: "Unable to load live dashboard metrics.",
            )
          }
        }
    }
  }

  // ---- Phase B: Merchants ----

  fun refreshDeliveryAreas() {
    viewModelScope.launch {
      repository.fetchDeliveryAreas()
        .onSuccess { areas ->
          _uiState.update { it.copy(deliveryAreas = areas) }
        }
    }
  }

  fun updateMerchantFilters(
    search: String = _uiState.value.merchantSearch,
    status: String = _uiState.value.merchantStatusFilter,
    areaId: String = _uiState.value.merchantAreaFilter,
    autoRefresh: Boolean = true,
  ) {
    _uiState.update {
      it.copy(
        merchantSearch = search,
        merchantStatusFilter = status,
        merchantAreaFilter = areaId,
      )
    }
    if (autoRefresh) refreshMerchants()
  }

  fun refreshMerchants() {
    val state = _uiState.value
    _uiState.update { it.copy(isLoadingMerchants = true, errorMessage = null) }
    viewModelScope.launch {
      repository.listMerchants(
        search = state.merchantSearch,
        status = state.merchantStatusFilter,
        areaId = state.merchantAreaFilter,
        limit = MERCHANT_PAGE_SIZE,
        offset = 0,
      ).onSuccess { rows ->
        _uiState.update {
          it.copy(
            merchants = rows,
            merchantsHasMore = rows.size >= MERCHANT_PAGE_SIZE,
            isLoadingMerchants = false,
            errorMessage = null,
            lastSyncedLabel = "Synced ${timeFmt.format(Date())}",
          )
        }
      }.onFailure { err ->
        _uiState.update {
          it.copy(
            isLoadingMerchants = false,
            errorMessage = err.message ?: "Unable to load merchants.",
          )
        }
      }
    }
  }

  fun loadMoreMerchants() {
    val state = _uiState.value
    if (state.isLoadingMerchants || !state.merchantsHasMore) return
    val offset = state.merchants.size
    _uiState.update { it.copy(isLoadingMerchants = true) }
    viewModelScope.launch {
      repository.listMerchants(
        search = state.merchantSearch,
        status = state.merchantStatusFilter,
        areaId = state.merchantAreaFilter,
        limit = MERCHANT_PAGE_SIZE,
        offset = offset,
      ).onSuccess { rows ->
        _uiState.update {
          it.copy(
            merchants = it.merchants + rows,
            merchantsHasMore = rows.size >= MERCHANT_PAGE_SIZE,
            isLoadingMerchants = false,
          )
        }
      }.onFailure { err ->
        _uiState.update {
          it.copy(
            isLoadingMerchants = false,
            errorMessage = err.message ?: "Unable to load more merchants.",
          )
        }
      }
    }
  }

  fun createMerchant(
    request: EdgeCreateMerchantRequest,
    onDone: (Boolean) -> Unit,
  ) {
    _uiState.update { it.copy(isMutating = true, errorMessage = null) }
    viewModelScope.launch {
      repository.createMerchantAccount(request)
        .onSuccess { resp ->
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = resp.message ?: "Merchant account created.",
            )
          }
          refreshMerchants()
          refreshMetrics()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = err.message ?: "Could not create merchant account.",
            )
          }
          onDone(false)
        }
    }
  }

  fun updateMerchant(
    request: RpcAdminUpdateMerchantRequest,
    onDone: (Boolean) -> Unit,
  ) {
    _uiState.update { it.copy(isMutating = true, errorMessage = null) }
    viewModelScope.launch {
      repository.updateMerchant(request)
        .onSuccess {
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = "Merchant profile updated and logged.",
            )
          }
          refreshMerchants()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = err.message ?: "Could not update merchant.",
            )
          }
          onDone(false)
        }
    }
  }

  fun setMerchantStatus(
    merchantId: String,
    status: String,
    reason: String,
    onDone: (Boolean) -> Unit,
  ) {
    _uiState.update { it.copy(isMutating = true, errorMessage = null) }
    viewModelScope.launch {
      repository.setMerchantStatus(merchantId, status, reason)
        .onSuccess {
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = "Merchant status changed to $status.",
            )
          }
          refreshMerchants()
          refreshMetrics()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = err.message ?: "Status update failed.",
            )
          }
          onDone(false)
        }
    }
  }

  fun loadMerchantDetailStats(merchantId: String) {
    _uiState.update { it.copy(selectedMerchantStats = null, isLoadingMerchantStats = true) }
    viewModelScope.launch {
      repository.fetchMerchantDetailStats(merchantId)
        .onSuccess { stats ->
          _uiState.update { it.copy(selectedMerchantStats = stats, isLoadingMerchantStats = false) }
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isLoadingMerchantStats = false,
              actionMessage = err.message ?: "Unable to load merchant activity.",
            )
          }
        }
    }
  }

  fun clearMerchantDetailStats() {
    _uiState.update { it.copy(selectedMerchantStats = null, isLoadingMerchantStats = false) }
  }

  fun resetUserPassword(
    email: String,
    newPassword: String?,
    reason: String,
    onDone: (Boolean) -> Unit,
  ) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.resetUserPassword(email, newPassword, reason)
        .onSuccess { msg ->
          _uiState.update { it.copy(isMutating = false, actionMessage = msg) }
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = err.message ?: "Password reset failed.",
            )
          }
          onDone(false)
        }
    }
  }

  // ---- Phase B: Onboarding Approvals ----

  fun setOnboardingFilter(status: String) {
    _uiState.update { it.copy(onboardingStatusFilter = status) }
    refreshOnboardingApps()
  }

  fun refreshOnboardingApps() {
    val status = _uiState.value.onboardingStatusFilter
    _uiState.update { it.copy(isLoadingOnboarding = true, errorMessage = null) }
    viewModelScope.launch {
      repository.fetchOnboardingRequests(status = status, limit = 50, offset = 0)
        .onSuccess { rows ->
          _uiState.update {
            it.copy(
              onboardingApps = rows,
              isLoadingOnboarding = false,
              errorMessage = null,
              lastSyncedLabel = "Synced ${timeFmt.format(Date())}",
            )
          }
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isLoadingOnboarding = false,
              errorMessage = err.message ?: "Unable to load onboarding applications.",
            )
          }
        }
    }
  }

  fun reviewOnboarding(
    requestId: String,
    decision: String,
    notes: String,
    onDone: (Boolean) -> Unit,
  ) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.reviewOnboardingRequest(requestId, decision, notes)
        .onSuccess {
          val label = when (decision) {
            "APPROVE" -> "Application approved."
            "REJECT" -> "Application rejected."
            else -> "More information requested."
          }
          _uiState.update { it.copy(isMutating = false, actionMessage = label) }
          refreshOnboardingApps()
          refreshMetrics()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = err.message ?: "Review action failed.",
            )
          }
          onDone(false)
        }
    }
  }

  // ---- Phase C: Products, Categories & Supply Price Approvals ----

  fun refreshCategories() {
    viewModelScope.launch {
      repository.listCategories()
        .onSuccess { rows -> _uiState.update { it.copy(categories = rows) } }
        .onFailure { err -> _uiState.update { it.copy(errorMessage = err.message ?: "Unable to load categories.") } }
    }
  }

  fun upsertCategory(request: RpcAdminUpsertCategoryRequest, onDone: (Boolean) -> Unit) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.upsertCategory(request)
        .onSuccess {
          _uiState.update { it.copy(isMutating = false, actionMessage = "Category saved and logged.") }
          refreshCategories()
          refreshProducts()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Category save failed.") }
          onDone(false)
        }
    }
  }

  fun updateProductFilters(
    search: String = _uiState.value.productSearch,
    categoryId: String = _uiState.value.productCategoryFilter,
    includeInactive: Boolean = _uiState.value.productIncludeInactive,
    autoRefresh: Boolean = true,
  ) {
    _uiState.update {
      it.copy(productSearch = search, productCategoryFilter = categoryId, productIncludeInactive = includeInactive)
    }
    if (autoRefresh) refreshProducts()
  }

  fun refreshProducts() {
    val state = _uiState.value
    _uiState.update { it.copy(isLoadingCatalog = true, errorMessage = null) }
    viewModelScope.launch {
      repository.listProducts(
        search = state.productSearch,
        categoryId = state.productCategoryFilter,
        includeInactive = state.productIncludeInactive,
        limit = PRODUCT_PAGE_SIZE,
        offset = 0,
      ).onSuccess { rows ->
        _uiState.update {
          it.copy(
            products = rows,
            productsHasMore = rows.size >= PRODUCT_PAGE_SIZE,
            isLoadingCatalog = false,
            errorMessage = null,
            lastSyncedLabel = "Synced ${timeFmt.format(Date())}",
          )
        }
      }.onFailure { err ->
        _uiState.update { it.copy(isLoadingCatalog = false, errorMessage = err.message ?: "Unable to load products.") }
      }
    }
  }

  fun loadMoreProducts() {
    val state = _uiState.value
    if (state.isLoadingCatalog || !state.productsHasMore) return
    val offset = state.products.size
    _uiState.update { it.copy(isLoadingCatalog = true) }
    viewModelScope.launch {
      repository.listProducts(
        search = state.productSearch,
        categoryId = state.productCategoryFilter,
        includeInactive = state.productIncludeInactive,
        limit = PRODUCT_PAGE_SIZE,
        offset = offset,
      ).onSuccess { rows ->
        _uiState.update {
          it.copy(
            products = it.products + rows,
            productsHasMore = rows.size >= PRODUCT_PAGE_SIZE,
            isLoadingCatalog = false,
          )
        }
      }.onFailure { err ->
        _uiState.update { it.copy(isLoadingCatalog = false, errorMessage = err.message ?: "Failed to load more products.") }
      }
    }
  }

  fun upsertProduct(request: RpcAdminUpsertProductRequest, onDone: (Boolean) -> Unit) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.upsertProduct(request)
        .onSuccess {
          _uiState.update {
            it.copy(isMutating = false, actionMessage = "Product saved. Previous order snapshots remain unchanged.")
          }
          refreshCategories()
          refreshProducts()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Product save failed.") }
          onDone(false)
        }
    }
  }

  fun saveProductWithGallery(
    request: RpcAdminUpsertProductRequest,
    galleryImages: List<com.example.data.supabase.GalleryImageWriteEntryDto>,
    onDone: (Boolean) -> Unit,
  ) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.upsertProduct(request)
        .onSuccess { savedProductId ->
          val targetProductId = savedProductId.ifBlank { request.id }
          repository.saveProductGallery(
            productId = targetProductId,
            images = galleryImages,
            reason = request.reason,
          ).onSuccess {
            _uiState.update {
              it.copy(
                isMutating = false,
                actionMessage = "Product and gallery updated (${galleryImages.size} images).",
              )
            }
            refreshCategories()
            refreshProducts()
            onDone(true)
          }.onFailure { err ->
            _uiState.update {
              it.copy(
                isMutating = false,
                actionMessage = "Product saved, but gallery update failed: ${err.message}",
              )
            }
            refreshProducts()
            onDone(false)
          }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Product save failed.") }
          onDone(false)
        }
    }
  }

  fun uploadProductGalleryPhoto(
    productIdOrSlug: String,
    bytes: ByteArray,
    mimeType: String,
    onResult: (Result<Pair<String, String>>) -> Unit,
  ) {
    _uiState.update { it.copy(isUploadingGalleryPhoto = true) }
    viewModelScope.launch {
      val result = repository.uploadProductGalleryPhoto(productIdOrSlug, bytes, mimeType)
      _uiState.update { st ->
        st.copy(
          isUploadingGalleryPhoto = false,
          actionMessage = result.exceptionOrNull()?.message ?: st.actionMessage,
        )
      }
      onResult(result)
    }
  }

  fun refreshCategoryRelationships() {
    viewModelScope.launch {
      repository.listCategoryRelationships()
        .onSuccess { rows -> _uiState.update { it.copy(categoryRelationships = rows) } }
        .onFailure { err ->
          _uiState.update { it.copy(errorMessage = err.message ?: "Unable to load related categories.") }
        }
    }
  }

  fun upsertCategoryRelationship(
    request: com.example.data.supabase.RpcAdminUpsertCategoryRelationshipRequest,
    onDone: (Boolean) -> Unit,
  ) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.upsertCategoryRelationship(request)
        .onSuccess {
          _uiState.update { it.copy(isMutating = false, actionMessage = "Related category configuration saved.") }
          refreshCategoryRelationships()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Failed to save relationship.") }
          onDone(false)
        }
    }
  }

  fun deleteCategoryRelationship(id: String, reason: String, onDone: (Boolean) -> Unit) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.deleteCategoryRelationship(id, reason)
        .onSuccess {
          _uiState.update { it.copy(isMutating = false, actionMessage = "Related category removed.") }
          refreshCategoryRelationships()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Failed to remove relationship.") }
          onDone(false)
        }
    }
  }

  fun moveCategoryRelationship(
    sourceCategoryId: String,
    relationshipId: String,
    moveUp: Boolean,
  ) {
    val group = _uiState.value.categoryRelationships
      .filter { it.sourceCategoryId == sourceCategoryId }
      .sortedBy { it.displayOrder }
    val idx = group.indexOfFirst { it.id == relationshipId }
    val targetIdx = if (moveUp) idx - 1 else idx + 1
    if (idx < 0 || targetIdx !in group.indices) return
    val reordered = group.toMutableList()
    val item = reordered.removeAt(idx)
    reordered.add(targetIdx, item)
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.reorderCategoryRelationships(
        sourceCategoryId = sourceCategoryId,
        orderedIds = reordered.map { it.id },
      ).onSuccess {
        _uiState.update { it.copy(isMutating = false, actionMessage = "Related categories reordered.") }
        refreshCategoryRelationships()
      }.onFailure { err ->
        _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Reorder failed.") }
      }
    }
  }

  fun setAreaRetailOverride(request: RpcAdminSetAreaOverrideRequest, onDone: (Boolean) -> Unit) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.setAreaRetailOverride(request)
        .onSuccess {
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = if (request.isActive) "Area retail price override saved." else "Area override removed.",
            )
          }
          refreshProducts()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Area override failed.") }
          onDone(false)
        }
    }
  }

  fun setSupplyPriceFilter(status: String) {
    _uiState.update { it.copy(supplyPriceFilter = status) }
    refreshSupplyPrices()
  }

  fun refreshSupplyPrices() {
    val filter = _uiState.value.supplyPriceFilter
    _uiState.update { it.copy(isLoadingPrices = true, errorMessage = null) }
    viewModelScope.launch {
      repository.listSupplyPrices(filterStatus = filter, limit = 60, offset = 0)
        .onSuccess { rows ->
          _uiState.update {
            it.copy(
              supplyPrices = rows,
              isLoadingPrices = false,
              errorMessage = null,
              lastSyncedLabel = "Synced ${timeFmt.format(Date())}",
            )
          }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isLoadingPrices = false, errorMessage = err.message ?: "Unable to load supply price queue.") }
        }
    }
  }

  fun reviewSupplyPrice(
    merchantId: String,
    productId: String,
    approve: Boolean,
    reason: String,
    variantId: String? = null,
    onDone: (Boolean) -> Unit,
  ) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.reviewSupplyPrice(merchantId, productId, approve, reason, variantId)
        .onSuccess {
          val scopeLabel = if (variantId != null) "Variant price" else "Product pricing"
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = if (approve) "$scopeLabel approved and recorded in history." else "$scopeLabel rejected and merchant notified.",
            )
          }
          refreshSupplyPrices()
          refreshMetrics()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Price review failed.") }
          onDone(false)
        }
    }
  }

  fun loadPriceHistory(productId: String? = null, merchantId: String? = null) {
    _uiState.update { it.copy(priceHistory = emptyList(), isLoadingPriceHistory = true) }
    viewModelScope.launch {
      repository.fetchPriceHistory(productId = productId, merchantId = merchantId, limit = 40)
        .onSuccess { rows ->
          _uiState.update { it.copy(priceHistory = rows, isLoadingPriceHistory = false) }
        }
        .onFailure { err ->
          _uiState.update { it.copy(isLoadingPriceHistory = false, actionMessage = err.message ?: "Unable to load price history.") }
        }
    }
  }

  fun clearPriceHistory() {
    _uiState.update { it.copy(priceHistory = emptyList(), isLoadingPriceHistory = false) }
  }

  // ---- Audit Logs ----

  fun updateAuditSearch(query: String) {
    _uiState.update { it.copy(auditSearchQuery = query) }
  }

  fun refreshAuditLogs() {
    _uiState.update { it.copy(isLoadingLogs = true, errorMessage = null) }
    viewModelScope.launch {
      repository.fetchAuditLogs(limit = PAGE_SIZE, offset = 0)
        .onSuccess { rows ->
          _uiState.update {
            it.copy(
              auditLogs = rows,
              auditHasMore = rows.size >= PAGE_SIZE,
              isLoadingLogs = false,
            )
          }
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isLoadingLogs = false,
              errorMessage = err.message ?: "Unable to load audit logs.",
            )
          }
        }
    }
  }

  fun loadMoreAuditLogs() {
    if (_uiState.value.isLoadingLogs || !_uiState.value.auditHasMore) return
    val offset = _uiState.value.auditLogs.size
    _uiState.update { it.copy(isLoadingLogs = true) }
    viewModelScope.launch {
      repository.fetchAuditLogs(limit = PAGE_SIZE, offset = offset)
        .onSuccess { rows ->
          _uiState.update {
            it.copy(
              auditLogs = it.auditLogs + rows,
              auditHasMore = rows.size >= PAGE_SIZE,
              isLoadingLogs = false,
            )
          }
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(isLoadingLogs = false, errorMessage = err.message ?: "Failed to load more logs.")
          }
        }
    }
  }

  // ---- Prompt 12: Notification Center & Availability Overrides ----

  fun setNotificationCenterVisible(visible: Boolean) {
    _uiState.update { it.copy(showNotificationCenter = visible) }
    if (visible) {
      refreshAdminNotifications()
    }
  }

  fun refreshAdminNotifications() {
    val state = _uiState.value
    _uiState.update { it.copy(isLoadingNotifications = true) }
    viewModelScope.launch {
      repository.fetchAdminNotificationCenter(
        category = state.notificationCategory,
        unreadOnly = state.notificationUnreadOnly,
      ).onSuccess { res ->
        _uiState.update {
          it.copy(
            isLoadingNotifications = false,
            adminNotifications = res.notifications,
            notificationCenterUnreadCount = res.unreadCount,
            urgentNotificationCount = res.urgentUnreadCount,
            unacknowledgedOrdersCount = res.unacknowledgedOrdersCount,
            availabilityHoldsCount = res.availabilityHoldsCount,
            awaitingPaymentCount = res.awaitingPaymentCount,
            awaitingApprovalCount = res.awaitingApprovalCount,
          )
        }
      }.onFailure {
        _uiState.update { it.copy(isLoadingNotifications = false) }
      }
    }
  }

  fun selectNotificationCategory(category: String) {
    _uiState.update { it.copy(notificationCategory = category) }
    refreshAdminNotifications()
  }

  fun toggleNotificationUnreadOnly(unreadOnly: Boolean) {
    _uiState.update { it.copy(notificationUnreadOnly = unreadOnly) }
    refreshAdminNotifications()
  }

  fun markAdminNotificationRead(notificationId: String) {
    _uiState.update { st ->
      val updated = st.adminNotifications.map { if (it.id == notificationId) it.copy(isUnread = false) else it }
      st.copy(
        adminNotifications = updated,
        notificationCenterUnreadCount = (st.notificationCenterUnreadCount - 1).coerceAtLeast(0),
      )
    }
    viewModelScope.launch {
      repository.markAdminNotificationRead(notificationId)
      refreshAdminNotifications()
    }
  }

  fun markAllAdminNotificationsRead() {
    val cat = _uiState.value.notificationCategory
    viewModelScope.launch {
      repository.markAllAdminNotificationsRead(cat)
      refreshAdminNotifications()
    }
  }

  fun runUnacknowledgedEscalationCheck(timeoutMinutes: Int = 5) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.checkUnacknowledgedMerchantOrders(timeoutMinutes)
        .onSuccess { res ->
          _uiState.update {
            it.copy(
              isMutating = false,
              actionMessage = if (res.unacknowledgedCount > 0) {
                "${res.unacknowledgedCount} kitchen order(s) unacknowledged > ${timeoutMinutes}m. Escalation alerts created."
              } else {
                "All dispatched kitchen orders acknowledged within ${timeoutMinutes}m."
              },
            )
          }
          refreshAdminNotifications()
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Escalation check failed.") }
        }
    }
  }

  fun loadMerchantAvailability(merchantId: String) {
    _uiState.update { it.copy(isLoadingMerchantAvailability = true, selectedMerchantAvailability = null) }
    viewModelScope.launch {
      repository.fetchMerchantAvailabilityState(merchantId)
        .onSuccess { avail ->
          _uiState.update { it.copy(isLoadingMerchantAvailability = false, selectedMerchantAvailability = avail) }
        }
        .onFailure { err ->
          _uiState.update {
            it.copy(
              isLoadingMerchantAvailability = false,
              actionMessage = err.message ?: "Could not load merchant availability.",
            )
          }
        }
    }
  }

  fun applyMerchantAvailabilityOverride(
    merchantId: String,
    overrideType: String,
    durationMinutes: Int?,
    reason: String,
    onDone: (Boolean) -> Unit,
  ) {
    _uiState.update { it.copy(isMutating = true) }
    viewModelScope.launch {
      repository.setMerchantAvailabilityOverride(merchantId, overrideType, durationMinutes, reason)
        .onSuccess { avail ->
          _uiState.update {
            it.copy(
              isMutating = false,
              selectedMerchantAvailability = avail,
              actionMessage = "Availability override ($overrideType) applied.",
            )
          }
          refreshMerchants()
          refreshAdminNotifications()
          onDone(true)
        }
        .onFailure { err ->
          _uiState.update { it.copy(isMutating = false, actionMessage = err.message ?: "Override failed.") }
          onDone(false)
        }
    }
  }

  fun reset() {
    customStartMillis = null
    customEndMillis = null
    _uiState.value = SuperAdminUiState()
  }

  private fun computeWindowIso(filter: AdminDateFilter): Pair<String, String> {
    val startCal = Calendar.getInstance(pktZone)
    val endCal = Calendar.getInstance(pktZone)
    startCal.setToStartOfDay()
    endCal.setToEndOfDay()

    when (filter) {
      AdminDateFilter.TODAY -> Unit
      AdminDateFilter.YESTERDAY -> {
        startCal.add(Calendar.DAY_OF_YEAR, -1)
        endCal.add(Calendar.DAY_OF_YEAR, -1)
        endCal.setToEndOfDay()
      }
      AdminDateFilter.LAST_7_DAYS -> startCal.add(Calendar.DAY_OF_YEAR, -6)
      AdminDateFilter.LAST_30_DAYS -> startCal.add(Calendar.DAY_OF_YEAR, -29)
      AdminDateFilter.THIS_MONTH -> startCal.set(Calendar.DAY_OF_MONTH, 1)
      AdminDateFilter.PREVIOUS_MONTH -> {
        startCal.add(Calendar.MONTH, -1)
        startCal.set(Calendar.DAY_OF_MONTH, 1)
        endCal.set(Calendar.DAY_OF_MONTH, 1)
        endCal.add(Calendar.DAY_OF_YEAR, -1)
        endCal.setToEndOfDay()
      }
      AdminDateFilter.CUSTOM -> {
        val s = customStartMillis
        val e = customEndMillis
        if (s != null && e != null) {
          startCal.timeInMillis = s
          startCal.setToStartOfDay()
          endCal.timeInMillis = e
          endCal.setToEndOfDay()
        } else {
          startCal.add(Calendar.DAY_OF_YEAR, -29)
        }
      }
    }
    return isoUtc.format(startCal.time) to isoUtc.format(endCal.time)
  }

  private fun Calendar.setToStartOfDay() {
    set(Calendar.HOUR_OF_DAY, 0)
    set(Calendar.MINUTE, 0)
    set(Calendar.SECOND, 0)
    set(Calendar.MILLISECOND, 0)
  }

  private fun Calendar.setToEndOfDay() {
    set(Calendar.HOUR_OF_DAY, 23)
    set(Calendar.MINUTE, 59)
    set(Calendar.SECOND, 59)
    set(Calendar.MILLISECOND, 999)
  }

  private companion object {
    const val PAGE_SIZE = 50
    const val MERCHANT_PAGE_SIZE = 25
    const val PRODUCT_PAGE_SIZE = 40
  }
}
