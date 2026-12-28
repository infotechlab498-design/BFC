// Supabase Edge Function: send-push-notification
// Sends Android push notifications via Firebase Cloud Messaging HTTP v1 API
// strictly as a push transport layer (auth & DB remain exclusively on Supabase).
//
// Required Supabase Edge Secrets:
//   - SUPABASE_URL
//   - SUPABASE_SERVICE_ROLE_KEY
//   - FCM_SERVICE_ACCOUNT_JSON   (Service account JSON with firebase.messaging scope)
//   - PUSH_WEBHOOK_SECRET        (Optional shared secret for Supabase Database Webhooks / Cron)
//
// Deploy with: supabase functions deploy send-push-notification

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-webhook-secret",
};

interface NotificationRow {
  id: string;
  recipient_uid: string;
  role: string;
  type: string;
  category?: string | null;
  merchant_id?: string | null;
  priority?: string | null;
  title: string;
  body: string;
  related_order_id?: string | null;
  related_offer_id?: string | null;
  action_payload?: Record<string, unknown> | null;
}

interface DeviceTokenRow {
  id: string;
  fcm_token: string;
  platform: string;
}

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const webhookSecret = Deno.env.get("PUSH_WEBHOOK_SECRET") ?? "";
    const saRaw = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON") ?? "";

    if (!supabaseUrl || !serviceRoleKey) {
      return jsonResponse({ error: "Server missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY" }, 500);
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    // Authorize caller: either PUSH_WEBHOOK_SECRET header / Bearer OR active SUPER_ADMIN JWT
    const headerSecret = req.headers.get("x-webhook-secret") ?? "";
    const authHeader = req.headers.get("Authorization") ?? "";
    const bearer = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";

    let authorized = false;
    if (webhookSecret && (headerSecret === webhookSecret || bearer === webhookSecret)) {
      authorized = true;
    } else if (bearer) {
      const { data: userData, error: userErr } = await admin.auth.getUser(bearer);
      if (!userErr && userData?.user) {
        const { data: callerProfile } = await admin
          .from("profiles")
          .select("role, status")
          .eq("id", userData.user.id)
          .single();
        if (callerProfile?.role === "SUPER_ADMIN" && callerProfile?.status === "ACTIVE") {
          authorized = true;
        }
      }
    }

    if (!authorized) {
      return jsonResponse({ error: "UNAUTHORIZED_PUSH_DISPATCHER" }, 401);
    }

    const payload = await req.json().catch(() => ({}));

    // Optional scheduled escalation sweep
    if (payload?.run_escalation_check === true) {
      const timeoutMinutes = Number(payload.timeout_minutes ?? 5);
      const { data: escData, error: escErr } = await admin.rpc("check_unacknowledged_merchant_orders", {
        p_timeout_minutes: timeoutMinutes,
      });
      if (escErr) {
        return jsonResponse({ error: escErr.message }, 500);
      }
      // Dispatch pushes for newly inserted escalation notifications
      const escalatedOrders = Array.isArray(escData?.orders) ? escData.orders : [];
      let escalatedPushes = 0;
      if (escalatedOrders.length > 0 && saRaw) {
        const orderIds = escalatedOrders.map((o: { order_id: string }) => o.order_id);
        const { data: alerts } = await admin
          .from("notifications")
          .select("*")
          .eq("category", "UNACKNOWLEDGED_ESCALATION")
          .in("related_order_id", orderIds)
          .eq("is_read", false);
        for (const alert of alerts ?? []) {
          await dispatchNotificationToTokens(admin, saRaw, alert as NotificationRow);
          escalatedPushes += 1;
        }
      }
      return jsonResponse({ escalation: escData, push_dispatched_count: escalatedPushes });
    }

    // Resolve notification record either from Database Webhook payload or notification_id
    let notif: NotificationRow | null = null;
    if (payload?.record && payload?.record?.id && payload?.record?.recipient_uid) {
      notif = payload.record as NotificationRow;
    } else if (typeof payload?.notification_id === "string" && payload.notification_id.length > 0) {
      const { data, error } = await admin
        .from("notifications")
        .select("*")
        .eq("id", payload.notification_id)
        .single();
      if (error || !data) {
        return jsonResponse({ error: "NOTIFICATION_NOT_FOUND" }, 404);
      }
      notif = data as NotificationRow;
    } else {
      return jsonResponse({ error: "Provide webhook record or notification_id" }, 400);
    }

    if (!saRaw) {
      await recordDeliveryAttempt(admin, {
        notificationId: notif.id,
        deviceTokenId: null,
        recipientUid: notif.recipient_uid,
        status: "FAILED",
        errorCode: "FCM_SECRET_UNCONFIGURED",
        errorMessage: "FCM_SERVICE_ACCOUNT_JSON secret not configured on Edge runtime",
      });
      return jsonResponse(
        { delivered: false, reason: "FCM_SERVICE_ACCOUNT_JSON_NOT_CONFIGURED", notification_id: notif.id },
        200,
      );
    }

    const summary = await dispatchNotificationToTokens(admin, saRaw, notif);
    return jsonResponse(summary, 200);
  } catch (err) {
    return jsonResponse({ error: String(err) }, 500);
  }
});

