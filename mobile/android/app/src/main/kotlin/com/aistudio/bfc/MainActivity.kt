package com.aistudio.bfc

import android.app.Activity
import android.content.Intent
import com.google.android.gms.common.api.ResolvableApiException
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.LocationSettingsRequest
import com.google.android.gms.location.Priority
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "bfc/location_settings"
    private val requestCheckSettings = 48151
    private var pendingEnableResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "promptEnableLocation") {
                    promptEnableLocation(result)
                } else {
                    result.notImplemented()
                }
            }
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
