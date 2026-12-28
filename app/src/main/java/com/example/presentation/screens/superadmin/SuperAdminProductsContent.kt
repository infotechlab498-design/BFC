package com.example.presentation.screens.superadmin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Category
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.ErrorOutline
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Inventory2
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.PriceChange
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminCategoryRowDto
import com.example.data.supabase.AdminProductRowDto
import com.example.data.supabase.AdminSupplyPriceRowDto
import com.example.data.supabase.AdminSupplyVariantDto
import com.example.data.supabase.RpcAdminSetAreaOverrideRequest
import com.example.data.supabase.RpcAdminUpsertCategoryRequest
import com.example.data.supabase.RpcAdminUpsertProductRequest
import com.example.data.supabase.formatPkrLong
import com.example.presentation.screens.EmptyRoleCard
import com.example.presentation.state.SuperAdminUiState
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcInfoBlue
import com.example.ui.theme.BfcInfoBlueSoft
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcOrangeSoft
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcSuccessSoft
import com.example.ui.theme.BfcWhite

@Composable
fun SuperAdminProductsContent(
  uiState: SuperAdminUiState,
  onSearchChange: (String) -> Unit,
  onApplySearch: () -> Unit,
  onCategoryFilterChange: (String) -> Unit,
  onIncludeInactiveChange: (Boolean) -> Unit,
  onLoadMore: () -> Unit,
  onRefresh: () -> Unit,
  onUpsertCategory: (RpcAdminUpsertCategoryRequest, (Boolean) -> Unit) -> Unit,
  onUpsertProduct: (RpcAdminUpsertProductRequest, (Boolean) -> Unit) -> Unit,
  onSetAreaOverride: (RpcAdminSetAreaOverrideRequest, (Boolean) -> Unit) -> Unit,
  onLoadPriceHistory: (productId: String?, merchantId: String?) -> Unit,
  onClearPriceHistory: () -> Unit,
) {
  var showCategoriesTab by remember { mutableStateOf(false) }
  var editingCategory by remember { mutableStateOf<AdminCategoryRowDto?>(null) }
  var showAddCategory by remember { mutableStateOf(false) }
  var editingProduct by remember { mutableStateOf<AdminProductRowDto?>(null) }
  var showAddProduct by remember { mutableStateOf(false) }
  var overrideProduct by remember { mutableStateOf<AdminProductRowDto?>(null) }
  var historyTitle by remember { mutableStateOf<String?>(null) }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    // Sub-view switcher: Products vs Categories
    item {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        FilterChip(
          selected = !showCategoriesTab,
          onClick = { showCategoriesTab = false },
          label = { Text("Products (${uiState.products.size})") },
          leadingIcon = { Icon(Icons.Filled.Inventory2, contentDescription = null, modifier = Modifier.size(16.dp)) },
          colors = FilterChipDefaults.filterChipColors(
            selectedContainerColor = BfcCharcoal,
            selectedLabelColor = BfcWhite,
            selectedLeadingIconColor = BfcWhite,
          ),
          modifier = Modifier.weight(1f).height(48.dp).testTag("admin_tab_products"),
        )
        FilterChip(
          selected = showCategoriesTab,
          onClick = { showCategoriesTab = true },
          label = { Text("Categories (${uiState.categories.size})") },
          leadingIcon = { Icon(Icons.Filled.Category, contentDescription = null, modifier = Modifier.size(16.dp)) },
          colors = FilterChipDefaults.filterChipColors(
            selectedContainerColor = BfcCharcoal,
            selectedLabelColor = BfcWhite,
            selectedLeadingIconColor = BfcWhite,
          ),
          modifier = Modifier.weight(1f).height(48.dp).testTag("admin_tab_categories"),
        )
      }
    }

    // Error banner
    uiState.errorMessage?.let { err ->
      item {
        Surface(
          shape = RoundedCornerShape(14.dp),
          color = BfcRedSoft,
          border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.35f)),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
              Icon(Icons.Filled.ErrorOutline, contentDescription = null, tint = BfcRed)
              Text("Catalog Unavailable", style = MaterialTheme.typography.titleSmall, color = BfcRed, fontWeight = FontWeight.Bold)
            }
            Text(err, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            OutlinedButton(onClick = onRefresh, modifier = Modifier.height(48.dp)) {
              Text("Retry", color = BfcRed, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }

    if (showCategoriesTab) {
      item {
        Button(
          onClick = { showAddCategory = true },
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.fillMaxWidth().height(48.dp).testTag("admin_add_category_button"),
        ) {
          Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcWhite)
          Spacer(Modifier.width(6.dp))
          Text("Add Category", color = BfcWhite, fontWeight = FontWeight.Bold)
        }
      }

      if (uiState.categories.isEmpty() && uiState.errorMessage == null) {
        item {
          EmptyRoleCard(
            icon = Icons.Filled.Category,
            title = "No categories yet",
            body = "Create global menu categories to organize customer-facing dishes.",
          )
        }
      } else {
        items(uiState.categories, key = { it.id }) { cat ->
          Surface(
            shape = RoundedCornerShape(14.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Row(
              modifier = Modifier.padding(12.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
              Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                  Text(cat.name, style = MaterialTheme.typography.titleSmall, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                  if (!cat.isActive) {
                    Text("INACTIVE", style = MaterialTheme.typography.labelSmall, color = BfcRed, fontWeight = FontWeight.Bold)
                  }
                }
                Text(
                  text = "${cat.activeProductsCount}/${cat.totalProductsCount} active items • Sort ${cat.sortOrder} • ${cat.imageKey}",
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcMutedText,
                )
              }
              IconButton(
                onClick = { editingCategory = cat },
                modifier = Modifier.testTag("admin_edit_category_${cat.id}"),
              ) {
                Icon(Icons.Filled.Edit, contentDescription = "Edit category", tint = BfcCharcoal)
              }
            }
          }
        }
      }
    } else {
      // Products search + Add button
      item {
        Row(
          modifier = Modifier.fillMaxWidth(),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          OutlinedTextField(
            value = uiState.productSearch,
            onValueChange = onSearchChange,
            label = { Text("Search product name or ID") },
            singleLine = true,
            trailingIcon = {
              IconButton(onClick = onApplySearch, modifier = Modifier.testTag("admin_product_search_button")) {
                Icon(Icons.Filled.Search, contentDescription = "Search products", tint = BfcCharcoal)
              }
            },
            modifier = Modifier.weight(1f).testTag("admin_product_search_input"),
          )
          Button(
            onClick = { showAddProduct = true },
            colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
            contentPadding = PaddingValues(horizontal = 14.dp),
            modifier = Modifier.height(52.dp).testTag("admin_add_product_button"),
          ) {
            Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcWhite)
            Spacer(Modifier.width(4.dp))
            Text("Add", color = BfcWhite, fontWeight = FontWeight.Bold)
          }
        }
      }

      // Category & inactive filter strip
      item {
        Row(
          modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          FilterChip(
            selected = uiState.productCategoryFilter == "ALL",
            onClick = { onCategoryFilterChange("ALL") },
            label = { Text("All") },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
          uiState.categories.forEach { cat ->
            FilterChip(
              selected = uiState.productCategoryFilter == cat.id,
              onClick = { onCategoryFilterChange(cat.id) },
              label = { Text(cat.name, maxLines = 1) },
              colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
              modifier = Modifier.height(48.dp),
            )
          }
          FilterChip(
            selected = uiState.productIncludeInactive,
            onClick = { onIncludeInactiveChange(!uiState.productIncludeInactive) },
            label = { Text(if (uiState.productIncludeInactive) "Showing Inactive" else "Active Only") },
            modifier = Modifier.height(48.dp),
          )
        }
      }

      if (uiState.products.isEmpty() && !uiState.isLoadingCatalog && uiState.errorMessage == null) {
        item {
          EmptyRoleCard(
            icon = Icons.Filled.Inventory2,
            title = "No products matched",
            body = "Adjust category/search filters or add a new global retail product.",
          )
        }
      } else {
        items(uiState.products, key = { it.id }) { prod ->
          AdminProductCard(
            product = prod,
            onEdit = { editingProduct = prod },
            onAreaPrices = { overrideProduct = prod },
            onHistory = {
              historyTitle = "${prod.name} — Price History"
              onLoadPriceHistory(prod.id, null)
            },
          )
        }
      }

      if (uiState.productsHasMore) {
        item {
          OutlinedButton(
            onClick = onLoadMore,
            enabled = !uiState.isLoadingCatalog,
            modifier = Modifier.fillMaxWidth().height(48.dp),
          ) {
            Text(if (uiState.isLoadingCatalog) "Loading..." else "Load More Products", color = BfcCharcoal)
          }
        }
      }
    }
  }

  // ---- Dialogs ----

  if (showAddCategory) {
    AddOrEditCategoryDialog(
      existing = null,
      isMutating = uiState.isMutating,
      onDismiss = { showAddCategory = false },
      onSave = { req -> onUpsertCategory(req) { ok -> if (ok) showAddCategory = false } },
    )
  }
  editingCategory?.let { cat ->
    AddOrEditCategoryDialog(
      existing = cat,
      isMutating = uiState.isMutating,
      onDismiss = { editingCategory = null },
      onSave = { req -> onUpsertCategory(req) { ok -> if (ok) editingCategory = null } },
    )
  }
  if (showAddProduct) {
    AddOrEditProductDialog(
      existing = null,
      categories = uiState.categories,
      isMutating = uiState.isMutating,
      onDismiss = { showAddProduct = false },
      onSave = { req -> onUpsertProduct(req) { ok -> if (ok) showAddProduct = false } },
    )
  }
  editingProduct?.let { prod ->
    AddOrEditProductDialog(
      existing = prod,
      categories = uiState.categories,
      isMutating = uiState.isMutating,
      onDismiss = { editingProduct = null },
      onSave = { req -> onUpsertProduct(req) { ok -> if (ok) editingProduct = null } },
    )
  }
  overrideProduct?.let { prod ->
    AreaRetailOverrideDialog(
      product = prod,
      deliveryAreas = uiState.deliveryAreas,
      isMutating = uiState.isMutating,
      onDismiss = { overrideProduct = null },
      onSave = { req -> onSetAreaOverride(req) { ok -> if (ok) overrideProduct = null } },
    )
  }
  historyTitle?.let { title ->
    PriceHistoryDialog(
      title = title,
      entries = uiState.priceHistory,
      isLoading = uiState.isLoadingPriceHistory,
      onDismiss = {
        historyTitle = null
        onClearPriceHistory()
      },
    )
  }
}

