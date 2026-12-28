package com.example.data.supabase

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * Lightweight Supabase Phoenix Realtime WebSocket client subscribing to live inserts/updates
 * on public.notifications (scoped to recipient_uid) and role-relevant orders changes.
 */
class SupabaseRealtimeClient(
  private val sessionStore: SupabaseSessionStore,
  private val onNotificationChange: () -> Unit,
  private val onOrderChange: () -> Unit,
) {
  private val scope = CoroutineScope(Dispatchers.IO)
  private val client = OkHttpClient.Builder()
    .connectTimeout(15, TimeUnit.SECONDS)
    .readTimeout(0, TimeUnit.MILLISECONDS)
    .pingInterval(25, TimeUnit.SECONDS)
    .build()

  private var webSocket: WebSocket? = null
  private var heartbeatJob: Job? = null
  private var reconnectJob: Job? = null
  private val refCounter = AtomicInteger(1)

  @Volatile
  private var activeUserId: String? = null

  @Volatile
  private var stopped = true

  fun start(userId: String, role: String) {
    if (!SupabaseConfig.isConfigured || userId.isBlank()) return
    if (!stopped && activeUserId == userId && webSocket != null) return
    stop()
    stopped = false
    activeUserId = userId
    connect(userId, role)
  }

  fun stop() {
    stopped = true
    activeUserId = null
    heartbeatJob?.cancel()
    heartbeatJob = null
    reconnectJob?.cancel()
    reconnectJob = null
    webSocket?.close(1000, "Client stopped")
    webSocket = null
  }

  private fun connect(userId: String, role: String) {
    val session = sessionStore.currentSession() ?: return
    val wsBase = SupabaseConfig.projectUrl
      .replaceFirst("https://", "wss://")
      .replaceFirst("http://", "ws://")
    val url = "$wsBase/realtime/v1/websocket?apikey=${SupabaseConfig.anonKey}&vsn=1.0.0"
    val req = Request.Builder().url(url).build()

    webSocket = client.newWebSocket(req, object : WebSocketListener() {
      override fun onOpen(ws: WebSocket, response: Response) {
        if (stopped) {
          ws.close(1000, "Stopped")
          return
        }
        sendJoin(ws, session.accessToken, userId, role)
        startHeartbeat(ws)
      }

      override fun onMessage(ws: WebSocket, text: String) {
        val json = runCatching { JSONObject(text) }.getOrNull() ?: return
        val event = json.optString("event")
        if (event == "postgres_changes") {
          val data = json.optJSONObject("payload")?.optJSONObject("data")
          val table = data?.optString("table").orEmpty()
          when (table) {
            "notifications" -> onNotificationChange()
            "orders", "merchant_availability_overrides", "merchants" -> onOrderChange()
          }
        }
      }

      override fun onClosed(ws: WebSocket, code: Int, reason: String) {
        scheduleReconnect(userId, role)
      }

      override fun onFailure(ws: WebSocket, t: Throwable, response: Response?) {
        scheduleReconnect(userId, role)
      }
    })
  }

  private fun sendJoin(ws: WebSocket, accessToken: String, userId: String, role: String) {
    val changes = JSONArray().apply {
      put(
        JSONObject().apply {
          put("event", "INSERT")
          put("schema", "public")
          put("table", "notifications")
          put("filter", "recipient_uid=eq.$userId")
        }
      )
      put(
        JSONObject().apply {
          put("event", "UPDATE")
          put("schema", "public")
          put("table", "notifications")
          put("filter", "recipient_uid=eq.$userId")
        }
      )
      if (role.equals("SUPER_ADMIN", ignoreCase = true) || role.equals("MERCHANT", ignoreCase = true)) {
        put(
          JSONObject().apply {
            put("event", "*")
            put("schema", "public")
            put("table", "orders")
          }
        )
      }
    }

    val payload = JSONObject().apply {
      put("config", JSONObject().apply {
        put("broadcast", JSONObject().put("self", false))
        put("presence", JSONObject().put("key", ""))
        put("postgres_changes", changes)
      })
      put("access_token", accessToken)
    }

    val joinFrame = JSONObject().apply {
      put("topic", "realtime:bfc_feed_$userId")
      put("event", "phx_join")
      put("payload", payload)
      put("ref", refCounter.getAndIncrement().toString())
    }
    ws.send(joinFrame.toString())
  }

  private fun startHeartbeat(ws: WebSocket) {
    heartbeatJob?.cancel()
    heartbeatJob = scope.launch {
      while (isActive && !stopped) {
        delay(25_000L)
        val hb = JSONObject().apply {
          put("topic", "phoenix")
          put("event", "heartbeat")
          put("payload", JSONObject())
          put("ref", refCounter.getAndIncrement().toString())
        }
        if (!ws.send(hb.toString())) break
      }
    }
  }

  private fun scheduleReconnect(userId: String, role: String) {
    heartbeatJob?.cancel()
    if (stopped || activeUserId != userId) return
    reconnectJob?.cancel()
    reconnectJob = scope.launch {
      delay(5_000L)
      if (!stopped && activeUserId == userId && sessionStore.currentSession() != null) {
        connect(userId, role)
      }
    }
  }
}
