package com.example.presentation.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.ShoppingCart
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.domain.model.CategoryId
import com.example.domain.model.CategoryRelationshipRule
import com.example.domain.model.Product
import com.example.domain.model.ProductGalleryStyleConfig
import com.example.domain.model.ProductSizeOption
import com.example.domain.model.RelatedProductsSelector
import com.example.domain.model.formatPkr
import com.example.presentation.components.BfcCartIconButton
import com.example.presentation.components.BfcCompactCategoryChip
import com.example.presentation.components.BfcDiscountBadge
import com.example.presentation.components.BfcFoodArtwork
import com.example.presentation.components.BfcFoodPhoto
import com.example.presentation.components.ProductImageGallery
import com.example.presentation.components.BfcPrimaryButton
import com.example.presentation.components.BfcProductCard
import com.example.presentation.components.BfcQuantityStepper
import com.example.presentation.components.BfcTopAppBar
import com.example.presentation.state.BfcUiState
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcGold
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcWhite
import com.example.ui.theme.currentResponsive

@Composable
fun CategoriesScreen(
  uiState: BfcUiState,
  onBack: () -> Unit,
  onCartClick: () -> Unit,
  onSelectCategory: (CategoryId) -> Unit,
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()
  val cols = if (resp.isCompactWidth) 2 else if (resp.isTabletOrLarger) 4 else 2

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(
      title = "Categories",
      onBack = onBack,
      trailingContent = { BfcCartIconButton(cartCount = uiState.totalCartCount, onClick = onCartClick) },
    )
    LazyColumn(
      modifier = Modifier
        .fillMaxSize()
        .then(
          if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = resp.contentMaxWidth)
          else Modifier
        ),
      contentPadding = PaddingValues(resp.horizontalPadding),
      verticalArrangement = Arrangement.spacedBy(resp.gridSpacing),
    ) {
      item {
        Text(
          text = "What are you craving today?",
          style = MaterialTheme.typography.headlineSmall,
          color = BfcCharcoal,
        )
      }
      val rows = uiState.categories.chunked(cols)
      items(rows.size) { index ->
        Row(
          modifier = Modifier.fillMaxWidth(),
          horizontalArrangement = Arrangement.spacedBy(resp.gridSpacing),
        ) {
          rows[index].forEach { cat ->
            Surface(
              shape = RoundedCornerShape(18.dp),
              color = BfcWhite,
              shadowElevation = 2.dp,
              border = BorderStroke(1.dp, BfcBorder.copy(alpha = 0.7f)),
              modifier = Modifier
                .weight(1f)
                .clip(RoundedCornerShape(18.dp))
                .clickable { onSelectCategory(cat.id) }
                .testTag("category_tile_${cat.id.name.lowercase()}"),
            ) {
              Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = Modifier.padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(5.dp),
              ) {
                BfcFoodArtwork(
                  kind = cat.visualKind,
                  modifier = Modifier
                    .fillMaxWidth()
                    .aspectRatio(1f)
                    .clip(RoundedCornerShape(12.dp)),
                )
                Text(
                  text = cat.name,
                  style = MaterialTheme.typography.titleMedium,
                  color = BfcCharcoal,
                  maxLines = 1,
                )
                Text(
                  text = "${cat.subtitle} • ${cat.itemCount} items",
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcMutedText,
                  maxLines = 1,
                  overflow = TextOverflow.Ellipsis,
                )
              }
            }
          }
          repeat(cols - rows[index].size) { Spacer(Modifier.weight(1f)) }
        }
      }
    }
  }
}

