# BFC .NET 10 partner API

This server is the BFC partner API. Supabase remains the source of truth for orders, payments, settlements, rewards, stock, and assignment. SQL Server `BfcFallback` is a supporting local store. It does not confirm marketplace orders or verify payments.

## What it serves

- `GET /health`
- `GET /api/catalog`
- `GET /api/categories`
- `GET /api/variants`
- `GET /api/offers`
- `GET /api/areas`
- `GET /api/payment-accounts`
- `GET /api/support-contact`
- `POST /api/checkout/validate` (customer JWT)
- `POST /api/orders` (customer JWT, idempotency key required)
- `GET /api/orders` (customer JWT; client customer IDs are ignored)
- `GET /api/orders/reconcile?idempotencyKey=` (customer JWT)
- `POST /api/orders/{orderId}/payment-proof` (customer JWT; proof is never treated as verified payment)
- `GET /api/places/search?q=` (authenticated, rate-limited)
- `POST /api/catalog/refresh` (Super Admin)
- `POST /api/admin/rpc` (Super Admin, allowlisted RPCs)
- `POST /api/rpc` (authenticated customer, merchant, or rider; role-allowlisted Supabase RPCs)

Public catalog, payment-account, and support-contact reads remain available without a JWT. Those reads are cache-first: memory, then SQL Server, then Supabase. Area-specific prices stay live through `get_public_catalog_pricing` and are not stored in the shared catalog snapshot. Checkout and order routes validate the Supabase access token, then load the caller's `profiles.role` and `profiles.status`. Cached catalog data is never used to confirm checkout, payment, or order creation. `POST /api/orders` forwards the same idempotency key to Supabase and, after a timeout or duplicate-key conflict, looks up the original order. Payment proof is proxied to Supabase and is never treated as verified payment. Role RPC proxies forward the caller JWT so RLS still applies. SQL Server does not confirm orders, payments, settlements, or rewards.

## Run locally

```powershell
cd e:\BFC\backend\Bfc.Api
dotnet run --urls http://localhost:5088
```

Swagger is available in Development at `http://localhost:5088/swagger`.

Optional environment variables:

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- `ConnectionStrings__BfcSqlServer`

The public anon key can also be read from `mobile/assets/config/supabase.local.json` during local development. Do not put a service-role key in this project.

## Tests

```powershell
cd e:\BFC\backend
dotnet test
```

## Deploy

1. Publish: `dotnet publish -c Release -o ./publish`
2. Set `ASPNETCORE_URLS=http://0.0.0.0:5088` or put the publish folder behind IIS / a reverse proxy.
3. Point Flutter at the deployed URL with `BFC_API_URL`.
4. Restrict CORS to the deployed Flutter web origin.

SQL Server is preferred in production. SQLite is only the automatic local fallback when SQL Server is not reachable.
