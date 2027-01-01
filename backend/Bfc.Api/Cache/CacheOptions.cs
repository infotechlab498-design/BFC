namespace Bfc.Api.Cache;

public sealed class CacheOptions
{
    public const string SectionName = "Cache";

    public int CatalogFreshSeconds { get; set; } = 60;
    public int CatalogStaleSeconds { get; set; } = 900;
    public int AreasFreshSeconds { get; set; } = 300;
    public int AreasStaleSeconds { get; set; } = 1800;
    public int PaymentsFreshSeconds { get; set; } = 300;
    public int PaymentsStaleSeconds { get; set; } = 1800;
    public int PlacesFreshSeconds { get; set; } = 600;
    public int BackgroundRefreshSeconds { get; set; } = 60;
    public int LiveFetchTimeoutSeconds { get; set; } = 12;
    public bool EnableBackgroundRefresh { get; set; } = true;
    public bool SimulateSqlUnavailable { get; set; }
    public string? SqlitePath { get; set; }

    public CacheWindow CatalogWindow => new(CatalogFreshSeconds, CatalogStaleSeconds, AllowStale: true);
    public CacheWindow AreasWindow => new(AreasFreshSeconds, AreasStaleSeconds, AllowStale: true);
    public CacheWindow PaymentsWindow => new(PaymentsFreshSeconds, PaymentsStaleSeconds, AllowStale: true);
    public CacheWindow PlacesWindow => new(PlacesFreshSeconds, PlacesFreshSeconds, AllowStale: false);

    public void Validate()
    {
        RequireRange(nameof(CatalogFreshSeconds), CatalogFreshSeconds, 5, 3600);
        RequireRange(nameof(CatalogStaleSeconds), CatalogStaleSeconds, CatalogFreshSeconds, 86400);
        RequireRange(nameof(AreasFreshSeconds), AreasFreshSeconds, 5, 3600);
        RequireRange(nameof(AreasStaleSeconds), AreasStaleSeconds, AreasFreshSeconds, 86400);
        RequireRange(nameof(PaymentsFreshSeconds), PaymentsFreshSeconds, 5, 3600);
        RequireRange(nameof(PaymentsStaleSeconds), PaymentsStaleSeconds, PaymentsFreshSeconds, 86400);
        RequireRange(nameof(PlacesFreshSeconds), PlacesFreshSeconds, 5, 3600);
        RequireRange(nameof(BackgroundRefreshSeconds), BackgroundRefreshSeconds, 15, 3600);
        RequireRange(nameof(LiveFetchTimeoutSeconds), LiveFetchTimeoutSeconds, 1, 30);
    }

    private static void RequireRange(string name, int value, int min, int max)
    {
        if (value < min || value > max)
        {
            throw new InvalidOperationException(
                $"Cache:{name} must be between {min} and {max}."
            );
        }
    }
}

public readonly record struct CacheWindow(int FreshSeconds, int StaleSeconds, bool AllowStale);
