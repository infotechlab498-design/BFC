using System.IdentityModel.Tokens.Jwt;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text.Json;
using Bfc.Api.Auth;
using Bfc.Api.Cache;
using Bfc.Api.Data;
using Bfc.Api.Services;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.AspNetCore.TestHost;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.IdentityModel.Tokens;
using Xunit;

namespace Bfc.Api.Tests;

public sealed class C2CacheTests : IClassFixture<C2ApiFactory>
{
    private readonly C2ApiFactory _factory;

    public C2CacheTests(C2ApiFactory factory) => _factory = factory;

    [Fact]
    public async Task FreshMemoryCacheHit()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        var first = await client.GetFromJsonAsync<JsonElement>("/api/catalog");
        var second = await client.GetFromJsonAsync<JsonElement>("/api/catalog");
        Assert.Equal("live", first.GetProperty("cache_layer").GetString());
        Assert.Equal("memory", second.GetProperty("cache_layer").GetString());
        Assert.False(second.GetProperty("stale").GetBoolean());
        Assert.Equal(1, _factory.Gateway.ProductFetches);
    }

    [Fact]
    public async Task SqlServerCacheHit()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        await client.GetAsync("/api/catalog");
        _factory.Cache.ClearMemory();
        var response = await client.GetFromJsonAsync<JsonElement>("/api/catalog");
        Assert.Equal("sql", response.GetProperty("cache_layer").GetString());
        Assert.Equal(1, _factory.Gateway.ProductFetches);
    }

    [Fact]
    public async Task CacheMiss_LoadsFromSupabase()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        var response = await client.GetAsync("/api/categories");
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("live", json.GetProperty("cache_layer").GetString());
        Assert.True(json.GetProperty("rows").GetArrayLength() > 0);
        Assert.True(json.TryGetProperty("fetched_at", out _));
    }

    [Fact]
    public async Task ExpiredCache_RefreshesFromSupabase()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        await client.GetAsync("/api/offers");
        await _factory.ExpireAsync(CacheKeys.Offers, staleStillValid: true);
        _factory.Cache.ClearMemory(CacheKeys.Offers);
        _factory.Gateway.ProductFetches = 0;
        _factory.Gateway.OfferFetches = 0;
        var json = await client.GetFromJsonAsync<JsonElement>("/api/offers");
        Assert.Equal("live", json.GetProperty("cache_layer").GetString());
        Assert.False(json.GetProperty("stale").GetBoolean());
        Assert.Equal(1, _factory.Gateway.OfferFetches);
    }

    [Fact]
    public async Task SlowSupabase_ServesStaleCache()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        await client.GetAsync("/api/areas");
        await _factory.ExpireAsync(CacheKeys.Areas, staleStillValid: true);
        _factory.Cache.ClearMemory(CacheKeys.Areas);
        _factory.Gateway.DelayMs = 2500;
        var json = await client.GetFromJsonAsync<JsonElement>("/api/areas");
        Assert.True(json.GetProperty("stale").GetBoolean());
        Assert.True(json.GetProperty("rows").GetArrayLength() > 0);
        _factory.Gateway.DelayMs = 0;
    }

    [Fact]
    public async Task SupabaseUnavailable_WithStaleCache()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        await client.GetAsync("/api/catalog");
        await _factory.ExpireAsync(CacheKeys.Catalog, staleStillValid: true);
        _factory.Cache.ClearMemory();
        _factory.Gateway.FailPublicReads = true;
        var json = await client.GetFromJsonAsync<JsonElement>("/api/catalog");
        Assert.True(json.GetProperty("stale").GetBoolean());
        Assert.True(json.GetProperty("products").GetArrayLength() > 0);
        _factory.Gateway.FailPublicReads = false;
    }

    [Fact]
    public async Task SupabaseUnavailable_WithoutCache_IsNotEmptySuccess()
    {
        _factory.ResetPublic();
        _factory.Gateway.FailPublicReads = true;
        var client = _factory.CreateClient();
        var response = await client.GetAsync("/api/variants");
        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.False(json.GetProperty("ok").GetBoolean());
        _factory.Gateway.FailPublicReads = false;
    }

    [Fact]
    public async Task SqlUnavailable_StillServesMemoryOrLive()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        await client.GetAsync("/api/catalog");
        _factory.SetSqlUnavailable(true);
        var memory = await client.GetFromJsonAsync<JsonElement>("/api/catalog");
        Assert.Equal("memory", memory.GetProperty("cache_layer").GetString());
        _factory.Cache.ClearMemory();
        var live = await client.GetAsync("/api/categories");
        Assert.Equal(HttpStatusCode.OK, live.StatusCode);
        _factory.SetSqlUnavailable(false);
    }

    [Fact]
    public async Task BackgroundRefresh_Succeeds()
    {
        _factory.ResetPublic();
        await _factory.Cache.RefreshPublicAsync("background", force: true, CancellationToken.None);
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        Assert.True(await db.CacheDocuments.AnyAsync(row => row.CacheKey == CacheKeys.Catalog));
        Assert.True(await db.CacheSyncRuns.AnyAsync(row => row.Trigger == "background" && row.Outcome == "SUCCESS"));
    }

    [Fact]
    public async Task BackgroundRefresh_Failure_PreservesLastGoodSnapshot()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        var first = await client.GetFromJsonAsync<JsonElement>("/api/catalog");
        var version = first.GetProperty("version").GetInt64();
        _factory.Gateway.FailPublicReads = true;
        await _factory.Cache.RefreshPublicAsync("background", force: true, CancellationToken.None);
        _factory.Cache.ClearMemory();
        _factory.Gateway.FailPublicReads = false;
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        var row = await db.CacheDocuments.SingleAsync(item => item.CacheKey == CacheKeys.Catalog);
        Assert.Equal(version, row.Version);
        Assert.True(await db.CacheSyncRuns.AnyAsync(item => item.Trigger == "background" && item.Outcome == "FAILED"));
    }

    [Fact]
    public async Task ConcurrentRefresh_IsSingleFlight()
    {
        _factory.ResetPublic();
        _factory.Gateway.DelayMs = 250;
        var client = _factory.CreateClient();
        var tasks = Enumerable.Range(0, 8).Select(_ => client.GetAsync("/api/catalog")).ToArray();
        var responses = await Task.WhenAll(tasks);
        Assert.All(responses, response => Assert.Equal(HttpStatusCode.OK, response.StatusCode));
        Assert.Equal(1, _factory.Gateway.ProductFetches);
        _factory.Gateway.DelayMs = 0;
    }

    [Fact]
    public async Task OlderSnapshot_CannotOverwriteNewer()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        await client.GetAsync("/api/catalog");
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        var current = await db.CacheDocuments.AsNoTracking().SingleAsync(row => row.CacheKey == CacheKeys.Catalog);
        await _factory.Cache.WriteSnapshotAsync(
            CacheKeys.Catalog,
            "catalog",
            """{"products":[{"id":"old"}]}""",
            "supabase",
            current.FetchedAtUtc.AddMinutes(-5),
            new CacheWindow(60, 900, true),
            CancellationToken.None,
            preserveExistingNewer: true
        );
        var after = await db.CacheDocuments.AsNoTracking().SingleAsync(row => row.CacheKey == CacheKeys.Catalog);
        Assert.Equal(current.Version, after.Version);
        Assert.Equal(current.PayloadJson, after.PayloadJson);
    }

    [Fact]
    public async Task UnauthorizedManualRefresh_IsRejected()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var response = await client.PostAsync("/api/catalog/refresh", null);
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task AreaSpecificPricing_IsLiveAndNotSharedAcrossAreas()
    {
        _factory.ResetPublic();
        var client = _factory.CreateClient();
        var areaA = await client.GetFromJsonAsync<JsonElement>("/api/catalog?areaId=PWD");
        var areaB = await client.GetFromJsonAsync<JsonElement>("/api/catalog?areaId=BAHRIA");
        Assert.Equal("live", areaA.GetProperty("area_pricing").GetString());
        Assert.False(areaA.GetProperty("area_pricing_cached").GetBoolean());
        Assert.Equal(410, areaA.GetProperty("products")[0].GetProperty("standard_price_pkr").GetInt32());
        Assert.Equal(410, areaA.GetProperty("products")[0].GetProperty("base_retail_price_pkr").GetInt32());
        Assert.Equal(410, areaA.GetProperty("products")[0].GetProperty("price_pkr").GetInt32());
        Assert.Equal(205, areaA.GetProperty("products")[0].GetProperty("half_price_pkr").GetInt32());
        Assert.Equal("HALF_FULL", areaA.GetProperty("products")[0].GetProperty("pricing_mode").GetString());
        Assert.Equal(530, areaB.GetProperty("products")[0].GetProperty("standard_price_pkr").GetInt32());
        Assert.Equal(530, areaB.GetProperty("products")[0].GetProperty("base_retail_price_pkr").GetInt32());
        Assert.True(areaA.GetProperty("area_pricing_rows").GetArrayLength() > 0);
        _factory.Cache.ClearMemory();
        var cachedBase = await client.GetFromJsonAsync<JsonElement>("/api/catalog");
        Assert.Equal("none", cachedBase.GetProperty("area_pricing").GetString());
        Assert.Equal(500, cachedBase.GetProperty("products")[0].GetProperty("price_pkr").GetInt32());
        Assert.Equal(500, cachedBase.GetProperty("products")[0].GetProperty("base_retail_price_pkr").GetInt32());
        Assert.False(cachedBase.GetProperty("products")[0].TryGetProperty("standard_price_pkr", out _));
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        var cached = await db.CacheDocuments.SingleAsync(row => row.CacheKey == CacheKeys.Catalog);
        Assert.DoesNotContain("standard_price_pkr", cached.PayloadJson);
        Assert.Contains("\"price_pkr\":500", cached.PayloadJson);
    }

    [Fact]
    public async Task AreaCatalog_HidesProductsUnavailableInThatArea()
    {
        _factory.ResetPublic();
        _factory.Gateway.HideFirstProductInArea = true;
        var client = _factory.CreateClient();
        var area = await client.GetFromJsonAsync<JsonElement>("/api/catalog?areaId=PWD");
        Assert.Equal("live", area.GetProperty("area_pricing").GetString());
        Assert.Equal(0, area.GetProperty("products").GetArrayLength());
        var global = await client.GetFromJsonAsync<JsonElement>("/api/catalog");
        Assert.Equal(1, global.GetProperty("products").GetArrayLength());
    }

    [Fact]
    public async Task UnusableLivePaymentAndSupport_UseCachedSqlFallback()
    {
        _factory.ResetPublic();
        _factory.Gateway.EmptyPaymentAndSupport = true;
        var client = _factory.CreateClient();
        var payments = await client.GetFromJsonAsync<JsonElement>("/api/payment-accounts");
        var support = await client.GetFromJsonAsync<JsonElement>("/api/support-contact");
        Assert.Equal("sql-support", payments.GetProperty("source").GetString());
        Assert.True(payments.GetProperty("rows").GetArrayLength() > 0);
        Assert.Equal("sql-support", support.GetProperty("source").GetString());
        Assert.True(support.GetProperty("whatsapp_number").GetString()!.Count(char.IsDigit) >= 7);
        var paymentsAgain = await client.GetFromJsonAsync<JsonElement>("/api/payment-accounts");
        var supportAgain = await client.GetFromJsonAsync<JsonElement>("/api/support-contact");
        Assert.Equal("memory", paymentsAgain.GetProperty("cache_layer").GetString());
        Assert.Equal("sql-support", paymentsAgain.GetProperty("source").GetString());
        Assert.Equal("memory", supportAgain.GetProperty("cache_layer").GetString());
        Assert.Equal("sql-support", supportAgain.GetProperty("source").GetString());
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        var paymentDoc = await db.CacheDocuments.SingleAsync(row => row.CacheKey == CacheKeys.PaymentAccounts);
        var supportDoc = await db.CacheDocuments.SingleAsync(row => row.CacheKey == CacheKeys.SupportContact);
        Assert.Equal("sql-support", paymentDoc.Source);
        Assert.Equal("sql-support", supportDoc.Source);
        Assert.DoesNotContain("[]", paymentDoc.PayloadJson);
        _factory.Gateway.EmptyPaymentAndSupport = false;
    }
}

