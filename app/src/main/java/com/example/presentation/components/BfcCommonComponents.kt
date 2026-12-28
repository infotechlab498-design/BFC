package com.example.presentation.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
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
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.LocalOffer
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.ReceiptLong
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.ShoppingCart
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.outlined.GridView
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.LocalOffer
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.ReceiptLong
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.NavigationRailItemDefaults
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
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.example.domain.model.Product
import com.example.domain.model.SpecialOffer
import com.example.domain.model.formatPkr
import com.example.presentation.state.BottomNavTab
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcGold
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcOrangeSoft
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcSuccessSoft
import com.example.ui.theme.BfcWhite
import kotlinx.coroutines.delay

@Composable
fun BfcTopAppBar(
  title: String,
  onBack: () -> Unit,
  modifier: Modifier = Modifier,
  containerColor: Color = BfcWhite,
  contentColor: Color = BfcCharcoal,
  trailingContent: @Composable () -> Unit = {},
) {
  Surface(color = containerColor, shadowElevation = 1.dp, modifier = modifier.fillMaxWidth()) {
    Row(
      modifier = Modifier
        .fillMaxWidth()
        .height(50.dp)
        .padding(horizontal = 4.dp),
      verticalAlignment = Alignment.CenterVertically,
    ) {
      IconButton(
        onClick = onBack,
        modifier = Modifier.testTag("top_bar_back_button"),
      ) {
        Icon(
          imageVector = Icons.AutoMirrored.Filled.ArrowBack,
          contentDescription = "Back",
          tint = contentColor,
          modifier = Modifier.size(22.dp),
        )
      }
      Text(
        text = title,
        style = MaterialTheme.typography.titleLarge,
        color = contentColor,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = Modifier.weight(1f).padding(horizontal = 2.dp),
      )
      trailingContent()
    }
  }
}

@Composable
fun BfcCartIconButton(
  cartCount: Int,
  onClick: () -> Unit,
  modifier: Modifier = Modifier,
  tint: Color = BfcCharcoal,
) {
  val badgeScale = remember { Animatable(1f) }
  LaunchedEffect(cartCount) {
    if (cartCount > 0) {
      badgeScale.snapTo(1.32f)
      badgeScale.animateTo(1f, spring(dampingRatio = 0.45f, stiffness = Spring.StiffnessMediumLow))
    }
  }

  IconButton(
    onClick = onClick,
    modifier = modifier.testTag("cart_icon_button"),
  ) {
    BadgedBox(
      badge = {
        if (cartCount > 0) {
          Badge(
            containerColor = BfcRed,
            contentColor = BfcWhite,
            modifier = Modifier.scale(badgeScale.value),
          ) {
            Text(text = if (cartCount > 99) "99+" else cartCount.toString(), fontSize = 10.sp)
          }
        }
      }
    ) {
      Icon(
        imageVector = Icons.Filled.ShoppingCart,
        contentDescription = "View Cart, $cartCount items",
        tint = tint,
      )
    }
  }
}

@Composable
fun BfcPrimaryButton(
  text: String,
  onClick: () -> Unit,
  modifier: Modifier = Modifier,
  enabled: Boolean = true,
  showArrow: Boolean = false,
  testTag: String = "primary_button",
) {
  Button(
    onClick = onClick,
    enabled = enabled,
    shape = RoundedCornerShape(14.dp),
    colors = ButtonDefaults.buttonColors(
      containerColor = BfcRed,
      contentColor = BfcWhite,
      disabledContainerColor = BfcBorder,
      disabledContentColor = BfcMutedText,
    ),
    contentPadding = PaddingValues(horizontal = 18.dp, vertical = 10.dp),
    modifier = modifier
      .height(48.dp)
      .testTag(testTag),
  ) {
    Text(text = text, style = MaterialTheme.typography.labelLarge)
    if (showArrow) {
      Spacer(Modifier.width(8.dp))
      Icon(
        imageVector = Icons.AutoMirrored.Filled.ArrowForward,
        contentDescription = null,
        modifier = Modifier.size(18.dp),
      )
    }
  }
}

