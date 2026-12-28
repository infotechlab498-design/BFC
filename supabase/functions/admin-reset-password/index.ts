// Supabase Edge Function: admin-reset-password
// Deploy with: supabase functions deploy admin-reset-password
//
// Sends a password recovery email OR sets a temporary password for a user.
// Strictly restricted to active SUPER_ADMIN callers. Never logs or stores plaintext passwords.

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
    const { data: caller, error: callerErr } = await admin.auth.getUser(token);
    if (callerErr || !caller?.user) {
      return jsonResponse({ error: "Invalid session token" }, 401);
    }

    const { data: callerProf } = await admin
      .from("profiles")
      .select("role, status")
      .eq("id", caller.user.id)
      .single();

    if (!callerProf || callerProf.role !== "SUPER_ADMIN" || callerProf.status !== "ACTIVE") {
      return jsonResponse({ error: "SUPER_ADMIN_ONLY" }, 403);
    }

    const body = await req.json();
    const email = String(body.email ?? "").trim().toLowerCase();
    const newPassword = body.new_password ? String(body.new_password) : null;
    const reason = String(body.reason ?? "Admin password reset").trim();

    if (!email.includes("@")) {
      return jsonResponse({ error: "Valid email is required" }, 400);
    }

    if (newPassword) {
      if (newPassword.length < 8 || !/[A-Za-z]/.test(newPassword) || !/\d/.test(newPassword)) {
        return jsonResponse(
          { error: "Temporary password must be at least 8 characters and include a letter and a number." },
          400,
        );
      }
      const { data: matches, error: lookupErr } = await admin
        .from("profiles")
        .select("id, role")
        .eq("email", email)
        .limit(2);
      if (lookupErr) {
        return jsonResponse({ error: `Account lookup failed: ${lookupErr.message}` }, 500);
      }
      if (!matches || matches.length === 0) {
        return jsonResponse({ error: "Account not found for that email." }, 404);
      }
      if (matches.length > 1) {
        return jsonResponse({ error: "Multiple profiles match that email; resolve duplicates first." }, 409);
      }
      const targetProfile = matches[0];
      if (targetProfile.role === "SUPER_ADMIN") {
        return jsonResponse({ error: "Cannot reset a SUPER_ADMIN password via this endpoint." }, 403);
      }
      const { error: updErr } = await admin.auth.admin.updateUserById(targetProfile.id, {
        password: newPassword,
        user_metadata: { must_change_password: true },
      });
      if (updErr) {
        return jsonResponse({ error: updErr.message }, 400);
      }
      const { error: auditErr } = await admin.from("audit_logs").insert({
        actor_uid: caller.user.id,
        actor_role: "SUPER_ADMIN",
        action: "ADMIN_TEMP_PASSWORD_RESET",
        target_table: "profiles",
        target_id: targetProfile.id,
        reason,
      });
      if (auditErr) {
        return jsonResponse({ error: `Password updated but audit log failed: ${auditErr.message}` }, 500);
      }
      return jsonResponse({ message: "Temporary password updated securely. Share directly and ask user to change it." });
    }

    const { error: linkErr } = await admin.auth.resetPasswordForEmail(email);
    if (linkErr) {
      return jsonResponse({ error: linkErr.message }, 400);
    }
    const { error: auditErr } = await admin.from("audit_logs").insert({
      actor_uid: caller.user.id,
      actor_role: "SUPER_ADMIN",
      action: "ADMIN_SEND_RECOVERY_EMAIL",
      target_table: "auth.users",
      target_id: email,
      reason,
    });
    if (auditErr) {
      return jsonResponse({ error: `Recovery email sent but audit log failed: ${auditErr.message}` }, 500);
    }
    return jsonResponse({ message: `Recovery email sent to ${email}.` });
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