public sealed class C2ApiFactory : WebApplicationFactory<Program>
{
    private readonly string _sqlite = Path.Combine(Path.GetTempPath(), $"bfc-c2-{Guid.NewGuid():N}.db");
    private readonly ECDsa _ecdsa = ECDsa.Create(ECCurve.NamedCurves.nistP256);
    private readonly string _kid = "c2-test-key";
    public C2SupabaseGateway Gateway { get; } = new();
    public PublicCacheService Cache => Services.GetRequiredService<PublicCacheService>();

    public HttpClient CreateAuthenticatedClient(string userId)
    {
        var client = CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", CreateToken(userId));
        return client;
    }

    public string CreateToken(string userId)
    {
        var key = new ECDsaSecurityKey(_ecdsa) { KeyId = _kid };
        var creds = new SigningCredentials(key, SecurityAlgorithms.EcdsaSha256);
        var token = new JwtSecurityToken(
            issuer: BfcApiFactory.Issuer,
            audience: BfcApiFactory.Audience,
            claims: [new Claim("sub", userId), new Claim("role", "authenticated")],
            notBefore: DateTime.UtcNow.AddMinutes(-10),
            expires: DateTime.UtcNow.AddMinutes(30),
            signingCredentials: creds
        );
        return new JwtSecurityTokenHandler().WriteToken(token);
    }