@Composable
fun ProductListingScreen(
  uiState: BfcUiState,
  initialCategory: CategoryId?,
  initialQuery: String,
  onBack: () -> Unit,
  onCartClick: () -> Unit,
  onProductClick: (Product) -> Unit,
  onQuickAddProduct: (Product) -> Unit,
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()
  var selectedCategory by remember(initialCategory) { mutableStateOf(initialCategory) }
  var query by remember(initialQuery) { mutableStateOf(initialQuery) }

  val filteredProducts = remember(uiState.products, selectedCategory, query) {
    uiState.products.filter { product ->
      val catMatch = selectedCategory == null || product.categoryId == selectedCategory
      val q = query.trim().lowercase()
      val queryMatch = q.isEmpty() ||
        product.name.lowercase().contains(q) ||
        product.description.lowercase().contains(q) ||
        product.categoryId.title.lowercase().contains(q)
      catMatch && queryMatch
    }
  }

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(
      title = selectedCategory?.title ?: "All Menu Items",
      onBack = onBack,
      trailingContent = { BfcCartIconButton(cartCount = uiState.totalCartCount, onClick = onCartClick) },
    )

    Column(
      modifier = Modifier
        .fillMaxSize()
        .then(
          if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = resp.contentMaxWidth)
          else Modifier
        ),
    ) {
      OutlinedTextField(
        value = query,
        onValueChange = { query = it },
        placeholder = { Text("Search dishes, pizza, wings, fries...") },
        leadingIcon = { Icon(Icons.Filled.Search, contentDescription = null, tint = BfcMutedText) },
        trailingIcon = {
          if (query.isNotEmpty()) {
            IconButton(onClick = { query = "" }) {
              Icon(Icons.Filled.Close, contentDescription = "Clear search")
            }
          }
        },
        singleLine = true,
        shape = RoundedCornerShape(14.dp),
        colors = OutlinedTextFieldDefaults.colors(
          focusedContainerColor = BfcWhite,
          unfocusedContainerColor = BfcWhite,
          focusedBorderColor = BfcRed,
          unfocusedBorderColor = BfcBorder,
        ),
        modifier = Modifier
          .fillMaxWidth()
          .padding(horizontal = resp.horizontalPadding, vertical = 6.dp)
          .testTag("listing_search_input"),
      )

      LazyRow(
        contentPadding = PaddingValues(horizontal = resp.horizontalPadding),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.padding(bottom = 2.dp),
      ) {
        item {
          BfcCompactCategoryChip(
            label = "All",
            selected = selectedCategory == null,
            onClick = { selectedCategory = null },
          )
        }
        items(CategoryId.entries, key = { it.name }) { cat ->
          BfcCompactCategoryChip(
            label = cat.title,
            selected = selectedCategory == cat,
            onClick = { selectedCategory = cat },
          )
        }
      }

      if (filteredProducts.isEmpty()) {
        Box(
          modifier = Modifier
            .fillMaxSize()
            .padding(32.dp),
          contentAlignment = Alignment.Center,
        ) {
          Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Filled.Search, contentDescription = null, tint = BfcMutedText, modifier = Modifier.size(48.dp))
            Text("No dishes found", style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
            Text(
              "Try a different keyword or select another category.",
              style = MaterialTheme.typography.bodyMedium,
              color = BfcMutedText,
            )
          }
        }
      } else {
        LazyColumn(
          contentPadding = PaddingValues(
            start = resp.horizontalPadding,
            end = resp.horizontalPadding,
            top = 4.dp,
            bottom = 24.dp,
          ),
          verticalArrangement = Arrangement.spacedBy(resp.gridSpacing),
        ) {
          item {
            Text(
              text = "${filteredProducts.size} available items",
              style = MaterialTheme.typography.labelMedium,
              color = BfcMutedText,
            )
          }
          val rows = filteredProducts.chunked(resp.productGridColumns)
          items(rows.size, key = { "listing_row_${selectedCategory?.name}_$it" }) { rowIdx ->
            Row(
              modifier = Modifier.fillMaxWidth(),
              horizontalArrangement = Arrangement.spacedBy(resp.gridSpacing),
            ) {
              rows[rowIdx].forEach { product ->
                BfcProductCard(
                  product = product,
                  onOpenDetail = { onProductClick(product) },
                  onQuickAdd = { onQuickAddProduct(product) },
                  modifier = Modifier.weight(1f),
                )
              }
              repeat(resp.productGridColumns - rows[rowIdx].size) {
                Spacer(Modifier.weight(1f))
              }
            }
          }
        }
      }
    }
  }
}