@Composable
fun BfcDiscountBadge(
  text: String,
  modifier: Modifier = Modifier,
  containerColor: Color = BfcOrange,
  contentColor: Color = BfcWhite,
) {
  Box(
    modifier = modifier
      .clip(RoundedCornerShape(8.dp))
      .background(containerColor)
      .padding(horizontal = 8.dp, vertical = 3.dp),
  ) {
    Text(
      text = text,
      style = MaterialTheme.typography.labelSmall,
      fontWeight = FontWeight.Bold,
      color = contentColor,
      maxLines = 1,
    )
  }
}

@Composable
fun BfcDemoTag(modifier: Modifier = Modifier) {
  Box(
    modifier = modifier
      .clip(RoundedCornerShape(999.dp))
      .background(BfcOrangeSoft)
      .border(1.dp, BfcOrange.copy(alpha = 0.25f), RoundedCornerShape(999.dp))
      .padding(horizontal = 10.dp, vertical = 3.dp),
  ) {
    Text(
      text = "DEMO MENU • ILLUSTRATIVE PKR",
      style = MaterialTheme.typography.labelSmall,
      color = BfcOrange,
      fontWeight = FontWeight.Bold,
      maxLines = 1,
    )
  }
}

@Composable
fun BfcQuantityStepper(
  quantity: Int,
  onDecrement: () -> Unit,
  onIncrement: () -> Unit,
  modifier: Modifier = Modifier,
  compact: Boolean = false,
) {
  val borderShape = RoundedCornerShape(10.dp)
  Row(
    modifier = modifier
      .clip(borderShape)
      .border(1.dp, BfcBorder, borderShape)
      .background(BfcWhite),
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Box(
      modifier = Modifier
        .minimumInteractiveComponentSize()
        .size(if (compact) 34.dp else 40.dp)
        .clickable(onClick = onDecrement)
        .testTag("qty_decrement"),
      contentAlignment = Alignment.Center,
    ) {
      Icon(
        imageVector = Icons.Filled.Remove,
        contentDescription = "Decrease quantity",
        tint = BfcCharcoal,
        modifier = Modifier.size(18.dp),
      )
    }
    Text(
      text = quantity.toString(),
      style = MaterialTheme.typography.titleMedium,
      color = BfcCharcoal,
      modifier = Modifier.padding(horizontal = if (compact) 6.dp else 10.dp),
    )
    Box(
      modifier = Modifier
        .minimumInteractiveComponentSize()
        .size(if (compact) 34.dp else 40.dp)
        .clickable(onClick = onIncrement)
        .testTag("qty_increment"),
      contentAlignment = Alignment.Center,
    ) {
      Icon(
        imageVector = Icons.Filled.Add,
        contentDescription = "Increase quantity",
        tint = BfcRed,
        modifier = Modifier.size(18.dp),
      )
    }
  }
}

/**
 * Upgraded commercial restaurant product card with 1:1 square studio photography,
 * crisp Manrope PKR pricing, subtle border, and animated Add-to-Cart feedback.
 */