    public void ResetPublic()
    {
        Gateway.Reset();
        Cache.ClearMemory();
        using var scope = Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        db.CacheDocuments.RemoveRange(db.CacheDocuments);
        db.CacheSyncRuns.RemoveRange(db.CacheSyncRuns);
        db.SaveChanges();
        SetSqlUnavailable(false);
    }

    public void SetSqlUnavailable(bool unavailable)
    {
        var options = Services.GetRequiredService<Microsoft.Extensions.Options.IOptions<CacheOptions>>().Value;
        options.SimulateSqlUnavailable = unavailable;
    }

    public async Task ExpireAsync(string key, bool staleStillValid)
    {
        using var scope = Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        var row = await db.CacheDocuments.SingleAsync(item => item.CacheKey == key);
        row.FreshUntilUtc = DateTime.UtcNow.AddSeconds(-5);
        row.StaleUntilUtc = staleStillValid ? DateTime.UtcNow.AddMinutes(10) : DateTime.UtcNow.AddSeconds(-1);
        await db.SaveChangesAsync();
    }

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.UseSetting("Supabase:Issuer", BfcApiFactory.Issuer);
        builder.UseSetting("Supabase:Audience", BfcApiFactory.Audience);
        builder.UseSetting("Cache:SqlitePath", _sqlite);
        builder.UseSetting("Cache:EnableBackgroundRefresh", "false");
        builder.UseSetting("Cache:LiveFetchTimeoutSeconds", "1");
        builder.UseSetting("Cache:CatalogFreshSeconds", "60");
        builder.UseSetting("Auth:StaticJwks", CreateJwks());
        builder.ConfigureTestServices(services =>
        {
            services.RemoveAll<ISupabaseGateway>();
            services.RemoveAll<IProfileDirectory>();
            services.RemoveAll<IPlacesSearchClient>();
            services.AddSingleton<ISupabaseGateway>(Gateway);
            services.AddSingleton<IProfileDirectory>(new FakeProfileDirectory());
            services.AddSingleton<IPlacesSearchClient, FakePlacesSearchClient>();
        });
    }

    private string CreateJwks()
    {
        var parameters = _ecdsa.ExportParameters(false);
        string B64(byte[] value) => Base64UrlEncoder.Encode(value);
        return JsonSerializer.Serialize(new
        {
            keys = new[]
            {
                new
                {
                    kty = "EC",
                    crv = "P-256",
                    use = "sig",
                    alg = "ES256",
                    kid = _kid,
                    x = B64(parameters.Q.X!),
                    y = B64(parameters.Q.Y!),
                },
            },
        });
    }
}

