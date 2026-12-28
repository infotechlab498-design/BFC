package com.example.presentation.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.LocalOffer
import androidx.compose.material.icons.filled.LocalShipping
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.ShoppingCart
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.example.domain.model.CartItem
import com.example.domain.model.SpecialOffer
import com.example.domain.model.formatPkr
import com.example.presentation.components.BfcCartIconButton
import com.example.presentation.components.BfcDiscountBadge
import com.example.presentation.components.BfcFoodArtwork
import com.example.presentation.components.BfcFoodPhoto
import com.example.presentation.components.BfcOfferPromoCard
import com.example.presentation.components.BfcPrimaryButton
import com.example.presentation.components.BfcQuantityStepper
import com.example.presentation.components.BfcTopAppBar
import com.example.presentation.state.BfcUiState
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcGold
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcOrangeSoft
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedBright
import com.example.ui.theme.BfcRedDark
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcSuccessSoft
import com.example.ui.theme.BfcWhite
import com.example.ui.theme.currentResponsive

@Composable
fun SpecialOffersScreen(
  uiState: BfcUiState,
  onBack: () -> Unit,
  onCartClick: () -> Unit,
  onOfferClick: (SpecialOffer) -> Unit,
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(
      title = "Special Offers",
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
      contentPadding = PaddingValues(bottom = 18.dp),
      verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
      item {
        Box(
          modifier = Modifier
            .fillMaxWidth()
            .background(
              Brush.horizontalGradient(
                colors = listOf(BfcRedDark, BfcRed, BfcRedBright),
              )
            )
            .padding(horizontal = resp.horizontalPadding, vertical = 12.dp),
        ) {
          Column(
            modifier = Modifier.fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
          ) {
            Row(
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
              Icon(Icons.Filled.LocalFireDepartment, contentDescription = null, tint = BfcGold, modifier = Modifier.size(26.dp))
              Text("Special Offers", style = MaterialTheme.typography.headlineLarge, color = BfcWhite)
              Icon(Icons.Filled.LocalFireDepartment, contentDescription = null, tint = BfcGold, modifier = Modifier.size(26.dp))
            }
            Text(
              text = "Delicious Deals Just for You!",
              style = MaterialTheme.typography.bodyMedium,
              color = BfcWhite.copy(alpha = 0.92f),
            )
          }
        }
      }

      if (resp.isTabletOrLarger) {
        val rows = uiState.specialOffers.chunked(resp.offerGridColumns)
        items(rows.size) { rowIdx ->
          Row(
            modifier = Modifier
              .fillMaxWidth()
              .padding(horizontal = resp.horizontalPadding),
            horizontalArrangement = Arrangement.spacedBy(resp.gridSpacing),
          ) {
            rows[rowIdx].forEach { offer ->
              BfcOfferPromoCard(
                offer = offer,
                onOrderClick = { onOfferClick(offer) },
                modifier = Modifier.weight(1f),
              )
            }
            repeat(resp.offerGridColumns - rows[rowIdx].size) { Spacer(Modifier.weight(1f)) }
          }
        }
      } else {
        items(uiState.specialOffers, key = { it.id }) { offer ->
          BfcOfferPromoCard(
            offer = offer,
            onOrderClick = { onOfferClick(offer) },
            modifier = Modifier.padding(horizontal = resp.horizontalPadding),
          )
        }
      }

      item {
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcSuccessSoft,
          border = BorderStroke(1.dp, BfcSuccess.copy(alpha = 0.25f)),
          modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = resp.horizontalPadding),
        ) {
          Row(
            modifier = Modifier.padding(14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
          ) {
            Icon(Icons.Filled.LocalShipping, contentDescription = null, tint = BfcSuccess, modifier = Modifier.size(24.dp))
            Column(modifier = Modifier.weight(1f)) {
              Text(
                text = "Free Delivery on Orders Rs. 1,500+",
                style = MaterialTheme.typography.titleMedium,
                color = BfcSuccess,
              )
              Text(
                text = "Applied automatically at cart & checkout across eligible BFC zones.",
                style = MaterialTheme.typography.bodySmall,
                color = BfcCharcoal,
              )
            }
          }
        }
      }
    }
  }
}

