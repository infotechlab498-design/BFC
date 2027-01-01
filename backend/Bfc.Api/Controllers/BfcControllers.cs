using System.Text.Json;
using System.Text.RegularExpressions;
using Bfc.Api.Auth;
using Bfc.Api.Cache;
using Bfc.Api.Errors;
using Bfc.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Bfc.Api.Controllers;

[ApiController]
[Route("health")]
[EnableRateLimiting("public")]
public sealed class HealthController(BfcFallbackService fallback) : ControllerBase
{
    [HttpGet]
    [AllowAnonymous]
    public Task<object> Get(CancellationToken cancellationToken) =>
        fallback.HealthAsync(cancellationToken);
}

[ApiController]
[Route("api")]
[EnableRateLimiting("public")]
public sealed class CatalogController(BfcFallbackService fallback, PublicCacheService cache) : ControllerBase
{
    [HttpGet("catalog")]
    [AllowAnonymous]
    public async Task<IActionResult> Catalog([FromQuery] string? areaId, CancellationToken cancellationToken)
    {
        var result = await fallback.CatalogAsync(cancellationToken);
        if (!result.Ok || result.Snapshot == null) return CacheFailure(result);
        return Ok(await cache.OverlayAreaPricingAsync(result.Snapshot, areaId, cancellationToken));
    }

    [HttpGet("categories")]
    [AllowAnonymous]
    public async Task<IActionResult> Categories(CancellationToken cancellationToken) =>
        CacheArray(await fallback.CategoriesAsync(cancellationToken));

    [HttpGet("variants")]
    [AllowAnonymous]
    public async Task<IActionResult> Variants(CancellationToken cancellationToken) =>
        CacheArray(await fallback.VariantsAsync(cancellationToken));

    [HttpGet("offers")]
    [AllowAnonymous]
    public async Task<IActionResult> Offers(CancellationToken cancellationToken) =>
        CacheArray(await fallback.OffersAsync(cancellationToken));

    [HttpGet("areas")]
    [AllowAnonymous]
    public async Task<IActionResult> Areas(CancellationToken cancellationToken) =>
        CacheArray(await fallback.AreasAsync(cancellationToken));

    [HttpPost("catalog/refresh")]
    [Authorize(Roles = "SUPER_ADMIN")]
    [EnableRateLimiting("sensitive")]
    public async Task<IActionResult> Refresh(CancellationToken cancellationToken)
    {
        await fallback.RefreshCatalogAsync(cancellationToken);
        var result = await fallback.CatalogAsync(cancellationToken);
        if (!result.Ok || result.Snapshot == null) return CacheFailure(result);
        return Ok(cache.Wrap(result.Snapshot));
    }

    private IActionResult CacheArray(CacheReadResult result)
    {
        if (!result.Ok || result.Snapshot == null) return CacheFailure(result);
        return Ok(cache.WrapArray(result.Snapshot));
    }

    private IActionResult CacheFailure(CacheReadResult result) =>
        StatusCode(result.StatusCode, ApiError.Body(
            string.IsNullOrWhiteSpace(result.ErrorCode) ? "CACHE_UNAVAILABLE" : result.ErrorCode,
            "outage",
            string.IsNullOrWhiteSpace(result.ErrorMessage)
                ? "Public data could not be loaded and no valid cached snapshot is available."
                : result.ErrorMessage
        ));
}

[ApiController]
[Route("api")]
[EnableRateLimiting("public")]
public sealed class PaymentsController(BfcFallbackService fallback, PublicCacheService cache) : ControllerBase
{
    [HttpGet("payment-accounts")]
    [AllowAnonymous]
    public async Task<IActionResult> Accounts(CancellationToken cancellationToken)
    {
        var result = await fallback.PaymentAccountsAsync(cancellationToken);
        if (!result.Ok || result.Snapshot == null)
        {
            return StatusCode(result.StatusCode, ApiError.Body(result.ErrorCode, "outage", result.ErrorMessage));
        }
        return Ok(cache.WrapArray(result.Snapshot));
    }

