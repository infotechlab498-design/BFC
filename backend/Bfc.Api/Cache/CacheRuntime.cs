using System.Collections.Concurrent;

namespace Bfc.Api.Cache;

public sealed class CacheRuntime
{
    public ConcurrentDictionary<string, Task<CacheSnapshot?>> Inflight { get; } = new(StringComparer.Ordinal);
    public SemaphoreSlim RefreshLock { get; } = new(1, 1);
}

public sealed class CacheSnapshot
{
    public required string CacheKey { get; init; }
    public required string DocumentType { get; init; }
    public required string PayloadJson { get; init; }
    public required string Source { get; init; }
    public DateTime FetchedAtUtc { get; init; }
    public DateTime FreshUntilUtc { get; init; }
    public DateTime StaleUntilUtc { get; init; }
    public long Version { get; set; }
    public string ContentHash { get; init; } = "";
    public string Layer { get; set; } = "memory";
    public bool Stale { get; set; }
}

public sealed class CacheReadResult
{
    public bool Ok { get; init; }
    public int StatusCode { get; init; } = 200;
    public CacheSnapshot? Snapshot { get; init; }
    public string ErrorCode { get; init; } = "";
    public string ErrorMessage { get; init; } = "";

    public static CacheReadResult Success(CacheSnapshot snapshot) => new()
    {
        Ok = true,
        Snapshot = snapshot,
    };

    public static CacheReadResult Fail(int status, string code, string message) => new()
    {
        Ok = false,
        StatusCode = status,
        ErrorCode = code,
        ErrorMessage = message,
    };
}
