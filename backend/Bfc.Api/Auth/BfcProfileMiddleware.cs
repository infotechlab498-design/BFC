using System.Security.Claims;
using Bfc.Api.Errors;
using Bfc.Api.Services;
using Microsoft.AspNetCore.Authorization;

namespace Bfc.Api.Auth;

public sealed class BfcProfileMiddleware(RequestDelegate next)
{
    public async Task InvokeAsync(HttpContext context, IProfileDirectory profiles)
    {
        var endpoint = context.GetEndpoint();
        var allowsAnonymous = endpoint?.Metadata.GetMetadata<IAllowAnonymous>() != null;
        var requiresAuth = endpoint?.Metadata.GetOrderedMetadata<IAuthorizeData>().Count > 0;
        if (allowsAnonymous || requiresAuth != true || context.User.Identity?.IsAuthenticated != true)
        {
            await next(context);
            return;
        }

        var userId = context.User.FindFirstValue("sub")
            ?? context.User.FindFirstValue(ClaimTypes.NameIdentifier);
        var bearer = ReadBearer(context);
        if (string.IsNullOrWhiteSpace(userId) || string.IsNullOrWhiteSpace(bearer))
        {
            await Write(context, 401, "AUTH_REQUIRED", "authentication", "A valid signed-in session is required.");
            return;
        }

        var (profile, result) = await profiles.LoadAsync(userId, bearer, context.RequestAborted);
        if (profile == null)
        {
            if (result.Failure == SupabaseFailureKind.Timeout || result.Failure == SupabaseFailureKind.Outage)
            {
                await Write(context, 503, "PROFILE_UNAVAILABLE", "outage", "The account profile could not be loaded.");
                return;
            }
            await Write(context, 403, "PROFILE_FORBIDDEN", "authorization", "The authenticated profile could not be authorized.");
            return;
        }

        if (!string.Equals(profile.Id, userId, StringComparison.OrdinalIgnoreCase))
        {
            await Write(context, 403, "PROFILE_MISMATCH", "authorization", "The authenticated profile does not match the session.");
            return;
        }

        if (!string.Equals(profile.Status, "ACTIVE", StringComparison.OrdinalIgnoreCase))
        {
            await Write(context, 403, "ACCOUNT_INACTIVE", "authorization", "This account is not active.");
            return;
        }

        if (context.User.Identity is ClaimsIdentity identity)
        {
            identity.AddClaim(new Claim(ClaimTypes.Role, profile.Role));
            identity.AddClaim(new Claim("bfc_role", profile.Role));
            identity.AddClaim(new Claim("bfc_status", profile.Status));
            if (!string.IsNullOrWhiteSpace(profile.MerchantId))
            {
                identity.AddClaim(new Claim("bfc_merchant_id", profile.MerchantId));
            }
            if (!string.IsNullOrWhiteSpace(profile.RiderId))
            {
                identity.AddClaim(new Claim("bfc_rider_id", profile.RiderId));
            }
        }

        context.Items["bfc_bearer"] = bearer;
        context.Items["bfc_uid"] = userId;
        context.Items["bfc_role"] = profile.Role;
        await next(context);
    }

    public static string? ReadBearer(HttpContext context)
    {
        var header = context.Request.Headers.Authorization.ToString();
        if (header.StartsWith("Bearer ", StringComparison.OrdinalIgnoreCase))
        {
            return header["Bearer ".Length..].Trim();
        }
        return null;
    }

    private static async Task Write(
        HttpContext context,
        int status,
        string code,
        string classification,
        string message
    )
    {
        context.Response.StatusCode = status;
        context.Response.ContentType = "application/json";
        await context.Response.WriteAsJsonAsync(ApiError.Body(code, classification, message));
    }
}

public static class CallerContext
{
    public static string? Bearer(HttpContext context) =>
        context.Items["bfc_bearer"] as string ?? BfcProfileMiddleware.ReadBearer(context);

    public static string? UserId(HttpContext context) =>
        context.Items["bfc_uid"] as string
        ?? context.User.FindFirstValue("sub")
        ?? context.User.FindFirstValue(ClaimTypes.NameIdentifier);
}
