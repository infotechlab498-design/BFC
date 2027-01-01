using System.Text.Json;

namespace Bfc.Api.Services;

public enum SupabaseFailureKind
{
    None,
    Timeout,
    Authentication,
    Authorization,
    Validation,
    Outage,
    NotConfigured,
}

public sealed class SupabaseCallResult
{
    public bool Ok { get; init; }
    public JsonElement? Json { get; init; }
    public int StatusCode { get; init; }
    public SupabaseFailureKind Failure { get; init; }
    public string Message { get; init; } = "";
    public bool IsTimeout => Failure == SupabaseFailureKind.Timeout;

    public static SupabaseCallResult Success(JsonElement json, int statusCode = 200) => new()
    {
        Ok = true,
        Json = json,
        StatusCode = statusCode,
        Failure = SupabaseFailureKind.None,
    };

    public static SupabaseCallResult Fail(
        SupabaseFailureKind failure,
        string message,
        int statusCode = 0,
        JsonElement? json = null
    ) => new()
    {
        Ok = false,
        Json = json,
        StatusCode = statusCode,
        Failure = failure,
        Message = message,
    };
}