public sealed class C2SupabaseGateway : ISupabaseGateway
{
    public bool IsConfigured => true;
    public string ProjectUrl => "https://bfc.test";
    public int ProductFetches { get; set; }
    public int OfferFetches { get; set; }
    public int DelayMs { get; set; }
    public bool FailPublicReads { get; set; }
    public bool EmptyPaymentAndSupport { get; set; }
    public bool HideFirstProductInArea { get; set; }

    public void Reset()
    {
        ProductFetches = 0;
        OfferFetches = 0;
        DelayMs = 0;
        FailPublicReads = false;
        EmptyPaymentAndSupport = false;
        HideFirstProductInArea = false;
    }

    public async Task<SupabaseCallResult> GetTableAsync(string table, string query, string? bearer, CancellationToken cancellationToken)
    {
        if (DelayMs > 0) await Task.Delay(DelayMs, cancellationToken);
        if (FailPublicReads && table is "product_categories" or "products" or "special_offers" or "delivery_areas")
        {
            return SupabaseCallResult.Fail(SupabaseFailureKind.Outage, "Supabase is unavailable.", 503);
        }
        if (table == "products") ProductFetches++;
        if (table == "special_offers") OfferFetches++;
        object[] rows = table switch
        {
            "product_categories" => [new { id = "PIZZA", name = "Pizza", is_active = true }],
            "products" => [new { id = "p1", name = "Tikka", price_pkr = 500, base_retail_price_pkr = 500, is_active = true }],
            "special_offers" => [new { id = "o1", title = "Deal", is_active = true }],
            "delivery_areas" => [new { id = "PWD", name = "PWD", is_active = true }],
            "orders" => [],
            _ => [],
        };
        return SupabaseCallResult.Success(JsonSerializer.SerializeToElement(rows));
    }