@Composable
fun OfferDetailScreen(
  offer: SpecialOffer,
  cartCount: Int,
  onBack: () -> Unit,
  onCartClick: () -> Unit,
  onAddOfferToCart: (SpecialOffer) -> Unit,
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcWhite),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(
      title = "Offer Details",
      onBack = onBack,
      trailingContent = { BfcCartIconButton(cartCount = cartCount, onClick = onCartClick) },
    )

    LazyColumn(
      modifier = Modifier
        .weight(1f)
        .fillMaxWidth()
        .then(
          if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp)
          else Modifier
        ),
      contentPadding = PaddingValues(bottom = 24.dp),
    ) {
      item {
        Box(
          modifier = Modifier
            .fillMaxWidth()
            .aspectRatio(if (resp.isTabletOrLarger) 2.2f else 16f / 9f),
        ) {
          BfcFoodPhoto(
            resId = offer.bannerResId,
            contentDescription = offer.title,
            modifier = Modifier.fillMaxSize(),
          )
          Row(
            modifier = Modifier
              .align(Alignment.TopStart)
              .padding(16.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
          ) {
            BfcDiscountBadge(text = offer.highlightBadge, containerColor = BfcRed)
            BfcDiscountBadge(
              text = "Save ${formatPkr(offer.savingsPkr)}",
              containerColor = BfcSuccess,
            )
          }
        }
      }
      item {
        Column(
          modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = resp.horizontalPadding, vertical = 18.dp),
          verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
          Text(offer.title, style = MaterialTheme.typography.headlineLarge, color = BfcCharcoal)
          Text(offer.subtitle, style = MaterialTheme.typography.titleMedium, color = BfcOrange)

          Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            modifier = Modifier
              .clip(RoundedCornerShape(10.dp))
              .background(BfcOrangeSoft)
              .padding(horizontal = 12.dp, vertical = 8.dp),
          ) {
            Icon(Icons.Filled.Schedule, contentDescription = null, tint = BfcOrange, modifier = Modifier.size(16.dp))
            Text(offer.expiryLabel, style = MaterialTheme.typography.labelMedium, color = BfcOrange)
            Spacer(Modifier.width(8.dp))
            Text("• Code: ${offer.promoCode}", style = MaterialTheme.typography.labelMedium, color = BfcCharcoal)
          }

          Text(offer.description, style = MaterialTheme.typography.bodyLarge, color = BfcMutedText)

          Surface(
            shape = RoundedCornerShape(16.dp),
            color = BfcBackground,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Column(
              modifier = Modifier.padding(16.dp),
              verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
              Text("What's Included", style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
              offer.includedItems.forEach { itemText ->
                Row(
                  verticalAlignment = Alignment.CenterVertically,
                  horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                  Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = BfcSuccess, modifier = Modifier.size(18.dp))
                  Text(itemText, style = MaterialTheme.typography.bodyLarge, color = BfcCharcoal)
                }
              }
            }
          }
        }
      }
    }

    Surface(color = BfcWhite, shadowElevation = 10.dp, modifier = Modifier.fillMaxWidth()) {
      Row(
        modifier = Modifier
          .fillMaxWidth()
          .navigationBarsPadding()
          .padding(horizontal = resp.horizontalPadding, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
      ) {
        Column {
          Text(
            text = formatPkr(offer.originalPricePkr),
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
            textDecoration = TextDecoration.LineThrough,
          )
          Text(
            text = formatPkr(offer.discountedPricePkr),
            style = MaterialTheme.typography.headlineSmall,
            color = BfcRed,
            fontWeight = FontWeight.Bold,
          )
        }
        BfcPrimaryButton(
          text = "Claim Deal & Add to Cart",
          onClick = { onAddOfferToCart(offer) },
          modifier = Modifier.weight(1f),
          testTag = "claim_offer_button",
        )
      }
    }
  }
}

