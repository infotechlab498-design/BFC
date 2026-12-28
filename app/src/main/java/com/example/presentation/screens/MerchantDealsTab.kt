package com.example.presentation.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.LocalOffer
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.data.supabase.MerchantDealItemInputDto
import com.example.data.supabase.RpcMerchantUpsertDealRequest
import com.example.domain.model.MerchantDeal
import com.example.domain.model.MerchantProductPrice
import com.example.domain.model.PricingCalculator
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcWhite
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

@Composable
fun MerchantDealsTab(
  deals: List<MerchantDeal>,
  catalogProducts: List<MerchantProductPrice>,
  isBusy: Boolean,
  onUpsertDeal: (RpcMerchantUpsertDealRequest, (Boolean) -> Unit) -> Unit,
  onTogglePause: (String, Boolean) -> Unit,
  onRefresh: () -> Unit,
) {
  var editingDeal by remember { mutableStateOf<MerchantDeal?>(null) }
  var showCreateDialog by remember { mutableStateOf(false) }

  LazyColumn(
    modifier = Modifier.testTag("merchant_deals_list"),
    contentPadding = PaddingValues(16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    item {
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
      ) {
        Column(modifier = Modifier.weight(1f)) {
          Text(
            text = "My Deals & Bundles",
            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
            color = BfcCharcoal,
          )
          Text(
            text = "Enter your kitchen's base deal price. Super Admin approves before customers see it.",
            style = MaterialTheme.typography.bodySmall,
            color = BfcMutedText,
          )
        }
        Spacer(Modifier.width(8.dp))
        Button(
          onClick = { editingDeal = null; showCreateDialog = true },
          enabled = !isBusy,
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier
            .heightIn(min = 48.dp)
            .testTag("merchant_create_deal_button"),
        ) {
          Icon(Icons.Filled.Add, contentDescription = null)
          Spacer(Modifier.width(4.dp))
          Text("New Deal")
        }
      }
    }

    if (deals.isEmpty()) {
      item {
        Surface(
          shape = RoundedCornerShape(16.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth().testTag("merchant_deals_empty"),
        ) {
          Column(
            modifier = Modifier.padding(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
          ) {
            Icon(Icons.Filled.LocalOffer, contentDescription = null, tint = BfcMutedText)
            Spacer(Modifier.height(8.dp))
            Text("No deals created yet", fontWeight = FontWeight.SemiBold, color = BfcCharcoal)
            Spacer(Modifier.height(4.dp))
            Text(
              "Create combo deals to feature your kitchen in area promotions.",
              style = MaterialTheme.typography.bodySmall,
              color = BfcMutedText,
            )
            Spacer(Modifier.height(10.dp))
            OutlinedButton(
              onClick = onRefresh,
              modifier = Modifier.heightIn(min = 48.dp),
            ) {
              Text("Refresh")
            }
          }
        }
      }
    } else {
      items(deals, key = { it.id }) { deal ->
        MerchantDealCard(
          deal = deal,
          isBusy = isBusy,
          onEdit = { editingDeal = deal; showCreateDialog = true },
          onTogglePause = { onTogglePause(deal.id, !deal.isPaused) },
        )
      }
    }
  }

  if (showCreateDialog) {
    MerchantDealEditorDialog(
      existing = editingDeal,
      catalogProducts = catalogProducts,
      onDismiss = { showCreateDialog = false },
      onSubmit = { req ->
        onUpsertDeal(req) { ok -> if (ok) showCreateDialog = false }
      },
    )
  }
}

@Composable
private fun MerchantDealCard(
  deal: MerchantDeal,
  isBusy: Boolean,
  onEdit: () -> Unit,
  onTogglePause: () -> Unit,
) {
  val statusBg = when {
    deal.isSuspended -> BfcRedSoft
    deal.isPaused -> Color(0xFFFFF4E5)
    deal.approvalStatus == "APPROVED" -> Color(0xFFE7F7ED)
    deal.approvalStatus == "REJECTED" -> BfcRedSoft
    else -> Color(0xFFFFF4E5)
  }
  val statusText = when {
    deal.isSuspended -> BfcRed
    deal.isPaused -> Color(0xFF9A6700)
    deal.approvalStatus == "APPROVED" -> BfcSuccess
    deal.approvalStatus == "REJECTED" -> BfcRed
    else -> Color(0xFF9A6700)
  }
  val statusLabel = when {
    deal.isSuspended -> "SUSPENDED"
    deal.isPaused -> "PAUSED"
    else -> deal.approvalStatus
  }

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier.fillMaxWidth().testTag("merchant_deal_card_${deal.id}"),
  ) {
    Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
      ) {
        Text(
          text = deal.title,
          style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold),
          color = BfcCharcoal,
          modifier = Modifier.weight(1f),
        )
        Surface(shape = RoundedCornerShape(8.dp), color = statusBg) {
          Text(
            text = statusLabel,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
            style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
            color = statusText,
          )
        }
      }

      if (deal.description.isNotBlank()) {
        Text(deal.description, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      }

      if (deal.hasPendingRevision) {
        Surface(shape = RoundedCornerShape(8.dp), color = Color(0xFFFFF4E5)) {
          Text(
            text = "Edit pending Super Admin review — live approved version stays active.",
            style = MaterialTheme.typography.labelSmall,
            color = Color(0xFF9A6700),
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
          )
        }
      }

      if (!deal.rejectionReason.isNullOrBlank()) {
        Text(
          text = "Rejection reason: ${deal.rejectionReason}",
          style = MaterialTheme.typography.bodySmall,
          color = BfcRed,
          fontWeight = FontWeight.Medium,
        )
      }

      Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Column {
          Text("Your Base Price", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
          Text(
            PricingCalculator.formatPkr(deal.merchantDealPricePkr),
            fontWeight = FontWeight.Bold,
            color = BfcCharcoal,
          )
        }
        Column(horizontalAlignment = Alignment.End) {
          Text("Approved Customer Price", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
          Text(
            text = deal.customerDealPricePkr?.let { PricingCalculator.formatPkr(it) } ?: "Pending",
            fontWeight = FontWeight.Bold,
            color = if (deal.customerDealPricePkr != null) BfcSuccess else BfcMutedText,
          )
        }
      }

      if (deal.items.isNotEmpty()) {
        Text(
          text = "Includes: " + deal.items.joinToString(", ") { "${it.quantity}× ${it.productName} (${it.size})" },
          style = MaterialTheme.typography.bodySmall,
          color = BfcMutedText,
        )
      }

      if (deal.stockLimit != null) {
        Text(
          text = "Stock: ${deal.stockRedeemed}/${deal.stockLimit} redeemed",
          style = MaterialTheme.typography.labelSmall,
          color = BfcMutedText,
        )
      }

      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        OutlinedButton(
          onClick = onEdit,
          enabled = !isBusy,
          modifier = Modifier.weight(1f).heightIn(min = 48.dp),
        ) {
          Icon(Icons.Filled.Edit, contentDescription = null)
          Spacer(Modifier.width(4.dp))
          Text("Edit")
        }
        OutlinedButton(
          onClick = onTogglePause,
          enabled = !isBusy && !deal.isSuspended,
          modifier = Modifier.weight(1f).heightIn(min = 48.dp),
        ) {
          Icon(
            if (deal.isPaused) Icons.Filled.PlayArrow else Icons.Filled.Pause,
            contentDescription = null,
          )
          Spacer(Modifier.width(4.dp))
          Text(if (deal.isPaused) "Resume" else "Pause")
        }
      }
    }
  }
}