async function dispatchNotificationToTokens(
  admin: ReturnType<typeof createClient>,
  serviceAccountJson: string,
  notif: NotificationRow,
) {
  const { data: tokens, error: tokErr } = await admin
    .from("device_push_tokens")
    .select("id, fcm_token, platform")
    .eq("user_uid", notif.recipient_uid)
    .eq("is_active", true);

  if (tokErr) {
    throw new Error(`Failed loading device tokens: ${tokErr.message}`);
  }

  const activeTokens = (tokens ?? []) as DeviceTokenRow[];
  if (activeTokens.length === 0) {
    await recordDeliveryAttempt(admin, {
      notificationId: notif.id,
      deviceTokenId: null,
      recipientUid: notif.recipient_uid,
      status: "SKIPPED_NO_TOKEN",
      errorCode: "NO_ACTIVE_TOKEN",
      errorMessage: "No active device push tokens registered for recipient",
    });
    return { notification_id: notif.id, sent: 0, skipped: 1, failed: 0 };
  }

  const sa = JSON.parse(serviceAccountJson) as ServiceAccount;
  const projectId = Deno.env.get("FCM_PROJECT_ID") || sa.project_id;
  if (!projectId || !sa.client_email || !sa.private_key) {
    throw new Error("Invalid FCM_SERVICE_ACCOUNT_JSON structure");
  }

  const accessToken = await getGoogleOAuthAccessToken(sa);
  const channelId = resolveAndroidChannelId(notif);
  const isUrgent = (notif.priority ?? "NORMAL") === "URGENT" || (notif.priority ?? "NORMAL") === "HIGH";

  let sent = 0;
  let failed = 0;
  let invalidated = 0;

  for (const tok of activeTokens) {
    const fcmMessage = {
      message: {
        token: tok.fcm_token,
        notification: {
          title: notif.title,
          body: notif.body,
        },
        data: {
          notification_id: String(notif.id),
          role: String(notif.role ?? ""),
          type: String(notif.type ?? ""),
          category: String(notif.category ?? "SYSTEM"),
          priority: String(notif.priority ?? "NORMAL"),
          title: String(notif.title),
          body: String(notif.body),
          order_id: String(notif.related_order_id ?? ""),
          offer_id: String(notif.related_offer_id ?? ""),
          merchant_id: String(notif.merchant_id ?? ""),
          screen: String((notif.action_payload as Record<string, unknown> | undefined)?.screen ?? ""),
          order_code: String((notif.action_payload as Record<string, unknown> | undefined)?.order_code ?? ""),
        },
        android: {
          priority: isUrgent ? "HIGH" : "NORMAL",
          ttl: "3600s",
          notification: {
            channel_id: channelId,
            sound: "default",
            notification_priority: isUrgent ? "PRIORITY_MAX" : "PRIORITY_DEFAULT",
            default_vibrate_timings: true,
          },
        },
      },
    };

    const result = await sendWithRetries(
      `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`,
      accessToken,
      fcmMessage,
    );

    if (result.ok) {
      sent += 1;
      await recordDeliveryAttempt(admin, {
        notificationId: notif.id,
        deviceTokenId: tok.id,
        recipientUid: notif.recipient_uid,
        status: "SENT",
        providerMessageId: result.messageName ?? null,
        attemptCount: result.attempts,
      });
    } else if (result.tokenInvalid) {
      invalidated += 1;
      await admin
        .from("device_push_tokens")
        .update({ is_active: false, updated_at: new Date().toISOString() })
        .eq("id", tok.id);
      await recordDeliveryAttempt(admin, {
        notificationId: notif.id,
        deviceTokenId: tok.id,
        recipientUid: notif.recipient_uid,
        status: "TOKEN_INVALIDATED",
        errorCode: result.errorCode ?? "UNREGISTERED",
        errorMessage: result.errorMessage ?? "Token unregistered",
        attemptCount: result.attempts,
      });
    } else {
      failed += 1;
      await recordDeliveryAttempt(admin, {
        notificationId: notif.id,
        deviceTokenId: tok.id,
        recipientUid: notif.recipient_uid,
        status: "FAILED",
        errorCode: result.errorCode ?? "FCM_ERROR",
        errorMessage: result.errorMessage ?? "Delivery failed",
        attemptCount: result.attempts,
      });
    }
  }

  return { notification_id: notif.id, sent, failed, invalidated };
}

