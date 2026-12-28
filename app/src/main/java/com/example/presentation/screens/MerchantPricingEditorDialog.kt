package com.example.presentation.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.example.data.supabase.RpcMerchantSubmitProductPricingRequest
import com.example.data.supabase.RpcMerchantVariantInputDto
import com.example.domain.model.MerchantChargeCalculator
import com.example.domain.model.MerchantProductPricingItem
import com.example.domain.model.PricingCalculator
import com.example.domain.model.PricingMode
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcInfoBlue
import com.example.ui.theme.BfcInfoBlueSoft
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcOrangeSoft
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcSuccessSoft
import com.example.ui.theme.BfcWhite
import java.math.BigDecimal

private data class DraftVariantUi(
  val localKey: String,
  val variantId: String?,
  val displayName: String,
  val sizeMeasurement: String,
  val description: String,
  val priceText: String,
  val isActive: Boolean,
  val approvalStatus: String,
  val rejectionReason: String?,
)

@Composable
fun MerchantPricingEditorDialog(
  item: MerchantProductPricingItem,
  isBusy: Boolean,
  onDismiss: () -> Unit,
  onSubmit: (RpcMerchantSubmitProductPricingRequest) -> Unit,
  onToggleVariantActive: (variantId: String, isActive: Boolean) -> Unit = { _, _ -> },
  onDeleteDraftVariant: (variantId: String, onDone: (Boolean) -> Unit) -> Unit = { _, _ -> },
) {
  val initialMode = item.pendingPricingMode ?: item.pricingMode
  var selectedMode by remember(item.productId) { mutableStateOf(initialMode) }

  var stdText by remember(item.productId) {
    mutableStateOf((item.pendingBaseStdPkr ?: item.approvedBaseStdPkr)?.stripTrailingZeros()?.toPlainString().orEmpty())
  }
  var halfLabel by remember(item.productId) {
    mutableStateOf((item.pendingHalfLabel ?: item.halfLabel).ifBlank { "Half" })
  }
  var fullLabel by remember(item.productId) {
    mutableStateOf((item.pendingFullLabel ?: item.fullLabel).ifBlank { "Full" })
  }
  var isHalfActive by remember(item.productId) {
    mutableStateOf(item.pendingIsHalfActive ?: item.isHalfActive)
  }
  var isFullActive by remember(item.productId) {
    mutableStateOf(item.pendingIsFullActive ?: item.isFullActive)
  }
  var halfPriceText by remember(item.productId) {
    mutableStateOf((item.pendingBaseHalfPkr ?: item.approvedBaseHalfPkr)?.stripTrailingZeros()?.toPlainString().orEmpty())
  }
  var fullPriceText by remember(item.productId) {
    mutableStateOf((item.pendingBaseFullPkr ?: item.approvedBaseFullPkr)?.stripTrailingZeros()?.toPlainString().orEmpty())
  }

  val draftVariants = remember(item.productId) {
    mutableStateListOf<DraftVariantUi>().apply {
      item.variants.sortedBy { it.sortOrder }.forEachIndexed { idx, v ->
        add(
          DraftVariantUi(
            localKey = v.variantId ?: "init_$idx",
            variantId = v.variantId,
            displayName = (v.pendingDisplayName ?: v.displayName),
            sizeMeasurement = (v.pendingSizeMeasurement ?: v.sizeMeasurement),
            description = (v.pendingDescription ?: v.description),
            priceText = (v.pendingBasePricePkr ?: v.merchantBasePricePkr)?.stripTrailingZeros()?.toPlainString().orEmpty(),
            isActive = v.isActive,
            approvalStatus = v.approvalStatus,
            rejectionReason = v.rejectionReason,
          )
        )
      }
      if (isEmpty() && initialMode == PricingMode.VARIANT) {
        add(
          DraftVariantUi(
            localKey = "new_0",
            variantId = null,
            displayName = "",
            sizeMeasurement = "",
            description = "",
            priceText = "",
            isActive = true,
            approvalStatus = "DRAFT",
            rejectionReason = null,
          )
        )
      }
    }
  }
  var validationError by remember(item.productId) { mutableStateOf<String?>(null) }

  fun buildAndSubmit(submitForApproval: Boolean) {
    validationError = null
    when (selectedMode) {
      PricingMode.FIXED -> {
        val price = PricingCalculator.parseDecimal(stdText)
        if (price == null || price <= BigDecimal.ZERO) {
          validationError = "Enter a valid positive base price in PKR."
          return
        }
        onSubmit(
          RpcMerchantSubmitProductPricingRequest(
            productId = item.productId,
            pricingMode = PricingMode.FIXED.name,
            standardPkr = price.toDouble(),
            submitForApproval = submitForApproval,
          )
        )
      }
      PricingMode.HALF_FULL -> {
        val halfPrice = if (isHalfActive) PricingCalculator.parseDecimal(halfPriceText) else null
        val fullPrice = if (isFullActive) PricingCalculator.parseDecimal(fullPriceText) else null
        if (!isHalfActive && !isFullActive) {
          validationError = "Enable at least one option (Half or Full)."
          return
        }
        if (isHalfActive && (halfPrice == null || halfPrice <= BigDecimal.ZERO)) {
          validationError = "Enter a positive base price for ${halfLabel.ifBlank { "Half" }}."
          return
        }
        if (isFullActive && (fullPrice == null || fullPrice <= BigDecimal.ZERO)) {
          validationError = "Enter a positive base price for ${fullLabel.ifBlank { "Full" }}."
          return
        }
        onSubmit(
          RpcMerchantSubmitProductPricingRequest(
            productId = item.productId,
            pricingMode = PricingMode.HALF_FULL.name,
            halfPkr = halfPrice?.toDouble(),
            fullPkr = fullPrice?.toDouble(),
            halfLabel = halfLabel.trim().ifBlank { "Half" },
            fullLabel = fullLabel.trim().ifBlank { "Full" },
            isHalfActive = isHalfActive,
            isFullActive = isFullActive,
            submitForApproval = submitForApproval,
          )
        )
      }
      PricingMode.VARIANT -> {
        if (draftVariants.isEmpty()) {
          validationError = "Add at least one variant."
          return
        }
        val activeSeen = mutableSetOf<String>()
        val inputs = mutableListOf<RpcMerchantVariantInputDto>()
        draftVariants.forEachIndexed { idx, row ->
          val cleanName = row.displayName.trim()
          if (cleanName.isEmpty()) {
            validationError = "Variant #${idx + 1} requires a display name."
            return
          }
          val price = PricingCalculator.parseDecimal(row.priceText)
          if (price == null || price <= BigDecimal.ZERO) {
            validationError = "Variant \"$cleanName\" requires a positive base price."
            return
          }
          if (row.isActive) {
            val norm = cleanName.lowercase().replace(Regex("\\s+"), " ")
            if (!activeSeen.add(norm)) {
              validationError = "Duplicate active variant name: \"$cleanName\"."
              return
            }
          }
          inputs += RpcMerchantVariantInputDto(
            variantId = row.variantId,
            displayName = cleanName,
            description = row.description.trim(),
            sizeMeasurement = row.sizeMeasurement.trim(),
            sortOrder = idx,
            isActive = row.isActive,
            merchantBasePricePkr = price.toDouble(),
          )
        }
        if (inputs.none { it.isActive }) {
          validationError = "Keep at least one active variant enabled."
          return
        }
        onSubmit(
          RpcMerchantSubmitProductPricingRequest(
            productId = item.productId,
            pricingMode = PricingMode.VARIANT.name,
            variants = inputs,
            submitForApproval = submitForApproval,
          )
        )
      }
    }
  }

  AlertDialog(
    onDismissRequest = onDismiss,
    containerColor = BfcWhite,
    title = {
      Column {
        Text("Configure Product Pricing", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = BfcCharcoal)
        Text(item.productName, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
      }
    },
    text = {
      Column(
        modifier = Modifier
          .fillMaxWidth()
          .heightIn(max = 460.dp)
          .verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(10.dp),
      ) {
        Surface(shape = RoundedCornerShape(10.dp), color = BfcInfoBlueSoft, modifier = Modifier.fillMaxWidth()) {
          Text(
            text = "Already-approved live prices remain active until Super Admin approves your updates. Preview below uses 15% default rate; final charge is computed on the server using your assigned rate.",
            style = MaterialTheme.typography.labelSmall,
            color = BfcInfoBlue,
            modifier = Modifier.padding(10.dp),
          )
        }

        Text("Pricing Mode", style = MaterialTheme.typography.labelMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        Row(
          modifier = Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          PricingMode.entries.forEach { mode ->
            FilterChip(
              selected = selectedMode == mode,
              onClick = {
                selectedMode = mode
                validationError = null
                if (mode == PricingMode.VARIANT && draftVariants.isEmpty()) {
                  draftVariants.add(
                    DraftVariantUi("new_0", null, "", "", "", "", true, "DRAFT", null)
                  )
                }
              },
              label = { Text(mode.label) },
              modifier = Modifier.heightIn(min = 48.dp).testTag("merchant_pricing_mode_${mode.name.lowercase()}"),
            )
          }
        }

        when (selectedMode) {
          PricingMode.FIXED -> {
            OutlinedTextField(
              value = stdText,
              onValueChange = { stdText = it },
              label = { Text("Merchant Base Price (PKR)") },
              keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
              singleLine = true,
              modifier = Modifier.fillMaxWidth().testTag("merchant_fixed_price_input"),
            )
            DecimalMarkupPreview(stdText)
          }

          PricingMode.HALF_FULL -> {
            Surface(shape = RoundedCornerShape(12.dp), color = BfcBackground, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
              Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                  Text("Enable Option 1", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                  Switch(
                    checked = isHalfActive,
                    onCheckedChange = { isHalfActive = it },
                    modifier = Modifier.testTag("merchant_half_active_switch"),
                  )
                }
                OutlinedTextField(
                  value = halfLabel,
                  onValueChange = { halfLabel = it },
                  label = { Text("Custom Label (e.g. Half / Regular)") },
                  singleLine = true,
                  modifier = Modifier.fillMaxWidth().testTag("merchant_half_label_input"),
                )
                OutlinedTextField(
                  value = halfPriceText,
                  onValueChange = { halfPriceText = it },
                  label = { Text("Base Price (PKR)") },
                  enabled = isHalfActive,
                  keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                  singleLine = true,
                  modifier = Modifier.fillMaxWidth().testTag("merchant_half_price_input"),
                )
                if (isHalfActive) DecimalMarkupPreview(halfPriceText)
              }
            }

            Surface(shape = RoundedCornerShape(12.dp), color = BfcBackground, border = BorderStroke(1.dp, BfcBorder), modifier = Modifier.fillMaxWidth()) {
              Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                  Text("Enable Option 2", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                  Switch(
                    checked = isFullActive,
                    onCheckedChange = { isFullActive = it },
                    modifier = Modifier.testTag("merchant_full_active_switch"),
                  )
                }
                OutlinedTextField(
                  value = fullLabel,
                  onValueChange = { fullLabel = it },
                  label = { Text("Custom Label (e.g. Full / Family)") },
                  singleLine = true,
                  modifier = Modifier.fillMaxWidth().testTag("merchant_full_label_input"),
                )
                OutlinedTextField(
                  value = fullPriceText,
                  onValueChange = { fullPriceText = it },
                  label = { Text("Base Price (PKR)") },
                  enabled = isFullActive,
                  keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                  singleLine = true,
                  modifier = Modifier.fillMaxWidth().testTag("merchant_full_price_input"),
                )
                if (isFullActive) DecimalMarkupPreview(fullPriceText)
              }
            }
          }

          PricingMode.VARIANT -> {
            draftVariants.forEachIndexed { idx, row ->
              Surface(
                shape = RoundedCornerShape(12.dp),
                color = BfcBackground,
                border = BorderStroke(1.dp, BfcBorder),
                modifier = Modifier.fillMaxWidth().testTag("merchant_variant_editor_$idx"),
              ) {
                Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                  Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                  ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                      Text("Variant #${idx + 1}", style = MaterialTheme.typography.labelLarge, color = BfcCharcoal, fontWeight = FontWeight.Bold)
                      Box(
                        modifier = Modifier
                          .clip(RoundedCornerShape(6.dp))
                          .background(if (row.approvalStatus == "APPROVED") BfcSuccessSoft else BfcOrangeSoft)
                          .padding(horizontal = 6.dp, vertical = 2.dp),
                      ) {
                        Text(
                          row.approvalStatus,
                          style = MaterialTheme.typography.labelSmall,
                          color = if (row.approvalStatus == "APPROVED") BfcSuccess else BfcOrange,
                          fontWeight = FontWeight.Bold,
                        )
                      }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                      if (idx > 0) {
                        IconButton(onClick = {
                          val moved = draftVariants.removeAt(idx)
                          draftVariants.add(idx - 1, moved)
                        }) {
                          Icon(Icons.Filled.ArrowUpward, contentDescription = "Move variant up", modifier = Modifier.size(18.dp))
                        }
                      }
                      if (idx < draftVariants.lastIndex) {
                        IconButton(onClick = {
                          val moved = draftVariants.removeAt(idx)
                          draftVariants.add(idx + 1, moved)
                        }) {
                          Icon(Icons.Filled.ArrowDownward, contentDescription = "Move variant down", modifier = Modifier.size(18.dp))
                        }
                      }
                      if (row.variantId == null || row.approvalStatus == "DRAFT") {
                        IconButton(onClick = {
                          val vid = row.variantId
                          if (vid == null) {
                            draftVariants.removeAt(idx)
                          } else {
                            onDeleteDraftVariant(vid) { ok -> if (ok) draftVariants.removeAt(idx) }
                          }
                        }) {
                          Icon(Icons.Filled.DeleteOutline, contentDescription = "Delete draft variant", tint = BfcRed, modifier = Modifier.size(18.dp))
                        }
                      }
                    }
                  }

                  OutlinedTextField(
                    value = row.displayName,
                    onValueChange = { draftVariants[idx] = row.copy(displayName = it) },
                    label = { Text("Display Name * (e.g. Large / 1 Kg)") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth().testTag("variant_name_input_$idx"),
                  )
                  Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                      value = row.sizeMeasurement,
                      onValueChange = { draftVariants[idx] = row.copy(sizeMeasurement = it) },
                      label = { Text("Size / Weight") },
                      singleLine = true,
                      modifier = Modifier.weight(1f),
                    )
                    OutlinedTextField(
                      value = row.priceText,
                      onValueChange = { draftVariants[idx] = row.copy(priceText = it) },
                      label = { Text("Base PKR *") },
                      keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                      singleLine = true,
                      modifier = Modifier.weight(1f).testTag("variant_price_input_$idx"),
                    )
                  }
                  OutlinedTextField(
                    value = row.description,
                    onValueChange = { draftVariants[idx] = row.copy(description = it) },
                    label = { Text("Description (optional)") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                  )
                  Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                    Text("Active for customers (once approved)", style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
                    Switch(
                      checked = row.isActive,
                      onCheckedChange = { checked ->
                        draftVariants[idx] = row.copy(isActive = checked)
                        val vid = row.variantId
                        if (vid != null && row.approvalStatus == "APPROVED") {
                          onToggleVariantActive(vid, checked)
                        }
                      },
                    )
                  }
                  DecimalMarkupPreview(row.priceText)
                  row.rejectionReason?.let { rr ->
                    Text("Rejected: $rr", style = MaterialTheme.typography.labelSmall, color = BfcRed)
                  }
                }
              }
            }
            OutlinedButton(
              onClick = {
                draftVariants.add(
                  DraftVariantUi(
                    localKey = "new_${System.nanoTime()}",
                    variantId = null,
                    displayName = "",
                    sizeMeasurement = "",
                    description = "",
                    priceText = "",
                    isActive = true,
                    approvalStatus = "DRAFT",
                    rejectionReason = null,
                  )
                )
              },
              modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag("merchant_add_variant_button"),
            ) {
              Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcRed)
              Spacer(Modifier.width(6.dp))
              Text("Add Another Variant", color = BfcRed, fontWeight = FontWeight.Bold)
            }
          }
        }

        validationError?.let { err ->
          Text(err, style = MaterialTheme.typography.bodySmall, color = BfcRed, fontWeight = FontWeight.SemiBold)
        }
      }
    },
    confirmButton = {
      Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedButton(
          enabled = !isBusy,
          onClick = { buildAndSubmit(submitForApproval = false) },
          modifier = Modifier.heightIn(min = 48.dp).testTag("merchant_save_draft_button"),
        ) {
          Text("Save Draft", color = BfcCharcoal, fontWeight = FontWeight.SemiBold)
        }
        Button(
          enabled = !isBusy,
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          onClick = { buildAndSubmit(submitForApproval = true) },
          modifier = Modifier.heightIn(min = 48.dp).testTag("merchant_submit_pricing_button"),
        ) {
          Text("Submit", color = BfcWhite, fontWeight = FontWeight.Bold)
        }
      }
    },
    dismissButton = {
      TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) {
        Text("Cancel")
      }
    },
  )
}

@Composable
private fun DecimalMarkupPreview(rawPrice: String) {
  val parsed = PricingCalculator.parseDecimal(rawPrice) ?: return
  if (parsed <= BigDecimal.ZERO) return
  val rate = MerchantChargeCalculator.DEFAULT_NEW_MERCHANT_PERCENT
  val estCust = PricingCalculator.calculateCustomerPrice(parsed, rate)
  val estFee = PricingCalculator.calculateMarkupAmount(parsed, rate)
  Text(
    text = "Preview (+${PricingCalculator.formatPercent(rate)} default): +${PricingCalculator.formatPkr(estFee)} → ${PricingCalculator.formatPkr(estCust)} customer",
    style = MaterialTheme.typography.labelSmall,
    color = BfcSuccess,
    fontWeight = FontWeight.SemiBold,
  )
}
