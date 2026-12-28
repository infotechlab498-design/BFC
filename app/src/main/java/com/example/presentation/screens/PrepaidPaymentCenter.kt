package com.example.presentation.screens

import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.AccountBalance
import androidx.compose.material.icons.filled.AccountBalanceWallet
import androidx.compose.material.icons.filled.Chat
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.WarningAmber
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil.compose.AsyncImage
import com.example.data.supabase.SupabaseBfcRepository
import com.example.domain.model.CustomerOrder
import com.example.domain.model.PaymentProviderCatalog
import com.example.domain.model.PublicPaymentAccount
import com.example.domain.model.PublicSupportContact
import com.example.domain.model.formatPkr
import com.example.presentation.components.BfcPrimaryButton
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
import com.example.util.ExternalPaymentLauncher
import com.example.util.LaunchAppResult

@Composable
fun EnhancedBfcReceivingAccountsCard(
  accounts: List<PublicPaymentAccount>,
  selectedProvider: String?,
  payableAmountPkr: Int,
  onSelectProvider: (String) -> Unit,
  supportContact: PublicSupportContact? = null,
  orderCode: String? = null,
  onActionFeedback: (String) -> Unit = {},
  modifier: Modifier = Modifier,
) {
  val context = LocalContext.current
  var copiedKey by remember { mutableStateOf<String?>(null) }
  var localFeedback by remember { mutableStateOf<String?>(null) }
  var missingAppDialog by remember { mutableStateOf<LaunchAppResult.NotInstalledWithStore?>(null) }

  Surface(
    shape = RoundedCornerShape(14.dp),
    color = BfcBackground,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = modifier.fillMaxWidth().testTag("bfc_receiving_accounts_card"),
  ) {
    Column(modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
      Text(
        text = "BFC Official Receiving Accounts",
        style = MaterialTheme.typography.titleSmall,
        color = BfcCharcoal,
        fontWeight = FontWeight.Bold,
      )

      // Payable amount summary banner with 1-tap copy
      Surface(
        shape = RoundedCornerShape(10.dp),
        color = BfcSuccessSoft,
        border = BorderStroke(1.dp, BfcSuccess.copy(alpha = 0.35f)),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Row(
          modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
          horizontalArrangement = Arrangement.SpaceBetween,
          verticalAlignment = Alignment.CenterVertically,
        ) {
          Column(modifier = Modifier.weight(1f)) {
            Text(
              text = "Exact Amount Payable",
              style = MaterialTheme.typography.labelSmall,
              color = BfcMutedText,
            )
            Text(
              text = formatPkr(payableAmountPkr),
              style = MaterialTheme.typography.titleMedium,
              color = BfcSuccess,
              fontWeight = FontWeight.ExtraBold,
            )
          }
          OutlinedButton(
            onClick = {
              val ok = ExternalPaymentLauncher.copyToClipboard(
                context = context,
                label = "BFC Payable Amount",
                value = payableAmountPkr.toString(),
              )
              if (ok) {
                copiedKey = "AMOUNT"
                onActionFeedback("Amount ${formatPkr(payableAmountPkr)} copied.")
              }
            },
            modifier = Modifier.heightIn(min = 48.dp).testTag("copy_exact_amount_button"),
          ) {
            Icon(Icons.Filled.ContentCopy, contentDescription = "Copy exact amount", modifier = Modifier.size(16.dp), tint = BfcCharcoal)
            Spacer(Modifier.width(6.dp))
            Text(
              text = if (copiedKey == "AMOUNT") "Copied" else "Copy Amount",
              color = BfcCharcoal,
              fontWeight = FontWeight.Bold,
            )
          }
        }
      }

      if (accounts.isEmpty()) {
        Text(
          text = "No online payment receiving accounts are currently enabled. Your prepaid order will remain in Awaiting Payment until BFC enables a wallet or bank account.",
          style = MaterialTheme.typography.bodySmall,
          color = BfcMutedText,
        )
      } else {
        val selected = accounts.firstOrNull { it.provider == selectedProvider } ?: accounts.first()
        val meta = PaymentProviderCatalog.resolve(selected.provider)
        val isBank = selected.providerType.equals("BANK", ignoreCase = true) || meta.providerType == "BANK"

        Row(
          modifier = Modifier.horizontalScroll(rememberScrollState()),
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          accounts.forEach { acc ->
            val accMeta = PaymentProviderCatalog.resolve(acc.provider)
            FilterChip(
              selected = acc.provider == selected.provider,
              onClick = {
                copiedKey = null
                localFeedback = null
                onSelectProvider(acc.provider)
              },
              label = { Text(acc.displayName.ifBlank { accMeta.displayTitle }) },
              modifier = Modifier
                .heightIn(min = 48.dp)
                .testTag("payment_provider_chip_${acc.provider.lowercase()}"),
            )
          }
        }

        Surface(
          shape = RoundedCornerShape(12.dp),
          color = BfcWhite,
          border = BorderStroke(1.dp, BfcBorder),
          modifier = Modifier.fillMaxWidth(),
        ) {
          Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(
              modifier = Modifier.fillMaxWidth(),
              horizontalArrangement = Arrangement.SpaceBetween,
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.weight(1f),
              ) {
                Icon(
                  imageVector = if (isBank) Icons.Filled.AccountBalance else Icons.Filled.AccountBalanceWallet,
                  contentDescription = null,
                  tint = BfcRed,
                  modifier = Modifier.size(18.dp),
                )
                Text(
                  text = selected.displayName.ifBlank { meta.displayTitle },
                  style = MaterialTheme.typography.titleSmall,
                  color = BfcRed,
                  fontWeight = FontWeight.Bold,
                )
              }
              Box(
                modifier = Modifier
                  .clip(RoundedCornerShape(8.dp))
                  .background(BfcInfoBlueSoft)
                  .padding(horizontal = 8.dp, vertical = 3.dp),
              ) {
                Text(
                  text = if (isBank) "BANK" else "WALLET",
                  style = MaterialTheme.typography.labelSmall,
                  color = BfcInfoBlue,
                  fontWeight = FontWeight.Bold,
                )
              }
            }

            Text(
              text = "Title: ${selected.accountTitle}",
              style = MaterialTheme.typography.bodyMedium,
              color = BfcCharcoal,
              fontWeight = FontWeight.SemiBold,
            )

            Row(
              modifier = Modifier.fillMaxWidth(),
              horizontalArrangement = Arrangement.SpaceBetween,
              verticalAlignment = Alignment.CenterVertically,
            ) {
              Column(modifier = Modifier.weight(1f)) {
                Text(
                  text = if (isBank) "Account Number" else "Mobile / Account #",
                  style = MaterialTheme.typography.labelSmall,
                  color = BfcMutedText,
                )
                Text(
                  text = selected.accountNumber,
                  style = MaterialTheme.typography.titleMedium,
                  color = BfcCharcoal,
                  fontWeight = FontWeight.ExtraBold,
                )
              }
              OutlinedButton(
                onClick = {
                  val ok = ExternalPaymentLauncher.copyToClipboard(
                    context = context,
                    label = "${meta.displayTitle} Account Number",
                    value = selected.accountNumber,
                  )
                  if (ok) {
                    copiedKey = "NUMBER"
                    onActionFeedback("${meta.displayTitle} account number copied.")
                  }
                },
                modifier = Modifier.heightIn(min = 48.dp).testTag("copy_payment_number_button"),
              ) {
                Icon(Icons.Filled.ContentCopy, contentDescription = "Copy account number", modifier = Modifier.size(16.dp), tint = BfcCharcoal)
                Spacer(Modifier.width(6.dp))
                Text(if (copiedKey == "NUMBER") "Copied" else "Copy #", color = BfcCharcoal, fontWeight = FontWeight.Bold)
              }
            }

            if (selected.iban.isNotBlank()) {
              HorizontalDivider(color = BfcBorder)
              Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
              ) {
                Column(modifier = Modifier.weight(1f)) {
                  Text("IBAN", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
                  Text(
                    text = selected.iban,
                    style = MaterialTheme.typography.bodyMedium,
                    color = BfcCharcoal,
                    fontWeight = FontWeight.Bold,
                  )
                }
                OutlinedButton(
                  onClick = {
                    val ok = ExternalPaymentLauncher.copyToClipboard(
                      context = context,
                      label = "${meta.displayTitle} IBAN",
                      value = selected.iban,
                    )
                    if (ok) {
                      copiedKey = "IBAN"
                      onActionFeedback("IBAN copied.")
                    }
                  },
                  modifier = Modifier.heightIn(min = 48.dp).testTag("copy_payment_iban_button"),
                ) {
                  Icon(Icons.Filled.ContentCopy, contentDescription = "Copy IBAN", modifier = Modifier.size(16.dp), tint = BfcCharcoal)
                  Spacer(Modifier.width(6.dp))
                  Text(if (copiedKey == "IBAN") "Copied" else "Copy IBAN", color = BfcCharcoal, fontWeight = FontWeight.Bold)
                }
              }
            }

            if (!selected.qrImageUrl.isNullOrBlank()) {
              AsyncImage(
                model = selected.qrImageUrl,
                contentDescription = "${selected.displayName} payment QR code",
                contentScale = ContentScale.Fit,
                modifier = Modifier.fillMaxWidth().height(160.dp),
              )
            }

            if (selected.instructions.isNotBlank()) {
              Text(selected.instructions, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            }

            Text(
              text = "Manual Super Admin verification: after placing your order, submit your transaction/reference ID. Submitting a reference does NOT auto-confirm payment.",
              style = MaterialTheme.typography.labelSmall,
              color = BfcOrange,
              fontWeight = FontWeight.SemiBold,
            )

            // Safe app launcher (never auto-verifies; zero PIN/OTP)
            Button(
              onClick = {
                when (val result = ExternalPaymentLauncher.launchExternalPaymentApp(context, selected.provider)) {
                  is LaunchAppResult.Launched -> {
                    val msg = "Opening ${result.providerTitle}. Complete transfer manually and return to submit your TID."
                    localFeedback = msg
                    onActionFeedback(msg)
                  }
                  is LaunchAppResult.NotInstalledWithStore -> {
                    missingAppDialog = result
                  }
                  is LaunchAppResult.ManualOnly -> {
                    val msg = "Open your ${result.providerTitle} app and transfer ${formatPkr(payableAmountPkr)} to ${selected.accountNumber}."
                    localFeedback = msg
                    onActionFeedback(msg)
                  }
                }
              },
              colors = ButtonDefaults.buttonColors(containerColor = BfcCharcoal),
              modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp)
                .testTag("open_payment_app_button"),
            ) {
              Icon(Icons.AutoMirrored.Filled.OpenInNew, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcWhite)
              Spacer(Modifier.width(8.dp))
              Text("Open ${meta.displayTitle} App", color = BfcWhite, fontWeight = FontWeight.Bold)
            }

            localFeedback?.let { msg ->
              Text(
                text = msg,
                style = MaterialTheme.typography.bodySmall,
                color = BfcInfoBlue,
                modifier = Modifier.testTag("external_payment_feedback_text"),
              )
            }
          }
        }
      }

      if (accounts.isEmpty()) {
        Text(
          text = "Manual Super Admin verification: after placing your order, submit your transaction/reference ID. Submitting a reference does NOT auto-confirm payment.",
          style = MaterialTheme.typography.labelSmall,
          color = BfcOrange,
          fontWeight = FontWeight.SemiBold,
        )
      }

      if (supportContact?.isAvailable == true) {
        OutlinedButton(
          onClick = {
            val activeAcc = accounts.firstOrNull { it.provider == selectedProvider } ?: accounts.firstOrNull()
            val providerLabel = activeAcc?.displayName?.ifBlank { activeAcc.provider }
            val opened = ExternalPaymentLauncher.openWhatsAppSupport(
              context = context,
              phoneNumber = supportContact.whatsappNumber,
              orderCode = orderCode,
              amountPkr = payableAmountPkr,
              providerName = providerLabel,
            )
            if (!opened) {
              val msg = "WhatsApp is not available on this device. Support: ${supportContact.whatsappNumber}"
              localFeedback = msg
              onActionFeedback(msg)
            }
          },
          border = BorderStroke(1.dp, BfcSuccess.copy(alpha = 0.6f)),
          modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .testTag("whatsapp_support_button"),
        ) {
          Icon(Icons.Filled.Chat, contentDescription = null, modifier = Modifier.size(18.dp), tint = BfcSuccess)
          Spacer(Modifier.width(8.dp))
          Text("Contact BFC on WhatsApp", color = BfcSuccess, fontWeight = FontWeight.Bold)
        }
      }

      Text(
        text = "Never share banking PINs, OTPs, or passwords with anyone.",
        style = MaterialTheme.typography.labelSmall,
        color = BfcMutedText,
      )
    }
  }

  missingAppDialog?.let { missing ->
    AlertDialog(
      onDismissRequest = { missingAppDialog = null },
      containerColor = BfcWhite,
      title = {
        Text(
          text = "${missing.providerTitle} Not Installed",
          fontWeight = FontWeight.Bold,
          color = BfcCharcoal,
        )
      },
      text = {
        Text(
          text = "${missing.providerTitle} was not detected on this device. You can install it from Google Play Store or transfer manually using the account details shown above.",
          style = MaterialTheme.typography.bodyMedium,
          color = BfcMutedText,
        )
      },
      confirmButton = {
        Button(
          onClick = {
            ExternalPaymentLauncher.openPlayStoreForApp(context, missing.playStorePackageId)
            missingAppDialog = null
          },
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.heightIn(min = 48.dp).testTag("install_payment_app_play_store_button"),
        ) {
          Text("Install on Play Store", color = BfcWhite, fontWeight = FontWeight.Bold)
        }
      },
      dismissButton = {
        TextButton(
          onClick = { missingAppDialog = null },
          modifier = Modifier.heightIn(min = 48.dp).testTag("pay_manually_dismiss_button"),
        ) {
          Text("Pay Manually", color = BfcCharcoal, fontWeight = FontWeight.Bold)
        }
      },
      modifier = Modifier.testTag("payment_app_fallback_dialog"),
    )
  }
}