    [HttpGet("support-contact")]
    [AllowAnonymous]
    public async Task<IActionResult> Support(CancellationToken cancellationToken)
    {
        var result = await fallback.SupportContactAsync(cancellationToken);
        if (!result.Ok || result.Snapshot == null)
        {
            return StatusCode(result.StatusCode, ApiError.Body(result.ErrorCode, "outage", result.ErrorMessage));
        }
        return Ok(cache.Wrap(result.Snapshot));
    }
}

[ApiController]
[Route("api")]
[Authorize(Roles = "CUSTOMER")]
[EnableRateLimiting("sensitive")]
public sealed class CheckoutController(OrderSafetyService orders) : ControllerBase
{
    [HttpPost("checkout/validate")]
    public async Task<IActionResult> Validate(
        [FromBody] CheckoutRequest request,
        CancellationToken cancellationToken
    )
    {
        var bearer = CallerContext.Bearer(HttpContext);
        if (string.IsNullOrWhiteSpace(bearer)) return Unauthorized(ApiError.Body("AUTH_REQUIRED", "authentication", "A valid signed-in session is required."));
        var (status, body) = await orders.ValidateCheckoutAsync(request, bearer, cancellationToken);
        return StatusCode(status, body);
    }

    [HttpPost("orders")]
    public async Task<IActionResult> Place(
        [FromBody] PlaceOrderRequest request,
        CancellationToken cancellationToken
    )
    {
        var bearer = CallerContext.Bearer(HttpContext);
        var customerId = CallerContext.UserId(HttpContext);
        if (string.IsNullOrWhiteSpace(bearer) || string.IsNullOrWhiteSpace(customerId))
        {
            return Unauthorized(ApiError.Body("AUTH_REQUIRED", "authentication", "A valid signed-in session is required."));
        }
        request.CustomerId = null;
        var (status, body) = await orders.PlaceOrderAsync(request, bearer, customerId, cancellationToken);
        return StatusCode(status, body);
    }

    [HttpGet("orders")]
    public async Task<IActionResult> List(
        [FromQuery] string? customerId,
        CancellationToken cancellationToken
    )
    {
        _ = customerId;
        var bearer = CallerContext.Bearer(HttpContext);
        var uid = CallerContext.UserId(HttpContext);
        if (string.IsNullOrWhiteSpace(bearer) || string.IsNullOrWhiteSpace(uid))
        {
            return Unauthorized(ApiError.Body("AUTH_REQUIRED", "authentication", "A valid signed-in session is required."));
        }
        var (status, body) = await orders.ListOrdersAsync(uid, bearer, cancellationToken);
        return StatusCode(status, body);
    }

    [HttpGet("orders/reconcile")]
    public async Task<IActionResult> Reconcile(
        [FromQuery] string? idempotencyKey,
        CancellationToken cancellationToken
    )
    {
        var bearer = CallerContext.Bearer(HttpContext);
        var uid = CallerContext.UserId(HttpContext);
        if (string.IsNullOrWhiteSpace(bearer) || string.IsNullOrWhiteSpace(uid))
        {
            return Unauthorized(ApiError.Body("AUTH_REQUIRED", "authentication", "A valid signed-in session is required."));
        }
        var (status, body) = await orders.ReconcileAsync(idempotencyKey ?? "", uid, bearer, cancellationToken);
        return StatusCode(status, body);
    }

    [HttpPost("orders/{orderId}/payment-proof")]
    public async Task<IActionResult> Proof(
        string orderId,
        [FromBody] PaymentProofRequest request,
        CancellationToken cancellationToken
    )
    {
        var bearer = CallerContext.Bearer(HttpContext);
        if (string.IsNullOrWhiteSpace(bearer)) return Unauthorized(ApiError.Body("AUTH_REQUIRED", "authentication", "A valid signed-in session is required."));
        var (status, body) = await orders.SubmitPaymentProofAsync(orderId, request, bearer, cancellationToken);
        return StatusCode(status, body);
    }
}

