package com.example.util

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.example.domain.model.PaymentProviderCatalog
import java.net.URLEncoder
import java.nio.charset.StandardCharsets

sealed interface LaunchAppResult {
  data class Launched(val providerTitle: String, val packageName: String) : LaunchAppResult
  data class NotInstalledWithStore(val providerTitle: String, val playStorePackageId: String) : LaunchAppResult
  data class ManualOnly(val providerTitle: String) : LaunchAppResult
}

object ExternalPaymentLauncher {

  fun copyToClipboard(context: Context, label: String, value: String): Boolean {
    if (value.isBlank()) return false
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
    clipboard.setPrimaryClip(ClipData.newPlainText(label, value))
    return true
  }

  /**
   * Launches an installed payment or banking app via PackageManager.getLaunchIntentForPackage
   * with zero fabricated deep-link URI schemes, never auto-verifying payments, and never
   * collecting PINs/OTPs.
   */
  fun launchExternalPaymentApp(context: Context, providerId: String): LaunchAppResult {
    val meta = PaymentProviderCatalog.resolve(providerId)
    val pm = context.packageManager
    for (pkg in meta.packageNames) {
      val launchIntent = runCatching { pm.getLaunchIntentForPackage(pkg) }.getOrNull()
      if (launchIntent != null) {
        launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val started = runCatching { context.startActivity(launchIntent) }.isSuccess
        if (started) {
          return LaunchAppResult.Launched(providerTitle = meta.displayTitle, packageName = pkg)
        }
      }
    }
    val storePkg = meta.playStorePackageId
    return if (!storePkg.isNullOrBlank()) {
      LaunchAppResult.NotInstalledWithStore(providerTitle = meta.displayTitle, playStorePackageId = storePkg)
    } else {
      LaunchAppResult.ManualOnly(providerTitle = meta.displayTitle)
    }
  }

  fun openPlayStoreForApp(context: Context, packageId: String): Boolean {
    if (packageId.isBlank()) return false
    val marketIntent = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$packageId"))
      .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    if (runCatching { context.startActivity(marketIntent) }.isSuccess) {
      return true
    }
    val webIntent = Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$packageId"))
      .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return runCatching { context.startActivity(webIntent) }.isSuccess
  }

  fun buildWhatsAppSupportUrl(
    phoneNumber: String,
    orderCode: String? = null,
    amountPkr: Int? = null,
    providerName: String? = null,
  ): String? {
    val digits = PaymentProviderCatalog.normalizeDigitsOnly(phoneNumber)
    if (digits.length < 10) return null
    val internationalDigits = when {
      digits.startsWith("00") -> digits.drop(2)
      digits.startsWith("0") && digits.length >= 10 -> "92${digits.drop(1)}"
      else -> digits
    }
    val prefill = buildString {
      append("Assalam-o-Alaikum BFC Support,")
      if (!orderCode.isNullOrBlank()) {
        append(" regarding Order ")
        append(orderCode.trim())
      }
      if (amountPkr != null && amountPkr > 0) {
        append(" (Amount: Rs. ")
        append(amountPkr)
        append(")")
      }
      if (!providerName.isNullOrBlank()) {
        append(" via ")
        append(providerName.trim())
      }
      append(". I am sharing my payment query/receipt.")
    }
    val encoded = URLEncoder.encode(prefill, StandardCharsets.UTF_8.name())
    return "https://wa.me/$internationalDigits?text=$encoded"
  }

  fun openWhatsAppSupport(
    context: Context,
    phoneNumber: String,
    orderCode: String? = null,
    amountPkr: Int? = null,
    providerName: String? = null,
  ): Boolean {
    val url = buildWhatsAppSupportUrl(
      phoneNumber = phoneNumber,
      orderCode = orderCode,
      amountPkr = amountPkr,
      providerName = providerName,
    ) ?: return false

    val uri = Uri.parse(url)
    for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
      val targeted = Intent(Intent.ACTION_VIEW, uri).apply {
        setPackage(pkg)
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      }
      if (runCatching { context.startActivity(targeted) }.isSuccess) {
        return true
      }
    }
    val generic = Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    return runCatching { context.startActivity(generic) }.isSuccess
  }
}