@Composable
fun BfcProductCard(
  product: Product,
  onOpenDetail: () -> Unit,
  onQuickAdd: () -> Unit,
  modifier: Modifier = Modifier,
) {
  var recentlyAdded by remember(product.id) { mutableStateOf(false) }
  val addBg by animateColorAsState(
    targetValue = if (recentlyAdded) BfcSuccess else BfcRed,
    animationSpec = tween(180),
    label = "add_bg",
  )
  val addScale by animateFloatAsState(
    targetValue = if (recentlyAdded) 1.14f else 1f,
    animationSpec = spring(dampingRatio = 0.45f, stiffness = Spring.StiffnessMedium),
    label = "add_scale",
  )

  LaunchedEffect(recentlyAdded) {
    if (recentlyAdded) {
      delay(650)
      recentlyAdded = false
    }
  }

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    shadowElevation = 1.dp,
    border = BorderStroke(1.dp, BfcBorder.copy(alpha = 0.72f)),
    modifier = modifier
      .clip(RoundedCornerShape(16.dp))
      .clickable(onClick = onOpenDetail)
      .testTag("product_card_${product.id}"),
  ) {
    Column {
      // Strictly 1:1 square studio photograph for consistent menu grid
      Box(
        modifier = Modifier
          .fillMaxWidth()
          .aspectRatio(1f)
          .clip(RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp)),
      ) {
        BfcFoodPhoto(
          imageUrl = product.primaryImageUrl,
          fallbackResId = product.visualKind.drawableRes,
          contentDescription = product.name,
          targetSizePx = 420,
          modifier = Modifier.matchParentSize(),
        )
        val discount = product.discountPercent
        if (discount != null && discount > 0) {
          BfcDiscountBadge(
            text = "-$discount%",
            modifier = Modifier
              .align(Alignment.TopStart)
              .padding(8.dp),
            containerColor = BfcRed,
          )
        } else if (product.badgeLabel != null) {
          BfcDiscountBadge(
            text = product.badgeLabel,
            modifier = Modifier
              .align(Alignment.TopStart)
              .padding(8.dp),
            containerColor = BfcCharcoal.copy(alpha = 0.88f),
          )
        }
        // Subtle floating rating pill
        Row(
          modifier = Modifier
            .align(Alignment.BottomEnd)
            .padding(7.dp)
            .clip(RoundedCornerShape(999.dp))
            .background(BfcWhite.copy(alpha = 0.94f))
            .padding(horizontal = 6.dp, vertical = 2.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
          Icon(
            imageVector = Icons.Filled.Star,
            contentDescription = null,
            tint = BfcGold,
            modifier = Modifier.size(12.dp),
          )
          Text(
            text = product.rating.toString(),
            style = MaterialTheme.typography.labelSmall,
            color = BfcCharcoal,
          )
        }
      }
      Column(
        modifier = Modifier.padding(start = 8.dp, end = 4.dp, top = 7.dp, bottom = 5.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
      ) {
        Text(
          text = product.name,
          style = MaterialTheme.typography.titleMedium,
          color = BfcCharcoal,
          maxLines = 1,
          overflow = TextOverflow.Ellipsis,
          modifier = Modifier.padding(end = 4.dp),
        )
        Text(
          text = when {
            product.hasActiveVariants -> "${product.activeVariants.size} options • ${product.prepMinutes}"
            product.supportsHalfAndFull -> {
              val sizeText = listOfNotNull(
                product.effectiveHalfLabel.takeIf { product.activeHalfPricePkr != null },
                product.effectiveFullLabel.takeIf { product.activeFullPricePkr != null },
              ).joinToString(" / ").ifBlank { "Half / Full" }
              "$sizeText • ${product.prepMinutes}"
            }
            else -> product.prepMinutes
          },
          style = MaterialTheme.typography.bodySmall,
          color = BfcMutedText,
          maxLines = 1,
          overflow = TextOverflow.Ellipsis,
          modifier = Modifier.padding(end = 4.dp),
        )
        Row(
          modifier = Modifier.fillMaxWidth(),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.SpaceBetween,
        ) {
          Column(modifier = Modifier.weight(1f)) {
            Text(
              text = if (product.hasMultipleCustomerOptions) {
                "From ${formatPkr(product.startingPricePkr)}"
              } else {
                formatPkr(product.startingPricePkr)
              },
              style = MaterialTheme.typography.titleMedium,
              fontWeight = FontWeight.ExtraBold,
              color = BfcCharcoal,
              maxLines = 1,
            )
            if (product.originalPricePkr != null) {
              Text(
                text = formatPkr(product.originalPricePkr),
                style = MaterialTheme.typography.labelSmall,
                color = BfcMutedText,
                textDecoration = TextDecoration.LineThrough,
                maxLines = 1,
              )
            }
          }
          Box(
            modifier = Modifier
              .minimumInteractiveComponentSize()
              .clickable {
                if (!product.hasMultipleCustomerOptions) {
                  recentlyAdded = true
                }
                onQuickAdd()
              }
              .testTag("quick_add_${product.id}"),
            contentAlignment = Alignment.Center,
          ) {
            Box(
              modifier = Modifier
                .size(30.dp)
                .scale(addScale)
                .clip(CircleShape)
                .background(addBg),
              contentAlignment = Alignment.Center,
            ) {
              Icon(
                imageVector = if (recentlyAdded) Icons.Filled.Check else Icons.Filled.Add,
                contentDescription = "Add ${product.name}",
                tint = BfcWhite,
                modifier = Modifier.size(16.dp),
              )
            }
          }
        }
      }
    }
  }
}

