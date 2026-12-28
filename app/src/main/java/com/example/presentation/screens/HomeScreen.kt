package com.example.presentation.screens

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.collectIsDraggedAsState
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.LocalBar
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.domain.model.CategoryId
import com.example.domain.model.FoodCategory
import com.example.domain.model.PktAvailabilityHelper
import com.example.domain.model.Product
import com.example.domain.model.SpecialOffer
import com.example.domain.model.formatPkr
import com.example.presentation.components.BfcCartIconButton
import com.example.presentation.components.BfcCompactCategoryChip
import com.example.presentation.components.BfcDemoTag
import com.example.presentation.components.BfcDiscountBadge
import com.example.presentation.components.BfcFoodPhoto
import com.example.presentation.components.BfcProductCard
import com.example.presentation.components.BfcSectionHeader
import com.example.presentation.state.BfcUiState
import com.example.ui.theme.BarlowCondensedFamily
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcGold
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcWhite
import com.example.ui.theme.currentResponsive
import kotlinx.coroutines.delay
import kotlin.math.absoluteValue

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun HomeScreen(
  uiState: BfcUiState,
  onLocationClick: () -> Unit,
  onNotificationsClick: () -> Unit,
  onCartClick: () -> Unit,
  onSearchClick: () -> Unit,
  onCategoryClick: (CategoryId) -> Unit,
  onSeeAllCategories: () -> Unit,
  onSeeAllOffers: () -> Unit,
  onSeeAllProducts: () -> Unit,
  onOfferClick: (SpecialOffer) -> Unit,
  onProductClick: (Product) -> Unit,
  onQuickAddProduct: (Product) -> Unit,
  onDealClick: (String) -> Unit = {},
  onRetryPromotions: () -> Unit = {},
  modifier: Modifier = Modifier,
  listState: LazyListState = rememberLazyListState(),
) {
  val resp = currentResponsive()
  val foodProducts = remember(uiState.products) { uiState.products.filter { it.categoryId != CategoryId.DRINKS } }
  val drinkProducts = remember(uiState.products) { uiState.products.filter { it.categoryId == CategoryId.DRINKS } }
  val foodFilterCategories = remember { CategoryId.entries.filter { it != CategoryId.DRINKS } }

  val popular = remember(foodProducts) { foodProducts.filter { it.isPopular }.take(4) }
  val bestSellers = remember(foodProducts) { foodProducts.filter { it.isBestSeller }.take(4) }
  val recommended = remember(foodProducts) { foodProducts.filter { it.isRecommended } }
  var quickFilterCategory by remember { mutableStateOf<CategoryId?>(null) }

  val filteredOtherFood = remember(foodProducts, quickFilterCategory) {
    if (quickFilterCategory == null) foodProducts
    else foodProducts.filter { it.categoryId == quickFilterCategory }
  }

  var headerRevealed by remember { mutableStateOf(false) }
  LaunchedEffect(Unit) { headerRevealed = true }

  Box(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground),
    contentAlignment = Alignment.TopCenter,
  ) {
    LazyColumn(
      state = listState,
      modifier = Modifier
        .fillMaxSize()
        .then(
          if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = resp.contentMaxWidth)
          else Modifier
        ),
      contentPadding = PaddingValues(bottom = 18.dp),
    ) {
      // 1. Compact Collapsing Header (50dp height excluding status bar)
      item(key = "location_header") {
        Surface(color = BfcWhite, modifier = Modifier.fillMaxWidth()) {
          Row(
            modifier = Modifier
              .fillMaxWidth()
              .height(50.dp)
              .padding(start = resp.horizontalPadding, end = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
          ) {
            // Compact BFC brand identity on left
            Row(
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(7.dp),
              modifier = Modifier.weight(1f),
            ) {
              Box(
                modifier = Modifier
                  .clip(RoundedCornerShape(8.dp))
                  .background(BfcRed)
                  .padding(horizontal = 8.dp, vertical = 4.dp),
                contentAlignment = Alignment.Center,
              ) {
                Text(
                  text = "BFC",
                  fontFamily = BarlowCondensedFamily,
                  fontWeight = FontWeight.Bold,
                  fontStyle = FontStyle.Italic,
                  fontSize = 17.sp,
                  lineHeight = 17.sp,
                  color = BfcWhite,
                )
              }
              Text(
                text = "BFCpak.com",
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
                color = BfcCharcoal,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
              )
            }

            // Attractive icon-only Location button (48dp touch target, circular tinted visual)
            Box(
              modifier = Modifier
                .minimumInteractiveComponentSize()
                .clip(CircleShape)
                .clickable(onClick = onLocationClick)
                .testTag("location_selector"),
              contentAlignment = Alignment.Center,
            ) {
              Box(
                modifier = Modifier
                  .size(36.dp)
                  .clip(CircleShape)
                  .background(Color(0xFFFFECEE)),
                contentAlignment = Alignment.Center,
              ) {
                Icon(
                  imageVector = Icons.Filled.LocationOn,
                  contentDescription = "Change delivery location (${uiState.selectedLocation})",
                  tint = BfcRed,
                  modifier = Modifier.size(19.dp),
                )
                Box(
                  modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(6.dp)
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(BfcSuccess),
                )
              }
            }

            IconButton(
              onClick = onNotificationsClick,
              modifier = Modifier.testTag("notifications_button"),
            ) {
              BadgedBox(
                badge = {
                  if (uiState.unreadNotificationCount > 0) {
                    Badge(containerColor = BfcRed, contentColor = BfcWhite) {
                      Text(uiState.unreadNotificationCount.toString(), fontSize = 9.sp)
                    }
                  }
                }
              ) {
                Icon(
                  imageVector = Icons.Filled.Notifications,
                  contentDescription = "Notifications",
                  tint = BfcCharcoal,
                  modifier = Modifier.size(21.dp),
                )
              }
            }

            BfcCartIconButton(
              cartCount = uiState.totalCartCount,
              onClick = onCartClick,
            )
          }
        }
      }

      // 2. Compact Sticky Search Bar (44dp bar inside 52dp strip)
      stickyHeader(key = "sticky_search") {
        Surface(color = BfcWhite, shadowElevation = 1.dp, modifier = Modifier.fillMaxWidth()) {
          Box(
            modifier = Modifier
              .fillMaxWidth()
              .padding(horizontal = resp.horizontalPadding, vertical = 4.dp),
          ) {
            Surface(
              shape = RoundedCornerShape(12.dp),
              color = BfcBackground,
              border = BorderStroke(1.dp, BfcBorder),
              modifier = Modifier
                .fillMaxWidth()
                .height(44.dp)
                .clip(RoundedCornerShape(12.dp))
                .clickable(onClick = onSearchClick)
                .testTag("home_search_bar"),
            ) {
              Row(
                modifier = Modifier.padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
              ) {
                Icon(
                  imageVector = Icons.Filled.Search,
                  contentDescription = null,
                  tint = BfcMutedText,
                  modifier = Modifier.size(18.dp),
                )
                Text(
                  text = "Search pizza, zinger, rolls, fries...",
                  style = MaterialTheme.typography.bodyMedium,
                  color = BfcMutedText,
                  maxLines = 1,
                  overflow = TextOverflow.Ellipsis,
                  modifier = Modifier.weight(1f),
                )
              }
            }
          }
        }
      }

      // 2.5 Public Service Availability Banner (when area kitchens are closed)
      val availability = uiState.serviceAvailability
      if (availability != null && !availability.isServiceAvailable) {
        item(key = "service_unavailable_banner") {
          Surface(
            shape = RoundedCornerShape(14.dp),
            color = Color(0xFFFFF3E0),
            border = BorderStroke(1.dp, Color(0xFFFF9800).copy(alpha = 0.5f)),
            modifier = Modifier
              .fillMaxWidth()
              .padding(horizontal = resp.horizontalPadding, vertical = 6.dp)
              .testTag("home_service_unavailable_banner"),
          ) {
            Row(
              modifier = Modifier.padding(12.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
              Icon(
                imageVector = Icons.Filled.AccessTime,
                contentDescription = "Service closed",
                tint = Color(0xFFE65100),
              )
              Column(modifier = Modifier.weight(1f)) {
                Text(
                  text = "Kitchens Currently Closed",
                  style = MaterialTheme.typography.titleSmall,
                  color = Color(0xFFE65100),
                  fontWeight = FontWeight.Bold,
                )
                Text(
                  text = availability.message.ifBlank { "No BFC partner kitchens are accepting orders in your area right now." },
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcCharcoal,
                )
                if (!availability.nextAvailableAt.isNullOrBlank()) {
                  Text(
                    text = "Next opening: ${PktAvailabilityHelper.formatPktTimestamp(availability.nextAvailableAt)}",
                    style = MaterialTheme.typography.labelMedium,
                    color = Color(0xFFE65100),
                    fontWeight = FontWeight.SemiBold,
                  )
                }
              }
            }
          }
        }
      }

      // 3. Special Offers Auto-Sliding Carousel (promoted directly beneath search!)
      item(key = "special_offers_carousel") {
        Spacer(Modifier.height(8.dp))
        AnimatedVisibility(
          visible = headerRevealed,
          enter = fadeIn(tween(300)) + slideInVertically(tween(300)) { 18 },
          exit = fadeOut(),
        ) {
          Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(
              modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = resp.horizontalPadding),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.SpaceBetween,
            ) {
              Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp),
              ) {
                Icon(
                  imageVector = Icons.Filled.LocalFireDepartment,
                  contentDescription = null,
                  tint = BfcRed,
                  modifier = Modifier.size(18.dp),
                )
                Text(
                  text = "Special Offers",
                  style = MaterialTheme.typography.titleLarge,
                  color = BfcCharcoal,
                )
              }
              Box(
                modifier = Modifier
                  .minimumInteractiveComponentSize()
                  .clip(RoundedCornerShape(8.dp))
                  .clickable(onClick = onSeeAllOffers)
                  .padding(horizontal = 6.dp, vertical = 2.dp),
                contentAlignment = Alignment.Center,
              ) {
                Text(
                  text = "See All >",
                  style = MaterialTheme.typography.labelMedium,
                  color = BfcRed,
                  fontWeight = FontWeight.Bold,
                )
              }
            }

            when {
              uiState.locationPromotions.isNotEmpty() -> {
                DynamicPromotionsCarousel(
                  deals = uiState.locationPromotions,
                  horizontalPadding = resp.horizontalPadding,
                  onDealClick = onDealClick,
                )
              }
              uiState.isSupabaseLive && uiState.isLoadingPromotions -> {
                Surface(
                  shape = RoundedCornerShape(18.dp),
                  color = BfcWhite,
                  border = BorderStroke(1.dp, BfcBorder),
                  modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = resp.horizontalPadding)
                    .height(148.dp)
                    .testTag("home_promotions_loading"),
                ) {
                  Box(contentAlignment = Alignment.Center) {
                    androidx.compose.material3.CircularProgressIndicator(color = BfcRed)
                  }
                }
              }
              uiState.isSupabaseLive && uiState.promotionsError != null -> {
                Surface(
                  shape = RoundedCornerShape(18.dp),
                  color = BfcWhite,
                  border = BorderStroke(1.dp, BfcBorder),
                  modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = resp.horizontalPadding)
                    .testTag("home_promotions_error"),
                ) {
                  Row(
                    modifier = Modifier.padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                  ) {
                    Text(
                      text = uiState.promotionsError,
                      style = MaterialTheme.typography.bodySmall,
                      color = BfcMutedText,
                      modifier = Modifier.weight(1f),
                    )
                    androidx.compose.material3.TextButton(
                      onClick = onRetryPromotions,
                      modifier = Modifier.height(48.dp),
                    ) {
                      Text("Retry", color = BfcRed, fontWeight = FontWeight.Bold)
                    }
                  }
                }
              }
              uiState.isSupabaseLive -> {
                Surface(
                  shape = RoundedCornerShape(18.dp),
                  color = BfcWhite,
                  border = BorderStroke(1.dp, BfcBorder),
                  modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = resp.horizontalPadding)
                    .testTag("home_promotions_empty"),
                ) {
                  Column(
                    modifier = Modifier.padding(16.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                  ) {
                    Text(
                      text = "No active deals in ${uiState.selectedLocation} right now.",
                      style = MaterialTheme.typography.bodyMedium,
                      color = BfcCharcoal,
                      fontWeight = FontWeight.SemiBold,
                    )
                    Text(
                      text = "Check back soon or switch delivery area.",
                      style = MaterialTheme.typography.bodySmall,
                      color = BfcMutedText,
                    )
                  }
                }
              }
              else -> {
                AutoSlidingOffersCarousel(
                  offers = uiState.specialOffers.take(3),
                  horizontalPadding = resp.horizontalPadding,
                  isTabletOrLarger = resp.isTabletOrLarger,
                  onOfferClick = onOfferClick,
                )
              }
            }
          }
        }
      }

      // Subtle compact demo indicator strip tucked neatly under carousel
      item(key = "demo_tag_row") {
        Row(
          modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = resp.horizontalPadding, vertical = 6.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.SpaceBetween,
        ) {
          BfcDemoTag()
          Text(
            text = "No login needed to browse",
            style = MaterialTheme.typography.labelSmall,
            color = BfcMutedText,
            maxLines = 1,
          )
        }
      }

      // 4. Compact Food Categories Row
      item(key = "categories_row") {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
          BfcSectionHeader(
            title = "Categories",
            actionLabel = "See All",
            onAction = onSeeAllCategories,
            modifier = Modifier.padding(horizontal = resp.horizontalPadding),
          )
          LazyRow(
            contentPadding = PaddingValues(horizontal = resp.horizontalPadding),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
          ) {
            items(uiState.categories, key = { it.id.name }) { category ->
              CategoryAvatarTile(
                category = category,
                onClick = { onCategoryClick(category.id) },
              )
            }
          }
        }
        Spacer(Modifier.height(10.dp))
      }

      // 5. Popular Products (Adaptive Grid — 2-col phone, 3/4-col tablet)
      item(key = "popular_header") {
        BfcSectionHeader(
          title = "Popular Products",
          actionLabel = "See All",
          onAction = onSeeAllProducts,
          modifier = Modifier.padding(horizontal = resp.horizontalPadding),
        )
      }
      val popularRows = popular.chunked(resp.productGridColumns)
      items(popularRows.size, key = { "pop_row_$it" }) { rowIdx ->
        ProductGridRow(
          products = popularRows[rowIdx],
          columns = resp.productGridColumns,
          horizontalPadding = resp.horizontalPadding,
          gridSpacing = resp.gridSpacing,
          onProductClick = onProductClick,
          onQuickAdd = onQuickAddProduct,
        )
      }

      // 6. Best Sellers (Adaptive Grid)
      item(key = "bestsellers_header") {
        Spacer(Modifier.height(4.dp))
        BfcSectionHeader(
          title = "Best Sellers",
          actionLabel = "See All",
          onAction = onSeeAllProducts,
          modifier = Modifier.padding(horizontal = resp.horizontalPadding),
        )
      }
      val bestRows = bestSellers.chunked(resp.productGridColumns)
      items(bestRows.size, key = { "best_row_$it" }) { rowIdx ->
        ProductGridRow(
          products = bestRows[rowIdx],
          columns = resp.productGridColumns,
          horizontalPadding = resp.horizontalPadding,
          gridSpacing = resp.gridSpacing,
          onProductClick = onProductClick,
          onQuickAdd = onQuickAddProduct,
        )
      }

      // 7. Recommended Products (compact horizontal swipe showcase)
      item(key = "recommended_section") {
        Spacer(Modifier.height(4.dp))
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
          BfcSectionHeader(
            title = "Recommended for You",
            actionLabel = "See All",
            onAction = onSeeAllProducts,
            modifier = Modifier.padding(horizontal = resp.horizontalPadding),
          )
          LazyRow(
            contentPadding = PaddingValues(horizontal = resp.horizontalPadding),
            horizontalArrangement = Arrangement.spacedBy(resp.gridSpacing),
          ) {
            items(recommended, key = { "rec_${it.id}" }) { product ->
              BfcProductCard(
                product = product,
                onOpenDetail = { onProductClick(product) },
                onQuickAdd = { onQuickAddProduct(product) },
                modifier = Modifier.width(if (resp.isCompactWidth) 144.dp else 156.dp),
              )
            }
          }
        }
        Spacer(Modifier.height(8.dp))
      }

      // 6. Other Food Items (Sticky compact category filter strip — food only, Drinks dedicated at bottom!)
      stickyHeader(key = "more_products_sticky_filter") {
        Surface(color = BfcBackground, modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(top = 2.dp, bottom = 4.dp)) {
            BfcSectionHeader(
              title = "Other Food Items",
              actionLabel = "Filter",
              onAction = onSeeAllProducts,
              modifier = Modifier.padding(horizontal = resp.horizontalPadding),
            )
            LazyRow(
              contentPadding = PaddingValues(horizontal = resp.horizontalPadding),
              horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
              item {
                BfcCompactCategoryChip(
                  label = "All (${foodProducts.size})",
                  selected = quickFilterCategory == null,
                  onClick = { quickFilterCategory = null },
                )
              }
              items(foodFilterCategories, key = { it.name }) { cat ->
                BfcCompactCategoryChip(
                  label = cat.title,
                  selected = quickFilterCategory == cat,
                  onClick = { quickFilterCategory = cat },
                )
              }
            }
          }
        }
      }

      // Adaptive Multi-Column Food Grid
      val chunked = filteredOtherFood.chunked(resp.productGridColumns)
      items(chunked.size, key = { "grid_row_${quickFilterCategory?.name}_$it" }) { rowIndex ->
        ProductGridRow(
          products = chunked[rowIndex],
          columns = resp.productGridColumns,
          horizontalPadding = resp.horizontalPadding,
          gridSpacing = resp.gridSpacing,
          onProductClick = onProductClick,
          onQuickAdd = onQuickAddProduct,
        )
      }

      // 7. Dedicated Drinks & Beverages Horizontal Slider (VERY BOTTOM of Home Screen!)
      if (drinkProducts.isNotEmpty()) {
        item(key = "drinks_and_beverages_bottom") {
          Spacer(Modifier.height(10.dp))
          Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(
              modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = resp.horizontalPadding),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.SpaceBetween,
            ) {
              Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
              ) {
                Icon(
                  imageVector = Icons.Filled.LocalBar,
                  contentDescription = null,
                  tint = BfcRed,
                  modifier = Modifier.size(18.dp),
                )
                Text(
                  text = "Drinks & Beverages",
                  style = MaterialTheme.typography.titleLarge,
                  color = BfcCharcoal,
                )
              }
              Box(
                modifier = Modifier
                  .minimumInteractiveComponentSize()
                  .clip(RoundedCornerShape(8.dp))
                  .clickable { onCategoryClick(CategoryId.DRINKS) }
                  .padding(horizontal = 6.dp, vertical = 2.dp)
                  .testTag("drinks_see_all_button"),
                contentAlignment = Alignment.Center,
              ) {
                Text(
                  text = "See All >",
                  style = MaterialTheme.typography.labelMedium,
                  color = BfcRed,
                  fontWeight = FontWeight.Bold,
                )
              }
            }
            LazyRow(
              contentPadding = PaddingValues(horizontal = resp.horizontalPadding),
              horizontalArrangement = Arrangement.spacedBy(resp.gridSpacing),
              modifier = Modifier.testTag("drinks_horizontal_slider"),
            ) {
              items(drinkProducts, key = { "drink_${it.id}" }) { drink ->
                BfcProductCard(
                  product = drink,
                  onOpenDetail = { onProductClick(drink) },
                  onQuickAdd = { onQuickAddProduct(drink) },
                  modifier = Modifier.width(if (resp.isCompactWidth) 136.dp else 148.dp),
                )
              }
            }
          }
          Spacer(Modifier.height(6.dp))
        }
      }
    }
  }
}

