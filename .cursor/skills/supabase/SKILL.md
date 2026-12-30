---
name: supabase
description: Configures and uses the BFC Supabase project safely from the Flutter app. Use when the user mentions Supabase, SUPABASE_ANON_KEY, publishable keys, live admin data, Auth, RLS, or making BFC fully functional against the backend.
disable-model-invocation: true
---

# BFC Supabase

## Rules

- Work in `E:\BFC\mobile` for the Flutter client. Treat `E:\BFC\BFC` as the read-only Kotlin reference.
- Use only the public project URL and the public anon/publishable key in Flutter, web, dart-define, or `assets/config/supabase.local.json`.
- Never put a secret key, service-role key, or `sb_secret_...` value in Flutter, browser code, assets, skills, commits, or chat replies.
- If a secret key is pasted into chat, do not copy it into the project. Tell the user to rotate it in the Supabase dashboard.
- Do not bypass RLS. Super Admin access still requires a trusted `profiles.role = SUPER_ADMIN` row and `is_super_admin()`.
- Do not invent RPC names or columns. Reuse the existing schema, RPCs, and Edge Functions.

## Project

- URL: `https://cweyhahqcggeeujvxbwd.supabase.co`
- Client loader: `lib/core/config/app_config.dart`
- Startup: `lib/main.dart` calls `AppConfig.loadRuntimeConfig()` then `Supabase.initialize` with `publishableKey`.
- Local public config path: `assets/config/supabase.local.json` (gitignored).
- Example shape: `assets/config/supabase.example.json`.

`supabase.local.json`:

```json
{
  "SUPABASE_URL": "https://cweyhahqcggeeujvxbwd.supabase.co",
  "SUPABASE_ANON_KEY": "YOUR_PUBLIC_PUBLISHABLE_OR_ANON_KEY"
}
```

Accepted public keys are the legacy anon JWT or the new `sb_publishable_...` key.

## Make the app live

1. Confirm `assets/config/supabase.local.json` exists and contains only the public URL and public key.
2. Restart the Flutter web/app process. Config is read at startup.
3. Confirm `AppConfig.isSupabaseConfigured` is true. The admin warning banner should disappear.
4. Sign in with a real Auth user. Demo Super Admin login works only while Supabase is unconfigured.
5. If live data fails, check Auth session, profile role/status, and RLS. Do not switch to the secret key.

## Verification

- Customer, merchant, rider, and Super Admin flows should read live rows when configured.
- `/admin` stays Super Admin only.
- Missing public key: show the configuration warning, keep navigation working, never present demo rows as live data.