@Composable
private fun AdminProductCard(
  product: AdminProductRowDto,
  onEdit: () -> Unit,
  onAreaPrices: () -> Unit,
  onHistory: () -> Unit,
) {
  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier.fillMaxWidth().testTag("admin_product_card_${product.id}"),
  ) {
    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.Top) {
        Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
          Text(
            text = product.name,
            style = MaterialTheme.typography.titleMedium,
            color = BfcCharcoal,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
          )
          Text(
            text = "${product.categoryName} • ${product.imageKey}",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
        }
        val (bg, fg, lbl) = when {
          !product.isActive -> Triple(BfcRedSoft, BfcRed, "HIDDEN")
          !product.isAvailable -> Triple(BfcOrangeSoft, BfcOrange, "UNAVAILABLE")
          else -> Triple(BfcSuccessSoft, BfcSuccess, "LIVE")
        }
        Box(modifier = Modifier.clip(RoundedCornerShape(999.dp)).background(bg).padding(horizontal = 10.dp, vertical = 4.dp)) {
          Text(lbl, style = MaterialTheme.typography.labelSmall, color = fg, fontWeight = FontWeight.Bold)
        }
      }

      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
          text = "Retail: ${formatPkrLong(product.baseRetailPricePkr.toLong())}",
          style = MaterialTheme.typography.titleSmall,
          color = BfcRed,
          fontWeight = FontWeight.Bold,
        )
        if (product.halfRetailPricePkr != null && product.fullRetailPricePkr != null) {
          Text(
            text = "• Half ${formatPkrLong(product.halfRetailPricePkr.toLong())} / Full ${formatPkrLong(product.fullRetailPricePkr.toLong())}",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
        }
      }

      if (product.areaOverrides.isNotEmpty()) {
        Row(
          modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
          horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
          product.areaOverrides.forEach { ov ->
            Box(
              modifier = Modifier
                .clip(RoundedCornerShape(8.dp))
                .background(BfcInfoBlueSoft)
                .padding(horizontal = 8.dp, vertical = 4.dp),
            ) {
              val priceLabel = ov.standardPricePkr?.let { formatPkrLong(it.toLong()) } ?: "Custom"
              Text("${ov.areaName}: $priceLabel", style = MaterialTheme.typography.labelSmall, color = BfcInfoBlue, fontWeight = FontWeight.SemiBold)
            }
          }
        }
      }

      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(
          text = "${product.approvedMerchantsCount} merchant(s) live" +
            if (product.pendingApprovalsCount > 0) " • ${product.pendingApprovalsCount} pending price(s)" else "",
          style = MaterialTheme.typography.labelSmall,
          color = if (product.pendingApprovalsCount > 0) BfcOrange else BfcMutedText,
        )
      }

      HorizontalDivider(color = BfcBorder)
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedButton(onClick = onEdit, modifier = Modifier.weight(1f).height(48.dp)) {
          Icon(Icons.Filled.Edit, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcCharcoal)
          Spacer(Modifier.width(4.dp))
          Text("Edit", color = BfcCharcoal, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
        }
        OutlinedButton(onClick = onAreaPrices, modifier = Modifier.weight(1f).height(48.dp)) {
          Icon(Icons.Filled.LocationOn, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcInfoBlue)
          Spacer(Modifier.width(4.dp))
          Text("Areas", color = BfcInfoBlue, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
        }
        OutlinedButton(onClick = onHistory, modifier = Modifier.weight(1f).height(48.dp)) {
          Icon(Icons.Filled.History, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcMutedText)
          Spacer(Modifier.width(4.dp))
          Text("History", color = BfcCharcoal, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
        }
      }
    }
  }
}