[ApiController]
[Route("api")]
[Authorize]
[EnableRateLimiting("rpc")]
public sealed class AuthenticatedRpcController(RpcProxyService proxy) : ControllerBase
{
    [HttpPost("rpc")]
    public async Task<IActionResult> Rpc(
        [FromBody] AdminRpcRequest request,
        CancellationToken cancellationToken
    )
    {
        var bearer = CallerContext.Bearer(HttpContext);
        var role = HttpContext.Items["bfc_role"] as string ?? "";
        if (string.IsNullOrWhiteSpace(bearer) || string.IsNullOrWhiteSpace(role))
        {
            return Unauthorized(ApiError.Body("AUTH_REQUIRED", "authentication", "A valid signed-in session is required."));
        }
        var (status, body) = await proxy.ForwardAsync(role, request.Name, request.Params, bearer, cancellationToken);
        return StatusCode(status, body);
    }
}

[ApiController]
[Route("api/admin")]
[Authorize(Roles = "SUPER_ADMIN")]
[EnableRateLimiting("rpc")]
public sealed class AdminRpcController(ISupabaseGateway supabase, PublicCacheService cache) : ControllerBase
{
    private static readonly Regex RpcName = new("^[a-z][a-z0-9_]*$", RegexOptions.Compiled);

    [HttpPost("rpc")]
    public async Task<IActionResult> Rpc(
        [FromBody] AdminRpcRequest request,
        CancellationToken cancellationToken
    )
    {
        var name = (request.Name ?? "").Trim();
        if (!IsAllowed(name))
        {
            return StatusCode(403, ApiError.Body("RPC_NOT_ALLOWED", "authorization", "This administrative operation is not allowed."));
        }
        var bearer = CallerContext.Bearer(HttpContext);
        if (string.IsNullOrWhiteSpace(bearer))
        {
            return Unauthorized(ApiError.Body("AUTH_REQUIRED", "authentication", "A valid signed-in session is required."));
        }
        var live = await supabase.RpcAsync(
            name,
            request.Params.ValueKind is JsonValueKind.Undefined or JsonValueKind.Null
                ? new { }
                : request.Params,
            bearer,
            cancellationToken
        );
        if (!live.Ok || live.Json == null)
        {
            var status = live.Failure switch
            {
                SupabaseFailureKind.Authentication => 401,
                SupabaseFailureKind.Authorization => 403,
                SupabaseFailureKind.Validation => live.StatusCode is >= 400 and < 500 ? live.StatusCode : 400,
                SupabaseFailureKind.Timeout => 504,
                _ => 502,
            };
            return StatusCode(status, ApiError.Body(
                live.Failure.ToString().ToUpperInvariant(),
                live.Failure == SupabaseFailureKind.Timeout ? "timeout" : "outage",
                string.IsNullOrWhiteSpace(live.Message) ? "Admin RPC failed." : live.Message
            ));
        }
        await cache.InvalidateCatalogGroupAsync(cancellationToken);
        return Ok(live.Json);
    }

    private static bool IsAllowed(string name)
    {
        if (!RpcName.IsMatch(name)) return false;
        return name.StartsWith("admin_", StringComparison.Ordinal)
            || name.StartsWith("get_admin_", StringComparison.Ordinal)
            || name is "mark_notification_read"
            || name is "mark_all_notifications_read"
            || name is "get_merchant_availability_state"
            || name is "set_merchant_availability_override"
            || name is "get_public_support_contact";
    }
}

public sealed class AdminRpcRequest
{
    public string Name { get; set; } = "";
    public JsonElement Params { get; set; }
}

[ApiController]
[Route("api/places")]
[Authorize]
[EnableRateLimiting("sensitive")]
public sealed class PlacesController(PublicCacheService cache) : ControllerBase
{
    [HttpGet("search")]
    public async Task<IActionResult> Search([FromQuery] string q, CancellationToken cancellationToken)
    {
        if (string.IsNullOrWhiteSpace(q) || q.Trim().Length < 3)
        {
            return Ok(new { stale = false, fetched_at = DateTime.UtcNow, cache_layer = "none", rows = Array.Empty<object>() });
        }
        if (q.Trim().Length > 120)
        {
            return BadRequest(ApiError.Body("QUERY_TOO_LONG", "validation", "Search text is too long."));
        }
        var result = await cache.GetPlacesAsync(q.Trim(), cancellationToken);
        if (!result.Ok || result.Snapshot == null)
        {
            return StatusCode(result.StatusCode, ApiError.Body(result.ErrorCode, "outage", result.ErrorMessage));
        }
        return Ok(cache.WrapArray(result.Snapshot));
    }
}
