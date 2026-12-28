package com.example.notifications

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.example.MainActivity
import com.example.R
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import kotlinx.coroutines.suspendCancellableCoroutine
import java.util.UUID
import kotlin.coroutines.resume

data class NotificationDeepLink(
  val notificationId: String? = null,
  val screen: String? = null,
  val orderId: String? = null,
  val orderCode: String? = null,
)

object BfcNotificationHelper {
  const val CHANNEL_MERCHANT_ORDERS = "merchant_new_orders"
  const val CHANNEL_ADMIN_ALERTS = "admin_order_alerts"
  const val CHANNEL_RIDER_OFFERS = "rider_delivery_offers"
  const val CHANNEL_CUSTOMER_UPDATES = "customer_order_updates"

  const val EXTRA_NOTIFICATION_ID = "bfc_notification_id"
  const val EXTRA_SCREEN = "bfc_screen"
  const val EXTRA_ORDER_ID = "bfc_order_id"
  const val EXTRA_ORDER_CODE = "bfc_order_code"

  private const val PREFS_NAME = "bfc_push_device_prefs"
  private const val KEY_DEVICE_ID = "device_id"
  private const val KEY_PENDING_FCM_TOKEN = "pending_fcm_token"

  fun ensureChannels(context: Context) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
    val manager = context.getSystemService(NotificationManager::class.java) ?: return
    val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
    val audioAttrs = AudioAttributes.Builder()
      .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
      .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
      .build()