@Composable
private fun MerchantDealEditorDialog(
  existing: MerchantDeal?,
  catalogProducts: List<MerchantProductPrice>,
  onDismiss: () -> Unit,
  onSubmit: (RpcMerchantUpsertDealRequest) -> Unit,
) {
  val isoUtc = remember {
    SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply {
      timeZone = TimeZone.getTimeZone("UTC")
    }
  }
  val defaultStart = remember { existing?.startsAtIso?.ifBlank { null } ?: isoUtc.format(Calendar.getInstance().time) }
  val defaultEnd = remember {
    existing?.endsAtIso?.ifBlank { null } ?: isoUtc.format(
      Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, 14) }.time,
    )
  }

  var title by remember { mutableStateOf(existing?.title ?: "") }
  var description by remember { mutableStateOf(existing?.description ?: "") }
  var coverUrl by remember { mutableStateOf(existing?.coverImageUrl ?: "") }
  var categoryId by remember { mutableStateOf(existing?.categoryId?.ifBlank { "DEALS" } ?: "DEALS") }
  var basePriceText by remember { mutableStateOf(existing?.merchantDealPricePkr?.toPlainString() ?: "") }
  var startsAt by remember { mutableStateOf(defaultStart) }
  var endsAt by remember { mutableStateOf(defaultEnd) }
  var dailyStart by remember { mutableStateOf(existing?.dailyStartTime ?: "") }
  var dailyEnd by remember { mutableStateOf(existing?.dailyEndTime ?: "") }
  var stockLimitText by remember { mutableStateOf(existing?.stockLimit?.toString() ?: "") }
  var terms by remember { mutableStateOf(existing?.termsAndConditions ?: "") }
  var errorText by remember { mutableStateOf<String?>(null) }

  val selectedItems = remember {
    mutableStateMapOf<String, Boolean>().apply {
      existing?.items?.forEach { put(it.productId, true) }
    }
  }
  val categories = listOf("DEALS", "PIZZA", "BURGERS", "FRIES_SIDES", "DRINKS")

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text(if (existing == null) "Create Merchant Deal" else "Edit Deal") },
    text = {
      Column(
        modifier = Modifier.verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        OutlinedTextField(
          value = title,
          onValueChange = { title = it },
          label = { Text("Deal Name *") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth().testTag("deal_title_input"),
        )
        OutlinedTextField(
          value = description,
          onValueChange = { description = it },
          label = { Text("Description") },
          modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
          value = basePriceText,
          onValueChange = { basePriceText = it },
          label = { Text("Your Base Deal Price (PKR) *") },
          keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
          singleLine = true,
          modifier = Modifier.fillMaxWidth().testTag("deal_price_input"),
        )
        OutlinedTextField(
          value = coverUrl,
          onValueChange = { coverUrl = it },
          label = { Text("Cover Image URL (optional)") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth(),
        )
        Text("Category", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
          categories.take(3).forEach { cat ->
            FilterChip(
              selected = categoryId.equals(cat, ignoreCase = true),
              onClick = { categoryId = cat },
              label = { Text(cat) },
              modifier = Modifier.heightIn(min = 48.dp),
            )
          }
        }
        OutlinedTextField(
          value = startsAt,
          onValueChange = { startsAt = it },
          label = { Text("Starts At (ISO UTC)") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
          value = endsAt,
          onValueChange = { endsAt = it },
          label = { Text("Ends At (ISO UTC)") },
          singleLine = true,
          modifier = Modifier.fillMaxWidth(),
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(
            value = dailyStart,
            onValueChange = { dailyStart = it },
            label = { Text("Daily Start (HH:mm)") },
            singleLine = true,
            modifier = Modifier.weight(1f),
          )
          OutlinedTextField(
            value = dailyEnd,
            onValueChange = { dailyEnd = it },
            label = { Text("Daily End (HH:mm)") },
            singleLine = true,
            modifier = Modifier.weight(1f),
          )
        }
        OutlinedTextField(
          value = stockLimitText,
          onValueChange = { stockLimitText = it },
          label = { Text("Stock Limit (optional)") },
          keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
          singleLine = true,
          modifier = Modifier.fillMaxWidth(),
        )
        OutlinedTextField(
          value = terms,
          onValueChange = { terms = it },
          label = { Text("Terms & Conditions") },
          modifier = Modifier.fillMaxWidth(),
        )
        Text("Included Products *", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
        catalogProducts.take(12).forEach { prod ->
          val checked = selectedItems[prod.productId] == true
          Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
          ) {
            Checkbox(
              checked = checked,
              onCheckedChange = { selectedItems[prod.productId] = it },
            )
            Text(prod.productName, style = MaterialTheme.typography.bodySmall)
          }
        }
        if (!errorText.isNullOrBlank()) {
          Text(errorText!!, color = BfcRed, style = MaterialTheme.typography.bodySmall)
        }
      }
    },
    confirmButton = {
      Button(
        onClick = {
          val parsedPrice = PricingCalculator.parseDecimal(basePriceText)
          val chosenIds = selectedItems.filterValues { it }.keys.toList()
          when {
            title.trim().length < 3 -> errorText = "Enter a deal name (3+ characters)."
            parsedPrice == null || parsedPrice.toDouble() <= 0.0 -> errorText = "Enter a valid positive base price."
            chosenIds.isEmpty() -> errorText = "Select at least one included product."
            else -> {
              errorText = null
              onSubmit(
                RpcMerchantUpsertDealRequest(
                  dealId = existing?.id ?: "",
                  title = title.trim(),
                  description = description.trim(),
                  coverImageUrl = coverUrl.trim().ifBlank { null },
                  imageKey = "DEAL_COMBO",
                  categoryId = categoryId,
                  merchantDealPricePkr = parsedPrice.toDouble(),
                  startsAtIso = startsAt.trim(),
                  endsAtIso = endsAt.trim(),
                  dailyStartTime = dailyStart.trim().ifBlank { null },
                  dailyEndTime = dailyEnd.trim().ifBlank { null },
                  stockLimit = stockLimitText.trim().toIntOrNull(),
                  terms = terms.trim(),
                  items = chosenIds.map { pid -> MerchantDealItemInputDto(productId = pid) },
                ),
              )
            }
          }
        },
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.heightIn(min = 48.dp).testTag("deal_submit_button"),
      ) {
        Text("Submit for Approval")
      }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) {
        Text("Cancel")
      }
    },
  )
}