@Composable
fun CartScreen(
  uiState: BfcUiState,
  onBack: () -> Unit,
  onBrowseMenu: () -> Unit,
  onUpdateQty: (String, Int) -> Unit,
  onRemoveItem: (String) -> Unit,
  onClearCart: () -> Unit,
  onProceedToCheckout: () -> Unit,
  modifier: Modifier = Modifier,
) {
  BackHandler(onBack = onBack)
  val resp = currentResponsive()

  Column(
    modifier = modifier
      .fillMaxSize()
      .background(BfcBackground),
    horizontalAlignment = Alignment.CenterHorizontally,
  ) {
    BfcTopAppBar(
      title = "Your Cart",
      onBack = onBack,
      trailingContent = {
        if (uiState.cartItems.isNotEmpty()) {
          IconButton(onClick = onClearCart, modifier = Modifier.testTag("clear_cart_button")) {
            Icon(Icons.Filled.DeleteOutline, contentDescription = "Clear cart", tint = BfcRed)
          }
        }
      },
    )

    if (uiState.cartItems.isEmpty()) {
      Box(
        modifier = Modifier
          .fillMaxSize()
          .padding(32.dp),
        contentAlignment = Alignment.Center,
      ) {
        Column(
          horizontalAlignment = Alignment.CenterHorizontally,
          verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
          Box(
            modifier = Modifier
              .size(84.dp)
              .clip(RoundedCornerShape(24.dp))
              .background(BfcRedSoft),
            contentAlignment = Alignment.Center,
          ) {
            Icon(
              Icons.Filled.ShoppingCart,
              contentDescription = null,
              tint = BfcRed,
              modifier = Modifier.size(40.dp),
            )
          }
          Text("Your cart is empty", style = MaterialTheme.typography.headlineSmall, color = BfcCharcoal)
          Text(
            "Explore hot pizzas, crispy zinger burgers, and limited-time BFC offers.",
            style = MaterialTheme.typography.bodyMedium,
            color = BfcMutedText,
          )
          Spacer(Modifier.height(4.dp))
          BfcPrimaryButton(
            text = "Browse Menu",
            onClick = onBrowseMenu,
            showArrow = true,
            testTag = "empty_cart_browse_button",
          )
        }
      }
    } else {
      LazyColumn(
        modifier = Modifier
          .weight(1f)
          .fillMaxWidth()
          .then(
            if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp)
            else Modifier
          ),
        contentPadding = PaddingValues(resp.horizontalPadding),
        verticalArrangement = Arrangement.spacedBy(10.dp),
      ) {
        // Free delivery progress bar
        item {
          val progress = (uiState.subtotalPkr / 1500f).coerceIn(0f, 1f)
          Surface(
            shape = RoundedCornerShape(14.dp),
            color = if (uiState.freeDeliveryRemainingPkr == 0) BfcSuccessSoft else BfcWhite,
            border = BorderStroke(
              1.dp,
              if (uiState.freeDeliveryRemainingPkr == 0) BfcSuccess.copy(alpha = 0.25f) else BfcBorder,
            ),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Column(
              modifier = Modifier.padding(14.dp),
              verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
              Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(
                  Icons.Filled.LocalShipping,
                  contentDescription = null,
                  tint = if (uiState.freeDeliveryRemainingPkr == 0) BfcSuccess else BfcRed,
                  modifier = Modifier.size(18.dp),
                )
                Text(
                  text = if (uiState.freeDeliveryRemainingPkr == 0) {
                    "You unlocked FREE delivery!"
                  } else {
                    "Add ${formatPkr(uiState.freeDeliveryRemainingPkr)} more for FREE delivery"
                  },
                  style = MaterialTheme.typography.labelLarge,
                  color = if (uiState.freeDeliveryRemainingPkr == 0) BfcSuccess else BfcCharcoal,
                )
              }
              LinearProgressIndicator(
                progress = { progress },
                color = if (uiState.freeDeliveryRemainingPkr == 0) BfcSuccess else BfcRed,
                trackColor = BfcBorder,
                modifier = Modifier
                  .fillMaxWidth()
                  .height(6.dp)
                  .clip(RoundedCornerShape(999.dp)),
              )
            }
          }
        }

        items(uiState.cartItems, key = { it.key }) { item ->
          CartItemRow(
            item = item,
            onDecrement = { onUpdateQty(item.key, -1) },
            onIncrement = { onUpdateQty(item.key, 1) },
            onRemove = { onRemoveItem(item.key) },
          )
        }

        // Order Summary breakdown
        item {
          Surface(
            shape = RoundedCornerShape(16.dp),
            color = BfcWhite,
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Column(
              modifier = Modifier.padding(16.dp),
              verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
              Text("Order Summary", style = MaterialTheme.typography.titleLarge, color = BfcCharcoal)
              PriceSummaryRow("Subtotal", formatPkr(uiState.subtotalPkr))
              PriceSummaryRow(
                label = "Delivery Fee",
                value = if (uiState.deliveryFeePkr == 0) "FREE" else formatPkr(uiState.deliveryFeePkr),
                valueColor = if (uiState.deliveryFeePkr == 0) BfcSuccess else BfcCharcoal,
              )
              if (uiState.discountPkr > 0) {
                PriceSummaryRow(
                  label = "Discount",
                  value = "- ${formatPkr(uiState.discountPkr)}",
                  valueColor = BfcSuccess,
                )
              }
              HorizontalDivider(color = BfcBorder)
              Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
              ) {
                Text("Total", style = MaterialTheme.typography.headlineSmall, color = BfcCharcoal)
                Text(
                  text = formatPkr(uiState.finalTotalPkr),
                  style = MaterialTheme.typography.headlineMedium,
                  color = BfcRed,
                  fontWeight = FontWeight.Bold,
                  modifier = Modifier.testTag("cart_total_amount"),
                )
              }
              if (!uiState.isLoggedIn) {
                Row(
                  modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(BfcRedSoft)
                    .padding(10.dp),
                  horizontalArrangement = Arrangement.spacedBy(8.dp),
                  verticalAlignment = Alignment.CenterVertically,
                ) {
                  Icon(Icons.Filled.LocalOffer, contentDescription = null, tint = BfcRed, modifier = Modifier.size(16.dp))
                  Text(
                    text = "Next step: Quick Sign In or Sign Up required only when placing your order.",
                    style = MaterialTheme.typography.bodySmall,
                    color = BfcRedDark,
                  )
                }
              }
            }
          }
        }
      }

      Surface(color = BfcWhite, shadowElevation = 10.dp, modifier = Modifier.fillMaxWidth()) {
        Box(
          modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(horizontal = resp.horizontalPadding, vertical = 8.dp),
          contentAlignment = Alignment.Center,
        ) {
          BfcPrimaryButton(
            text = "Proceed to Checkout • ${formatPkr(uiState.finalTotalPkr)}",
            onClick = onProceedToCheckout,
            showArrow = true,
            modifier = Modifier
              .fillMaxWidth()
              .then(
                if (resp.contentMaxWidth.value.isFinite()) Modifier.widthIn(max = 760.dp)
                else Modifier
              ),
            testTag = "proceed_to_checkout_button",
          )
        }
      }
    }
  }
}

