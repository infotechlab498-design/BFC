namespace Bfc.Api.Data;

public sealed class CatalogCacheRow
{
    public int Id { get; set; } = 1;
    public string Source { get; set; } = "local";
    public string PayloadJson { get; set; } = "{}";
    public DateTime UpdatedAtUtc { get; set; } = DateTime.UtcNow;
}

public sealed class PaymentAccountRow
{
    public string ProviderId { get; set; } = "";
    public string DisplayTitle { get; set; } = "";
    public string AccountTitle { get; set; } = "BFC Admin";
    public string AccountNumber { get; set; } = "03053346690";
    public string Iban { get; set; } = "";
    public bool IsEnabled { get; set; } = true;
}

public sealed class FallbackOrderRow
{
    public string Id { get; set; } = Guid.NewGuid().ToString("N");
    public string OrderCode { get; set; } = "";
    public string CustomerId { get; set; } = "";
    public string ContactPhone { get; set; } = "";
    public string AreaId { get; set; } = "";
    public string FullAddress { get; set; } = "";
    public string Instructions { get; set; } = "";
    public string ItemsJson { get; set; } = "[]";
    public int SubtotalPkr { get; set; }
    public int DeliveryFeePkr { get; set; }
    public int DiscountPkr { get; set; }
    public int TotalPkr { get; set; }
    public string PaymentMethod { get; set; } = "PREPAID";
    public string PaymentStatus { get; set; } = "AWAITING_PAYMENT";
    public string Status { get; set; } = "AWAITING_PAYMENT";
    public string? PaymentProvider { get; set; }
    public string? TransactionReference { get; set; }
    public double? Lat { get; set; }
    public double? Lng { get; set; }
    public DateTime CreatedAtUtc { get; set; } = DateTime.UtcNow;
}

public sealed class SupportContactRow
{
    public int Id { get; set; } = 1;
    public bool IsEnabled { get; set; } = true;
    public string WhatsAppNumber { get; set; } = "03053346690";
}

public sealed class CacheDocumentRow
{
    public string CacheKey { get; set; } = "";
    public string DocumentType { get; set; } = "";
    public string PayloadJson { get; set; } = "{}";
    public string Source { get; set; } = "supabase";
    public DateTime FetchedAtUtc { get; set; }
    public DateTime FreshUntilUtc { get; set; }
    public DateTime StaleUntilUtc { get; set; }
    public long Version { get; set; }
    public string ContentHash { get; set; } = "";
    public DateTime UpdatedAtUtc { get; set; }
}

public sealed class CacheSyncRunRow
{
    public long Id { get; set; }
    public string CacheKey { get; set; } = "";
    public string Trigger { get; set; } = "";
    public DateTime StartedAtUtc { get; set; }
    public DateTime? CompletedAtUtc { get; set; }
    public int DurationMs { get; set; }
    public string Outcome { get; set; } = "";
    public string Message { get; set; } = "";
    public long? VersionAfter { get; set; }
}
