using System.Text.Json;
using Bfc.Api.Cache;
using Bfc.Api.Errors;

namespace Bfc.Api.Services;

public sealed class RpcProxyService(ISupabaseGateway supabase, PublicCacheService cache)
{
    public async Task<(int Status, object Body)> ForwardAsync(
        string role,
        string? name,
        JsonElement parameters,
        string bearer,
        CancellationToken cancellationToken
    )
    {
        var rpc = (name ?? "").Trim();
        if (!RpcAllowlist.IsAllowed(role, rpc))
        {
            return (403, ApiError.Body("RPC_NOT_ALLOWED", "authorization", "This operation is not allowed."));
        }

        var live = await supabase.RpcAsync(
            rpc,
            parameters.ValueKind is JsonValueKind.Undefined or JsonValueKind.Null ? new { } : parameters,
            bearer,
            cancellationToken
        );
        if (!live.Ok || live.Json == null)
        {
            return Failure(live, "The requested operation could not be completed.");
        }

        if (RpcAllowlist.InvalidatesCatalog(rpc))
        {
            await cache.InvalidateCatalogGroupAsync(cancellationToken);
        }

        return (200, live.Json.Value);
    }

    private static (int Status, object Body) Failure(SupabaseCallResult result, string fallback)
    {
        var status = result.Failure switch
        {
            SupabaseFailureKind.Authentication => 401,
            SupabaseFailureKind.Authorization => 403,
            SupabaseFailureKind.Validation => result.StatusCode is >= 400 and < 500 ? result.StatusCode : 400,
            SupabaseFailureKind.Timeout => 504,
            SupabaseFailureKind.NotConfigured => 503,
            _ => 502,
        };
        var classification = result.Failure switch
        {
            SupabaseFailureKind.Authentication => "authentication",
            SupabaseFailureKind.Authorization => "authorization",
            SupabaseFailureKind.Validation => "validation",
            SupabaseFailureKind.Timeout => "timeout",
            _ => "outage",
        };
        return (status, ApiError.Body(
            result.Failure.ToString().ToUpperInvariant(),
            classification,
            string.IsNullOrWhiteSpace(result.Message) ? fallback : result.Message
        ));
    }
}