@Composable
private fun CartItemRow(
  item: CartItem,
  onDecrement: () -> Unit,
  onIncrement: () -> Unit,
  onRemove: () -> Unit,
) {
  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    shadowElevation = 1.dp,
    border = BorderStroke(1.dp, BfcBorder.copy(alpha = 0.8f)),
    modifier = Modifier.fillMaxWidth(),
  ) {
    Row(
      modifier = Modifier
        .fillMaxWidth()
        .padding(12.dp),
      verticalAlignment = Alignment.CenterVertically,
      horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
      BfcFoodArtwork(
        kind = item.visualKind,
        modifier = Modifier
          .size(72.dp)
          .clip(RoundedCornerShape(14.dp)),
      )
      Column(
        modifier = Modifier.weight(1f),
        verticalArrangement = Arrangement.spacedBy(4.dp),
      ) {
        Row(
          modifier = Modifier.fillMaxWidth(),
          verticalAlignment = Alignment.Top,
          horizontalArrangement = Arrangement.SpaceBetween,
        ) {
          Column(modifier = Modifier.weight(1f)) {
            Text(
              text = item.name,
              style = MaterialTheme.typography.titleMedium,
              color = BfcCharcoal,
              maxLines = 2,
              overflow = TextOverflow.Ellipsis,
            )
            Text(
              text = when {
                item.isOfferBundle -> "Special Offer Bundle"
                item.isMerchantDeal -> "BFC Deal • ${formatPkr(item.unitPricePkr)}"
                else -> "${item.optionDisplayLabel} • ${formatPkr(item.unitPricePkr)}"
              },
              style = MaterialTheme.typography.bodySmall,
              color = if (item.isOfferBundle || item.isMerchantDeal) BfcOrange else BfcMutedText,
            )
          }
          IconButton(onClick = onRemove) {
            Icon(
              Icons.Filled.Close,
              contentDescription = "Remove ${item.name}",
              tint = BfcMutedText,
              modifier = Modifier.size(18.dp),
            )
          }
        }
        Row(
          modifier = Modifier.fillMaxWidth(),
          horizontalArrangement = Arrangement.SpaceBetween,
          verticalAlignment = Alignment.CenterVertically,
        ) {
          BfcQuantityStepper(
            quantity = item.quantity,
            onDecrement = onDecrement,
            onIncrement = onIncrement,
            compact = true,
          )
          Text(
            text = formatPkr(item.lineTotalPkr),
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.Bold,
            color = BfcCharcoal,
          )
        }
      }
    }
  }
}

@Composable
fun PriceSummaryRow(
  label: String,
  value: String,
  valueColor: androidx.compose.ui.graphics.Color = BfcCharcoal,
) {
  Row(
    modifier = Modifier.fillMaxWidth(),
    horizontalArrangement = Arrangement.SpaceBetween,
    verticalAlignment = Alignment.CenterVertically,
  ) {
    Text(label, style = MaterialTheme.typography.bodyLarge, color = BfcMutedText)
    Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, color = valueColor)
  }
}