@Composable
fun BfcOfferPromoCard(
  offer: SpecialOffer,
  onOrderClick: () -> Unit,
  modifier: Modifier = Modifier,
) {
  Surface(
    shape = RoundedCornerShape(18.dp),
    color = BfcWhite,
    shadowElevation = 2.dp,
    border = BorderStroke(1.dp, BfcBorder.copy(alpha = 0.85f)),
    modifier = modifier
      .clip(RoundedCornerShape(18.dp))
      .clickable(onClick = onOrderClick)
      .testTag("offer_card_${offer.id}"),
  ) {
    Row(
      modifier = Modifier
        .fillMaxWidth()
        .padding(10.dp),
      verticalAlignment = Alignment.CenterVertically,
      horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
      Column(
        modifier = Modifier.weight(1.35f),
        verticalArrangement = Arrangement.spacedBy(4.dp),
      ) {
        Row(
          horizontalArrangement = Arrangement.spacedBy(6.dp),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          BfcDiscountBadge(
            text = if (offer.discountPercent > 0) "${offer.discountPercent}% OFF" else offer.highlightBadge,
            containerColor = BfcRed,
          )
          BfcDiscountBadge(
            text = "Save ${formatPkr(offer.savingsPkr)}",
            containerColor = BfcSuccessSoft,
            contentColor = BfcSuccess,
          )
        }
        Text(
          text = offer.title,
          style = MaterialTheme.typography.titleLarge,
          color = BfcCharcoal,
          maxLines = 2,
          overflow = TextOverflow.Ellipsis,
        )
        Text(
          text = offer.expiryLabel,
          style = MaterialTheme.typography.bodySmall,
          color = BfcOrange,
          fontWeight = FontWeight.SemiBold,
        )
        Row(
          verticalAlignment = Alignment.Bottom,
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          Text(
            text = formatPkr(offer.discountedPricePkr),
            style = MaterialTheme.typography.headlineSmall,
            color = BfcRed,
            fontWeight = FontWeight.ExtraBold,
          )
          Text(
            text = formatPkr(offer.originalPricePkr),
            style = MaterialTheme.typography.bodyMedium,
            color = BfcMutedText,
            textDecoration = TextDecoration.LineThrough,
          )
        }
        Spacer(Modifier.height(2.dp))
        Surface(
          shape = RoundedCornerShape(999.dp),
          color = BfcRed,
          modifier = Modifier
            .minimumInteractiveComponentSize()
            .clickable(onClick = onOrderClick),
        ) {
          Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
          ) {
            Text("Order Now", style = MaterialTheme.typography.labelMedium, color = BfcWhite)
            Icon(
              imageVector = Icons.AutoMirrored.Filled.ArrowForward,
              contentDescription = null,
              tint = BfcWhite,
              modifier = Modifier.size(14.dp),
            )
          }
        }
      }
      BfcFoodPhoto(
        resId = offer.visualKind.drawableRes,
        contentDescription = offer.title,
        modifier = Modifier
          .size(102.dp)
          .clip(RoundedCornerShape(12.dp)),
      )
    }
  }
}

