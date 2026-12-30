# BFC Flutter

Genuine Flutter/Dart client for the BFC multi-merchant food marketplace.

The existing Supabase project remains authoritative. Pass the public anon key at build/run time:

```bash
flutter run --dart-define=SUPABASE_URL=https://cweyhahqcggeeujvxbwd.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
```

Never put a service-role key in this app.

The previous Kotlin/Compose client remains in `../BFC` until Flutter feature parity is fully verified.