@Composable
fun SuperAdminPriceApprovalsContent(
  uiState: SuperAdminUiState,
  onFilterChange: (String) -> Unit,
  onRefresh: () -> Unit,
  onReview: (merchantId: String, productId: String, approve: Boolean, reason: String, variantId: String?, (Boolean) -> Unit) -> Unit,
  onLoadPriceHistory: (productId: String?, merchantId: String?) -> Unit,
  onClearPriceHistory: () -> Unit,
) {
  var pendingReview by remember { mutableStateOf<Triple<AdminSupplyPriceRowDto, AdminSupplyVariantDto?, Boolean>?>(null) }
  var historyTitle by remember { mutableStateOf<String?>(null) }

  LazyColumn(
    modifier = Modifier.fillMaxSize(),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(10.dp),
  ) {
    item {
      Surface(shape = RoundedCornerShape(12.dp), color = BfcInfoBlueSoft, modifier = Modifier.fillMaxWidth()) {
        Text(
          text = "Internal Only: Supply prices are NEVER visible to customers. Approving a product or variant writes an immutable record into price_lists and leaves previous orders unchanged.",
          style = MaterialTheme.typography.bodySmall,
          color = BfcCharcoal,
          modifier = Modifier.padding(10.dp),
        )
      }
    }

    item {
      Row(
        modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        listOf("PENDING" to "Pending", "APPROVED" to "Approved", "REJECTED" to "Rejected", "ALL" to "All").forEach { (key, label) ->
          FilterChip(
            selected = uiState.supplyPriceFilter == key,
            onClick = { onFilterChange(key) },
            label = { Text(label) },
            colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
            modifier = Modifier.height(48.dp),
          )
        }
      }
    }

    uiState.errorMessage?.let { err ->
      item {
        Surface(shape = RoundedCornerShape(14.dp), color = BfcRedSoft, border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.35f)), modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(err, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            OutlinedButton(onClick = onRefresh, modifier = Modifier.height(48.dp)) {
              Text("Retry", color = BfcRed, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
    }

    if (uiState.supplyPrices.isEmpty() && !uiState.isLoadingPrices && uiState.errorMessage == null) {
      item {
        EmptyRoleCard(
          icon = Icons.Filled.PriceChange,
          title = "No supply prices in this view",
          body = "Merchant supply price submissions appear here with live retail margin comparison.",
        )
      }
    } else {
      items(uiState.supplyPrices, key = { "${it.merchantId}_${it.productId}" }) { row ->
        SupplyPriceReviewCard(
          row = row,
          isMutating = uiState.isMutating,
          onApprove = { pendingReview = Triple(row, null, true) },
          onReject = { pendingReview = Triple(row, null, false) },
          onApproveVariant = { variant -> pendingReview = Triple(row, variant, true) },
          onRejectVariant = { variant -> pendingReview = Triple(row, variant, false) },
          onHistory = {
            historyTitle = "${row.merchantName} • ${row.productName}"
            onLoadPriceHistory(row.productId, row.merchantId)
          },
        )
      }
    }
  }

  pendingReview?.let { (row, variant, approve) ->
    SupplyPriceReviewDialog(
      row = row,
      variant = variant,
      approve = approve,
      isMutating = uiState.isMutating,
      onDismiss = { pendingReview = null },
      onConfirm = { reason ->
        onReview(row.merchantId, row.productId, approve, reason, variant?.variantId) { ok ->
          if (ok) pendingReview = null
        }
      },
    )
  }

  historyTitle?.let { title ->
    PriceHistoryDialog(
      title = title,
      entries = uiState.priceHistory,
      isLoading = uiState.isLoadingPriceHistory,
      onDismiss = {
        historyTitle = null
        onClearPriceHistory()
      },
    )
  }
}

@Composable
private fun SupplyPriceReviewCard(
  row: AdminSupplyPriceRowDto,
  isMutating: Boolean,
  onApprove: () -> Unit,
  onReject: () -> Unit,
  onApproveVariant: (AdminSupplyVariantDto) -> Unit,
  onRejectVariant: (AdminSupplyVariantDto) -> Unit,
  onHistory: () -> Unit,
) {
  val isPending = row.hasPendingPriceChange || row.approvalStatus == "PENDING"
  val (bg, fg, lbl) = when {
    isPending -> Triple(BfcOrangeSoft, BfcOrange, "PENDING")
    row.approvalStatus == "APPROVED" -> Triple(BfcSuccessSoft, BfcSuccess, "APPROVED")
    else -> Triple(BfcRedSoft, BfcRed, row.approvalStatus)
  }

  val proposedStd = row.pendingSupplyStandardPkr ?: row.approvedSupplyStandardPkr
  val marginStd = proposedStd?.let { row.baseRetailPricePkr - it }
  val activeMode = row.pendingPricingMode?.takeIf { it.isNotBlank() } ?: row.pricingMode

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier.fillMaxWidth().testTag("admin_price_card_${row.merchantId}_${row.productId}"),
  ) {
    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
          Text(row.productName, style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
          Text("${row.merchantName} • Mode: $activeMode", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        }
        Box(modifier = Modifier.clip(RoundedCornerShape(999.dp)).background(bg).padding(horizontal = 10.dp, vertical = 4.dp)) {
          Text(lbl, style = MaterialTheme.typography.labelSmall, color = fg, fontWeight = FontWeight.Bold)
        }
      }

      if (activeMode == "HALF_FULL") {
        val hLbl = row.pendingHalfLabel?.takeIf { it.isNotBlank() } ?: row.halfLabel
        val fLbl = row.pendingFullLabel?.takeIf { it.isNotBlank() } ?: row.fullLabel
        val hOn = row.pendingIsHalfActive ?: row.isHalfActive
        val fOn = row.pendingIsFullActive ?: row.isFullActive
        Text(
          text = "Options: $hLbl (${if (hOn) "Active" else "Off"}) / $fLbl (${if (fOn) "Active" else "Off"})",
          style = MaterialTheme.typography.labelSmall,
          color = BfcInfoBlue,
          fontWeight = FontWeight.SemiBold,
        )
      }

      Column(
        modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(BfcBackground).padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
      ) {
        PriceCompareRow("Retail (Customer)", row.baseRetailPricePkr, row.halfRetailPricePkr, row.fullRetailPricePkr, BfcCharcoal)
        PriceCompareRow("Approved Supply", row.approvedSupplyStandardPkr, row.approvedSupplyHalfPkr, row.approvedSupplyFullPkr, BfcMutedText)
        if (row.pendingSupplyStandardPkr != null || row.pendingSupplyHalfPkr != null || row.pendingSupplyFullPkr != null) {
          PriceCompareRow("Proposed Supply", row.pendingSupplyStandardPkr, row.pendingSupplyHalfPkr, row.pendingSupplyFullPkr, BfcOrange)
        }
        val activeMarkup = row.currentPlatformMarkupPercent ?: row.appliedMarkupPercent
        val calcMarkupAmt = row.previewMarkupAmountStdPkr ?: row.approvedMarkupStdPkr
        val calcCustPrice = row.previewCustomerPriceStdPkr ?: row.approvedCustomerStdPkr
        if (activeMarkup != null && calcCustPrice != null) {
          val markupBd = java.math.BigDecimal.valueOf(activeMarkup)
          val amtBd = calcMarkupAmt?.let { java.math.BigDecimal.valueOf(it) }
          val custBd = java.math.BigDecimal.valueOf(calcCustPrice)
          Text(
            text = "Dynamic Markup (${com.example.domain.model.PricingCalculator.formatPercent(markupBd)}): " +
              (amtBd?.let { "+${com.example.domain.model.PricingCalculator.formatPkr(it)} → " } ?: "") +
              "Customer ${com.example.domain.model.PricingCalculator.formatPkr(custBd)}",
            style = MaterialTheme.typography.labelMedium,
            color = BfcSuccess,
            fontWeight = FontWeight.Bold,
          )
        } else if (marginStd != null && row.baseRetailPricePkr > 0) {
          val pct = (marginStd * 100) / row.baseRetailPricePkr
          Text(
            text = "Gross Margin (Std): ${formatPkrLong(marginStd.toLong())} ($pct%)",
            style = MaterialTheme.typography.labelMedium,
            color = if (marginStd > 0) BfcSuccess else BfcRed,
            fontWeight = FontWeight.Bold,
          )
        }
      }

      if (row.variants.isNotEmpty()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
          Text(
            text = "Product Variants (${row.variants.size})",
            style = MaterialTheme.typography.labelMedium,
            color = BfcCharcoal,
            fontWeight = FontWeight.Bold,
          )
          row.variants.sortedBy { it.sortOrder }.forEach { v ->
            val vPending = v.hasPendingChange || v.approvalStatus == "PENDING"
            val vName = v.pendingDisplayName?.takeIf { it.isNotBlank() } ?: v.displayName
            val vMeasure = v.pendingSizeMeasurement?.takeIf { it.isNotBlank() } ?: v.sizeMeasurement
            val vBase = v.pendingBasePricePkr ?: v.merchantBasePricePkr
            val vCust = v.previewCustomerPricePkr ?: v.approvedCustomerPricePkr
            val vMarkup = v.previewMarkupAmountPkr ?: v.approvedMarkupAmountPkr
            Surface(
              shape = RoundedCornerShape(10.dp),
              color = BfcBackground,
              border = BorderStroke(1.dp, if (vPending) BfcOrange.copy(alpha = 0.4f) else BfcBorder),
              modifier = Modifier.fillMaxWidth().testTag("admin_variant_row_${v.variantId}"),
            ) {
              Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                  Text(
                    text = if (vMeasure.isNotBlank()) "$vName ($vMeasure)" else vName,
                    style = MaterialTheme.typography.bodySmall,
                    fontWeight = FontWeight.Bold,
                    color = BfcCharcoal,
                    modifier = Modifier.weight(1f),
                  )
                  Text(
                    text = v.approvalStatus + if (!v.isActive) " • INACTIVE" else "",
                    style = MaterialTheme.typography.labelSmall,
                    color = if (vPending) BfcOrange else if (v.approvalStatus == "APPROVED") BfcSuccess else BfcRed,
                    fontWeight = FontWeight.Bold,
                  )
                }
                val baseText = vBase?.let { com.example.domain.model.PricingCalculator.formatPkr(java.math.BigDecimal.valueOf(it)) } ?: "—"
                val custText = vCust?.let { com.example.domain.model.PricingCalculator.formatPkr(java.math.BigDecimal.valueOf(it)) } ?: "—"
                val markupText = vMarkup?.let { com.example.domain.model.PricingCalculator.formatPkr(java.math.BigDecimal.valueOf(it)) } ?: "—"
                Text(
                  text = "Base $baseText • Markup +$markupText → Customer $custText",
                  style = MaterialTheme.typography.labelSmall,
                  color = BfcSuccess,
                )
                if (!v.rejectionReason.isNullOrBlank()) {
                  Text("Rejection: ${v.rejectionReason}", style = MaterialTheme.typography.labelSmall, color = BfcRed)
                }
                if (vPending) {
                  Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(
                      onClick = { onRejectVariant(v) },
                      enabled = !isMutating,
                      border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.6f)),
                      modifier = Modifier.weight(1f).height(48.dp).testTag("admin_reject_variant_${v.variantId}"),
                    ) {
                      Text("Reject Variant", color = BfcRed, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold)
                    }
                    Button(
                      onClick = { onApproveVariant(v) },
                      enabled = !isMutating,
                      colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
                      modifier = Modifier.weight(1f).height(48.dp).testTag("admin_approve_variant_${v.variantId}"),
                    ) {
                      Text("Approve Variant", color = BfcWhite, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold)
                    }
                  }
                }
              }
            }
          }
        }
      }

      if (!row.rejectionReason.isNullOrBlank()) {
        Text("Last rejection: ${row.rejectionReason}", style = MaterialTheme.typography.bodySmall, color = BfcRed)
      }
      val ts = row.submittedLabel.ifBlank { row.updatedLabel }
      if (ts.isNotBlank()) {
        Text("Updated: $ts PKT", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
      }

      HorizontalDivider(color = BfcBorder)
      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (isPending) {
          Button(
            onClick = onApprove,
            enabled = !isMutating,
            colors = ButtonDefaults.buttonColors(containerColor = BfcSuccess),
            modifier = Modifier.weight(1f).height(48.dp),
          ) {
            Icon(Icons.Filled.CheckCircle, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcWhite)
            Spacer(Modifier.width(4.dp))
            Text("Approve", color = BfcWhite, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
          }
          OutlinedButton(
            onClick = onReject,
            enabled = !isMutating,
            border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.6f)),
            modifier = Modifier.weight(1f).height(48.dp),
          ) {
            Icon(Icons.Filled.Close, contentDescription = null, modifier = Modifier.size(16.dp), tint = BfcRed)
            Spacer(Modifier.width(4.dp))
            Text("Reject", color = BfcRed, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold)
          }
        }
        OutlinedButton(onClick = onHistory, modifier = Modifier.height(48.dp)) {
          Icon(Icons.Filled.History, contentDescription = "Price history", modifier = Modifier.size(16.dp), tint = BfcCharcoal)
        }
      }
    }
  }
}

@Composable
private fun PriceCompareRow(
  label: String,
  std: Int?,
  half: Int?,
  full: Int?,
  color: androidx.compose.ui.graphics.Color,
) {
  val text = buildString {
    append(std?.let { "Std Rs.$it" } ?: "Std —")
    if (half != null || full != null) {
      append(" • H ${half?.let { "Rs.$it" } ?: "—"} / F ${full?.let { "Rs.$it" } ?: "—"}")
    }
  }
  Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
    Text(label, style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
    Text(text, style = MaterialTheme.typography.labelSmall, color = color, fontWeight = FontWeight.Bold)
  }
}
