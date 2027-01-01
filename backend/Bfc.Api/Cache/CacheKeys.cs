namespace Bfc.Api.Cache;

public static class CacheKeys
{
    public const string Catalog = "catalog";
    public const string Categories = "categories";
    public const string Variants = "variants";
    public const string Offers = "offers";
    public const string Areas = "areas";
    public const string PaymentAccounts = "payment-accounts";
    public const string SupportContact = "support-contact";

    public static readonly string[] CatalogGroup =
    [
        Catalog, Categories, Variants, Offers,
    ];

    public static readonly string[] PublicGroup =
    [
        Catalog, Categories, Variants, Offers, Areas, PaymentAccounts, SupportContact,
    ];

    public static string Places(string query) =>
        "places:" + query.Trim().ToLowerInvariant();
}