    public async Task<SupabaseCallResult> RpcAsync(string name, object? body, string? bearer, CancellationToken cancellationToken)
    {
        if (DelayMs > 0) await Task.Delay(DelayMs, cancellationToken);
        if (FailPublicReads && name.StartsWith("get_", StringComparison.Ordinal))
        {
            return SupabaseCallResult.Fail(SupabaseFailureKind.Outage, "Supabase is unavailable.", 503);
        }
        if (name == "get_public_product_variants")
        {
            return SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new[]
            {
                new { id = "v1", product_id = "p1", name = "Full", price_pkr = 500 },
            }));
        }
        if (name == "get_enabled_payment_accounts")
        {
            if (EmptyPaymentAndSupport)
            {
                return SupabaseCallResult.Success(JsonSerializer.SerializeToElement(Array.Empty<object>()));
            }
            return SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new[]
            {
                new { provider = "JAZZCASH", display_name = "JazzCash" },
            }));
        }
        if (name == "get_public_support_contact")
        {
            if (EmptyPaymentAndSupport)
            {
                return SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new { is_enabled = false, whatsapp_number = "" }));
            }
            return SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new { is_enabled = true, whatsapp_number = "03053346690" }));
        }
        if (name == "get_public_catalog_pricing")
        {
            var area = body?.GetType().GetProperty("p_area_id")?.GetValue(body)?.ToString();
            var price = string.Equals(area, "BAHRIA", StringComparison.OrdinalIgnoreCase) ? 530 : 410;
            return SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new[]
            {
                new
                {
                    product_id = "p1",
                    standard_price_pkr = price,
                    half_price_pkr = price / 2,
                    full_price_pkr = price,
                    pricing_mode = "HALF_FULL",
                    half_label = "Half",
                    full_label = "Full",
                    is_half_active = true,
                    is_full_active = true,
                    is_available_in_area = !HideFirstProductInArea,
                    has_approved_merchant_in_area = !HideFirstProductInArea,
                },
            }));
        }
        return SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new { ok = true }));
    }
}

public sealed class FakePlacesSearchClient : IPlacesSearchClient
{
    public Task<PlacesSearchResult> SearchAsync(string query, CancellationToken cancellationToken) =>
        Task.FromResult(new PlacesSearchResult { Ok = true, PayloadJson = """[{"display_name":"PWD"}]""" });
}
