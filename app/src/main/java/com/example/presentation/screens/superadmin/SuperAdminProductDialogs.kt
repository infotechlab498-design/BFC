package com.example.presentation.screens.superadmin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminCategoryRowDto
import com.example.data.supabase.AdminPriceHistoryRowDto
import com.example.data.supabase.AdminProductRowDto
import com.example.data.supabase.AdminSupplyPriceRowDto
import com.example.data.supabase.AdminSupplyVariantDto
import com.example.data.supabase.BFC_IMAGE_KEY_PRESETS
import com.example.data.supabase.RpcAdminSetAreaOverrideRequest
import com.example.data.supabase.RpcAdminUpsertCategoryRequest
import com.example.data.supabase.RpcAdminUpsertProductRequest
import com.example.data.supabase.SupabaseDeliveryAreaDto
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcInfoBlue
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcWhite

@Composable
internal fun AddOrEditCategoryDialog(
  existing: AdminCategoryRowDto?,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onSave: (RpcAdminUpsertCategoryRequest) -> Unit,
) {
  val isEdit = existing != null
  var idText by remember(existing) { mutableStateOf(existing?.id.orEmpty()) }
  var name by remember(existing) { mutableStateOf(existing?.name.orEmpty()) }
  var subtitle by remember(existing) { mutableStateOf(existing?.subtitle.orEmpty()) }
  var imageKey by remember(existing) { mutableStateOf(existing?.imageKey ?: "PIZZA_TIKKA") }
  var imageUrl by remember(existing) { mutableStateOf(existing?.imageUrl.orEmpty()) }
  var sortOrderText by remember(existing) { mutableStateOf((existing?.sortOrder ?: 0).toString()) }
  var isActive by remember(existing) { mutableStateOf(existing?.isActive ?: true) }
  var errorText by remember { mutableStateOf<String?>(null) }

  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text(if (isEdit) "Edit Category" else "Create Category", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(
        modifier = Modifier.fillMaxWidth().heightIn(max = 420.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        if (!isEdit) {
          OutlinedTextField(value = idText, onValueChange = { idText = it }, label = { Text("Category ID (optional, e.g. WRAPS)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
        OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("Category Name *") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = subtitle, onValueChange = { subtitle = it }, label = { Text("Subtitle") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = imageKey, onValueChange = { imageKey = it }, label = { Text("Image Key") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
          listOf("PIZZA_TIKKA", "BURGER_ZINGER", "LOADED_FRIES", "NUGGETS", "DEAL_COMBO", "DRINK_PEPSI", "CALZONE").forEach { key ->
            FilterChip(selected = imageKey == key, onClick = { imageKey = key }, label = { Text(key, style = MaterialTheme.typography.labelSmall) }, modifier = Modifier.height(48.dp))
          }
        }
        OutlinedTextField(value = imageUrl, onValueChange = { imageUrl = it }, label = { Text("Image URL (optional HTTPS)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = sortOrderText, onValueChange = { sortOrderText = it }, label = { Text("Sort Order") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.fillMaxWidth())
        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
          Text("Active (visible in customer app)", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
          Switch(checked = isActive, onCheckedChange = { isActive = it })
        }
        errorText?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = BfcRed) }
      }
    },
    confirmButton = {
      Button(
        enabled = !isMutating,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        onClick = {
          if (name.trim().length < 2) {
            errorText = "Category name must be at least 2 characters."
          } else {
            errorText = null
            onSave(
              RpcAdminUpsertCategoryRequest(
                id = existing?.id ?: idText.trim(),
                name = name.trim(),
                subtitle = subtitle.trim(),
                imageKey = imageKey.trim().ifBlank { "PIZZA_TIKKA" },
                imageUrl = imageUrl.trim().ifBlank { null },
                sortOrder = sortOrderText.toIntOrNull() ?: 0,
                isActive = isActive,
              )
            )
          }
        },
        modifier = Modifier.height(48.dp),
      ) { Text(if (isMutating) "Saving..." else "Save Category", color = BfcWhite, fontWeight = FontWeight.Bold) }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
internal fun AddOrEditProductDialog(
  existing: AdminProductRowDto?,
  categories: List<AdminCategoryRowDto>,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onSave: (RpcAdminUpsertProductRequest) -> Unit,
) {
  val isEdit = existing != null
  var name by remember(existing) { mutableStateOf(existing?.name.orEmpty()) }
  var categoryId by remember(existing, categories) {
    mutableStateOf(existing?.categoryId ?: categories.firstOrNull()?.id.orEmpty())
  }
  var description by remember(existing) { mutableStateOf(existing?.description.orEmpty()) }
  var imageKey by remember(existing) { mutableStateOf(existing?.imageKey ?: "PIZZA_TIKKA") }
  var imageUrl by remember(existing) { mutableStateOf(existing?.imageUrl.orEmpty()) }
  var basePriceText by remember(existing) { mutableStateOf((existing?.baseRetailPricePkr ?: 0).takeIf { it > 0 }?.toString().orEmpty()) }
  var originalPriceText by remember(existing) { mutableStateOf(existing?.originalRetailPricePkr?.toString().orEmpty()) }
  var halfPriceText by remember(existing) { mutableStateOf(existing?.halfRetailPricePkr?.toString().orEmpty()) }
  var fullPriceText by remember(existing) { mutableStateOf(existing?.fullRetailPricePkr?.toString().orEmpty()) }
  var prepLabel by remember(existing) { mutableStateOf(existing?.prepMinutesLabel ?: "20-25 min") }
  var badgeLabel by remember(existing) { mutableStateOf(existing?.badgeLabel.orEmpty()) }
  var sortOrderText by remember(existing) { mutableStateOf((existing?.sortOrder ?: 0).toString()) }
  var spiceLevel by remember(existing) { mutableIntStateOf(existing?.spiceLevel ?: 0) }
  var isAvailable by remember(existing) { mutableStateOf(existing?.isAvailable ?: true) }
  var isActive by remember(existing) { mutableStateOf(existing?.isActive ?: true) }
  var isPopular by remember(existing) { mutableStateOf(existing?.isPopular ?: false) }
  var isBestSeller by remember(existing) { mutableStateOf(existing?.isBestSeller ?: false) }
  var isRecommended by remember(existing) { mutableStateOf(existing?.isRecommended ?: false) }
  var errorText by remember { mutableStateOf<String?>(null) }

  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text(if (isEdit) "Edit Global Product" else "Create Global Product", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(
        modifier = Modifier.fillMaxWidth().heightIn(max = 460.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        Text(
          text = "Customer retail prices only. Changing prices here never modifies past order snapshots.",
          style = MaterialTheme.typography.bodySmall,
          color = BfcInfoBlue,
        )
        OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("Product Name *") }, singleLine = true, modifier = Modifier.fillMaxWidth())

        Text("Category *", style = MaterialTheme.typography.labelMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
          categories.forEach { cat ->
            FilterChip(
              selected = categoryId == cat.id,
              onClick = { categoryId = cat.id },
              label = { Text(cat.name) },
              colors = FilterChipDefaults.filterChipColors(selectedContainerColor = BfcRed, selectedLabelColor = BfcWhite),
              modifier = Modifier.height(48.dp),
            )
          }
        }

        OutlinedTextField(value = description, onValueChange = { description = it }, label = { Text("Description") }, maxLines = 2, modifier = Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = basePriceText, onValueChange = { basePriceText = it }, label = { Text("Retail PKR *") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
          OutlinedTextField(value = originalPriceText, onValueChange = { originalPriceText = it }, label = { Text("Was PKR") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = halfPriceText, onValueChange = { halfPriceText = it }, label = { Text("Half Plate PKR") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
          OutlinedTextField(value = fullPriceText, onValueChange = { fullPriceText = it }, label = { Text("Full Plate PKR") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
        }
        OutlinedTextField(value = imageKey, onValueChange = { imageKey = it }, label = { Text("Bundled Image Key") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
          BFC_IMAGE_KEY_PRESETS.forEach { key ->
            FilterChip(selected = imageKey == key, onClick = { imageKey = key }, label = { Text(key, style = MaterialTheme.typography.labelSmall) }, modifier = Modifier.height(48.dp))
          }
        }
        OutlinedTextField(value = imageUrl, onValueChange = { imageUrl = it }, label = { Text("Image URL (optional HTTPS)") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          OutlinedTextField(value = prepLabel, onValueChange = { prepLabel = it }, label = { Text("Prep Time") }, singleLine = true, modifier = Modifier.weight(1f))
          OutlinedTextField(value = badgeLabel, onValueChange = { badgeLabel = it }, label = { Text("Badge (e.g. Hot)") }, singleLine = true, modifier = Modifier.weight(1f))
        }
        OutlinedTextField(value = sortOrderText, onValueChange = { sortOrderText = it }, label = { Text("Sort Order") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.fillMaxWidth())

        Text("Spice Level", style = MaterialTheme.typography.labelMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          listOf(0 to "Mild", 1 to "Medium", 2 to "Spicy").forEach { (lvl, lbl) ->
            FilterChip(selected = spiceLevel == lvl, onClick = { spiceLevel = lvl }, label = { Text(lbl) }, modifier = Modifier.height(48.dp))
          }
        }

        ToggleLine("Active (listed in catalog)", isActive) { isActive = it }
        ToggleLine("Available to order", isAvailable) { isAvailable = it }
        ToggleLine("Popular section", isPopular) { isPopular = it }
        ToggleLine("Best seller", isBestSeller) { isBestSeller = it }
        ToggleLine("Recommended", isRecommended) { isRecommended = it }

        errorText?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = BfcRed) }
      }
    },
    confirmButton = {
      Button(
        enabled = !isMutating,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        onClick = {
          val base = basePriceText.toIntOrNull()
          val orig = originalPriceText.trim().takeIf { it.isNotEmpty() }?.toIntOrNull()
          val half = halfPriceText.trim().takeIf { it.isNotEmpty() }?.toIntOrNull()
          val full = fullPriceText.trim().takeIf { it.isNotEmpty() }?.toIntOrNull()
          when {
            name.trim().length < 2 -> errorText = "Product name must be at least 2 characters."
            categoryId.isBlank() -> errorText = "Select a category."
            base == null || base < 0 -> errorText = "Enter a valid non-negative retail price."
            (orig != null && orig < 0) || (half != null && half < 0) || (full != null && full < 0) ->
              errorText = "Prices cannot be negative."
            else -> {
              errorText = null
              onSave(
                RpcAdminUpsertProductRequest(
                  id = existing?.id.orEmpty(),
                  categoryId = categoryId,
                  name = name.trim(),
                  description = description.trim(),
                  imageKey = imageKey.trim().ifBlank { "PIZZA_TIKKA" },
                  imageUrl = imageUrl.trim().ifBlank { null },
                  baseRetailPricePkr = base,
                  originalRetailPricePkr = orig,
                  halfRetailPricePkr = half,
                  fullRetailPricePkr = full,
                  prepMinutesLabel = prepLabel.trim().ifBlank { "20-25 min" },
                  isAvailable = isAvailable,
                  isPopular = isPopular,
                  isBestSeller = isBestSeller,
                  isRecommended = isRecommended,
                  badgeLabel = badgeLabel.trim().ifBlank { null },
                  spiceLevel = spiceLevel,
                  isActive = isActive,
                  sortOrder = sortOrderText.toIntOrNull() ?: 0,
                )
              )
            }
          }
        },
        modifier = Modifier.height(48.dp),
      ) { Text(if (isMutating) "Saving..." else "Save Product", color = BfcWhite, fontWeight = FontWeight.Bold) }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
private fun ToggleLine(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
  Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
    Text(label, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
    Switch(checked = checked, onCheckedChange = onChange)
  }
}

@Composable
internal fun AreaRetailOverrideDialog(
  product: AdminProductRowDto,
  deliveryAreas: List<SupabaseDeliveryAreaDto>,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onSave: (RpcAdminSetAreaOverrideRequest) -> Unit,
) {
  var selectedAreaId by remember { mutableStateOf(deliveryAreas.firstOrNull()?.id.orEmpty()) }
  val existingOv = product.areaOverrides.firstOrNull { it.areaId == selectedAreaId }
  var stdText by remember(selectedAreaId) { mutableStateOf(existingOv?.standardPricePkr?.toString().orEmpty()) }
  var halfText by remember(selectedAreaId) { mutableStateOf(existingOv?.halfPricePkr?.toString().orEmpty()) }
  var fullText by remember(selectedAreaId) { mutableStateOf(existingOv?.fullPricePkr?.toString().orEmpty()) }
  var reason by remember { mutableStateOf("Area retail price adjustment") }

  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text("Area Retail Override", fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      Column(
        modifier = Modifier.fillMaxWidth().heightIn(max = 400.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(8.dp),
      ) {
        Text("${product.name} (Global base Rs.${product.baseRetailPricePkr})", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
        if (deliveryAreas.isEmpty()) {
          Text("No active delivery areas loaded.", style = MaterialTheme.typography.bodySmall, color = BfcRed)
        } else {
          Row(modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            deliveryAreas.forEach { area ->
              FilterChip(
                selected = selectedAreaId == area.id,
                onClick = { selectedAreaId = area.id },
                label = { Text(area.name) },
                modifier = Modifier.height(48.dp),
              )
            }
          }
          OutlinedTextField(value = stdText, onValueChange = { stdText = it }, label = { Text("Standard Override PKR") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.fillMaxWidth())
          Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(value = halfText, onValueChange = { halfText = it }, label = { Text("Half PKR") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
            OutlinedTextField(value = fullText, onValueChange = { fullText = it }, label = { Text("Full PKR") }, singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
          }
          OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("Reason") }, singleLine = true, modifier = Modifier.fillMaxWidth())

          if (existingOv != null) {
            OutlinedButton(
              onClick = {
                onSave(
                  RpcAdminSetAreaOverrideRequest(
                    areaId = selectedAreaId,
                    productId = product.id,
                    isActive = false,
                    reason = reason.trim().ifBlank { "Remove area override" },
                  )
                )
              },
              enabled = !isMutating,
              border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.6f)),
              modifier = Modifier.fillMaxWidth().height(48.dp),
            ) { Text("Remove Active Override for This Area", color = BfcRed, fontWeight = FontWeight.Bold) }
          }
        }
      }
    },
    confirmButton = {
      Button(
        enabled = !isMutating && selectedAreaId.isNotBlank(),
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        onClick = {
          onSave(
            RpcAdminSetAreaOverrideRequest(
              areaId = selectedAreaId,
              productId = product.id,
              standardPricePkr = stdText.trim().takeIf { it.isNotEmpty() }?.toIntOrNull(),
              halfPricePkr = halfText.trim().takeIf { it.isNotEmpty() }?.toIntOrNull(),
              fullPricePkr = fullText.trim().takeIf { it.isNotEmpty() }?.toIntOrNull(),
              isActive = true,
              reason = reason.trim().ifBlank { "Area retail price override" },
            )
          )
        },
        modifier = Modifier.height(48.dp),
      ) { Text(if (isMutating) "Saving..." else "Save Override", color = BfcWhite, fontWeight = FontWeight.Bold) }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Close") }
    },
  )
}

@Composable
internal fun SupplyPriceReviewDialog(
  row: AdminSupplyPriceRowDto,
  approve: Boolean,
  isMutating: Boolean,
  onDismiss: () -> Unit,
  onConfirm: (String) -> Unit,
  variant: AdminSupplyVariantDto? = null,
) {
  var reason by remember { mutableStateOf("") }
  val targetDesc = if (variant != null) {
    val vLabel = variant.pendingDisplayName?.takeIf { it.isNotBlank() } ?: variant.displayName
    "${row.merchantName} — ${row.productName} ($vLabel)"
  } else {
    "${row.merchantName} — ${row.productName}"
  }
  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = {
      Text(
        text = when {
          variant != null && approve -> "Approve Variant Price"
          variant != null -> "Reject Variant Price"
          approve -> "Approve Supply Price"
          else -> "Reject Supply Price"
        },
        fontWeight = FontWeight.Bold,
        color = BfcCharcoal,
      )
    },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
          text = if (approve) {
            "Activates the proposed supply price for $targetDesc and appends an immutable record to price_lists."
          } else {
            "Rejects the pending change for $targetDesc (any previously approved price stays active) and notifies the merchant."
          },
          style = MaterialTheme.typography.bodySmall,
          color = BfcMutedText,
        )
        OutlinedTextField(
          value = reason,
          onValueChange = { reason = it },
          label = { Text(if (approve) "Approval Note (optional)" else "Rejection Reason (min 3 chars) *") },
          maxLines = 3,
          modifier = Modifier.fillMaxWidth(),
        )
      }
    },
    confirmButton = {
      Button(
        onClick = { onConfirm(reason.trim()) },
        enabled = !isMutating && (approve || reason.trim().length >= 3),
        colors = ButtonDefaults.buttonColors(containerColor = if (approve) BfcSuccess else BfcRed),
        modifier = Modifier.height(48.dp),
      ) { Text(if (isMutating) "Saving..." else if (approve) "Approve" else "Reject", color = BfcWhite, fontWeight = FontWeight.Bold) }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Cancel") }
    },
  )
}

@Composable
internal fun PriceHistoryDialog(
  title: String,
  entries: List<AdminPriceHistoryRowDto>,
  isLoading: Boolean,
  onDismiss: () -> Unit,
) {
  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = { Text(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = BfcCharcoal) },
    text = {
      if (isLoading) {
        Box(modifier = Modifier.fillMaxWidth().padding(20.dp), contentAlignment = Alignment.Center) {
          CircularProgressIndicator(color = BfcRed, modifier = Modifier.size(28.dp))
        }
      } else if (entries.isEmpty()) {
        Text("No historical price revisions recorded yet.", style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      } else {
        Column(
          modifier = Modifier.fillMaxWidth().heightIn(max = 380.dp).verticalScroll(rememberScrollState()),
          verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          entries.forEachIndexed { idx, entry ->
            if (idx > 0) HorizontalDivider(color = BfcBorder)
            Surface(shape = RoundedCornerShape(10.dp), color = BfcBackground, modifier = Modifier.fillMaxWidth()) {
              Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(
                  text = if (entry.type == "AREA_RETAIL_OVERRIDE") "Area Override: ${entry.areaName ?: entry.areaId}" else "Supply: ${entry.merchantName ?: entry.merchantId}",
                  style = MaterialTheme.typography.labelMedium,
                  color = BfcCharcoal,
                  fontWeight = FontWeight.Bold,
                )
                Text(
                  text = "Std ${entry.standardPricePkr?.let { "Rs.$it" } ?: "—"} • H ${entry.halfPricePkr?.let { "Rs.$it" } ?: "—"} / F ${entry.fullPricePkr?.let { "Rs.$it" } ?: "—"}",
                  style = MaterialTheme.typography.bodySmall,
                  color = BfcInfoBlue,
                )
                Text(
                  text = "${entry.effectiveLabel} PKT • ${if (entry.isActive) "ACTIVE" else "SUPERSEDED"}",
                  style = MaterialTheme.typography.labelSmall,
                  color = BfcMutedText,
                )
              }
            }
          }
        }
      }
    },
    confirmButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.height(48.dp)) { Text("Close", color = BfcCharcoal, fontWeight = FontWeight.Bold) }
    },
  )
}