@Composable
private fun ProductGridRow(
  products: List<Product>,
  columns: Int,
  horizontalPadding: Dp,
  gridSpacing: Dp,
  onProductClick: (Product) -> Unit,
  onQuickAdd: (Product) -> Unit,
) {
  Row(
    modifier = Modifier
      .fillMaxWidth()
      .padding(horizontal = horizontalPadding)
      .padding(bottom = gridSpacing),
    horizontalArrangement = Arrangement.spacedBy(gridSpacing),
  ) {
    products.forEach { product ->
      BfcProductCard(
        product = product,
        onOpenDetail = { onProductClick(product) },
        onQuickAdd = { onQuickAdd(product) },
        modifier = Modifier.weight(1f),
      )
    }
    repeat(columns - products.size) {
      Spacer(Modifier.weight(1f))
    }
  }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun AutoSlidingOffersCarousel(
  offers: List<SpecialOffer>,
  horizontalPadding: Dp,
  isTabletOrLarger: Boolean,
  onOfferClick: (SpecialOffer) -> Unit,
) {
  if (offers.isEmpty()) return
  val pagerState = rememberPagerState(pageCount = { offers.size })
  val isDragged by pagerState.interactionSource.collectIsDraggedAsState()

  // Auto-advance every 4.5s, pausing while user drags
  LaunchedEffect(pagerState, isDragged, offers.size) {
    if (!isDragged && offers.size > 1) {
      while (true) {
        delay(4500)
        val next = (pagerState.currentPage + 1) % offers.size
        pagerState.animateScrollToPage(
          page = next,
          animationSpec = tween(durationMillis = 460),
        )
      }
    }
  }

  Column(
    verticalArrangement = Arrangement.spacedBy(6.dp),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    HorizontalPager(
      state = pagerState,
      contentPadding = PaddingValues(horizontal = horizontalPadding),
      pageSpacing = 10.dp,
      modifier = Modifier.fillMaxWidth(),
    ) { page ->
      val offer = offers[page]
      val pageOffset = ((pagerState.currentPage - page) + pagerState.currentPageOffsetFraction).absoluteValue
      val scale = 0.97f + (1f - pageOffset.coerceIn(0f, 1f)) * 0.03f

      Surface(
        shape = RoundedCornerShape(18.dp),
        shadowElevation = 2.dp,
        modifier = Modifier
          .fillMaxWidth()
          .aspectRatio(if (isTabletOrLarger) 2.5f else 16f / 8.5f)
          .graphicsLayer {
            scaleX = scale
            scaleY = scale
          }
          .clip(RoundedCornerShape(18.dp))
          .clickable { onOfferClick(offer) }
          .testTag("hero_promo_banner_${offer.id}"),
      ) {
        Box(modifier = Modifier.fillMaxSize()) {
          BfcFoodPhoto(
            resId = offer.bannerResId,
            contentDescription = offer.title,
            modifier = Modifier.matchParentSize(),
          )
          Box(
            modifier = Modifier
              .matchParentSize()
              .background(
                Brush.horizontalGradient(
                  colorStops = arrayOf(
                    0.0f to Color(0xEB7E0D18),
                    0.48f to Color(0xC7991522),
                    0.76f to Color(0x381A1A1A),
                    1.0f to Color.Transparent,
                  )
                )
              )
          )
          Column(
            modifier = Modifier
              .align(Alignment.CenterStart)
              .fillMaxWidth(0.68f)
              .padding(horizontal = 13.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(3.dp),
          ) {
            Row(
              horizontalArrangement = Arrangement.spacedBy(5.dp),
              verticalAlignment = Alignment.CenterVertically,
            ) {
              BfcDiscountBadge(
                text = if (offer.discountPercent > 0) "${offer.discountPercent}% OFF" else offer.highlightBadge,
                containerColor = BfcGold,
                contentColor = BfcCharcoal,
              )
              if (offer.savingsPkr > 0) {
                BfcDiscountBadge(
                  text = "Save ${formatPkr(offer.savingsPkr)}",
                  containerColor = BfcSuccess,
                  contentColor = BfcWhite,
                )
              }
            }
            Text(
              text = offer.title,
              style = MaterialTheme.typography.titleLarge,
              fontWeight = FontWeight.ExtraBold,
              color = BfcWhite,
              maxLines = 2,
              overflow = TextOverflow.Ellipsis,
            )
            Row(
              verticalAlignment = Alignment.Bottom,
              horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
              Text(
                text = formatPkr(offer.discountedPricePkr),
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.ExtraBold,
                color = BfcGold,
              )
              Text(
                text = formatPkr(offer.originalPricePkr),
                style = MaterialTheme.typography.labelSmall,
                color = BfcWhite.copy(alpha = 0.8f),
                textDecoration = TextDecoration.LineThrough,
              )
            }
            Text(
              text = offer.expiryLabel,
              style = MaterialTheme.typography.labelSmall,
              color = BfcWhite.copy(alpha = 0.9f),
              maxLines = 1,
            )
            Spacer(Modifier.height(1.dp))
            Surface(
              shape = RoundedCornerShape(999.dp),
              color = BfcWhite,
            ) {
              Row(
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
              ) {
                Text(
                  text = "Order Now",
                  style = MaterialTheme.typography.labelSmall,
                  fontWeight = FontWeight.Bold,
                  color = BfcRed,
                )
                Icon(
                  imageVector = Icons.AutoMirrored.Filled.ArrowForward,
                  contentDescription = null,
                  tint = BfcRed,
                  modifier = Modifier.size(12.dp),
                )
              }
            }
          }
        }
      }
    }

    Row(
      horizontalArrangement = Arrangement.spacedBy(5.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      repeat(offers.size) { index ->
        val selected = pagerState.currentPage == index
        val dotWidth by animateDpAsState(
          targetValue = if (selected) 18.dp else 6.dp,
          animationSpec = tween(220),
          label = "dot_width",
        )
        Box(
          modifier = Modifier
            .height(6.dp)
            .width(dotWidth)
            .clip(CircleShape)
            .background(if (selected) BfcRed else BfcBorder),
        )
      }
    }
  }
}

@Composable
private fun CategoryAvatarTile(
  category: FoodCategory,
  onClick: () -> Unit,
) {
  Column(
    modifier = Modifier
      .width(64.dp)
      .clip(RoundedCornerShape(12.dp))
      .clickable(onClick = onClick)
      .padding(vertical = 2.dp)
      .testTag("home_category_${category.id.name.lowercase()}"),
    horizontalAlignment = Alignment.CenterHorizontally,
    verticalArrangement = Arrangement.spacedBy(4.dp),
  ) {
    Surface(
      shape = CircleShape,
      color = BfcWhite,
      shadowElevation = 1.dp,
      border = BorderStroke(1.dp, BfcBorder),
      modifier = Modifier.size(52.dp),
    ) {
      BfcFoodPhoto(
        resId = category.visualKind.drawableRes,
        contentDescription = category.name,
        modifier = Modifier
          .fillMaxSize()
          .clip(CircleShape),
      )
    }
    Text(
      text = category.name,
      style = MaterialTheme.typography.labelSmall,
      color = BfcCharcoal,
      maxLines = 1,
      overflow = TextOverflow.Ellipsis,
    )
  }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun DynamicPromotionsCarousel(
  deals: List<com.example.domain.model.LocationPromotionDeal>,
  horizontalPadding: androidx.compose.ui.unit.Dp,
  onDealClick: (String) -> Unit,
) {
  val pagerState = rememberPagerState(pageCount = { deals.size })
  LaunchedEffect(deals.size) {
    if (deals.size > 1) {
      while (true) {
        delay(4500L)
        pagerState.animateScrollToPage((pagerState.currentPage + 1) % deals.size)
      }
    }
  }
  Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    HorizontalPager(
      state = pagerState,
      contentPadding = PaddingValues(horizontal = horizontalPadding),
      pageSpacing = 12.dp,
      modifier = Modifier.fillMaxWidth().testTag("home_dynamic_promotions_slider"),
    ) { page ->
      val deal = deals[page]
      Surface(
        shape = RoundedCornerShape(18.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, BfcBorder),
        modifier = Modifier
          .fillMaxWidth()
          .height(156.dp)
          .clip(RoundedCornerShape(18.dp))
          .clickable { onDealClick(deal.dealId) }
          .testTag("promo_deal_slide_${deal.dealId}"),
      ) {
        Box(modifier = Modifier.fillMaxSize()) {
          coil.compose.AsyncImage(
            model = deal.coverImageUrl ?: com.example.R.drawable.img_deal_hero_banner,
            placeholder = androidx.compose.ui.res.painterResource(com.example.R.drawable.img_deal_hero_banner),
            error = androidx.compose.ui.res.painterResource(com.example.R.drawable.img_deal_hero_banner),
            contentDescription = deal.title,
            contentScale = androidx.compose.ui.layout.ContentScale.Crop,
            modifier = Modifier.fillMaxSize(),
          )
          Box(
            modifier = Modifier
              .fillMaxSize()
              .background(
                Brush.horizontalGradient(
                  colors = listOf(Color(0xDD1A1A1A), Color(0x661A1A1A), Color.Transparent),
                ),
              ),
          )
          Column(
            modifier = Modifier
              .align(Alignment.CenterStart)
              .padding(16.dp)
              .fillMaxWidth(0.72f),
            verticalArrangement = Arrangement.spacedBy(4.dp),
          ) {
            Surface(shape = RoundedCornerShape(8.dp), color = BfcRed) {
              Text(
                text = deal.badgeLabel,
                style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
                color = BfcWhite,
                modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
              )
            }
            Text(
              text = deal.title,
              style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.ExtraBold),
              color = BfcWhite,
              maxLines = 2,
              overflow = TextOverflow.Ellipsis,
            )
            Text(
              text = "${com.example.domain.model.PricingCalculator.formatPkr(deal.customerDealPricePkr)} • ${deal.merchantDisplayLabel}",
              style = MaterialTheme.typography.labelMedium,
              color = Color(0xFFF3F4F6),
              maxLines = 1,
              overflow = TextOverflow.Ellipsis,
            )
          }
        }
      }
    }
    if (deals.size > 1) {
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.Center,
      ) {
        repeat(deals.size) { idx ->
          val active = pagerState.currentPage == idx
          Box(
            modifier = Modifier
              .padding(horizontal = 3.dp)
              .height(6.dp)
              .width(if (active) 18.dp else 6.dp)
              .clip(CircleShape)
              .background(if (active) BfcRed else BfcBorder),
          )
        }
      }
    }
  }
}