function resolveAndroidChannelId(notif: NotificationRow): string {
  const role = (notif.role ?? "").toUpperCase();
  const cat = (notif.category ?? "").toUpperCase();
  if (role === "MERCHANT" || cat === "ORDER_DISPATCHED" || notif.type === "NEW_DISPATCHED_ORDER") {
    return "merchant_new_orders";
  }
  if (role === "SUPER_ADMIN") {
    return "admin_order_alerts";
  }
  if (role === "RIDER" || notif.type === "RIDER_OFFER") {
    return "rider_delivery_offers";
  }
  return "customer_order_updates";
}

async function sendWithRetries(
  endpoint: string,
  accessToken: string,
  body: unknown,
): Promise<{
  ok: boolean;
  attempts: number;
  messageName?: string;
  tokenInvalid?: boolean;
  errorCode?: string;
  errorMessage?: string;
}> {
  const delays = [0, 300, 900];
  let lastErrorCode = "";
  let lastErrorMessage = "";

  for (let i = 0; i < delays.length; i++) {
    if (delays[i] > 0) {
      await new Promise((r) => setTimeout(r, delays[i]));
    }
    const resp = await fetch(endpoint, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(body),
    });

    const json = await resp.json().catch(() => ({}));
    if (resp.ok) {
      return { ok: true, attempts: i + 1, messageName: json?.name };
    }

    const status = String(json?.error?.status ?? resp.status);
    const details = Array.isArray(json?.error?.details) ? json.error.details : [];
    const fcmErrCode = String(details.find((d: { errorCode?: string }) => d?.errorCode)?.errorCode ?? status);
    lastErrorCode = fcmErrCode;
    lastErrorMessage = String(json?.error?.message ?? `HTTP ${resp.status}`);

    if (
      fcmErrCode === "UNREGISTERED" ||
      (fcmErrCode === "INVALID_ARGUMENT" && lastErrorMessage.toLowerCase().includes("registration token"))
    ) {
      return {
        ok: false,
        attempts: i + 1,
        tokenInvalid: true,
        errorCode: fcmErrCode,
        errorMessage: lastErrorMessage,
      };
    }

    if (resp.status !== 429 && resp.status < 500) {
      return {
        ok: false,
        attempts: i + 1,
        errorCode: fcmErrCode,
        errorMessage: lastErrorMessage,
      };
    }
  }

  return {
    ok: false,
    attempts: delays.length,
    errorCode: lastErrorCode,
    errorMessage: lastErrorMessage,
  };
}

async function recordDeliveryAttempt(
  admin: ReturnType<typeof createClient>,
  params: {
    notificationId: string;
    deviceTokenId: string | null;
    recipientUid: string;
    status: "PENDING" | "SENT" | "FAILED" | "SKIPPED_NO_TOKEN" | "TOKEN_INVALIDATED";
    providerMessageId?: string | null;
    errorCode?: string | null;
    errorMessage?: string | null;
    attemptCount?: number;
  },
) {
  await admin.from("notification_delivery_attempts").upsert(
    {
      notification_id: params.notificationId,
      device_token_id: params.deviceTokenId,
      recipient_uid: params.recipientUid,
      channel: "FCM_V1",
      status: params.status,
      provider_message_id: params.providerMessageId ?? null,
      error_code: params.errorCode ?? null,
      error_message: params.errorMessage ?? null,
      attempt_count: params.attemptCount ?? 1,
    },
    {
      onConflict: params.deviceTokenId
        ? "notification_id,device_token_id,channel"
        : "notification_id,recipient_uid,channel",
    },
  );
}

async function getGoogleOAuthAccessToken(sa: ServiceAccount): Promise<string> {
  const nowSec = Math.floor(Date.now() / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64UrlEncode(
    JSON.stringify({
      iss: sa.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: nowSec,
      exp: nowSec + 3600,
    }),
  );

  const signingInput = `${header}.${claim}`;
  const key = await importPkcs8PrivateKey(sa.private_key);
  const sigBuf = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(signingInput),
  );
  const assertion = `${signingInput}.${base64UrlEncodeBytes(new Uint8Array(sigBuf))}`;

  const tokenResp = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });

  const tokenJson = await tokenResp.json();
  if (!tokenResp.ok || !tokenJson?.access_token) {
    throw new Error(`Google OAuth2 failed: ${JSON.stringify(tokenJson)}`);
  }
  return String(tokenJson.access_token);
}

async function importPkcs8PrivateKey(pem: string): Promise<CryptoKey> {
  const cleaned = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const bin = atob(cleaned);
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) {
    bytes[i] = bin.charCodeAt(i);
  }
  return await crypto.subtle.importKey(
    "pkcs8",
    bytes.buffer,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
}

function base64UrlEncode(input: string): string {
  return base64UrlEncodeBytes(new TextEncoder().encode(input));
}

function base64UrlEncodeBytes(bytes: Uint8Array): string {
  let str = "";
  for (let i = 0; i < bytes.length; i++) {
    str += String.fromCharCode(bytes[i]);
  }
  return btoa(str).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function jsonResponse(payload: unknown, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
