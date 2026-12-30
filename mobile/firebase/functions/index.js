/**
 * BFC Firebase backend.
 *
 * Supabase remains the source of truth for Auth, orders, payments, and RLS.
 * Firebase gives visitors an instant public catalog, live status fan-out,
 * and push delivery.
 *
 * Required function secrets / env:
 *   SUPABASE_URL
 *   SUPABASE_ANON_KEY          public catalog read
 *   SUPABASE_SERVICE_ROLE_KEY  optional privileged sync
 *   BFC_SYNC_SECRET            shared secret for webhooks / manual sync
 */

const { onRequest } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { setGlobalOptions } = require("firebase-functions/v2");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getMessaging } = require("firebase-admin/messaging");

setGlobalOptions({ region: "asia-south1", maxInstances: 20 });
initializeApp();

const db = getFirestore();
const CATALOG_DOC = db.collection("public_catalog").doc("current");
const HEALTH_DOC = db.collection("public_health").doc("status");

function cors(res) {
  res.set("Access-Control-Allow-Origin", "*");
  res.set("Access-Control-Allow-Headers", "authorization, content-type, x-bfc-sync-secret");
  res.set("Access-Control-Allow-Methods", "GET,POST,OPTIONS");
}

function json(res, status, body, cacheSeconds = 0) {
  cors(res);
  if (cacheSeconds > 0) {
    res.set("Cache-Control", `public, max-age=${cacheSeconds}, stale-while-revalidate=60`);
  } else {
    res.set("Cache-Control", "no-store");
  }
  res.status(status).json(body);
}

function authorized(req) {
  const secret = process.env.BFC_SYNC_SECRET || "";
  if (!secret) return false;
  const header = req.get("x-bfc-sync-secret") || "";
  const bearer = (req.get("authorization") || "").replace(/^Bearer\s+/i, "");
  return header === secret || bearer === secret;
}

async function supabaseGet(path) {
  const url = process.env.SUPABASE_URL;
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY || process.env.SUPABASE_ANON_KEY;
  if (!url || !key) {
    throw new Error("SUPABASE_URL and a Supabase key are required for sync.");
  }
  const response = await fetch(`${url}/rest/v1/${path}`, {
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
    },
  });
  if (!response.ok) {
    const body = await response.text();
    throw new Error(`Supabase ${path} failed: ${response.status} ${body}`);
  }
  return response.json();
}

function mapCatalog({ categories, products, offers, areas }) {
  return {
    source: "supabase",
    updated_at: new Date().toISOString(),
    categories: (categories || []).map((row) => ({
      id: row.id,
      name: row.name || "",
      subtitle: row.subtitle || "",
      visual_kind: row.image_key || "PIZZA_TIKKA",
      item_count: row.item_count || 0,
    })),
    products: (products || []).map((row) => ({
      id: row.id,
      name: row.name || "",
      category_id: row.category_id,
      description: row.description || "",
      visual_kind: row.image_key || "PIZZA_TIKKA",
      base_price_pkr: row.base_retail_price_pkr || 0,
      original_price_pkr: row.original_retail_price_pkr || null,
      half_price_pkr: row.half_retail_price_pkr || null,
      full_price_pkr: row.full_retail_price_pkr || null,
      rating: row.rating || 4.7,
      prep_minutes: row.prep_minutes_label || "20-25 min",
      is_available: row.is_available !== false,
      is_popular: row.is_popular === true,
      is_recommended: row.is_recommended === true,
      is_best_seller: row.is_best_seller === true,
      badge_label: row.badge_label || null,
      spice_level: row.spice_level || 0,
      pricing_mode:
        row.half_retail_price_pkr || row.full_retail_price_pkr ? "HALF_FULL" : "FIXED",
      primary_image_url: row.image_url || null,
    })),
    offers: (offers || []).map((row) => ({
      id: row.id,
      title: row.title || "",
      highlight_badge: row.highlight_badge || "",
      subtitle: row.subtitle || "",
      description: row.description || "",
      visual_kind: row.image_key || "PIZZA_TIKKA",
      banner_kind: row.banner_image_key || "HERO_BANNER",
      original_price_pkr: row.original_price_pkr || 0,
      discounted_price_pkr: row.discounted_price_pkr || 0,
      expiry_label: row.expiry_label || "Limited time",
      promo_code: row.promo_code || "",
      included_items: row.included_items || [],
      min_order_pkr: row.min_order_pkr || 0,
      linked_product_id: row.linked_product_id || null,
    })),
    delivery_areas: (areas || []).map((row) => ({
      id: row.id,
      city: row.city || "",
      name: row.name || "",
      display_label: row.display_label || row.name || "",
      center_lat: row.center_lat || 33.6261,
      center_lng: row.center_lng || 73.0714,
      delivery_fee_pkr: row.delivery_fee_pkr || 100,
      free_delivery_threshold_pkr: row.free_delivery_threshold_pkr || 1500,
      min_order_pkr: row.min_order_pkr || 0,
    })),
  };
}