@Composable
fun ProductDetailScreen(
  product: Product,
  cartCount: Int,
  onBack: () -> Unit,
  onCartClick: () -> Unit,
  onAddToCart: (Product, ProductSizeOption, Int) -> Unit,
  onAddVariantToCart: (Product, com.example.domain.model.ProductVariantOption, Int) -> Unit = { _, _, _ -> },
  allProducts: List<Product> = emptyList(),
  categoryRelationships: List<CategoryRelationshipRule> = emptyList(),
  galleryConfig: ProductGalleryStyleConfig = ProductGalleryStyleConfig(),
  otherProducts: List<Product> = emptyList(),
  onProductClick: (Product) -> Unit = {},
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()
  val activeSizes = remember(product.id, product.isHalfActive, product.isFullActive, product.halfPricePkr, product.fullPricePkr) {
    listOfNotNull(
      ProductSizeOption.HALF.takeIf { product.isHalfActive && product.activeHalfPricePkr != null },
      ProductSizeOption.FULL.takeIf { product.isFullActive && product.activeFullPricePkr != null },
    )
  }
  var selectedSize by remember(product.id, activeSizes) {
    mutableStateOf(activeSizes.firstOrNull() ?: product.defaultSize)
  }
  var selectedVariantId by remember(product.id, product.activeVariants) {
    mutableStateOf(product.activeVariants.firstOrNull()?.variantId)
  }
  val selectedVariant = product.activeVariants.firstOrNull { it.variantId == selectedVariantId }
    ?: product.activeVariants.firstOrNull()
  var quantity by remember(product.id) { mutableIntStateOf(1) }

  val unitPrice = if (product.hasActiveVariants && selectedVariant != null) {
    selectedVariant.customerPriceIntPkr
  } else {
    product.priceForSize(selectedSize)
  }
  val totalPrice = unitPrice * quantity

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcWhite),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(
      title = product.categoryId.title,
      onBack = onBack,
      trailingContent = { BfcCartIconButton(cartCount = cartCount, onClick = onCartClick) },
    )

    val relatedSections = remember(product.id, allProducts, categoryRelationships, galleryConfig.sameCategoryMaxItems) {
      RelatedProductsSelector.buildSections(
        currentProduct = product,
        allProducts = allProducts,
        relationships = categoryRelationships,
        sameCategoryLimit = galleryConfig.sameCategoryMaxItems,
      ).ifEmpty {
        if (otherProducts.isNotEmpty()) {
          listOf(
            com.example.domain.model.RelatedCategorySection(
              key = "legacy_other",
              title = "Other Products",
              categoryId = product.categoryId,
              products = otherProducts,
            )
          )
        } else emptyList()
      }
    }

    LazyColumn(
      modifier = Modifier
        .weight(1f)
        .fillMaxWidth()
        .then(
          if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp)
          else Modifier
        )
        .testTag("product_detail_lazy_column"),
      contentPadding = PaddingValues(bottom = 24.dp),
    ) {
      // Configurable Featured Product Image Gallery
      item {
        ProductImageGallery(
          images = product.resolvedGalleryImages,
          fallbackResId = product.visualKind.drawableRes,
          productName = product.name,
          styleConfig = galleryConfig,
          discountPercent = product.discountPercent,
          badgeLabel = product.badgeLabel,
          isAvailable = product.isAvailable,
          modifier = Modifier.padding(horizontal = resp.horizontalPadding, vertical = 6.dp),
        )
      }

      // Details content
      item {
        Column(
          modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = resp.horizontalPadding, vertical = 12.dp),
          verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
          Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
              Text(
                text = product.name,
                style = MaterialTheme.typography.headlineLarge,
                color = BfcCharcoal,
                modifier = Modifier.weight(1f),
              )
              if (product.isAvailable) {
                Row(
                  verticalAlignment = Alignment.CenterVertically,
                  horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                  Icon(
                    imageVector = Icons.Filled.CheckCircle,
                    contentDescription = null,
                    tint = BfcSuccess,
                    modifier = Modifier.size(16.dp),
                  )
                  Text("Available", style = MaterialTheme.typography.labelSmall, color = BfcSuccess)
                }
              }
            }

            Row(
              horizontalArrangement = Arrangement.spacedBy(14.dp),
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Icon(Icons.Filled.Star, contentDescription = null, tint = BfcGold, modifier = Modifier.size(16.dp))
                Text("${product.rating}", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal)
              }
              Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Icon(Icons.Filled.AccessTime, contentDescription = null, tint = BfcMutedText, modifier = Modifier.size(16.dp))
                Text(product.prepMinutes, style = MaterialTheme.typography.bodyMedium, color = BfcMutedText)
              }
              if (product.spiceLevel > 0) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                  repeat(product.spiceLevel) {
                    Icon(
                      Icons.Filled.LocalFireDepartment,
                      contentDescription = null,
                      tint = BfcOrange,
                      modifier = Modifier.size(15.dp),
                    )
                  }
                  Text(
                    if (product.spiceLevel == 2) "Spicy" else "Mild Spice",
                    style = MaterialTheme.typography.bodySmall,
                    color = BfcOrange,
                  )
                }
              }
            }

            Text(
              text = product.description,
              style = MaterialTheme.typography.bodyLarge,
              color = BfcMutedText,
            )
          }

          // Multi-Variant, Half/Full, or Single Fixed Pricing Selector
          if (product.hasActiveVariants) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
              Text(
                text = "Select Option",
                style = MaterialTheme.typography.titleLarge,
                color = BfcCharcoal,
              )
              product.activeVariants.forEach { variant ->
                val isSelected = selectedVariant?.variantId == variant.variantId
                Surface(
                  shape = RoundedCornerShape(14.dp),
                  color = if (isSelected) BfcRed else BfcWhite,
                  border = BorderStroke(
                    width = if (isSelected) 0.dp else 1.5.dp,
                    color = if (isSelected) BfcRed else BfcBorder,
                  ),
                  shadowElevation = if (isSelected) 3.dp else 0.dp,
                  modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .clickable { selectedVariantId = variant.variantId }
                    .testTag("variant_option_${variant.variantId}"),
                ) {
                  Row(
                    modifier = Modifier.padding(vertical = 14.dp, horizontal = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                  ) {
                    Column(
                      modifier = Modifier.weight(1f),
                      verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                      Text(
                        text = variant.displayName,
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                        color = if (isSelected) BfcWhite else BfcCharcoal,
                      )
                      if (!variant.sizeMeasurement.isNullOrBlank()) {
                        Text(
                          text = variant.sizeMeasurement,
                          style = MaterialTheme.typography.labelMedium,
                          color = if (isSelected) BfcWhite.copy(alpha = 0.9f) else BfcMutedText,
                        )
                      }
                      if (!variant.description.isNullOrBlank()) {
                        Text(
                          text = variant.description,
                          style = MaterialTheme.typography.bodySmall,
                          color = if (isSelected) BfcWhite.copy(alpha = 0.85f) else BfcMutedText,
                        )
                      }
                    }
                    Spacer(Modifier.width(12.dp))
                    Text(
                      text = com.example.domain.model.PricingCalculator.formatPkr(variant.customerPricePkr),
                      style = MaterialTheme.typography.titleLarge,
                      fontWeight = FontWeight.Bold,
                      color = if (isSelected) BfcWhite else BfcRed,
                    )
                  }
                }
              }
            }
          } else if (product.supportsHalfAndFull && activeSizes.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
              Text(
                text = "Select Size",
                style = MaterialTheme.typography.titleLarge,
                color = BfcCharcoal,
              )
              Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
              ) {
                activeSizes.forEach { size ->
                  val isSelected = selectedSize == size
                  val price = product.priceForSize(size)
                  Surface(
                    shape = RoundedCornerShape(14.dp),
                    color = if (isSelected) BfcRed else BfcWhite,
                    border = BorderStroke(
                      width = if (isSelected) 0.dp else 1.5.dp,
                      color = if (isSelected) BfcRed else BfcBorder,
                    ),
                    shadowElevation = if (isSelected) 3.dp else 0.dp,
                    modifier = Modifier
                      .weight(1f)
                      .clip(RoundedCornerShape(14.dp))
                      .clickable { selectedSize = size }
                      .testTag("size_option_${size.name.lowercase()}"),
                  ) {
                    Column(
                      modifier = Modifier.padding(vertical = 14.dp, horizontal = 12.dp),
                      horizontalAlignment = Alignment.CenterHorizontally,
                      verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                      Text(
                        text = product.labelForSize(size),
                        style = MaterialTheme.typography.titleMedium,
                        fontWeight = FontWeight.Bold,
                        color = if (isSelected) BfcWhite else BfcCharcoal,
                      )
                      Text(
                        text = formatPkr(price),
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.Bold,
                        color = if (isSelected) BfcWhite else BfcRed,
                      )
                      Text(
                        text = size.shortHint,
                        style = MaterialTheme.typography.labelSmall,
                        color = if (isSelected) BfcWhite.copy(alpha = 0.85f) else BfcMutedText,
                        maxLines = 1,
                      )
                    }
                  }
                }
              }
            }
          } else {
            // Single standard size price readout
            Row(
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(10.dp),
              modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(14.dp))
                .background(BfcRedSoft)
                .border(1.dp, BfcRed.copy(alpha = 0.18f), RoundedCornerShape(14.dp))
                .padding(horizontal = 16.dp, vertical = 12.dp),
            ) {
              Text("Price:", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal)
              Text(
                text = formatPkr(unitPrice),
                style = MaterialTheme.typography.headlineSmall,
                color = BfcRed,
                fontWeight = FontWeight.Bold,
              )
              if (product.originalPricePkr != null) {
                Text(
                  text = formatPkr(product.originalPricePkr),
                  style = MaterialTheme.typography.bodyMedium,
                  color = BfcMutedText,
                  textDecoration = TextDecoration.LineThrough,
                )
              }
            }
          }

          // Quantity Stepper
          Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
          ) {
            Text(
              text = "Quantity",
              style = MaterialTheme.typography.titleLarge,
              color = BfcCharcoal,
            )
            BfcQuantityStepper(
              quantity = quantity,
              onDecrement = { if (quantity > 1) quantity-- },
              onIncrement = { quantity++ },
            )
          }
        }
      }

      items(relatedSections, key = { "rel_sec_${it.key}" }) { section ->
        Column(
          modifier = Modifier
            .fillMaxWidth()
            .padding(top = 16.dp)
            .testTag("other_products_section"),
        ) {
          HorizontalDivider(color = BfcBorder.copy(alpha = 0.8f), thickness = 1.dp)
          Row(
            modifier = Modifier
              .fillMaxWidth()
              .padding(horizontal = resp.horizontalPadding, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
          ) {
            Text(
              text = section.title,
              style = MaterialTheme.typography.titleMedium,
              fontWeight = FontWeight.Bold,
              color = BfcCharcoal,
              modifier = Modifier.testTag("related_section_header_${section.categoryId.name.lowercase()}"),
            )
            Text(
              text = "Swipe to explore",
              style = MaterialTheme.typography.labelSmall,
              color = BfcMutedText,
            )
          }
          LazyRow(
            contentPadding = PaddingValues(horizontal = resp.horizontalPadding),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier
              .fillMaxWidth()
              .testTag("other_products_scroller"),
          ) {
            items(section.products, key = { it.id }) { item ->
              Surface(
                shape = RoundedCornerShape(14.dp),
                color = BfcWhite,
                border = BorderStroke(1.dp, BfcBorder.copy(alpha = 0.85f)),
                shadowElevation = 1.dp,
                modifier = Modifier
                  .width(135.dp)
                  .clip(RoundedCornerShape(14.dp))
                  .clickable { onProductClick(item) }
                  .testTag("other_product_box_${item.id}"),
              ) {
                Column {
                  Box(
                    modifier = Modifier
                      .fillMaxWidth()
                      .height(88.dp)
                      .clip(RoundedCornerShape(topStart = 14.dp, topEnd = 14.dp)),
                  ) {
                    BfcFoodPhoto(
                      imageUrl = item.primaryImageUrl,
                      fallbackResId = item.visualKind.drawableRes,
                      contentDescription = item.name,
                      targetSizePx = 300,
                      modifier = Modifier.fillMaxSize(),
                    )
                    val itemDisc = item.discountPercent
                    if (itemDisc != null && itemDisc > 0) {
                      Box(
                        modifier = Modifier
                          .align(Alignment.TopStart)
                          .padding(6.dp)
                          .clip(RoundedCornerShape(6.dp))
                          .background(BfcRed)
                          .padding(horizontal = 6.dp, vertical = 2.dp),
                      ) {
                        Text(
                          text = "-$itemDisc%",
                          style = MaterialTheme.typography.labelSmall,
                          color = BfcWhite,
                          fontWeight = FontWeight.Bold,
                        )
                      }
                    }
                  }
                  Column(
                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                  ) {
                    Text(
                      text = item.name,
                      style = MaterialTheme.typography.labelMedium,
                      fontWeight = FontWeight.Bold,
                      color = BfcCharcoal,
                      maxLines = 1,
                      overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                      text = if (item.hasMultipleCustomerOptions) {
                        "From ${formatPkr(item.startingPricePkr)}"
                      } else {
                        formatPkr(item.startingPricePkr)
                      },
                      style = MaterialTheme.typography.labelSmall,
                      fontWeight = FontWeight.Bold,
                      color = BfcRed,
                      maxLines = 1,
                      overflow = TextOverflow.Ellipsis,
                    )
                  }
                }
              }
            }
          }
        }
      }
    }

    // Sticky bottom Add to Cart bar
    Surface(
      color = BfcWhite,
      shadowElevation = 10.dp,
      modifier = Modifier.fillMaxWidth(),
    ) {
      Row(
        modifier = Modifier
          .fillMaxWidth()
          .navigationBarsPadding()
          .padding(horizontal = resp.horizontalPadding, vertical = 8.dp)
          .then(
            if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp)
            else Modifier
          ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
      ) {
        Column {
          Text("Total", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
          Text(
            text = formatPkr(totalPrice),
            style = MaterialTheme.typography.headlineSmall,
            color = BfcRed,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.testTag("product_detail_total"),
          )
        }
        BfcPrimaryButton(
          text = "Add to Cart",
          onClick = {
            if (product.hasActiveVariants && selectedVariant != null) {
              onAddVariantToCart(product, selectedVariant, quantity)
            } else {
              onAddToCart(product, selectedSize, quantity)
            }
          },
          modifier = Modifier.weight(1f),
          testTag = "add_to_cart_button",
        )
      }
    }
  }
}
