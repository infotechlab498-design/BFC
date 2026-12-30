package com.aistudio.bfc

import android.app.Activity
import android.content.Intent
import android.net.Uri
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
                if (call.method == "launchProvider") {
                    launchPaymentProvider(call.argument<String>("providerId"), result)
                } else {
                    result.notImplemented()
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
            val launchIntent = Intent(Intent.ACTION_MAIN).apply {
                addCategory(Intent.CATEGORY_LAUNCHER)
                setPackage(packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val resolved = packageManager.resolveActivity(launchIntent, 0)
            if (resolved == null) continue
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
