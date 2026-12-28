package com.example.notifications

import com.example.data.supabase.SupabaseBfcRepository
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

class BfcFirebaseMessagingService : FirebaseMessagingService() {

  private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

  override fun onNewToken(token: String) {
    super.onNewToken(token)
    BfcNotificationHelper.savePendingFcmToken(applicationContext, token)
    serviceScope.launch {
      val repo = SupabaseBfcRepository(applicationContext)
      if (repo.isSupabaseConfigured && repo.sessionStore.currentSession() != null) {
        repo.registerDevicePushToken(
          fcmToken = token,
          deviceId = BfcNotificationHelper.getOrCreateDeviceId(applicationContext),
        )
      }
    }
  }

  override fun onMessageReceived(message: RemoteMessage) {
    super.onMessageReceived(message)
    val data = message.data
    val title = data["title"] ?: message.notification?.title ?: "BFC Update"
    val body = data["body"] ?: message.notification?.body ?: "Tap to view details."
    val channelId = data["channel_id"] ?: BfcNotificationHelper.channelForRoleAndPriority(
      role = data["role"],
      priority = data["priority"],
    )
    val priority = data["priority"] ?: "HIGH"

    val deepLink = NotificationDeepLink(
      notificationId = data["notification_id"],
      screen = data["screen"],
      orderId = data["order_id"],
      orderCode = data["order_code"],
    )

    BfcNotificationHelper.showLocalNotification(
      context = applicationContext,
      title = title,
      body = body,
      channelId = channelId,
      priority = priority,
      deepLink = deepLink,
    )
  }

  override fun onDestroy() {
    serviceScope.cancel()
    super.onDestroy()
  }
}