@Composable
fun BfcBottomNavBar(
  selectedTab: BottomNavTab,
  activeOrdersCount: Int,
  onSelectTab: (BottomNavTab) -> Unit,
  modifier: Modifier = Modifier,
) {
  Surface(
    color = BfcWhite,
    shadowElevation = 6.dp,
    tonalElevation = 0.dp,
    modifier = modifier.fillMaxWidth(),
  ) {
    Row(
      modifier = Modifier
        .fillMaxWidth()
        .windowInsetsPadding(WindowInsets.navigationBars)
        .height(58.dp)
        .padding(horizontal = 4.dp),
      horizontalArrangement = Arrangement.SpaceEvenly,
      verticalAlignment = Alignment.CenterVertically,
    ) {
      BottomNavTab.entries.forEach { tab ->
        val selected = tab == selectedTab
        val icon = when (tab) {
          BottomNavTab.HOME -> if (selected) Icons.Filled.Home else Icons.Outlined.Home
          BottomNavTab.CATEGORIES -> if (selected) Icons.Filled.GridView else Icons.Outlined.GridView
          BottomNavTab.OFFERS -> if (selected) Icons.Filled.LocalOffer else Icons.Outlined.LocalOffer
          BottomNavTab.ORDERS -> if (selected) Icons.Filled.ReceiptLong else Icons.Outlined.ReceiptLong
          BottomNavTab.PROFILE -> if (selected) Icons.Filled.Person else Icons.Outlined.Person
        }
        Column(
          modifier = Modifier
            .weight(1f)
            .minimumInteractiveComponentSize()
            .clip(RoundedCornerShape(10.dp))
            .clickable { onSelectTab(tab) }
            .padding(vertical = 3.dp)
            .testTag("nav_tab_${tab.name.lowercase()}"),
          horizontalAlignment = Alignment.CenterHorizontally,
          verticalArrangement = Arrangement.spacedBy(1.dp),
        ) {
          Box(
            modifier = Modifier
              .clip(RoundedCornerShape(999.dp))
              .background(if (selected) BfcRedSoft else Color.Transparent)
              .padding(horizontal = 10.dp, vertical = 2.dp),
            contentAlignment = Alignment.Center,
          ) {
            if (tab == BottomNavTab.ORDERS && activeOrdersCount > 0) {
              BadgedBox(
                badge = {
                  Badge(containerColor = BfcRed, contentColor = BfcWhite) {
                    Text(activeOrdersCount.toString(), fontSize = 9.sp)
                  }
                }
              ) {
                Icon(
                  imageVector = icon,
                  contentDescription = tab.label,
                  tint = if (selected) BfcRed else BfcMutedText,
                  modifier = Modifier.size(20.dp),
                )
              }
            } else {
              Icon(
                imageVector = icon,
                contentDescription = tab.label,
                tint = if (selected) BfcRed else BfcMutedText,
                modifier = Modifier.size(20.dp),
              )
            }
          }
          Text(
            text = tab.label,
            style = MaterialTheme.typography.labelSmall,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
            color = if (selected) BfcRed else BfcMutedText,
            maxLines = 1,
          )
        }
      }
    }
  }
}

