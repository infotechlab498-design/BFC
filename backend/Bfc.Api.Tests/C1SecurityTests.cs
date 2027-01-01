using System.IdentityModel.Tokens.Jwt;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Bfc.Api.Auth;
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

public sealed class C1SecurityTests : IClassFixture<BfcApiFactory>
{
    private readonly BfcApiFactory _factory;

    public C1SecurityTests(BfcApiFactory factory) => _factory = factory;

    [Fact]
    public async Task MissingJwt_IsRejected()
    {
        var client = _factory.CreateClient();
        var response = await client.GetAsync("/api/orders");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task InvalidJwt_IsRejected()
    {
        var client = _factory.CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", "not-a-valid-token");
        var response = await client.GetAsync("/api/orders");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task ExpiredJwt_IsRejected()
    {
        var client = _factory.CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue(
            "Bearer",
            _factory.CreateToken(BfcApiFactory.CustomerId, expires: DateTime.UtcNow.AddMinutes(-5))
        );
        var response = await client.GetAsync("/api/orders");
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }

    [Fact]
    public async Task Customer_CannotAccessSuperAdminEndpoints()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var refresh = await client.PostAsync("/api/catalog/refresh", null);
        var admin = await client.PostAsJsonAsync("/api/admin/rpc", new { name = "admin_list_products", @params = new { } });
        Assert.Equal(HttpStatusCode.Forbidden, refresh.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, admin.StatusCode);
    }

    [Fact]
    public async Task Merchant_CannotAccessCustomerOnlyEndpoints()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.MerchantUserId);
        var response = await client.PostAsJsonAsync("/api/orders", new
        {
            prepaid = true,
            idempotency_key = "merchant-should-not-order",
            area_id = "PWD",
        });
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task Rider_CannotAccessUnauthorizedEndpoints()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.RiderUserId);
        var orders = await client.GetAsync("/api/orders");
        var admin = await client.PostAsJsonAsync("/api/admin/rpc", new { name = "admin_list_products", @params = new { } });
        var deleteMerchant = await client.PostAsJsonAsync("/api/admin/rpc", new { name = "admin_delete_merchant", @params = new { p_merchant_id = "m_test", p_reason = "test delete" } });
        var deleteProduct = await client.PostAsJsonAsync("/api/admin/rpc", new { name = "admin_delete_product", @params = new { p_product_id = "p_test", p_reason = "test delete" } });
        Assert.Equal(HttpStatusCode.Forbidden, orders.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, admin.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, deleteMerchant.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, deleteProduct.StatusCode);
    }

    [Fact]
    public async Task SuperAdmin_PermissionsWork()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.AdminId);
        var refresh = await client.PostAsync("/api/catalog/refresh", null);
        var admin = await client.PostAsJsonAsync("/api/admin/rpc", new { name = "admin_list_products", @params = new { } });
        var deleteMerchant = await client.PostAsJsonAsync("/api/admin/rpc", new { name = "admin_delete_merchant", @params = new { p_merchant_id = "m_test", p_reason = "test delete" } });
        var deleteProduct = await client.PostAsJsonAsync("/api/admin/rpc", new { name = "admin_delete_product", @params = new { p_product_id = "p_test", p_reason = "test delete" } });
        Assert.Equal(HttpStatusCode.OK, refresh.StatusCode);
        Assert.Equal(HttpStatusCode.OK, admin.StatusCode);
        Assert.Equal(HttpStatusCode.OK, deleteMerchant.StatusCode);
        Assert.Equal(HttpStatusCode.OK, deleteProduct.StatusCode);
    }

    [Fact]
    public async Task ClientCustomerId_CannotListAnotherCustomersOrders()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var response = await client.GetAsync("/api/orders?customerId=" + BfcApiFactory.OtherCustomerId);
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(JsonValueKind.Array, json.ValueKind);
        Assert.All(json.EnumerateArray(), row =>
        {
            Assert.Equal(BfcApiFactory.CustomerId, row.GetProperty("customer_id").GetString());
        });
        Assert.DoesNotContain(
            json.EnumerateArray(),
            row => row.GetProperty("customer_id").GetString() == BfcApiFactory.OtherCustomerId
        );
    }

    [Fact]
    public async Task FailedSupabaseOrder_DoesNotCreateLocalConfirmedOrder()
    {
        _factory.Gateway.PlaceShouldFail = true;
        _factory.Gateway.LookupRows = [];
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var response = await client.PostAsJsonAsync("/api/orders", new
        {
            prepaid = true,
            idempotency_key = "fail-no-local-order",
            customer_id = BfcApiFactory.OtherCustomerId,
            area_id = "PWD",
            items = Array.Empty<object>(),
        });
        Assert.Equal(HttpStatusCode.Accepted, response.StatusCode);
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("UNKNOWN", json.GetProperty("outcome").GetString());
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        Assert.Equal(0, await db.Orders.CountAsync());
        _factory.Gateway.PlaceShouldFail = false;
    }

    [Fact]
    public async Task TimeoutAfterSuccess_ReconcilesWithoutDuplicateWrite()
    {
        _factory.Gateway.PlaceTimeoutAfterSuccess = true;
        _factory.Gateway.PlaceCalls = 0;
        _factory.Gateway.LookupRows =
        [
            new Dictionary<string, object?>
            {
                ["id"] = "11111111-1111-1111-1111-111111111111",
                ["order_code"] = "BFC-2040",
                ["status"] = "AWAITING_PAYMENT",
                ["payment_method"] = "PREPAID",
                ["payment_status"] = "AWAITING_PAYMENT",
                ["customer_id"] = BfcApiFactory.CustomerId,
                ["idempotency_key"] = "timeout-success-key",
                ["subtotal_pkr"] = 599,
                ["delivery_fee_pkr"] = 100,
                ["discount_pkr"] = 0,
                ["total_pkr"] = 699,
                ["merchant_display_label"] = "Kitchen",
                ["estimated_delivery_label"] = "35-45 min",
            },
        ];
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var response = await client.PostAsJsonAsync("/api/orders", new
        {
            prepaid = true,
            idempotency_key = "timeout-success-key",
            area_id = "PWD",
            items = Array.Empty<object>(),
        });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("BFC-2040", json.GetProperty("order_code").GetString());
        Assert.Equal(1, _factory.Gateway.PlaceCalls);
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        Assert.Equal(0, await db.Orders.CountAsync());
        _factory.Gateway.PlaceTimeoutAfterSuccess = false;
        _factory.Gateway.LookupRows = _factory.Gateway.DefaultLookupRows;
    }

    [Fact]
    public async Task PaymentProof_IsNeverTreatedAsVerifiedPayment()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var response = await client.PostAsJsonAsync(
            "/api/orders/11111111-1111-1111-1111-111111111111/payment-proof",
            new
            {
                provider_id = "JAZZCASH",
                transaction_reference = "TID12345",
            }
        );
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        var status = json.GetProperty("payment_status").GetString();
        Assert.Equal("PENDING_VERIFICATION", status);
        Assert.NotEqual("PAYMENT_VERIFIED", status);
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        Assert.Equal(0, await db.Orders.CountAsync());
    }
}

