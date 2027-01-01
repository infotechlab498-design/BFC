using Bfc.Api.Cache;
using Bfc.Api.Data;
using Microsoft.EntityFrameworkCore;

namespace Bfc.Api.Services;

public sealed class BfcFallbackService(
    BfcDbContext db,
    ISupabaseGateway supabase,
    PublicCacheService cache,
    CacheMetrics metrics
)
{
    public async Task EnsureSeededAsync(CancellationToken cancellationToken)
    {
        await CacheSchema.ApplyAdditiveAsync(db, cancellationToken);
        if (!await db.PaymentAccounts.AnyAsync(cancellationToken))
        {
            db.PaymentAccounts.AddRange(
                Wallet("JAZZCASH", "JazzCash"),
                Wallet("EASYPAISA", "Easypaisa"),
                Wallet("NAYAPAY", "NayaPay")
            );
        }
        if (!await db.SupportContacts.AnyAsync(cancellationToken))
        {
            db.SupportContacts.Add(new SupportContactRow());
        }
        await db.SaveChangesAsync(cancellationToken);
        await cache.SeedFromExistingTablesAsync(cancellationToken);
    }

    public async Task<object> HealthAsync(CancellationToken cancellationToken)
    {
        var sqlOk = false;
        CatalogCacheRow? catalog = null;
        var localOrders = 0;
        var cacheDocuments = 0;
        try
        {
            sqlOk = await db.Database.CanConnectAsync(cancellationToken);
            catalog = await db.CatalogCache.AsNoTracking().FirstOrDefaultAsync(cancellationToken);
            localOrders = await db.Orders.CountAsync(cancellationToken);
            cacheDocuments = await db.CacheDocuments.CountAsync(cancellationToken);
        }
        catch
        {
            sqlOk = false;
        }

        return new
        {
            ok = sqlOk,
            service = "bfc-dotnet-api",
            supabase = supabase.IsConfigured,
            sql_server = sqlOk,
            catalog_source = catalog?.Source ?? "none",
            catalog_updated_at = catalog?.UpdatedAtUtc,
            cache_documents = cacheDocuments,
            cache = metrics.Snapshot(),
            local_orders_frozen = localOrders,
        };
    }

    public Task<CacheReadResult> CatalogAsync(CancellationToken cancellationToken) =>
        cache.GetCatalogAsync(cancellationToken);

    public Task<CacheReadResult> CategoriesAsync(CancellationToken cancellationToken) =>
        cache.GetCategoriesAsync(cancellationToken);

    public Task<CacheReadResult> VariantsAsync(CancellationToken cancellationToken) =>
        cache.GetVariantsAsync(cancellationToken);

    public Task<CacheReadResult> OffersAsync(CancellationToken cancellationToken) =>
        cache.GetOffersAsync(cancellationToken);

    public Task<CacheReadResult> AreasAsync(CancellationToken cancellationToken) =>
        cache.GetAreasAsync(cancellationToken);

    public async Task<CacheReadResult> PaymentAccountsAsync(CancellationToken cancellationToken)
    {
        var cached = await cache.GetPaymentAccountsAsync(cancellationToken);
        if (cached.Ok && HasRows(cached.Snapshot?.PayloadJson)) return cached;
        try
        {
            var rows = await db.PaymentAccounts.AsNoTracking().Where(row => row.IsEnabled).ToListAsync(cancellationToken);
            if (rows.Count == 0) return cached;
            var payload = System.Text.Json.JsonSerializer.Serialize(rows.Select(row => new
            {
                provider = row.ProviderId,
                display_name = row.DisplayTitle,
                account_title = row.AccountTitle,
                account_number = row.AccountNumber,
                iban = row.Iban,
                provider_type = "WALLET",
            }));
            return await cache.StoreSupportFallbackAsync(
                CacheKeys.PaymentAccounts,
                "payment-accounts",
                payload,
                cancellationToken
            );
        }
        catch
        {
            return cached;
        }
    }

    public async Task<CacheReadResult> SupportContactAsync(CancellationToken cancellationToken)
    {
        var cached = await cache.GetSupportContactAsync(cancellationToken);
        if (cached.Ok && HasSupportNumber(cached.Snapshot?.PayloadJson)) return cached;
        try
        {
            var local = await db.SupportContacts.AsNoTracking().FirstOrDefaultAsync(cancellationToken);
            if (local == null) return cached;
            var payload = System.Text.Json.JsonSerializer.Serialize(new
            {
                is_enabled = local.IsEnabled,
                whatsapp_number = local.WhatsAppNumber,
            });
            return await cache.StoreSupportFallbackAsync(
                CacheKeys.SupportContact,
                "support-contact",
                payload,
                cancellationToken
            );
        }
        catch
        {
            return cached;
        }
    }

    public Task RefreshCatalogAsync(CancellationToken cancellationToken) =>
        cache.RefreshPublicAsync("admin", force: true, cancellationToken);

    private static bool HasRows(string? payload)
    {
        if (string.IsNullOrWhiteSpace(payload)) return false;
        try
        {
            using var doc = System.Text.Json.JsonDocument.Parse(payload);
            return doc.RootElement.ValueKind == System.Text.Json.JsonValueKind.Array
                && doc.RootElement.GetArrayLength() > 0;
        }
        catch
        {
            return false;
        }
    }

    private static bool HasSupportNumber(string? payload)
    {
        if (string.IsNullOrWhiteSpace(payload)) return false;
        try
        {
            using var doc = System.Text.Json.JsonDocument.Parse(payload);
            if (!doc.RootElement.TryGetProperty("whatsapp_number", out var number)) return false;
            return number.ToString().Count(char.IsDigit) >= 7;
        }
        catch
        {
            return false;
        }
    }

    private static PaymentAccountRow Wallet(string id, string title) => new()
    {
        ProviderId = id,
        DisplayTitle = title,
        AccountTitle = "BFC Admin",
        AccountNumber = "03053346690",
    };
}

public class CheckoutRequest
{
    public string? AreaId { get; set; }
    public double? Lat { get; set; }
    public double? Lng { get; set; }
    public System.Text.Json.JsonElement Items { get; set; } =
        System.Text.Json.JsonSerializer.SerializeToElement(Array.Empty<object>());
    public string? PromoCode { get; set; }
    public string? RewardCode { get; set; }
}

public sealed class PlaceOrderRequest : CheckoutRequest
{
    public bool Prepaid { get; set; } = true;
    public string? IdempotencyKey { get; set; }
    public string? CustomerId { get; set; }
    public string? FullAddress { get; set; }
    public string? ContactPhone { get; set; }
    public string? Instructions { get; set; }
}

public sealed class PaymentProofRequest
{
    public string ProviderId { get; set; } = "";
    public string TransactionReference { get; set; } = "";
    public string? EvidencePath { get; set; }
}
