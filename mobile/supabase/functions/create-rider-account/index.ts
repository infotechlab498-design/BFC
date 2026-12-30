// Supabase Edge Function: create-rider-account
// Deploy with: supabase functions deploy create-rider-account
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
    const fullName = String(body.full_name ?? "").trim();
    const email = String(body.email ?? "").trim().toLowerCase();
    const phone = String(body.phone ?? "").trim();
    const password = String(body.password ?? "");
    const merchantId = String(body.merchant_id ?? "").trim();
    const vehicleType = String(body.vehicle_type ?? "BIKE").trim().toUpperCase();
    const riderCodeInput = String(body.rider_code ?? "").trim().toUpperCase();

    if (
      fullName.length < 2 ||
      !email.includes("@") ||
      password.length < 8 ||
      !/[A-Za-z]/.test(password) ||
      !/\d/.test(password) ||
      merchantId.length < 2
    ) {
      return jsonResponse(
        { error: "Provide valid full name, email, assigned merchant, and password (min 8 chars with letter and number)." },
        400,
      );
    }
    if (!["BIKE", "BICYCLE", "CAR"].includes(vehicleType)) {
      return jsonResponse({ error: "Invalid vehicle type. Use BIKE, BICYCLE, or CAR." }, 400);
    }

    // Pre-verify assigned merchant exists and is ACTIVE before creating Auth user
    const { data: merchantRow, error: merchantLookupErr } = await admin
      .from("merchants")
      .select("id, status, is_active")
      .eq("id", merchantId)
      .maybeSingle();

    if (merchantLookupErr) {
      return jsonResponse({ error: `Merchant lookup failed: ${merchantLookupErr.message}` }, 500);
    }
    if (!merchantRow) {
      return jsonResponse({ error: "Assigned merchant not found." }, 404);
    }
    if (merchantRow.status !== "ACTIVE" || !merchantRow.is_active) {
      return jsonResponse({ error: "Cannot assign a new rider to an inactive or suspended merchant." }, 400);
    }

    const { data: createdAuth, error: authCreateErr } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      phone: phone.startsWith("+") ? phone : undefined,
      phone_confirm: phone.startsWith("+") ? true : undefined,
      user_metadata: {
        full_name: fullName,
        phone,
        must_change_password: true,
      },
    });

    if (authCreateErr || !createdAuth?.user) {
      return jsonResponse({ error: authCreateErr?.message ?? "Could not create Auth account" }, 400);
    }

    const newUid = createdAuth.user.id;
    const suffix = Date.now().toString(36).slice(-4).toUpperCase();
    const riderId = `r_${fullName.toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "").slice(0, 16)}_${suffix.toLowerCase()}`;
    const riderCode = riderCodeInput || `BFC-R-${suffix}`;

    const { error: riderErr } = await admin.from("riders").insert({
      id: riderId,
      uid: newUid,
      merchant_id: merchantId,
      rider_code: riderCode,
      full_name: fullName,
      phone: phone || "N/A",
      vehicle_type: vehicleType,
      status: "ACTIVE",
      is_online: false,
      is_available: true,
    });

    if (riderErr) {
      await admin.auth.admin.deleteUser(newUid);
      return jsonResponse({ error: `Rider insert failed: ${riderErr.message}` }, 500);
    }

    const { error: linkErr } = await admin
      .from("profiles")
      .update({
        role: "RIDER",
        rider_id: riderId,
        merchant_id: merchantId,
        full_name: fullName,
        phone,
        email,
        status: "ACTIVE",
      })
      .eq("id", newUid);

    if (linkErr) {
      // Roll back riders row and Auth user so no orphaned accounts remain
      await admin.from("riders").delete().eq("id", riderId);
      await admin.auth.admin.deleteUser(newUid);
      return jsonResponse({ error: `Profile link failed (rolled back): ${linkErr.message}` }, 500);
    }

    const { error: auditErr } = await admin.from("audit_logs").insert({
      actor_uid: userData.user.id,
      actor_role: "SUPER_ADMIN",
      action: "CREATE_RIDER_ACCOUNT",
      target_table: "riders",
      target_id: riderId,
      after_state: { full_name: fullName, rider_code: riderCode, merchant_id: merchantId, vehicle_type: vehicleType },
      reason: "Created via Super Admin dashboard",
    });
    if (auditErr) {
      return jsonResponse({ error: `Rider created but audit log failed: ${auditErr.message}` }, 500);
    }

    return jsonResponse({
      rider_id: riderId,
      rider_code: riderCode,
      uid: newUid,
      email,
      status: "ACTIVE",
      message: `Rider ${riderCode} created. Share login credentials securely; password is never stored in plaintext.`,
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
