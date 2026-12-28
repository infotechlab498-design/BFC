package com.example.presentation.screens

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import com.example.R
import com.example.domain.model.LocationPromotionDeal
import com.example.domain.model.PricingCalculator
import com.example.presentation.components.BfcPrimaryButton
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcWhite

/**
 * Customer-facing deal detail screen.
 * STRICT PRIVACY: Displays ONLY final customer price and public kitchen label — never merchant base prices or markup.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DealDetailScreen(
  deal: LocationPromotionDeal?,
  isLoading: Boolean,
  onBack: () -> Unit,
  onAddDealToCart: (LocationPromotionDeal) -> Unit,
) {
  BackHandler(onBack = onBack)

  Scaffold(
    containerColor = BfcBackground,
    topBar = {
      TopAppBar(
        title = { Text("Deal Details", fontWeight = FontWeight.Bold) },
        navigationIcon = {
          IconButton(onClick = onBack, modifier = Modifier.testTag("deal_detail_back")) {
            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
          }
        },
        colors = TopAppBarDefaults.topAppBarColors(containerColor = BfcWhite),
      )
    },
  ) { innerPadding ->
    if (isLoading && deal == null) {
      Box(
        modifier = Modifier.fillMaxSize().padding(innerPadding),
        contentAlignment = Alignment.Center,
      ) {
        CircularProgressIndicator(color = BfcRed)
      }
      return@Scaffold
    }

    if (deal == null) {
      Box(
        modifier = Modifier.fillMaxSize().padding(innerPadding).padding(24.dp),
        contentAlignment = Alignment.Center,
      ) {
        Text(
          "This deal is currently unavailable or expired.",
          style = MaterialTheme.typography.bodyMedium,
          color = BfcMutedText,
        )
      }
      return@Scaffold
    }

    Column(
      modifier = Modifier
        .fillMaxSize()
        .padding(innerPadding)
        .verticalScroll(rememberScrollState())
        .padding(16.dp)
        .testTag("deal_detail_content"),
      verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
      Box(
        modifier = Modifier
          .fillMaxWidth()
          .height(210.dp)
          .clip(RoundedCornerShape(18.dp)),
      ) {
        AsyncImage(
          model = deal.coverImageUrl ?: R.drawable.img_deal_hero_banner,
          placeholder = painterResource(R.drawable.img_deal_hero_banner),
          error = painterResource(R.drawable.img_deal_hero_banner),
          contentDescription = deal.title,
          contentScale = ContentScale.Crop,
          modifier = Modifier.fillMaxSize(),
        )
        Surface(
          shape = RoundedCornerShape(10.dp),
          color = BfcRed,
          modifier = Modifier.align(Alignment.TopStart).padding(12.dp),
        ) {
          Text(
            text = deal.badgeLabel,
            color = BfcWhite,
            style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
          )
        }
      }

      Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(
          text = deal.merchantDisplayLabel,
          style = MaterialTheme.typography.labelMedium,
          color = BfcRed,
          fontWeight = FontWeight.SemiBold,
        )
        Text(
          text = deal.title,
          style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.Bold),
          color = BfcCharcoal,
        )
        if (deal.description.isNotBlank()) {
          Text(
            text = deal.description,
            style = MaterialTheme.typography.bodyMedium,
            color = BfcMutedText,
          )
        }
      }

      Surface(
        shape = RoundedCornerShape(16.dp),
        color = BfcWhite,
        border = BorderStroke(1.dp, BfcBorder),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Row(
          modifier = Modifier.padding(16.dp),
          horizontalArrangement = Arrangement.SpaceBetween,
          verticalAlignment = Alignment.CenterVertically,
        ) {
          Column {
            Text("Deal Price", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
            Text(
              text = PricingCalculator.formatPkr(deal.customerDealPricePkr),
              style = MaterialTheme.typography.headlineSmall.copy(fontWeight = FontWeight.ExtraBold),
              color = BfcCharcoal,
            )
            if (deal.referenceOriginalPricePkr > deal.customerDealPricePkr) {
              Text(
                text = "Value ${PricingCalculator.formatPkr(deal.referenceOriginalPricePkr)}",
                style = MaterialTheme.typography.bodySmall,
                color = BfcMutedText,
                textDecoration = TextDecoration.LineThrough,
              )
            }
          }
          if (deal.savingsPkr > java.math.BigDecimal.ZERO) {
            Surface(shape = RoundedCornerShape(10.dp), color = Color(0xFFE7F7ED)) {
              Text(
                text = "Save ${PricingCalculator.formatPkr(deal.savingsPkr)}",
                color = BfcSuccess,
                fontWeight = FontWeight.Bold,
                style = MaterialTheme.typography.labelMedium,
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
              )
            }
          }
        }
      }

      if (deal.validUntilLabel.isNotBlank()) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
          Icon(Icons.Filled.Schedule, contentDescription = null, tint = BfcMutedText)
          Text(
            text = "Valid until ${deal.validUntilLabel}",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
        }
      }

      if (deal.items.isNotEmpty()) {
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Included Items", fontWeight = FontWeight.Bold, color = BfcCharcoal)
            deal.items.forEach { item ->
              Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = BfcSuccess)
                Text(
                  text = "${item.quantity}× ${item.productName} (${item.size})",
                  style = MaterialTheme.typography.bodyMedium,
                  color = BfcCharcoal,
                )
              }
            }
          }
        }
      }

      if (deal.termsAndConditions.isNotBlank()) {
        Surface(
          shape = RoundedCornerShape(12.dp),
          color = BfcRedSoft,
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(12.dp)) {
            Text("Terms & Conditions", fontWeight = FontWeight.SemiBold, color = BfcCharcoal)
            Spacer(Modifier.height(4.dp))
            Text(deal.termsAndConditions, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
          }
        }
      }

      BfcPrimaryButton(
        text = "Add Deal to Cart • ${PricingCalculator.formatPkr(deal.customerDealPricePkr)}",
        enabled = deal.isMerchantOpen && deal.servesSelectedArea,
        onClick = { onAddDealToCart(deal) },
        testTag = "deal_detail_add_to_cart",
      )
      if (!deal.isMerchantOpen) {
        Text(
          "This partner kitchen is currently closed. Check back during opening hours.",
          style = MaterialTheme.typography.bodySmall,
          color = BfcRed,
        )
      }
    }
  }
}
