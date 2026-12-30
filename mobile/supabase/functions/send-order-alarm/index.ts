// Supabase Edge Function: send-order-alarm
// Deploy with: supabase functions deploy send-order-alarm
//
// SECURITY: FCM credentials stay in Edge secrets. Never put the service
// account JSON or the Supabase service-role key in Flutter.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-webhook-secret",
};

type AlarmSettings = {
  is_alarm_enabled: boolean;
  sound_key: string;
  loop_until_accepted: boolean;
  max_ring_seconds: number;
  override_silent_mode: boolean;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!supabaseUrl || !serviceRoleKey) {
      return jsonResponse({ error: "Server missing Supabase environment variables" }, 500);
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    const body = await req.json().catch(() => ({}));
    const authHeader = req.headers.get("Authorization") ?? "";
    const webhookSecret = Deno.env.get("ORDER_ALARM_WEBHOOK_SECRET") ?? "";
    const presentedSecret = req.headers.get("x-webhook-secret") ?? "";
    const bearer = authHeader.startsWith("Bearer ")
      ? authHeader.slice("Bearer ".length).trim()
      : "";

    const trustedWebhook =
      (webhookSecret.length > 0 && presentedSecret === webhookSecret) ||
      (bearer.length > 0 && bearer === serviceRoleKey);

    let merchantId = "";
    let orderId = "";
    let testAlarm = false;

    if (String(body.action ?? "") === "TEST_ALARM") {
      const caller = await requireSuperAdmin(admin, bearer);
      if (!caller.ok) return jsonResponse({ error: caller.error }, caller.status);
      merchantId = String(body.merchant_id ?? "").trim();
      orderId = "TEST";
      testAlarm = true;
    } else if (trustedWebhook || body.record || body.type === "INSERT") {
      if (!trustedWebhook) {
        const caller = await requireSuperAdmin(admin, bearer);
        if (!caller.ok) {
          return jsonResponse({ error: "UNAUTHORIZED_ORDER_ALARM" }, 401);
        }
      }
      const record = body.record ?? body;
      const status = String(record.status ?? "").toUpperCase();
      if (status !== "PLACED" && status !== "PENDING") {
        return jsonResponse({ ok: true, skipped: true, reason: "NOT_NEW_ORDER" });
      }
      merchantId = String(record.merchant_id ?? "").trim();
      orderId = String(record.id ?? record.order_id ?? "").trim();
    } else {
      return jsonResponse({ error: "UNSUPPORTED_ALARM_REQUEST" }, 400);
    }

    if (!merchantId) {
      return jsonResponse({ error: "MERCHANT_REQUIRED" }, 400);
    }

    const settings = await loadSettings(admin, merchantId);
    if (!settings.is_alarm_enabled) {
      return jsonResponse({ ok: true, skipped: true, reason: "ALARM_DISABLED" });
    }

    const { data: devices, error: deviceError } = await admin
      .from("merchant_devices")
      .select("fcm_token, platform")
      .eq("merchant_id", merchantId)
      .eq("is_active", true);
    if (deviceError) {
      return jsonResponse({ error: deviceError.message }, 500);
    }

    const tokens = (devices ?? [])
      .map((row) => String(row.fcm_token ?? "").trim())
      .filter((token) => token.length > 0);
    if (tokens.length === 0) {
      return jsonResponse({
        ok: true,
        sent: 0,
        reason: "NO_ACTIVE_DEVICE",
        merchant_id: merchantId,
      });
    }

    const access = await firebaseAccessToken();
    const results = [];
    for (const token of tokens) {
      results.push(
        await sendFcm({
          accessToken: access.token,
          projectId: access.projectId,
          token,
          orderId,
          merchantId,
          settings,
          testAlarm,
        }),
      );
    }

    return jsonResponse({
      ok: true,
      merchant_id: merchantId,
      order_id: orderId,
      sent: results.filter((row) => row.ok).length,
      failed: results.filter((row) => !row.ok).length,
      results,
    });
  } catch (error) {
    return jsonResponse({ error: String(error) }, 500);
  }
});

async function requireSuperAdmin(
  admin: ReturnType<typeof createClient>,
  bearer: string,
): Promise<{ ok: true } | { ok: false; error: string; status: number }> {
  if (!bearer) return { ok: false, error: "Missing bearer token", status: 401 };
  const { data: userData, error: userErr } = await admin.auth.getUser(bearer);
  if (userErr || !userData?.user) {
    return { ok: false, error: "Invalid or expired session token", status: 401 };
  }
  const { data: profile } = await admin
    .from("profiles")
    .select("role, status")
    .eq("id", userData.user.id)
    .maybeSingle();
  if (!profile || profile.role !== "SUPER_ADMIN" || profile.status !== "ACTIVE") {
    return { ok: false, error: "SUPER_ADMIN_ONLY", status: 403 };
  }
  return { ok: true };
}