public sealed class BfcApiFactory : WebApplicationFactory<Program>
{
    public const string CustomerId = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa";
    public const string OtherCustomerId = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb";
    public const string MerchantUserId = "cccccccc-cccc-cccc-cccc-cccccccccccc";
    public const string RiderUserId = "dddddddd-dddd-dddd-dddd-dddddddddddd";
    public const string AdminId = "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee";
    public const string Issuer = "https://bfc.test/auth/v1";
    public const string Audience = "authenticated";

    private readonly ECDsa _ecdsa = ECDsa.Create(ECCurve.NamedCurves.nistP256);
    private readonly string _kid = "c1-test-key";
    public FakeSupabaseGateway Gateway { get; } = new();

    public HttpClient CreateAuthenticatedClient(string userId)
    {
        var client = CreateClient();
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", CreateToken(userId));
        return client;
    }

    public string CreateToken(string userId, DateTime? expires = null)
    {
        var key = new ECDsaSecurityKey(_ecdsa) { KeyId = _kid };
        var creds = new SigningCredentials(key, SecurityAlgorithms.EcdsaSha256);
        var token = new JwtSecurityToken(
            issuer: Issuer,
            audience: Audience,
            claims: [new Claim("sub", userId), new Claim("role", "authenticated")],
            notBefore: DateTime.UtcNow.AddMinutes(-10),
            expires: expires ?? DateTime.UtcNow.AddMinutes(30),
            signingCredentials: creds
        );
        return new JwtSecurityTokenHandler().WriteToken(token);
    }

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Testing");
        builder.UseSetting("Supabase:Issuer", Issuer);
        builder.UseSetting("Supabase:Audience", Audience);
        builder.UseSetting("Auth:StaticJwks", CreateJwks());
        builder.ConfigureTestServices(services =>
        {
            services.RemoveAll<ISupabaseGateway>();
            services.RemoveAll<IProfileDirectory>();
            services.AddSingleton<ISupabaseGateway>(Gateway);
            services.AddSingleton<IProfileDirectory>(new FakeProfileDirectory());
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

public sealed class FakeProfileDirectory : IProfileDirectory
{
    public Task<(BfcProfile? Profile, SupabaseCallResult Result)> LoadAsync(
        string userId,
        string bearer,
        CancellationToken cancellationToken
    )
    {
        var profile = userId switch
        {
            BfcApiFactory.CustomerId => Profile(userId, "CUSTOMER"),
            BfcApiFactory.OtherCustomerId => Profile(userId, "CUSTOMER"),
            BfcApiFactory.MerchantUserId => Profile(userId, "MERCHANT"),
            BfcApiFactory.RiderUserId => Profile(userId, "RIDER"),
            BfcApiFactory.AdminId => Profile(userId, "SUPER_ADMIN"),
            _ => null,
        };
        return Task.FromResult<(BfcProfile?, SupabaseCallResult)>((
            profile,
            profile == null
                ? SupabaseCallResult.Fail(SupabaseFailureKind.Authorization, "missing", 403)
                : SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new { }))
        ));
    }

    private static BfcProfile Profile(string id, string role) => new()
    {
        Id = id,
        Role = role,
        Status = "ACTIVE",
    };
}

public sealed class FakeSupabaseGateway : ISupabaseGateway
{
    public bool IsConfigured => true;
    public string ProjectUrl => "https://bfc.test";
    public bool PlaceShouldFail { get; set; }
    public bool PlaceTimeoutAfterSuccess { get; set; }
    public bool ProofShouldTimeout { get; set; }
    public int PlaceCalls { get; set; }
    public Dictionary<string, JsonElement> PlacedByKey { get; } = new(StringComparer.Ordinal);
    public List<Dictionary<string, object?>> LookupRows { get; set; }
    public List<Dictionary<string, object?>> DefaultLookupRows { get; }