async function syncCatalogFromSupabase() {
  const [categories, products, offers, areas] = await Promise.all([
    supabaseGet("product_categories?is_active=eq.true&order=sort_order"),
    supabaseGet("products?is_active=eq.true&order=sort_order"),
    supabaseGet("special_offers?is_active=eq.true&order=sort_order"),
    supabaseGet("delivery_areas?is_active=eq.true&order=sort_order"),
  ]);
  const catalog = mapCatalog({ categories, products, offers, areas });
  if (!catalog.products.length) {
    throw new Error("Supabase catalog is empty; keeping the current Firebase snapshot.");
  }
  await CATALOG_DOC.set(catalog, { merge: false });
  await HEALTH_DOC.set(
    {
      ok: true,
      catalog_source: "supabase",
      product_count: catalog.products.length,
      updated_at: catalog.updated_at,
      server_time: FieldValue.serverTimestamp(),
    },
    { merge: true },
  );
  return catalog;
}

async function readCatalog() {
  const snap = await CATALOG_DOC.get();
  return snap.exists ? snap.data() : null;
}

exports.health = onRequest(async (req, res) => {
  if (req.method === "OPTIONS") {
    cors(res);
    return res.status(204).send("");
  }
  const health = (await HEALTH_DOC.get()).data() || {};
  json(
    res,
    200,
    {
      ok: true,
      service: "bfc-firebase",
      supabase_configured: Boolean(process.env.SUPABASE_URL),
      ...health,
    },
    5,
  );
});

exports.publicCatalog = onRequest(async (req, res) => {
  if (req.method === "OPTIONS") {
    cors(res);
    return res.status(204).send("");
  }
  if (req.method !== "GET") {
    return json(res, 405, { error: "GET required" });
  }
  const catalog = await readCatalog();
  if (!catalog) {
    return json(res, 404, { error: "Catalog snapshot is not published yet." });
  }
  json(res, 200, catalog, 15);
});

exports.syncPublicCatalog = onRequest(async (req, res) => {
  if (req.method === "OPTIONS") {
    cors(res);
    return res.status(204).send("");
  }
  if (!authorized(req)) {
    return json(res, 401, { error: "Sync secret required." });
  }
  try {
    const catalog = await syncCatalogFromSupabase();
    json(res, 200, {
      ok: true,
      products: catalog.products.length,
      updated_at: catalog.updated_at,
    });
  } catch (error) {
    json(res, 500, { error: String(error.message || error) });
  }
});

exports.scheduledCatalogSync = onSchedule("every 2 minutes", async () => {
  try {
    await syncCatalogFromSupabase();
  } catch (error) {
    await HEALTH_DOC.set(
      {
        ok: false,
        last_sync_error: String(error.message || error),
        updated_at: new Date().toISOString(),
      },
      { merge: true },
    );
  }
});

exports.supabaseCatalogWebhook = onRequest(async (req, res) => {
  if (req.method === "OPTIONS") {
    cors(res);
    return res.status(204).send("");
  }
  if (!authorized(req)) {
    return json(res, 401, { error: "Sync secret required." });
  }
  try {
    const catalog = await syncCatalogFromSupabase();
    json(res, 200, { ok: true, products: catalog.products.length });
  } catch (error) {
    json(res, 500, { error: String(error.message || error) });
  }
});

exports.orderStatusWebhook = onRequest(async (req, res) => {
  if (req.method === "OPTIONS") {
    cors(res);
    return res.status(204).send("");
  }
  if (!authorized(req)) {
    return json(res, 401, { error: "Sync secret required." });
  }
  const row = req.body?.record || req.body || {};
  const orderId = row.id || row.order_id;
  if (!orderId) {
    return json(res, 400, { error: "order id required" });
  }
  const feed = {
    order_id: orderId,
    order_code: row.order_code || row.code || orderId,
    status: row.status || "PLACED",
    customer_id: row.customer_id || null,
    merchant_uid: row.merchant_uid || null,
    rider_uid: row.rider_uid || null,
    merchant_id: row.merchant_id || null,
    updated_at: new Date().toISOString(),
  };
  await db.collection("order_feeds").doc(String(orderId)).set(feed, { merge: true });

  const tokens = [];
  if (feed.customer_id) {
    const devices = await supabaseGet(
      `device_push_tokens?user_uid=eq.${feed.customer_id}&is_active=eq.true&select=fcm_token`,
    ).catch(() => []);
    for (const device of devices) {
      if (device.fcm_token) tokens.push(device.fcm_token);
    }
  }
  if (tokens.length) {
    await getMessaging().sendEachForMulticast({
      tokens,
      notification: {
        title: `Order ${feed.order_code}`,
        body: `Status updated to ${feed.status}`,
      },
      data: {
        order_id: String(orderId),
        status: String(feed.status),
        screen: "orders",
      },
    });
  }
  json(res, 200, { ok: true, notified: tokens.length });
});

exports.sendPush = onRequest(async (req, res) => {
  if (req.method === "OPTIONS") {
    cors(res);
    return res.status(204).send("");
  }
  if (!authorized(req)) {
    return json(res, 401, { error: "Sync secret required." });
  }
  const { token, title, body, data } = req.body || {};
  if (!token || !title) {
    return json(res, 400, { error: "token and title are required" });
  }
  const id = await getMessaging().send({
    token,
    notification: { title, body: body || "" },
    data: data || {},
  });
  json(res, 200, { ok: true, id });
});