async function loadSettings(
  admin: ReturnType<typeof createClient>,
  merchantId: string,
): Promise<AlarmSettings> {
  const { data: override } = await admin
    .from("alarm_settings")
    .select(
      "is_alarm_enabled, sound_key, loop_until_accepted, max_ring_seconds, override_silent_mode",
    )
    .eq("id", merchantId)
    .maybeSingle();
  if (override) return normalizeSettings(override);

  const { data: global } = await admin
    .from("alarm_settings")
    .select(
      "is_alarm_enabled, sound_key, loop_until_accepted, max_ring_seconds, override_silent_mode",
    )
    .eq("id", "global")
    .maybeSingle();
  return normalizeSettings(global ?? {});
}

function normalizeSettings(row: Record<string, unknown>): AlarmSettings {
  const sound = String(row.sound_key ?? "order_bell");
  return {
    is_alarm_enabled: row.is_alarm_enabled !== false,
    sound_key: ["order_bell", "urgent_chime", "kitchen_gong"].includes(sound)
      ? sound
      : "order_bell",
    loop_until_accepted: row.loop_until_accepted !== false,
    max_ring_seconds: clampSeconds(Number(row.max_ring_seconds ?? 60)),
    override_silent_mode: row.override_silent_mode !== false,
  };
}

function clampSeconds(value: number): number {
  if (!Number.isFinite(value)) return 60;
  return Math.min(120, Math.max(15, Math.round(value)));
}

async function firebaseAccessToken(): Promise<{ token: string; projectId: string }> {
  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") ?? "";
  if (!raw) {
    throw new Error("FIREBASE_SERVICE_ACCOUNT_JSON is not configured");
  }
  const account = JSON.parse(raw);
  const projectId = String(account.project_id ?? "");
  const clientEmail = String(account.client_email ?? "");
  const privateKey = String(account.private_key ?? "");
  if (!projectId || !clientEmail || !privateKey) {
    throw new Error("Firebase service account JSON is incomplete");
  }

  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64Url(
    JSON.stringify({
      iss: clientEmail,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: "https://oauth2.googleapis.com/token",
      iat: now,
      exp: now + 3600,
    }),
  );
  const unsigned = `${header}.${claim}`;
  const signature = await signJwt(unsigned, privateKey);
  const assertion = `${unsigned}.${signature}`;

  const tokenResponse = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const tokenJson = await tokenResponse.json();
  if (!tokenResponse.ok || !tokenJson.access_token) {
    throw new Error("Firebase access token request failed");
  }
  return { token: String(tokenJson.access_token), projectId };
}

async function sendFcm(args: {
  accessToken: string;
  projectId: string;
  token: string;
  orderId: string;
  merchantId: string;
  settings: AlarmSettings;
  testAlarm: boolean;
}): Promise<{ ok: boolean; status: number; error?: string }> {
  const sound = args.settings.sound_key;
  const title = args.testAlarm ? "BFC test order alarm" : "New BFC order";
  const body = args.testAlarm
    ? "Super Admin sent a test ring to this kitchen."
    : "A new order is waiting for kitchen acceptance.";
  const payload = {
    message: {
      token: args.token,
      notification: { title, body },
      data: {
        type: "NEW_ORDER_ALARM",
        order_id: args.orderId,
        merchant_id: args.merchantId,
        sound_key: sound,
        loop_until_accepted: String(args.settings.loop_until_accepted),
        max_ring_seconds: String(args.settings.max_ring_seconds),
        override_silent_mode: String(args.settings.override_silent_mode),
        title,
        body,
      },
      android: {
        priority: "high",
        ttl: "60s",
        notification: {
          channel_id: `order_alarm_${sound}`,
          sound,
          default_vibrate_timings: false,
          vibrate_timings: ["0s", "1s", "0.5s", "1s"],
          notification_priority: "PRIORITY_MAX",
        },
      },
      apns: {
        headers: { "apns-priority": "10" },
        payload: {
          aps: {
            sound: `${sound}.wav`,
            "content-available": 1,
          },
        },
      },
    },
  };

  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${args.projectId}/messages:send`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${args.accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(payload),
    },
  );
  if (!response.ok) {
    const text = await response.text();
    return { ok: false, status: response.status, error: text.slice(0, 240) };
  }
  return { ok: true, status: response.status };
}

async function signJwt(unsigned: string, privateKeyPem: string): Promise<string> {
  const pem = privateKeyPem.replace(/\\n/g, "\n");
  const binary = pem
    .replace("-----BEGIN PRIVATE KEY-----", "")
    .replace("-----END PRIVATE KEY-----", "")
    .replace(/\s+/g, "");
  const keyBytes = Uint8Array.from(atob(binary), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    keyBytes,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  return base64UrlBytes(new Uint8Array(signature));
}

function base64Url(value: string): string {
  return base64UrlBytes(new TextEncoder().encode(value));
}

function base64UrlBytes(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