    public FakeSupabaseGateway()
    {
        DefaultLookupRows =
        [
            new Dictionary<string, object?>
            {
                ["id"] = "99999999-9999-9999-9999-999999999999",
                ["order_code"] = "BFC-1001",
                ["status"] = "PLACED",
                ["payment_status"] = "PENDING",
                ["customer_id"] = BfcApiFactory.CustomerId,
                ["idempotency_key"] = "existing-key",
            },
            new Dictionary<string, object?>
            {
                ["id"] = "88888888-8888-8888-8888-888888888888",
                ["order_code"] = "BFC-1002",
                ["status"] = "PLACED",
                ["payment_status"] = "PENDING",
                ["customer_id"] = BfcApiFactory.OtherCustomerId,
                ["idempotency_key"] = "other-key",
            },
        ];
        LookupRows = DefaultLookupRows;
    }

    public Task<SupabaseCallResult> GetTableAsync(
        string table,
        string query,
        string? bearer,
        CancellationToken cancellationToken
    )
    {
        if (table == "orders")
        {
            IEnumerable<Dictionary<string, object?>> rows = LookupRows;
            if (query.Contains("customer_id=eq.", StringComparison.Ordinal))
            {
                var customerId = Extract(query, "customer_id=eq.");
                rows = rows.Where(row => $"{row["customer_id"]}" == customerId);
            }
            if (query.Contains("idempotency_key=eq.", StringComparison.Ordinal))
            {
                var key = Extract(query, "idempotency_key=eq.");
                rows = rows.Where(row => $"{row["idempotency_key"]}" == key);
            }
            return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(rows.ToList())));
        }

