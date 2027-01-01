using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using Bfc.Api.Data;
using Bfc.Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;

namespace Bfc.Api.Cache;

public sealed class PublicCacheService(
    IServiceScopeFactory scopes,
    IMemoryCache memory,
    ISupabaseGateway supabase,
    IPlacesSearchClient places,
    CacheRuntime runtime,
    CacheMetrics metrics,
    IOptions<CacheOptions> options,
    ILogger<PublicCacheService> logger
)
{
    private readonly CacheOptions _options = options.Value;

    public void ClearMemory()
    {
        foreach (var key in CacheKeys.PublicGroup)
        {
            memory.Remove(MemoryKey(key));
        }
    }

    public void ClearMemory(string cacheKey) => memory.Remove(MemoryKey(cacheKey));

    public Task<CacheReadResult> GetCatalogAsync(CancellationToken cancellationToken) =>
        GetAsync(CacheKeys.Catalog, "catalog", _options.CatalogWindow, FetchCatalogAsync, cancellationToken);

    public Task<CacheReadResult> GetCategoriesAsync(CancellationToken cancellationToken) =>
        GetAsync(CacheKeys.Categories, "categories", _options.CatalogWindow, ct => FetchTableAsync("product_categories", "select=*&is_active=eq.true&order=sort_order", ct), cancellationToken);

    public Task<CacheReadResult> GetVariantsAsync(CancellationToken cancellationToken) =>
        GetAsync(CacheKeys.Variants, "variants", _options.CatalogWindow, FetchVariantsAsync, cancellationToken);

    public Task<CacheReadResult> GetOffersAsync(CancellationToken cancellationToken) =>
        GetAsync(CacheKeys.Offers, "offers", _options.CatalogWindow, ct => FetchTableAsync("special_offers", "select=*&is_active=eq.true&order=sort_order", ct), cancellationToken);

    public Task<CacheReadResult> GetAreasAsync(CancellationToken cancellationToken) =>
        GetAsync(CacheKeys.Areas, "areas", _options.AreasWindow, ct => FetchTableAsync("delivery_areas", "select=*&is_active=eq.true&order=sort_order", ct), cancellationToken);

    public Task<CacheReadResult> GetPaymentAccountsAsync(CancellationToken cancellationToken) =>
        GetAsync(CacheKeys.PaymentAccounts, "payment-accounts", _options.PaymentsWindow, FetchPaymentAccountsAsync, cancellationToken);

    public Task<CacheReadResult> GetSupportContactAsync(CancellationToken cancellationToken) =>
        GetAsync(CacheKeys.SupportContact, "support-contact", _options.PaymentsWindow, FetchSupportContactAsync, cancellationToken);

    public async Task<CacheReadResult> StoreSupportFallbackAsync(
        string cacheKey,
        string documentType,
        string payloadJson,
        CancellationToken cancellationToken
    )
    {
        var written = await WriteSnapshotAsync(
            cacheKey,
            documentType,
            payloadJson,
            "sql-support",
            DateTime.UtcNow,
            _options.PaymentsWindow,
            cancellationToken,
            preserveExistingNewer: false
        );
        if (written == null)
        {
            return CacheReadResult.Fail(
                503,
                "CACHE_UNAVAILABLE",
                "Public data could not be loaded and no valid cached snapshot is available."
            );
        }
        written.Layer = "sql";
        written.Stale = true;
        StoreMemory(written);
        return CacheReadResult.Success(written);
    }

    public Task<CacheReadResult> GetPlacesAsync(string query, CancellationToken cancellationToken) =>
        GetAsync(CacheKeys.Places(query), "places", _options.PlacesWindow, ct => FetchPlacesAsync(query, ct), cancellationToken);

    public async Task RefreshPublicAsync(string trigger, bool force, CancellationToken cancellationToken)
    {
        if (!await runtime.RefreshLock.WaitAsync(0, cancellationToken))
        {
            logger.LogInformation("Skipped overlapping cache refresh from {Trigger}.", trigger);
            return;
        }
        try
        {
            foreach (var key in CacheKeys.PublicGroup)
            {
                cancellationToken.ThrowIfCancellationRequested();
                var window = WindowFor(key);
                if (!force)
                {
                    var current = await ReadSqlAsync(key, cancellationToken) ?? ReadMemory(key);
                    if (current != null && DateTime.UtcNow < current.FreshUntilUtc) continue;
                }
                await RefreshKeyAsync(key, TypeFor(key), window, trigger, cancellationToken);
            }
        }
        finally
        {
            runtime.RefreshLock.Release();
        }
    }

    public async Task InvalidateCatalogGroupAsync(CancellationToken cancellationToken)
    {
        foreach (var key in CacheKeys.CatalogGroup.Concat([CacheKeys.Areas, CacheKeys.PaymentAccounts, CacheKeys.SupportContact]))
        {
            ClearMemory(key);
            await ExpireSqlAsync(key, cancellationToken);
        }
    }

    public async Task<JsonObject> OverlayAreaPricingAsync(
        CacheSnapshot catalog,
        string? areaId,
        CancellationToken cancellationToken
    )
    {
        var payload = JsonNode.Parse(catalog.PayloadJson) as JsonObject ?? new JsonObject();
        var body = Wrap(catalog, payload);
        if (string.IsNullOrWhiteSpace(areaId))
        {
            body["area_id"] = null;
            body["area_pricing"] = "none";
            body["area_pricing_cached"] = false;
            return body;
        }

        body["area_id"] = areaId;
        body["area_pricing_cached"] = false;
        var live = await supabase.RpcAsync(
            "get_public_catalog_pricing",
            new { p_area_id = areaId },
            null,
            cancellationToken
        );
        if (!live.Ok || live.Json is not { ValueKind: JsonValueKind.Array } pricing)
        {
            body["area_pricing"] = "unavailable";
            return body;
        }

        OverlayPrices(payload, pricing);
        HideUnavailableAreaProducts(payload, pricing);
        body["area_pricing"] = "live";
        body["area_pricing_rows"] = JsonNode.Parse(pricing.GetRawText());
        foreach (var property in payload)
        {
            body[property.Key] = property.Value?.DeepClone();
        }
        return body;
    }

    public JsonObject Wrap(CacheSnapshot snapshot, JsonNode? payload = null)
    {
        payload ??= JsonNode.Parse(snapshot.PayloadJson);
        var body = new JsonObject
        {
            ["source"] = snapshot.Source,
            ["stale"] = snapshot.Stale,
            ["fetched_at"] = snapshot.FetchedAtUtc,
            ["fresh_until"] = snapshot.FreshUntilUtc,
            ["stale_until"] = snapshot.StaleUntilUtc,
            ["cache_layer"] = snapshot.Layer,
            ["version"] = snapshot.Version,
        };
        if (payload is JsonObject obj)
        {
            foreach (var property in obj)
            {
                body[property.Key] = property.Value?.DeepClone();
            }
        }
        else
        {
            body["rows"] = payload?.DeepClone();
        }
        return body;
    }

    public JsonObject WrapArray(CacheSnapshot snapshot)
    {
        var rows = JsonNode.Parse(snapshot.PayloadJson);
        return new JsonObject
        {
            ["source"] = snapshot.Source,
            ["stale"] = snapshot.Stale,
            ["fetched_at"] = snapshot.FetchedAtUtc,
            ["fresh_until"] = snapshot.FreshUntilUtc,
            ["stale_until"] = snapshot.StaleUntilUtc,
            ["cache_layer"] = snapshot.Layer,
            ["version"] = snapshot.Version,
            ["rows"] = rows?.DeepClone(),
        };
    }

    public async Task SeedFromExistingTablesAsync(CancellationToken cancellationToken)
    {
        using var scope = scopes.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        try
        {
            if (await db.CacheDocuments.AsNoTracking().AnyAsync(row => row.CacheKey == CacheKeys.Catalog, cancellationToken))
            {
                return;
            }
            var catalog = await db.CatalogCache.AsNoTracking().FirstOrDefaultAsync(cancellationToken);
            if (catalog == null || string.IsNullOrWhiteSpace(catalog.PayloadJson) || catalog.PayloadJson == "{}")
            {
                return;
            }
            var fetched = catalog.UpdatedAtUtc == default ? DateTime.UtcNow.AddMinutes(-2) : catalog.UpdatedAtUtc;
            await WriteSnapshotAsync(
                CacheKeys.Catalog,
                "catalog",
                catalog.PayloadJson,
                catalog.Source,
                fetched,
                _options.CatalogWindow,
                cancellationToken,
                preserveExistingNewer: true
            );
        }
        catch (Exception ex)
        {
            logger.LogWarning(ex, "Could not seed cache documents from the existing CatalogCache row.");
        }
    }

    private async Task<CacheReadResult> GetAsync(
        string cacheKey,
        string documentType,
        CacheWindow window,
        Func<CancellationToken, Task<FetchOutcome>> fetch,
        CancellationToken cancellationToken
    )
    {
        var memoryHit = ReadMemory(cacheKey);
        if (memoryHit != null && DateTime.UtcNow < memoryHit.FreshUntilUtc)
        {
            metrics.MemoryHit();
            memoryHit.Layer = "memory";
            memoryHit.Stale = IsSupportFallback(memoryHit);
            return CacheReadResult.Success(memoryHit);
        }

        var sqlHit = await ReadSqlAsync(cacheKey, cancellationToken);
        if (sqlHit != null)
        {
            StoreMemory(sqlHit);
            if (DateTime.UtcNow < sqlHit.FreshUntilUtc)
            {
                metrics.SqlHit();
                sqlHit.Layer = "sql";
                sqlHit.Stale = IsSupportFallback(sqlHit);
                return CacheReadResult.Success(sqlHit);
            }
        }
        else if (memoryHit == null)
        {
            metrics.Miss();
        }

        var refreshed = await SingleFlightAsync(cacheKey, () => RefreshAndReadAsync(cacheKey, documentType, window, fetch, "request", cancellationToken));
        if (refreshed != null && DateTime.UtcNow < refreshed.FreshUntilUtc)
        {
            refreshed.Layer = "live";
            refreshed.Stale = false;
            return CacheReadResult.Success(refreshed);
        }

        var fallback = refreshed ?? sqlHit ?? memoryHit;
        if (fallback != null && window.AllowStale && DateTime.UtcNow < fallback.StaleUntilUtc)
        {
            metrics.StaleServe();
            fallback.Stale = true;
            fallback.Layer = fallback.Layer is "live" ? "sql" : fallback.Layer;
            StoreMemory(fallback);
            return CacheReadResult.Success(fallback);
        }

        metrics.RefreshFailure();
        return CacheReadResult.Fail(
            503,
            "CACHE_UNAVAILABLE",
            "Public data could not be loaded and no valid cached snapshot is available."
        );
    }

    private async Task<CacheSnapshot?> RefreshAndReadAsync(
        string cacheKey,
        string documentType,
        CacheWindow window,
        Func<CancellationToken, Task<FetchOutcome>> fetch,
        string trigger,
        CancellationToken cancellationToken
    )
    {
        var started = DateTime.UtcNow;
        var sw = System.Diagnostics.Stopwatch.StartNew();
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeout.CancelAfter(TimeSpan.FromSeconds(_options.LiveFetchTimeoutSeconds));
        FetchOutcome outcome;
        try
        {
            outcome = await fetch(timeout.Token);
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            outcome = FetchOutcome.Fail("Live refresh timed out.");
        }
        catch (Exception ex)
        {
            outcome = FetchOutcome.Fail(ex.Message);
        }

        if (!outcome.Ok || outcome.PayloadJson == null)
        {
            await RecordRunAsync(cacheKey, trigger, started, sw.ElapsedMilliseconds, "FAILED", outcome.Message, null, cancellationToken);
            metrics.RefreshFailure();
            return await ReadSqlAsync(cacheKey, cancellationToken) ?? ReadMemory(cacheKey);
        }

        metrics.LiveRefresh();
        var written = await WriteSnapshotAsync(
            cacheKey,
            documentType,
            outcome.PayloadJson,
            outcome.Source,
            DateTime.UtcNow,
            window,
            cancellationToken,
            preserveExistingNewer: true
        );
        await RecordRunAsync(cacheKey, trigger, started, sw.ElapsedMilliseconds, "SUCCESS", "Refresh completed.", written?.Version, cancellationToken);
        if (written != null) StoreMemory(written);
        return written;
    }

    private async Task RefreshKeyAsync(
        string cacheKey,
        string documentType,
        CacheWindow window,
        string trigger,
        CancellationToken cancellationToken
    )
    {
        Func<CancellationToken, Task<FetchOutcome>> fetch = cacheKey switch
        {
            CacheKeys.Catalog => FetchCatalogAsync,
            CacheKeys.Categories => ct => FetchTableAsync("product_categories", "select=*&is_active=eq.true&order=sort_order", ct),
            CacheKeys.Variants => FetchVariantsAsync,
            CacheKeys.Offers => ct => FetchTableAsync("special_offers", "select=*&is_active=eq.true&order=sort_order", ct),
            CacheKeys.Areas => ct => FetchTableAsync("delivery_areas", "select=*&is_active=eq.true&order=sort_order", ct),
            CacheKeys.PaymentAccounts => FetchPaymentAccountsAsync,
            CacheKeys.SupportContact => FetchSupportContactAsync,
            _ => _ => Task.FromResult(FetchOutcome.Fail("Unknown cache key.")),
        };
        await SingleFlightAsync(cacheKey, () => RefreshAndReadAsync(cacheKey, documentType, window, fetch, trigger, cancellationToken));
    }

    private async Task<CacheSnapshot?> SingleFlightAsync(string cacheKey, Func<Task<CacheSnapshot?>> factory)
    {
        var task = runtime.Inflight.GetOrAdd(cacheKey, _ => factory());
        try
        {
            return await task;
        }
        finally
        {
            runtime.Inflight.TryRemove(new KeyValuePair<string, Task<CacheSnapshot?>>(cacheKey, task));
        }
    }

    private async Task<FetchOutcome> FetchCatalogAsync(CancellationToken cancellationToken)
    {
        var categories = FetchTableAsync("product_categories", "select=*&is_active=eq.true&order=sort_order", cancellationToken);
        var products = FetchTableAsync("products", "select=*&is_active=eq.true&order=sort_order", cancellationToken);
        var offers = FetchTableAsync("special_offers", "select=*&is_active=eq.true&order=sort_order", cancellationToken);
        var areas = FetchTableAsync("delivery_areas", "select=*&is_active=eq.true&order=sort_order", cancellationToken);
        var variants = FetchVariantsAsync(cancellationToken);
        await Task.WhenAll(categories, products, offers, areas, variants);
        if (!categories.Result.Ok || !products.Result.Ok)
        {
            return FetchOutcome.Fail("Catalog tables could not be loaded.");
        }

        var payload = new JsonObject
        {
            ["categories"] = JsonNode.Parse(categories.Result.PayloadJson!),
            ["products"] = JsonNode.Parse(products.Result.PayloadJson!),
            ["variants"] = variants.Result.Ok ? JsonNode.Parse(variants.Result.PayloadJson!) : new JsonArray(),
            ["offers"] = offers.Result.Ok ? JsonNode.Parse(offers.Result.PayloadJson!) : new JsonArray(),
            ["delivery_areas"] = areas.Result.Ok ? JsonNode.Parse(areas.Result.PayloadJson!) : new JsonArray(),
        };
        if (categories.Result.Ok) await StorePartAsync(CacheKeys.Categories, "categories", categories.Result.PayloadJson!, _options.CatalogWindow, cancellationToken);
        if (products.Result.Ok) { /* products live inside catalog snapshot */ }
        if (variants.Result.Ok) await StorePartAsync(CacheKeys.Variants, "variants", variants.Result.PayloadJson!, _options.CatalogWindow, cancellationToken);
        if (offers.Result.Ok) await StorePartAsync(CacheKeys.Offers, "offers", offers.Result.PayloadJson!, _options.CatalogWindow, cancellationToken);
        if (areas.Result.Ok) await StorePartAsync(CacheKeys.Areas, "areas", areas.Result.PayloadJson!, _options.AreasWindow, cancellationToken);
        return FetchOutcome.Success(payload.ToJsonString());
    }

    private async Task StorePartAsync(
        string key,
        string type,
        string payload,
        CacheWindow window,
        CancellationToken cancellationToken
    )
    {
        var written = await WriteSnapshotAsync(key, type, payload, "supabase", DateTime.UtcNow, window, cancellationToken, true);
        if (written != null) StoreMemory(written);
    }

    private async Task<FetchOutcome> FetchTableAsync(string table, string query, CancellationToken cancellationToken)
    {
        var live = await supabase.GetTableAsync(table, query, null, cancellationToken);
        if (!live.Ok || live.Json is not { ValueKind: JsonValueKind.Array } array)
        {
            return FetchOutcome.Fail(string.IsNullOrWhiteSpace(live.Message) ? $"{table} could not be loaded." : live.Message);
        }
        return FetchOutcome.Success(array.GetRawText());
    }

    private async Task<FetchOutcome> FetchVariantsAsync(CancellationToken cancellationToken)
    {
        var live = await supabase.RpcAsync("get_public_product_variants", new { }, null, cancellationToken);
        if (!live.Ok || live.Json is not { ValueKind: JsonValueKind.Array } array)
        {
            return FetchOutcome.Fail(string.IsNullOrWhiteSpace(live.Message) ? "Variants could not be loaded." : live.Message);
        }
        return FetchOutcome.Success(array.GetRawText());
    }

    private async Task<FetchOutcome> FetchPaymentAccountsAsync(CancellationToken cancellationToken)
    {
        var live = await supabase.RpcAsync("get_enabled_payment_accounts", new { }, null, cancellationToken);
        if (live.Ok && live.Json is { ValueKind: JsonValueKind.Array } array && array.GetArrayLength() > 0)
        {
            return FetchOutcome.Success(array.GetRawText());
        }
        return FetchOutcome.Fail(string.IsNullOrWhiteSpace(live.Message) ? "Payment accounts could not be loaded." : live.Message);
    }

    private async Task<FetchOutcome> FetchSupportContactAsync(CancellationToken cancellationToken)
    {
        var live = await supabase.RpcAsync("get_public_support_contact", new { }, null, cancellationToken);
        if (live.Ok && live.Json is { ValueKind: JsonValueKind.Object } obj)
        {
            var number = obj.TryGetProperty("whatsapp_number", out var phone) ? phone.ToString() : "";
            var enabled = !obj.TryGetProperty("is_enabled", out var flag) || flag.ValueKind != JsonValueKind.False;
            if (enabled && number.Count(char.IsDigit) >= 7)
            {
                return FetchOutcome.Success(obj.GetRawText());
            }
        }
        return FetchOutcome.Fail(string.IsNullOrWhiteSpace(live.Message) ? "Support contact could not be loaded." : live.Message);
    }

    private async Task<FetchOutcome> FetchPlacesAsync(string query, CancellationToken cancellationToken)
    {
        var live = await places.SearchAsync(query, cancellationToken);
        if (!live.Ok) return FetchOutcome.Fail(live.Message);
        return FetchOutcome.Success(live.PayloadJson, "osm");
    }

    private CacheSnapshot? ReadMemory(string cacheKey) =>
        memory.TryGetValue(MemoryKey(cacheKey), out CacheSnapshot? snapshot) ? Clone(snapshot!) : null;

    private void StoreMemory(CacheSnapshot snapshot)
    {
        var ttl = snapshot.StaleUntilUtc - DateTime.UtcNow;
        if (ttl < TimeSpan.FromSeconds(5)) ttl = TimeSpan.FromSeconds(5);
        memory.Set(MemoryKey(snapshot.CacheKey), Clone(snapshot), ttl);
    }

    private async Task<CacheSnapshot?> ReadSqlAsync(string cacheKey, CancellationToken cancellationToken)
    {
        if (_options.SimulateSqlUnavailable)
        {
            metrics.SqlUnavailable();
            return ReadMemory(cacheKey);
        }
        try
        {
            using var scope = scopes.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
            var row = await db.CacheDocuments.AsNoTracking()
                .FirstOrDefaultAsync(item => item.CacheKey == cacheKey, cancellationToken);
            return row == null ? null : FromRow(row);
        }
        catch (Exception ex)
        {
            metrics.SqlUnavailable();
            logger.LogWarning(ex, "SQL cache read failed for {CacheKey}.", cacheKey);
            return null;
        }
    }

    public async Task<CacheSnapshot?> WriteSnapshotAsync(
        string cacheKey,
        string documentType,
        string payloadJson,
        string source,
        DateTime fetchedAtUtc,
        CacheWindow window,
        CancellationToken cancellationToken,
        bool preserveExistingNewer
    )
    {
        var hash = Hash(payloadJson);
        var snapshot = new CacheSnapshot
        {
            CacheKey = cacheKey,
            DocumentType = documentType,
            PayloadJson = payloadJson,
            Source = source,
            FetchedAtUtc = fetchedAtUtc,
            FreshUntilUtc = fetchedAtUtc.AddSeconds(window.FreshSeconds),
            StaleUntilUtc = fetchedAtUtc.AddSeconds(window.StaleSeconds),
            Version = 1,
            ContentHash = hash,
            Layer = "live",
        };

        if (_options.SimulateSqlUnavailable)
        {
            metrics.SqlUnavailable();
            var memoryExisting = ReadMemory(cacheKey);
            if (preserveExistingNewer && memoryExisting != null && memoryExisting.FetchedAtUtc > fetchedAtUtc)
            {
                return memoryExisting;
            }
            snapshot.Version = (memoryExisting?.Version ?? 0) + 1;
            StoreMemory(snapshot);
            return snapshot;
        }

        try
        {
            using var scope = scopes.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
            var row = await db.CacheDocuments.FirstOrDefaultAsync(item => item.CacheKey == cacheKey, cancellationToken);
            if (row != null && preserveExistingNewer && row.FetchedAtUtc > fetchedAtUtc)
            {
                logger.LogInformation("Rejected older cache snapshot for {CacheKey}.", cacheKey);
                return FromRow(row);
            }
            if (row == null)
            {
                row = new CacheDocumentRow { CacheKey = cacheKey };
                db.CacheDocuments.Add(row);
                snapshot.Version = 1;
            }
            else
            {
                snapshot.Version = row.Version + 1;
            }
            row.DocumentType = documentType;
            row.PayloadJson = payloadJson;
            row.Source = source;
            row.FetchedAtUtc = snapshot.FetchedAtUtc;
            row.FreshUntilUtc = snapshot.FreshUntilUtc;
            row.StaleUntilUtc = snapshot.StaleUntilUtc;
            row.Version = snapshot.Version;
            row.ContentHash = hash;
            row.UpdatedAtUtc = DateTime.UtcNow;
            if (cacheKey == CacheKeys.Catalog)
            {
                await UpsertCatalogCacheAsync(db, payloadJson, source, cancellationToken);
            }
            await db.SaveChangesAsync(cancellationToken);
            return snapshot;
        }
        catch (Exception ex)
        {
            metrics.SqlUnavailable();
            logger.LogWarning(ex, "SQL cache write failed for {CacheKey}.", cacheKey);
            StoreMemory(snapshot);
            return snapshot;
        }
    }

    private async Task ExpireSqlAsync(string cacheKey, CancellationToken cancellationToken)
    {
        if (_options.SimulateSqlUnavailable) return;
        try
        {
            using var scope = scopes.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
            var row = await db.CacheDocuments.FirstOrDefaultAsync(item => item.CacheKey == cacheKey, cancellationToken);
            if (row == null) return;
            row.FreshUntilUtc = DateTime.UtcNow.AddSeconds(-1);
            await db.SaveChangesAsync(cancellationToken);
        }
        catch (Exception ex)
        {
            logger.LogWarning(ex, "Could not invalidate SQL cache for {CacheKey}.", cacheKey);
        }
    }

    private async Task RecordRunAsync(
        string cacheKey,
        string trigger,
        DateTime started,
        long durationMs,
        string outcome,
        string message,
        long? versionAfter,
        CancellationToken cancellationToken
    )
    {
        logger.LogInformation(
            "Cache refresh {Outcome} key={CacheKey} trigger={Trigger} durationMs={Duration} version={Version}",
            outcome,
            cacheKey,
            trigger,
            durationMs,
            versionAfter
        );
        if (_options.SimulateSqlUnavailable) return;
        try
        {
            using var scope = scopes.CreateScope();
            var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
            db.CacheSyncRuns.Add(new CacheSyncRunRow
            {
                CacheKey = cacheKey,
                Trigger = trigger,
                StartedAtUtc = started,
                CompletedAtUtc = DateTime.UtcNow,
                DurationMs = (int)Math.Min(durationMs, int.MaxValue),
                Outcome = outcome,
                Message = message.Length > 400 ? message[..400] : message,
                VersionAfter = versionAfter,
            });
            await db.SaveChangesAsync(cancellationToken);
        }
        catch (Exception ex)
        {
            logger.LogWarning(ex, "Could not record cache sync run for {CacheKey}.", cacheKey);
        }
    }

    private static async Task UpsertCatalogCacheAsync(
        BfcDbContext db,
        string payloadJson,
        string source,
        CancellationToken cancellationToken
    )
    {
        var row = await db.CatalogCache.FirstOrDefaultAsync(cancellationToken);
        if (row == null)
        {
            db.CatalogCache.Add(new CatalogCacheRow
            {
                Id = 1,
                PayloadJson = payloadJson,
                Source = source,
                UpdatedAtUtc = DateTime.UtcNow,
            });
            return;
        }
        row.PayloadJson = payloadJson;
        row.Source = source;
        row.UpdatedAtUtc = DateTime.UtcNow;
    }

    private static void HideUnavailableAreaProducts(JsonObject catalog, JsonElement pricing)
    {
        if (catalog["products"] is not JsonArray products) return;
        var visible = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var row in pricing.EnumerateArray())
        {
            if (row.ValueKind != JsonValueKind.Object) continue;
            if (!row.TryGetProperty("product_id", out var id)) continue;
            var available = !row.TryGetProperty("is_available_in_area", out var flag)
                || flag.ValueKind != JsonValueKind.False;
            var merchantReady = !row.TryGetProperty("has_approved_merchant_in_area", out var merchant)
                || merchant.ValueKind != JsonValueKind.False;
            if (available && merchantReady) visible.Add(id.ToString());
        }
        for (var i = products.Count - 1; i >= 0; i--)
        {
            var productId = products[i]?["id"]?.ToString();
            if (string.IsNullOrWhiteSpace(productId) || !visible.Contains(productId))
            {
                products.RemoveAt(i);
            }
        }
    }

    private static void OverlayPrices(JsonObject catalog, JsonElement pricing)
    {
        if (catalog["products"] is not JsonArray products) return;
        var byId = new Dictionary<string, JsonElement>(StringComparer.OrdinalIgnoreCase);
        foreach (var row in pricing.EnumerateArray())
        {
            if (row.ValueKind != JsonValueKind.Object) continue;
            if (!row.TryGetProperty("product_id", out var id)) continue;
            byId[id.ToString()] = row;
        }
        foreach (var product in products.OfType<JsonObject>())
        {
            var id = product["id"]?.ToString();
            if (string.IsNullOrWhiteSpace(id) || !byId.TryGetValue(id, out var priceRow)) continue;
            CopyNumber(product, priceRow, "standard_price_pkr", "standard_price_pkr", "base_retail_price_pkr", "price_pkr");
            CopyNumber(product, priceRow, "half_price_pkr", "half_price_pkr", "half_retail_price_pkr");
            CopyNumber(product, priceRow, "full_price_pkr", "full_price_pkr", "full_retail_price_pkr");
            CopyNumber(product, priceRow, "price_pkr", "price_pkr", "base_retail_price_pkr");
            CopyNumber(product, priceRow, "customer_price_pkr", "customer_price_pkr");
            CopyNumber(product, priceRow, "base_retail_price_pkr", "base_retail_price_pkr");
            CopyNumber(product, priceRow, "retail_price_pkr", "retail_price_pkr");
            CopyValue(product, priceRow, "pricing_mode");
            CopyValue(product, priceRow, "half_label");
            CopyValue(product, priceRow, "full_label");
            CopyValue(product, priceRow, "is_half_active");
            CopyValue(product, priceRow, "is_full_active");
            CopyValue(product, priceRow, "variants");
            CopyValue(product, priceRow, "has_approved_merchant_in_area");
            CopyValue(product, priceRow, "merchant_cohort_key");
        }
    }

    private static void CopyNumber(JsonObject product, JsonElement priceRow, string source, params string[] targets)
    {
        if (!priceRow.TryGetProperty(source, out var value) || value.ValueKind != JsonValueKind.Number) return;
        var number = value.TryGetInt32(out var parsed)
            ? parsed
            : value.TryGetDecimal(out var dec)
                ? (int)Math.Round(dec)
                : (int)Math.Round(value.GetDouble());
        foreach (var target in targets)
        {
            product[target] = number;
        }
    }

    private static void CopyValue(JsonObject product, JsonElement priceRow, string field)
    {
        if (!priceRow.TryGetProperty(field, out var value) || value.ValueKind is JsonValueKind.Undefined or JsonValueKind.Null)
        {
            return;
        }
        product[field] = JsonNode.Parse(value.GetRawText());
    }

    private CacheWindow WindowFor(string key) => key switch
    {
        CacheKeys.Areas => _options.AreasWindow,
        CacheKeys.PaymentAccounts or CacheKeys.SupportContact => _options.PaymentsWindow,
        _ => _options.CatalogWindow,
    };

    private static string TypeFor(string key) => key switch
    {
        CacheKeys.Catalog => "catalog",
        CacheKeys.Categories => "categories",
        CacheKeys.Variants => "variants",
        CacheKeys.Offers => "offers",
        CacheKeys.Areas => "areas",
        CacheKeys.PaymentAccounts => "payment-accounts",
        CacheKeys.SupportContact => "support-contact",
        _ => "public",
    };

    private static CacheSnapshot FromRow(CacheDocumentRow row) => new()
    {
        CacheKey = row.CacheKey,
        DocumentType = row.DocumentType,
        PayloadJson = row.PayloadJson,
        Source = row.Source,
        FetchedAtUtc = row.FetchedAtUtc,
        FreshUntilUtc = row.FreshUntilUtc,
        StaleUntilUtc = row.StaleUntilUtc,
        Version = row.Version,
        ContentHash = row.ContentHash,
        Layer = "sql",
    };

    private static CacheSnapshot Clone(CacheSnapshot snapshot) => new()
    {
        CacheKey = snapshot.CacheKey,
        DocumentType = snapshot.DocumentType,
        PayloadJson = snapshot.PayloadJson,
        Source = snapshot.Source,
        FetchedAtUtc = snapshot.FetchedAtUtc,
        FreshUntilUtc = snapshot.FreshUntilUtc,
        StaleUntilUtc = snapshot.StaleUntilUtc,
        Version = snapshot.Version,
        ContentHash = snapshot.ContentHash,
        Layer = snapshot.Layer,
        Stale = snapshot.Stale,
    };

    private static bool IsSupportFallback(CacheSnapshot snapshot) =>
        string.Equals(snapshot.Source, "sql-support", StringComparison.OrdinalIgnoreCase);

    private static string MemoryKey(string cacheKey) => "bfc-cache:" + cacheKey;

    private static string Hash(string payload)
    {
        var bytes = SHA256.HashData(Encoding.UTF8.GetBytes(payload));
        return Convert.ToHexString(bytes);
    }

    private sealed class FetchOutcome
    {
        public bool Ok { get; init; }
        public string? PayloadJson { get; init; }
        public string Source { get; init; } = "supabase";
        public string Message { get; init; } = "";

        public static FetchOutcome Success(string payload, string source = "supabase") => new()
        {
            Ok = true,
            PayloadJson = payload,
            Source = source,
        };

        public static FetchOutcome Fail(string message) => new()
        {
            Ok = false,
            Message = message,
        };
    }
}
