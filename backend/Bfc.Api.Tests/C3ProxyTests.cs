using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Bfc.Api.Data;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace Bfc.Api.Tests;

public sealed class C3ProxyTests : IClassFixture<BfcApiFactory>
{
    private readonly BfcApiFactory _factory;

    public C3ProxyTests(BfcApiFactory factory) => _factory = factory;

    [Fact]
    public async Task SameIdempotencyKey_ReturnsOriginalOrder()
    {
        _factory.Gateway.PlaceCalls = 0;
        _factory.Gateway.PlacedByKey.Clear();
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var body = new
        {
            prepaid = true,
            idempotency_key = "c3-same-key",
            area_id = "PWD",
            items = Array.Empty<object>(),
        };
        var first = await client.PostAsJsonAsync("/api/orders", body);
        var second = await client.PostAsJsonAsync("/api/orders", body);
        Assert.Equal(HttpStatusCode.OK, first.StatusCode);
        Assert.Equal(HttpStatusCode.OK, second.StatusCode);
        var firstJson = await first.Content.ReadFromJsonAsync<JsonElement>();
        var secondJson = await second.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("BFC-3001", firstJson.GetProperty("order_code").GetString());
        Assert.Equal(firstJson.GetProperty("order_code").GetString(), secondJson.GetProperty("order_code").GetString());
        Assert.Equal(2, _factory.Gateway.PlaceCalls);
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        Assert.Equal(0, await db.Orders.CountAsync());
    }

    [Fact]
    public async Task PaymentProofTimeout_IsUnknownAndNeverVerified()
    {
        _factory.Gateway.ProofShouldTimeout = true;
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var response = await client.PostAsJsonAsync(
            "/api/orders/11111111-1111-1111-1111-111111111111/payment-proof",
            new { provider_id = "JAZZCASH", transaction_reference = "TID-TIMEOUT" }
        );
        Assert.Equal(HttpStatusCode.Accepted, response.StatusCode);
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("UNKNOWN", json.GetProperty("payment_status").GetString());
        Assert.NotEqual("PAYMENT_VERIFIED", json.GetProperty("payment_status").GetString());
        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<BfcDbContext>();
        Assert.Equal(0, await db.Orders.CountAsync());
        _factory.Gateway.ProofShouldTimeout = false;
    }

    [Fact]
    public async Task Customer_CanProxyOwnAuthenticatedRpc()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var response = await client.PostAsJsonAsync("/api/rpc", new { name = "get_my_loyalty_summary", @params = new { } });
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var json = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("get_my_loyalty_summary", json.GetProperty("name").GetString());
    }

    [Fact]
    public async Task Customer_CannotProxyMerchantOrPlaceOrderRpc()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.CustomerId);
        var merchant = await client.PostAsJsonAsync("/api/rpc", new { name = "merchant_order_action", @params = new { } });
        var place = await client.PostAsJsonAsync("/api/rpc", new { name = "place_prepaid_order", @params = new { p_idempotency_key = "nope" } });
        var admin = await client.PostAsJsonAsync("/api/rpc", new { name = "admin_list_products", @params = new { } });
        Assert.Equal(HttpStatusCode.Forbidden, merchant.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, place.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, admin.StatusCode);
    }

    [Fact]
    public async Task Merchant_CanProxyMerchantRpc_AndCannotPlaceCustomerOrder()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.MerchantUserId);
        var allowed = await client.PostAsJsonAsync("/api/rpc", new { name = "merchant_list_my_deals", @params = new { } });
        var rider = await client.PostAsJsonAsync("/api/rpc", new { name = "accept_rider_offer", @params = new { p_offer_id = "x" } });
        var order = await client.PostAsJsonAsync("/api/orders", new { prepaid = true, idempotency_key = "merchant-no", area_id = "PWD" });
        Assert.Equal(HttpStatusCode.OK, allowed.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, rider.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, order.StatusCode);
    }

    [Fact]
    public async Task Rider_CanProxyRiderRpc_AndCannotUseMerchantRpc()
    {
        var client = _factory.CreateAuthenticatedClient(BfcApiFactory.RiderUserId);
        var allowed = await client.PostAsJsonAsync("/api/rpc", new { name = "toggle_rider_online_status", @params = new { p_is_online = false } });
        var merchant = await client.PostAsJsonAsync("/api/rpc", new { name = "merchant_list_my_deals", @params = new { } });
        Assert.Equal(HttpStatusCode.OK, allowed.StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, merchant.StatusCode);
    }

    [Fact]
    public async Task UnauthenticatedRpc_IsRejected()
    {
        var client = _factory.CreateClient();
        var response = await client.PostAsJsonAsync("/api/rpc", new { name = "get_my_loyalty_summary", @params = new { } });
        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
    }
}