@Composable
fun BfcNavigationRail(
  selectedTab: BottomNavTab,
  cartCount: Int,
  activeOrdersCount: Int,
  onSelectTab: (BottomNavTab) -> Unit,
  onOpenCart: () -> Unit,
  modifier: Modifier = Modifier,
) {
  NavigationRail(
    containerColor = BfcWhite,
    modifier = modifier,
    header = {
      Spacer(Modifier.height(8.dp))
      BfcClocheIcon(modifier = Modifier.size(34.dp), color = BfcRed, accentColor = BfcGold)
      Spacer(Modifier.height(10.dp))
      BfcCartIconButton(cartCount = cartCount, onClick = onOpenCart, tint = BfcRed)
    },
  ) {
    Spacer(Modifier.height(8.dp))
    BottomNavTab.entries.forEach { tab ->
      val selected = tab == selectedTab
      val icon = when (tab) {
        BottomNavTab.HOME -> if (selected) Icons.Filled.Home else Icons.Outlined.Home
        BottomNavTab.CATEGORIES -> if (selected) Icons.Filled.GridView else Icons.Outlined.GridView
        BottomNavTab.OFFERS -> if (selected) Icons.Filled.LocalOffer else Icons.Outlined.LocalOffer
        BottomNavTab.ORDERS -> if (selected) Icons.Filled.ReceiptLong else Icons.Outlined.ReceiptLong
        BottomNavTab.PROFILE -> if (selected) Icons.Filled.Person else Icons.Outlined.Person
      }
      NavigationRailItem(
        selected = selected,
        onClick = { onSelectTab(tab) },
        icon = {
          if (tab == BottomNavTab.ORDERS && activeOrdersCount > 0) {
            BadgedBox(badge = { Badge(containerColor = BfcRed) { Text("$activeOrdersCount") } }) {
              Icon(icon, contentDescription = tab.label)
            }
          } else {
            Icon(icon, contentDescription = tab.label)
          }
        },
        label = { Text(tab.label) },
        colors = NavigationRailItemDefaults.colors(
          selectedIconColor = BfcRed,
          selectedTextColor = BfcRed,
          indicatorColor = BfcRedSoft,
          unselectedIconColor = BfcMutedText,
          unselectedTextColor = BfcMutedText,
        ),
      )
    }
  }
}

@Composable
fun BfcCompactCategoryChip(
  label: String,
  selected: Boolean,
  onClick: () -> Unit,
  modifier: Modifier = Modifier,
) {
  Box(
    modifier = modifier
      .minimumInteractiveComponentSize()
      .clip(RoundedCornerShape(999.dp))
      .clickable(onClick = onClick),
    contentAlignment = Alignment.Center,
  ) {
    Surface(
      shape = RoundedCornerShape(999.dp),
      color = if (selected) BfcRed else BfcWhite,
      border = BorderStroke(1.dp, if (selected) BfcRed else BfcBorder),
      modifier = Modifier.height(34.dp),
    ) {
      Box(
        modifier = Modifier.padding(horizontal = 12.dp),
        contentAlignment = Alignment.Center,
      ) {
        Text(
          text = label,
          style = MaterialTheme.typography.labelMedium,
          fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
          color = if (selected) BfcWhite else BfcCharcoal,
          maxLines = 1,
        )
      }
    }
  }
}

@Composable
fun BfcSectionHeader(
  title: String,
  actionLabel: String? = null,
  onAction: (() -> Unit)? = null,
  modifier: Modifier = Modifier,
) {
  Row(
    modifier = modifier.fillMaxWidth(),
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.SpaceBetween,
  ) {
    Text(
      text = title,
      style = MaterialTheme.typography.titleLarge,
      color = BfcCharcoal,
      maxLines = 1,
      overflow = TextOverflow.Ellipsis,
      modifier = Modifier.weight(1f),
    )
    if (actionLabel != null && onAction != null) {
      Box(
        modifier = Modifier
          .minimumInteractiveComponentSize()
          .clip(RoundedCornerShape(8.dp))
          .clickable(onClick = onAction)
          .padding(horizontal = 6.dp, vertical = 2.dp),
        contentAlignment = Alignment.Center,
      ) {
        Text(
          text = "$actionLabel >",
          style = MaterialTheme.typography.labelMedium,
          color = BfcRed,
          fontWeight = FontWeight.Bold,
        )
      }
    }
  }
}
