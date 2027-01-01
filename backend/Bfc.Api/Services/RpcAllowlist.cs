using System.Text.RegularExpressions;

namespace Bfc.Api.Services;

public static class RpcAllowlist
{
    private static readonly Regex NamePattern = new("^[a-z][a-z0-9_]*$", RegexOptions.Compiled);

    private static readonly HashSet<string> Shared = new(StringComparer.Ordinal)
    {
        "list_my_notifications",
        "mark_notification_read",
        "mark_all_notifications_read",
        "mark_notifications_read",
        "register_device_push_token",
        "deactivate_device_push_token",
        "get_order_chat_messages",
        "send_order_chat_message",
    };

    private static readonly HashSet<string> Customer = new(StringComparer.Ordinal)
    {
        "merge_guest_cart",
        "set_default_address",
        "get_my_loyalty_summary",
        "get_reviewable_merchants",
        "submit_customer_review",
        "list_my_customer_reviews",
        "get_location_promotions",
    };

    private static readonly HashSet<string> Merchant = new(StringComparer.Ordinal)
    {
        "submit_merchant_supply_price",
        "get_merchant_availability_state",
        "toggle_merchant_open_status",
        "save_merchant_weekly_schedule",
        "merchant_list_my_improvement_instructions",
        "merchant_respond_to_instruction",
        "merchant_order_action",
        "merchant_list_my_orders",
        "merchant_list_my_deals",
        "merchant_toggle_deal_pause",
        "merchant_list_my_riders",
        "merchant_create_rider",
        "merchant_update_rider",
        "merchant_set_rider_status",
        "merchant_remove_rider",
        "merchant_list_my_catalog_products",
        "merchant_upsert_catalog_product",
        "merchant_set_catalog_product_active",
        "merchant_list_delivery_areas",
        "merchant_set_delivery_areas",
        "merchant_set_area_radius",
        "merchant_create_delivery_area",
        "merchant_update_shop_coverage",
        "merchant_upsert_deal",
        "merchant_create_deal",
        "merchant_set_deal_area",
        "merchant_register_fcm_token",
        "merchant_effective_alarm_settings",
    };

    private static readonly HashSet<string> Rider = new(StringComparer.Ordinal)
    {
        "rider_confirm_access",
        "toggle_rider_online_status",
        "accept_rider_offer",
        "decline_rider_offer",
        "rider_order_action",
        "rider_record_cod_collection",
    };

    private static readonly HashSet<string> CatalogMutations = new(StringComparer.Ordinal)
    {
        "merchant_upsert_catalog_product",
        "merchant_set_catalog_product_active",
        "merchant_set_delivery_areas",
        "merchant_set_area_radius",
        "merchant_create_delivery_area",
        "merchant_update_shop_coverage",
        "merchant_upsert_deal",
        "merchant_create_deal",
        "merchant_set_deal_area",
        "merchant_toggle_deal_pause",
        "toggle_merchant_open_status",
        "submit_merchant_supply_price",
    };

    public static bool IsWellFormed(string name) => NamePattern.IsMatch(name);

    public static bool IsAllowed(string role, string name)
    {
        if (!IsWellFormed(name)) return false;
        if (IsReservedTypedWrite(name) || name.StartsWith("admin_", StringComparison.Ordinal))
        {
            return false;
        }
        if (Shared.Contains(name)) return true;
        return role.ToUpperInvariant() switch
        {
            "CUSTOMER" => Customer.Contains(name),
            "MERCHANT" => Merchant.Contains(name) || name.StartsWith("merchant_", StringComparison.Ordinal),
            "RIDER" => Rider.Contains(name) || name.StartsWith("rider_", StringComparison.Ordinal),
            _ => false,
        };
    }

    public static bool InvalidatesCatalog(string name) => CatalogMutations.Contains(name);

    public static bool IsReservedTypedWrite(string name) => name is
        "validate_checkout"
        or "place_prepaid_order"
        or "place_cod_order"
        or "submit_customer_payment_proof";
}