    val channels = listOf(
      NotificationChannel(
        CHANNEL_MERCHANT_ORDERS,
        "Merchant Incoming Orders",
        NotificationManager.IMPORTANCE_HIGH,
      ).apply {
        description = "Urgent alerts when a verified order is dispatched to your kitchen."
        enableLights(true)
        enableVibration(true)
        vibrationPattern = longArrayOf(0, 350, 150, 350)
        setSound(soundUri, audioAttrs)
      },
      NotificationChannel(
        CHANNEL_ADMIN_ALERTS,
        "Super Admin Order Alerts",
        NotificationManager.IMPORTANCE_HIGH,
      ).apply {
        description = "New customer orders, payment verifications, holds, and unacknowledged alerts."
        enableLights(true)
        enableVibration(true)
        setSound(soundUri, audioAttrs)
      },
      NotificationChannel(
        CHANNEL_RIDER_OFFERS,
        "Rider Delivery Offers",
        NotificationManager.IMPORTANCE_HIGH,
      ).apply {
        description = "Real-time pickup and delivery dispatch offers."
        enableLights(true)
        enableVibration(true)
        setSound(soundUri, audioAttrs)
      },
      NotificationChannel(
        CHANNEL_CUSTOMER_UPDATES,
        "Order Status Updates",
        NotificationManager.IMPORTANCE_DEFAULT,
      ).apply {
        description = "Live confirmation, preparation, and delivery status updates."
      },
    )
    manager.createNotificationChannels(channels)
  }

  fun hasPostPermission(context: Context): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
    return ContextCompat.checkSelfPermission(
      context,
      Manifest.permission.POST_NOTIFICATIONS,
    ) == PackageManager.PERMISSION_GRANTED
  }

  fun showLocalNotification(
    context: Context,
    title: String,
    body: String,
    channelId: String = CHANNEL_CUSTOMER_UPDATES,
    priority: String = "NORMAL",
    deepLink: NotificationDeepLink = NotificationDeepLink(),
  ) {
    ensureChannels(context)
    if (!hasPostPermission(context)) return

    val resolvedChannel = when (channelId) {
      CHANNEL_MERCHANT_ORDERS,
      CHANNEL_ADMIN_ALERTS,
      CHANNEL_RIDER_OFFERS,
      CHANNEL_CUSTOMER_UPDATES -> channelId
      else -> CHANNEL_CUSTOMER_UPDATES
    }

    val intent = Intent(context, MainActivity::class.java).apply {
      flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
      deepLink.notificationId?.let { putExtra(EXTRA_NOTIFICATION_ID, it) }
      deepLink.screen?.let { putExtra(EXTRA_SCREEN, it) }
      deepLink.orderId?.let { putExtra(EXTRA_ORDER_ID, it) }
      deepLink.orderCode?.let { putExtra(EXTRA_ORDER_CODE, it) }
    }

    val requestCode = (deepLink.notificationId ?: deepLink.orderId ?: title).hashCode()
    val pendingIntent = PendingIntent.getActivity(
      context,
      requestCode,
      intent,
      PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    val compatPriority = when (priority.uppercase()) {
      "URGENT", "HIGH" -> NotificationCompat.PRIORITY_HIGH
      else -> NotificationCompat.PRIORITY_DEFAULT
    }

    val builder = NotificationCompat.Builder(context, resolvedChannel)
      .setSmallIcon(R.mipmap.ic_launcher)
      .setContentTitle(title)
      .setContentText(body)
      .setStyle(NotificationCompat.BigTextStyle().bigText(body))
      .setPriority(compatPriority)
      .setAutoCancel(true)
      .setContentIntent(pendingIntent)

    if (compatPriority == NotificationCompat.PRIORITY_HIGH) {
      builder.setDefaults(NotificationCompat.DEFAULT_SOUND or NotificationCompat.DEFAULT_VIBRATE)
    }

    runCatching {
      NotificationManagerCompat.from(context).notify(requestCode, builder.build())
    }
  }

  fun parseDeepLink(intent: Intent?): NotificationDeepLink? {
    intent ?: return null
    val screen = intent.getStringExtra(EXTRA_SCREEN)
    val orderId = intent.getStringExtra(EXTRA_ORDER_ID)
    val orderCode = intent.getStringExtra(EXTRA_ORDER_CODE)
    val notifId = intent.getStringExtra(EXTRA_NOTIFICATION_ID)
    if (screen.isNullOrBlank() && orderId.isNullOrBlank() && orderCode.isNullOrBlank() && notifId.isNullOrBlank()) {
      return null
    }
    return NotificationDeepLink(
      notificationId = notifId,
      screen = screen,
      orderId = orderId,
      orderCode = orderCode,
    )
  }

  fun clearDeepLinkExtras(intent: Intent?) {
    intent ?: return
    intent.removeExtra(EXTRA_NOTIFICATION_ID)
    intent.removeExtra(EXTRA_SCREEN)
    intent.removeExtra(EXTRA_ORDER_ID)
    intent.removeExtra(EXTRA_ORDER_CODE)
  }

  fun getOrCreateDeviceId(context: Context): String {
    val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    val existing = prefs.getString(KEY_DEVICE_ID, null)
    if (!existing.isNullOrBlank()) return existing
    val generated = UUID.randomUUID().toString()
    prefs.edit().putString(KEY_DEVICE_ID, generated).apply()
    return generated
  }

  fun savePendingFcmToken(context: Context, token: String) {
    if (token.isBlank()) return
    context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      .edit()
      .putString(KEY_PENDING_FCM_TOKEN, token)
      .apply()
  }

  fun getCachedFcmToken(context: Context): String? =
    context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
      .getString(KEY_PENDING_FCM_TOKEN, null)

  suspend fun fetchFcmTokenOrNull(context: Context): String? {
    val appReady = runCatching { FirebaseApp.getApps(context.applicationContext).isNotEmpty() }.getOrDefault(false)
    if (!appReady) {
      return getCachedFcmToken(context)
    }
    return runCatching {
      suspendCancellableCoroutine<String?> { cont ->
        FirebaseMessaging.getInstance().token
          .addOnSuccessListener { token ->
            if (!token.isNullOrBlank()) {
              savePendingFcmToken(context, token)
            }
            if (cont.isActive) cont.resume(token?.takeIf { it.isNotBlank() })
          }
          .addOnFailureListener {
            if (cont.isActive) cont.resume(getCachedFcmToken(context))
          }
      }
    }.getOrNull() ?: getCachedFcmToken(context)
  }

  fun channelForRoleAndPriority(role: String?, priority: String?): String = when (role?.uppercase()) {
    "MERCHANT" -> CHANNEL_MERCHANT_ORDERS
    "SUPER_ADMIN" -> CHANNEL_ADMIN_ALERTS
    "RIDER" -> CHANNEL_RIDER_OFFERS
    else -> if (priority.equals("URGENT", ignoreCase = true) || priority.equals("HIGH", ignoreCase = true)) {
      CHANNEL_ADMIN_ALERTS
    } else {
      CHANNEL_CUSTOMER_UPDATES
    }
  }
}
