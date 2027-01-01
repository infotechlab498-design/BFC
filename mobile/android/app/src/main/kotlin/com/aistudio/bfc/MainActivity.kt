package com.aistudio.bfc

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import java.io.File
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val locationChannelName = "bfc/location_settings"
    private val paymentChannelName = "bfc/external_payments"
    private val requestCheckSettings = 48151
    private var pendingEnableResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, locationChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "promptEnableLocation") {
                    promptEnableLocation(result)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, paymentChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "launchProvider" -> launchPaymentProvider(
                        call.argument<String>("providerId"),
                        result,
                    )
                    "sharePaymentProof" -> sharePaymentProof(
                        call.argument<String>("message"),
                        call.argument<String>("imagePath"),
                        result,
                    )
                    else -> result.notImplemented()
                }
            }
    }

    private fun launchPaymentProvider(providerId: String?, result: MethodChannel.Result) {
        val normalized = providerId?.trim()?.uppercase() ?: ""
        val packageNames = when (normalized) {
            "JAZZCASH" -> listOf(
                "com.techlogix.mobilinkcustomer",
                "com.techlogix.mobilinkcustomer.debug"
            )
            "EASYPAISA" -> listOf(
                "pk.com.telenor.phoenix",
                "com.easypaisa"
            )
            "NAYAPAY" -> listOf("com.nayapay.app")
            else -> emptyList()
        }
        val title = when (normalized) {
            "JAZZCASH" -> "JazzCash"
            "EASYPAISA" -> "Easypaisa"
            "NAYAPAY" -> "NayaPay"
            else -> normalized
        }
        for (packageName in packageNames) {
            val launchIntent = packageManager.getLaunchIntentForPackage(packageName) ?: continue
            launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                startActivity(launchIntent)
                result.success(mapOf("status" to "launched", "providerTitle" to title))
                return
            } catch (_: Exception) {
            }
        }
        val playStoreUrl = Uri.parse(
            "https://play.google.com/store/apps/details?id=${packageNames.firstOrNull() ?: ""}"
        )
        if (packageNames.isNotEmpty()) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW, playStoreUrl).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                result.success(mapOf("status" to "notInstalled", "providerTitle" to title))
                return
            } catch (_: Exception) {
            }
        }
        result.success(mapOf("status" to "manual", "providerTitle" to title))
    }

    private fun sharePaymentProof(
        message: String?,
        imagePath: String?,
        result: MethodChannel.Result,
    ) {
        val text = message?.trim().orEmpty()
        val path = imagePath?.trim().orEmpty()
        if (text.isEmpty() || path.isEmpty()) {
            result.success(false)
            return
        }
        val file = File(path)
        if (!file.exists()) {
            result.success(false)
            return
        }
        val uri = FileProvider.getUriForFile(
            this,
            "$packageName.bfc.fileprovider",
            file,
        )
        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "image/*"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_TEXT, text)
                setPackage(pkg)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            try {
                startActivity(send)
                result.success(true)
                return
            } catch (_: Exception) {
            }
        }
        result.success(false)
    }

    private fun promptEnableLocation(result: MethodChannel.Result) {
        if (pendingEnableResult != null) {
            result.error("IN_PROGRESS", "Location enable prompt already showing", null)
            return
        }

        val locationRequest = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, 10_000L)
            .setMinUpdateIntervalMillis(5_000L)
            .build()
        val settingsRequest = LocationSettingsRequest.Builder()
            .addLocationRequest(locationRequest)
            .setAlwaysShow(true)
            .build()

        LocationServices.getSettingsClient(this)
            .checkLocationSettings(settingsRequest)
            .addOnSuccessListener {
                result.success(true)
            }
            .addOnFailureListener { exception ->
                if (exception is ResolvableApiException) {
                    try {
                        pendingEnableResult = result
                        exception.startResolutionForResult(this, requestCheckSettings)
                    } catch (_: Exception) {
                        pendingEnableResult = null
                        result.success(false)
                    }
                } else {
                    result.success(false)
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != requestCheckSettings) return
        val pending = pendingEnableResult ?: return
        pendingEnableResult = null
        pending.success(resultCode == Activity.RESULT_OK)
    }

    override fun onDestroy() {
        pendingEnableResult?.success(false)
        pendingEnableResult = null
        super.onDestroy()
    }
}