@Composable
fun PrepaidPaymentProofSection(
  order: CustomerOrder,
  enabledPaymentAccounts: List<PublicPaymentAccount>,
  selectedPaymentProvider: String?,
  supportContact: PublicSupportContact? = null,
  paymentTxnRefDraft: String = "",
  paymentEvidencePathDraft: String = "",
  isSubmittingPaymentProof: Boolean = false,
  isUploadingPaymentEvidence: Boolean = false,
  paymentEvidenceLocalLabel: String? = null,
  paymentEvidenceUploadError: String? = null,
  paymentProofSubmitted: Boolean = false,
  onSelectPaymentProvider: (String) -> Unit = {},
  onUpdateTxnRef: (String) -> Unit = {},
  onUploadEvidence: (orderUuid: String, bytes: ByteArray, mimeType: String, displayName: String) -> Unit = { _, _, _, _ -> },
  onClearEvidence: () -> Unit = {},
  onSubmitPaymentProof: (orderUuid: String) -> Unit = {},
  onActionFeedback: (String) -> Unit = {},
) {
  val orderUuid = order.dbOrderUuid ?: return
  val context = LocalContext.current
  var localPickerError by remember(orderUuid) { mutableStateOf<String?>(null) }

  val photoPickerLauncher = rememberLauncherForActivityResult(
    contract = ActivityResultContracts.PickVisualMedia(),
  ) { uri ->
    if (uri == null) return@rememberLauncherForActivityResult
    localPickerError = null
    val resolver = context.contentResolver
    val rawMime = resolver.getType(uri)?.trim()?.lowercase().orEmpty()
    val mimeType = when (rawMime) {
      "image/jpg" -> "image/jpeg"
      else -> rawMime
    }
    if (mimeType !in setOf("image/jpeg", "image/png", "image/webp")) {
      localPickerError = "Please select a JPG, PNG, or WEBP receipt image."
      return@rememberLauncherForActivityResult
    }
    val displayName = runCatching {
      resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
        if (cursor.moveToFirst()) cursor.getString(0) else null
      }
    }.getOrNull()?.takeIf { it.isNotBlank() } ?: "receipt_image"

    val readResult = runCatching {
      resolver.openInputStream(uri)?.use { input ->
        val buffer = java.io.ByteArrayOutputStream()
        val chunk = ByteArray(8192)
        var total = 0
        while (true) {
          val read = input.read(chunk)
          if (read <= 0) break
          total += read
          if (total > SupabaseBfcRepository.MAX_PAYMENT_EVIDENCE_BYTES) {
            throw IllegalArgumentException("Receipt image must be 5 MB or smaller.")
          }
          buffer.write(chunk, 0, read)
        }
        buffer.toByteArray()
      } ?: throw IllegalStateException("Could not open selected image.")
    }
    readResult.onSuccess { bytes ->
      if (bytes.isEmpty()) {
        localPickerError = "Selected receipt image is empty."
      } else {
        onUploadEvidence(orderUuid, bytes, mimeType, displayName)
      }
    }.onFailure { err ->
      localPickerError = err.message ?: "Could not read selected receipt image."
    }
  }

  Column(
    modifier = Modifier.fillMaxWidth(),
    verticalArrangement = Arrangement.spacedBy(8.dp),
  ) {
    if (order.unpaidRiskFlag) {
      Surface(
        shape = RoundedCornerShape(12.dp),
        color = BfcRedSoft,
        border = BorderStroke(1.dp, BfcRed.copy(alpha = 0.45f)),
        modifier = Modifier.fillMaxWidth().testTag("customer_unpaid_risk_banner"),
      ) {
        Row(
          modifier = Modifier.padding(12.dp),
          horizontalArrangement = Arrangement.spacedBy(10.dp),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          Icon(Icons.Filled.WarningAmber, contentDescription = null, tint = BfcRed)
          Column(modifier = Modifier.weight(1f)) {
            Text(
              text = order.unpaidRiskLabel ?: "UNPAID — PAYMENT NOT VERIFIED",
              style = MaterialTheme.typography.labelLarge,
              color = BfcRed,
              fontWeight = FontWeight.Bold,
            )
            Text(
              text = "Kitchen preparation starts only after BFC Admin confirms receipt of funds.",
              style = MaterialTheme.typography.bodySmall,
              color = BfcCharcoal,
            )
          }
        }
      }
    }

    EnhancedBfcReceivingAccountsCard(
      accounts = enabledPaymentAccounts,
      selectedProvider = selectedPaymentProvider,
      payableAmountPkr = order.totalPkr,
      onSelectProvider = onSelectPaymentProvider,
      supportContact = supportContact,
      orderCode = order.orderId,
      onActionFeedback = onActionFeedback,
    )

    if (enabledPaymentAccounts.isNotEmpty()) {
      val alreadySubmitted = paymentProofSubmitted || order.paymentStatus.equals("PENDING_VERIFICATION", ignoreCase = true)
      if (alreadySubmitted) {
        Surface(
          shape = RoundedCornerShape(12.dp),
          color = BfcSuccessSoft,
          border = BorderStroke(1.dp, BfcSuccess.copy(alpha = 0.4f)),
          modifier = Modifier.fillMaxWidth().testTag("payment_proof_submitted_banner"),
        ) {
          Row(
            modifier = Modifier.padding(12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
          ) {
            Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = BfcSuccess)
            Text(
              text = "Payment proof submitted. Status remains PENDING_VERIFICATION until Super Admin verifies funds in BFC's account.",
              style = MaterialTheme.typography.bodySmall,
              color = BfcCharcoal,
              modifier = Modifier.weight(1f),
            )
          }
        }
      } else {
        OutlinedTextField(
          value = paymentTxnRefDraft,
          onValueChange = onUpdateTxnRef,
          label = { Text("Transaction / Reference ID (TID)") },
          singleLine = true,
          shape = RoundedCornerShape(12.dp),
          modifier = Modifier.fillMaxWidth().testTag("payment_proof_tid_input"),
        )

        val hasUploadedEvidence = paymentEvidencePathDraft.isNotBlank()
        if (hasUploadedEvidence) {
          Surface(
            shape = RoundedCornerShape(12.dp),
            color = BfcSuccessSoft,
            border = BorderStroke(1.dp, BfcSuccess.copy(alpha = 0.35f)),
            modifier = Modifier.fillMaxWidth().testTag("payment_evidence_attached_card"),
          ) {
            Row(
              modifier = Modifier.padding(start = 12.dp, end = 4.dp, top = 6.dp, bottom = 6.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
              Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = BfcSuccess, modifier = Modifier.size(20.dp))
              Column(modifier = Modifier.weight(1f)) {
                Text(
                  text = paymentEvidenceLocalLabel ?: "Receipt image uploaded",
                  style = MaterialTheme.typography.bodySmall,
                  fontWeight = FontWeight.SemiBold,
                  color = BfcCharcoal,
                  maxLines = 1,
                  overflow = TextOverflow.Ellipsis,
                )
                Text(
                  text = "Attached securely to your account",
                  style = MaterialTheme.typography.labelSmall,
                  color = BfcMutedText,
                )
              }
              IconButton(
                onClick = {
                  localPickerError = null
                  onClearEvidence()
                },
                enabled = !isSubmittingPaymentProof && !isUploadingPaymentEvidence,
                modifier = Modifier.testTag("clear_payment_evidence_button"),
              ) {
                Icon(
                  imageVector = Icons.Filled.Close,
                  contentDescription = "Remove receipt screenshot",
                  tint = BfcMutedText,
                )
              }
            }
          }
        } else {
          OutlinedButton(
            onClick = {
              photoPickerLauncher.launch(
                PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly),
              )
            },
            enabled = !isUploadingPaymentEvidence && !isSubmittingPaymentProof,
            shape = RoundedCornerShape(12.dp),
            border = BorderStroke(1.dp, BfcBorder),
            modifier = Modifier
              .fillMaxWidth()
              .heightIn(min = 48.dp)
              .testTag("pick_payment_evidence_button"),
          ) {
            if (isUploadingPaymentEvidence) {
              CircularProgressIndicator(
                strokeWidth = 2.dp,
                color = BfcRed,
                modifier = Modifier.size(18.dp),
              )
              Spacer(Modifier.width(8.dp))
              Text("Uploading receipt…", color = BfcCharcoal, fontWeight = FontWeight.SemiBold)
            } else {
              Icon(Icons.Filled.PhotoLibrary, contentDescription = null, tint = BfcRed, modifier = Modifier.size(18.dp))
              Spacer(Modifier.width(8.dp))
              Text("Upload Receipt Screenshot (Optional)", color = BfcCharcoal, fontWeight = FontWeight.SemiBold)
            }
          }
          Text(
            text = "JPG, PNG, or WEBP • Max 5 MB",
            style = MaterialTheme.typography.labelSmall,
            color = BfcMutedText,
          )
        }

        val combinedError = localPickerError ?: paymentEvidenceUploadError
        if (!combinedError.isNullOrBlank()) {
          Text(
            text = combinedError,
            style = MaterialTheme.typography.bodySmall,
            color = BfcRed,
            modifier = Modifier.fillMaxWidth().testTag("payment_evidence_error_text"),
          )
        }

        BfcPrimaryButton(
          text = if (isSubmittingPaymentProof) "Submitting..." else "Submit Payment Reference",
          enabled = !isSubmittingPaymentProof &&
            !isUploadingPaymentEvidence &&
            paymentTxnRefDraft.trim().length >= 4 &&
            !selectedPaymentProvider.isNullOrBlank(),
          onClick = { onSubmitPaymentProof(orderUuid) },
          modifier = Modifier.fillMaxWidth(),
          testTag = "submit_payment_proof_button",
        )
        Text(
          text = "Status remains PENDING_VERIFICATION until Super Admin verifies funds in BFC's account.",
          style = MaterialTheme.typography.labelSmall,
          color = BfcMutedText,
          textAlign = TextAlign.Center,
          modifier = Modifier.fillMaxWidth(),
        )
      }
    }
  }
}
