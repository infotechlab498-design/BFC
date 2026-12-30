// Supabase Edge Function: create-merchant-account
// Deploy with: supabase functions deploy create-merchant-account
//
// SECURITY: Runs exclusively on Supabase Edge with SUPABASE_SERVICE_ROLE_KEY.
// NEVER place service_role credentials inside the Android APK.
// Never stores or returns plaintext passwords in database or audit logs.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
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

    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return jsonResponse({ error: "Missing bearer token" }, 401);
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    // Verify caller JWT & active SUPER_ADMIN role
    const token = authHeader.replace("Bearer ", "").trim();
    const { data: userData, error: userErr } = await admin.auth.getUser(token);
    if (userErr || !userData?.user) {
      return jsonResponse({ error: "Invalid or expired session token" }, 401);
    }

    const { data: callerProfile, error: profErr } = await admin
      .from("profiles")
      .select("role, status")
      .eq("id", userData.user.id)
      .single();

    if (profErr || !callerProfile || callerProfile.role !== "SUPER_ADMIN" || callerProfile.status !== "ACTIVE") {
      return jsonResponse({ error: "SUPER_ADMIN_ONLY" }, 403);
    }

    const body = await req.json();
    const businessName = String(body.business_name ?? "").trim();
    const ownerName = String(body.owner_name ?? "").trim();
    const email = String(body.email ?? "").trim().toLowerCase();
    const phone = String(body.phone ?? "").trim();
    const password = String(body.password ?? "");
    const address = String(body.address ?? "").trim();
    const description = String(body.description ?? "").trim();
    const lat = Number(body.lat ?? 33.6261);
    const lng = Number(body.lng ?? 73.0714);
    const maxRadiusKm = Number(body.max_radius_km ?? 8.0);
    const avgPrepMinutes = Number(body.avg_prep_minutes ?? 25);
    const defaultDeliveryFeePkr = Number(body.default_delivery_fee_pkr ?? 100);
    const commissionRateBps = Number(body.commission_rate_bps ?? 1500);
    const commissionNotes = String(body.commission_notes ?? "").trim();
    const openingTimeLabel = String(body.opening_time_label ?? "11:00 AM").trim();
    const closingTimeLabel = String(body.closing_time_label ?? "01:00 AM").trim();
    const areaIds: string[] = Array.isArray(body.area_ids) ? body.area_ids : [];
    const enableInitialCatalog = Boolean(body.enable_initial_catalog ?? true);

    if (
      businessName.length < 3 ||
      ownerName.length < 2 ||
      !email.includes("@") ||
      password.length < 8 ||
      !/[A-Za-z]/.test(password) ||
      !/\d/.test(password)
    ) {
      return jsonResponse(
        { error: "Provide valid business name, owner name, email, and password (min 8 chars with letter and number)." },
        400,
      );
    }

    // 1. Create Supabase Auth user (phone attached only when non-empty)
    const { data: createdAuth, error: authCreateErr } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      phone: phone.startsWith("+") ? phone : undefined,
      phone_confirm: phone.startsWith("+") ? true : undefined,
      user_metadata: {
        full_name: ownerName,
        phone,
        must_change_password: true,
      },
    });

    if (authCreateErr || !createdAuth?.user) {
      return jsonResponse({ error: authCreateErr?.message ?? "Could not create Auth account" }, 400);
    }

    const newUid = createdAuth.user.id;
    const slug = businessName.toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "").slice(0, 20);
    const merchantId = `m_${slug}_${Date.now().toString(36).slice(-4)}`;
    const publicLabel = `BFC Partner Kitchen (${businessName.slice(0, 28)})`;

    // 2. Insert merchant, private config, coverage & link profile (rollback Auth user on failure)
    const { error: merchantErr } = await admin.from("merchants").insert({
      id: merchantId,
      name: businessName,
      public_display_label: publicLabel,
      owner_uid: newUid,
      owner_name: ownerName,
      description,
      address: address || "Pakistan",
      lat,
      lng,
      max_delivery_radius_km: maxRadiusKm,
      avg_prep_minutes: avgPrepMinutes,
      default_delivery_fee_pkr: defaultDeliveryFeePkr,
      commission_rate_bps: commissionRateBps,
      commission_notes: commissionNotes,
      opening_time_label: openingTimeLabel,
      closing_time_label: closingTimeLabel,
      is_active: true,
      is_open_now: false,
      accepting_orders: true,
      schedule_configured: false,
      status: "ACTIVE",
    });

    if (merchantErr) {
      await admin.auth.admin.deleteUser(newUid);
      return jsonResponse({ error: `Merchant insert failed: ${merchantErr.message}` }, 500);
    }

    const warnings: string[] = [];

    const { error: cfgErr } = await admin.from("merchant_private_configs").insert({
      merchant_id: merchantId,
      contact_phone: phone || "N/A",
    });
    if (cfgErr) {
      await admin.from("merchants").delete().eq("id", merchantId);
      await admin.auth.admin.deleteUser(newUid);
      return jsonResponse({ error: `Merchant config insert failed (rolled back): ${cfgErr.message}` }, 500);
    }

    // Resolve initial merchant-specific platform charge percentage:
    // use explicit authorized override from Super Admin if supplied, otherwise read current onboarding default from app_settings.
    let initialChargePercent = 15.0;
    const rawCharge = body.platform_charge_percent;
    if (rawCharge !== undefined && rawCharge !== null && String(rawCharge).trim() !== "") {
      const parsed = Number(rawCharge);
      if (!Number.isFinite(parsed) || parsed < 0 || parsed > 200) {
        await admin.from("merchant_private_configs").delete().eq("merchant_id", merchantId);
        await admin.from("merchants").delete().eq("id", merchantId);
        await admin.auth.admin.deleteUser(newUid);
        return jsonResponse({ error: "Invalid platform_charge_percent (must be between 0 and 200)." }, 400);
      }
      initialChargePercent = Math.round(parsed * 100) / 100;
    } else {
      const { data: markupSetting } = await admin
        .from("app_settings")
        .select("value")
        .eq("key", "platform_markup_config")
        .maybeSingle();
      const configured = Number((markupSetting?.value as Record<string, unknown> | null)?.markup_percent);
      if (Number.isFinite(configured) && configured >= 0 && configured <= 200) {
        initialChargePercent = Math.round(configured * 100) / 100;
      }
    }

    const effectiveFromIso = new Date().toISOString();
    const { data: callerMeta } = await admin
      .from("profiles")
      .select("email")
      .eq("id", userData.user.id)
      .maybeSingle();
    const creatorEmail = String(callerMeta?.email ?? userData.user.email ?? "super-admin");

    const { error: chargeErr } = await admin.from("merchant_platform_charges").insert({
      merchant_id: merchantId,
      charge_percent: initialChargePercent,
      effective_from: effectiveFromIso,
      effective_to: null,
      version: 1,
      is_active: true,
      created_by_uid: userData.user.id,
      created_by_email: creatorEmail,
      reason: "Initial merchant platform charge seeded at account creation",
    });
    if (chargeErr) {
      await admin.from("merchant_private_configs").delete().eq("merchant_id", merchantId);
      await admin.from("merchants").delete().eq("id", merchantId);
      await admin.auth.admin.deleteUser(newUid);
      return jsonResponse({ error: `Merchant platform charge seed failed (rolled back): ${chargeErr.message}` }, 500);
    }

    if (areaIds.length > 0) {
      const { error: areaErr } = await admin.from("delivery_area_merchants").upsert(
        areaIds.map((areaId) => ({ area_id: areaId, merchant_id: merchantId, is_active: true })),
      );
      if (areaErr) warnings.push(`Area link warning: ${areaErr.message}`);
    }

    // Optional initial product links (start PENDING until supply prices approved by Admin)
    if (enableInitialCatalog) {
      const { data: activeProducts, error: prodErr } = await admin
        .from("products")
        .select("id")
        .eq("is_active", true);
      if (prodErr) {
        warnings.push(`Catalog fetch warning: ${prodErr.message}`);
      } else if (activeProducts && activeProducts.length > 0) {
        const { error: mpErr } = await admin.from("merchant_products").upsert(
          activeProducts.map((p: { id: string }) => ({
            merchant_id: merchantId,
            product_id: p.id,
            is_available: true,
            approval_status: "PENDING",
          })),
        );
        if (mpErr) warnings.push(`Catalog link warning: ${mpErr.message}`);
      }
    }

    // Promote profile to MERCHANT linked to new merchantId
    const { error: linkErr } = await admin
      .from("profiles")
      .update({
        role: "MERCHANT",
        merchant_id: merchantId,
        full_name: ownerName,
        phone,
        email,
        status: "ACTIVE",
      })
      .eq("id", newUid);

    if (linkErr) {
      // Full rollback so no orphaned merchant or Auth user remains
      await admin.from("merchant_products").delete().eq("merchant_id", merchantId);
      await admin.from("delivery_area_merchants").delete().eq("merchant_id", merchantId);
      await admin.from("merchant_platform_charges").delete().eq("merchant_id", merchantId);
      await admin.from("merchant_private_configs").delete().eq("merchant_id", merchantId);
      await admin.from("merchants").delete().eq("id", merchantId);
      await admin.auth.admin.deleteUser(newUid);
      return jsonResponse({ error: `Profile link failed (rolled back): ${linkErr.message}` }, 500);
    }

    // Record immutable charge history after account creation is committed
    const { error: chargeHistErr } = await admin.from("merchant_platform_charge_history").insert({
      merchant_id: merchantId,
      old_charge_percent: null,
      new_charge_percent: initialChargePercent,
      old_version: null,
      new_version: 1,
      effective_from: effectiveFromIso,
      changed_by_uid: userData.user.id,
      changed_by_email: creatorEmail,
      reason: "Initial merchant platform charge seeded at account creation",
    });
    if (chargeHistErr) {
      warnings.push(`Charge history warning: ${chargeHistErr.message}`);
    }

    // Write immutable audit log (ZERO plaintext password stored!)
    const { error: auditErr } = await admin.from("audit_logs").insert({
      actor_uid: userData.user.id,
      actor_role: "SUPER_ADMIN",
      action: "CREATE_MERCHANT_ACCOUNT",
      target_table: "merchants",
      target_id: merchantId,
      after_state: {
        business_name: businessName,
        owner_name: ownerName,
        email,
        area_ids: areaIds,
        initial_platform_charge_percent: initialChargePercent,
      },
      reason: "Created via Super Admin dashboard",
    });
    if (auditErr) {
      warnings.push(`Audit log warning: ${auditErr.message}`);
    }

    return jsonResponse({
      merchant_id: merchantId,
      owner_uid: newUid,
      email,
      initial_platform_charge_percent: initialChargePercent,
      status: "ACTIVE",
      warnings,
      message: "Merchant account created. Share login credentials securely; password is never stored in plaintext.",
    });
  } catch (err) {
    return jsonResponse({ error: String(err) }, 500);
  }
});

function jsonResponse(payload: unknown, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
