using System.Text.Json;
using Bfc.Api.Services;

namespace Bfc.Api.Auth;

public sealed class BfcProfile
{
    public string Id { get; init; } = "";
    public string Role { get; init; } = "";
    public string Status { get; init; } = "";
    public string? MerchantId { get; init; }
    public string? RiderId { get; init; }
}

public interface IProfileDirectory
{
    Task<(BfcProfile? Profile, SupabaseCallResult Result)> LoadAsync(
        string userId,
        string bearer,
        CancellationToken cancellationToken
    );
}

public sealed class SupabaseProfileDirectory(ISupabaseGateway supabase) : IProfileDirectory
{
    public async Task<(BfcProfile? Profile, SupabaseCallResult Result)> LoadAsync(
        string userId,
        string bearer,
        CancellationToken cancellationToken
    )
    {
        var result = await supabase.GetTableAsync(
            "profiles",
            $"select=id,role,status,merchant_id,rider_id&id=eq.{Uri.EscapeDataString(userId)}",
            bearer,
            cancellationToken
        );
        if (!result.Ok || result.Json is not { ValueKind: JsonValueKind.Array } array)
        {
            return (null, result);
        }
        if (array.GetArrayLength() == 0)
        {
            return (null, SupabaseCallResult.Fail(
                SupabaseFailureKind.Authorization,
                "Authenticated profile was not found.",
                403
            ));
        }
        var row = array[0];
        var profile = new BfcProfile
        {
            Id = Read(row, "id"),
            Role = Read(row, "role"),
            Status = Read(row, "status"),
            MerchantId = ReadOrNull(row, "merchant_id"),
            RiderId = ReadOrNull(row, "rider_id"),
        };
        return (profile, result);
    }

    private static string Read(JsonElement row, string key) =>
        row.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString() ?? ""
            : "";

    private static string? ReadOrNull(JsonElement row, string key)
    {
        if (!row.TryGetProperty(key, out var value) || value.ValueKind == JsonValueKind.Null)
        {
            return null;
        }
        return value.ValueKind == JsonValueKind.String ? value.GetString() : value.ToString();
    }
}
