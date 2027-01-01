namespace Bfc.Api.Cache;

public sealed class CacheMetrics
{
    private long _memoryHits;
    private long _sqlHits;
    private long _misses;
    private long _staleServes;
    private long _liveRefreshes;
    private long _refreshFailures;
    private long _sqlUnavailable;

    public void MemoryHit() => Interlocked.Increment(ref _memoryHits);
    public void SqlHit() => Interlocked.Increment(ref _sqlHits);
    public void Miss() => Interlocked.Increment(ref _misses);
    public void StaleServe() => Interlocked.Increment(ref _staleServes);
    public void LiveRefresh() => Interlocked.Increment(ref _liveRefreshes);
    public void RefreshFailure() => Interlocked.Increment(ref _refreshFailures);
    public void SqlUnavailable() => Interlocked.Increment(ref _sqlUnavailable);

    public object Snapshot() => new
    {
        memory_hits = Interlocked.Read(ref _memoryHits),
        sql_hits = Interlocked.Read(ref _sqlHits),
        misses = Interlocked.Read(ref _misses),
        stale_serves = Interlocked.Read(ref _staleServes),
        live_refreshes = Interlocked.Read(ref _liveRefreshes),
        refresh_failures = Interlocked.Read(ref _refreshFailures),
        sql_unavailable = Interlocked.Read(ref _sqlUnavailable),
    };
}