        if (table is "product_categories" or "products" or "special_offers" or "delivery_areas")
        {
            object[] rows = table switch
            {
                "product_categories" => [new { id = "PIZZA", name = "Pizza", is_active = true }],
                "products" => [new { id = "p1", name = "Tikka", price_pkr = 500, is_active = true }],
                "special_offers" => [new { id = "o1", title = "Deal", is_active = true }],
                _ => [new { id = "PWD", name = "PWD", is_active = true }],
            };
            return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(rows)));
        }

        return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(Array.Empty<object>())));
    }

    public Task<SupabaseCallResult> RpcAsync(
        string name,
        object? body,
        string? bearer,
        CancellationToken cancellationToken
    )
    {
        if (name is "place_prepaid_order" or "place_cod_order")
        {
            PlaceCalls++;
            var key = ReadKey(body);
            if (!string.IsNullOrWhiteSpace(key) && PlacedByKey.TryGetValue(key, out var existing))
            {
                return Task.FromResult(SupabaseCallResult.Success(existing));
            }
            if (PlaceTimeoutAfterSuccess)
            {
                return Task.FromResult(SupabaseCallResult.Fail(SupabaseFailureKind.Timeout, "Supabase request timed out."));
            }
            if (PlaceShouldFail)
            {
                return Task.FromResult(SupabaseCallResult.Fail(SupabaseFailureKind.Outage, "Supabase is unavailable.", 503));
            }
            var created = JsonSerializer.SerializeToElement(new
            {
                order_id = "11111111-1111-1111-1111-111111111111",
                order_code = "BFC-3001",
                status = "AWAITING_PAYMENT",
                payment_status = "AWAITING_PAYMENT",
                idempotency_key = key,
            });
            if (!string.IsNullOrWhiteSpace(key)) PlacedByKey[key] = created;
            return Task.FromResult(SupabaseCallResult.Success(created));
        }

        if (name == "submit_customer_payment_proof")
        {
            if (ProofShouldTimeout)
            {
                return Task.FromResult(SupabaseCallResult.Fail(SupabaseFailureKind.Timeout, "Supabase request timed out."));
            }
            return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new
            {
                ok = true,
                payment_status = "PENDING_VERIFICATION",
            })));
        }

        if (name == "get_public_product_variants")
        {
            return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new[]
            {
                new { id = "v1", product_id = "p1", name = "Full", price_pkr = 500 },
            })));
        }

        if (name is "get_enabled_payment_accounts")
        {
            return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new[]
            {
                new { provider = "JAZZCASH", display_name = "JazzCash" },
            })));
        }

        if (name == "get_public_support_contact")
        {
            return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new
            {
                is_enabled = true,
                whatsapp_number = "03053346690",
            })));
        }

        if (name == "get_public_catalog_pricing")
        {
            return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(Array.Empty<object>())));
        }

        if (name.StartsWith("admin_", StringComparison.Ordinal)
            || name.StartsWith("get_", StringComparison.Ordinal)
            || name.StartsWith("merchant_", StringComparison.Ordinal)
            || name.StartsWith("rider_", StringComparison.Ordinal)
            || name.StartsWith("list_", StringComparison.Ordinal)
            || name.StartsWith("mark_", StringComparison.Ordinal))
        {
            return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new { ok = true, name })));
        }

        return Task.FromResult(SupabaseCallResult.Success(JsonSerializer.SerializeToElement(new { ok = true, name })));
    }

    private static string ReadKey(object? body)
    {
        if (body == null) return "";
        var json = JsonSerializer.SerializeToElement(body);
        if (json.ValueKind == JsonValueKind.Object && json.TryGetProperty("p_idempotency_key", out var key))
        {
            return key.ToString();
        }
        return "";
    }

    private static string Extract(string query, string marker)
    {
        var start = query.IndexOf(marker, StringComparison.Ordinal);
        if (start < 0) return "";
        start += marker.Length;
        var end = query.IndexOf('&', start);
        var raw = end < 0 ? query[start..] : query[start..end];
        return Uri.UnescapeDataString(raw);
    }
}
