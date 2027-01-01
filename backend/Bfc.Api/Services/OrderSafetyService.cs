using System.Text.Json;
using Bfc.Api.Data;
using Microsoft.EntityFrameworkCore;

namespace Bfc.Api.Services;

public sealed class OrderSafetyService(BfcDbContext db, ISupabaseGateway supabase)
{
    public async Task<(int Status, object Body)> ValidateCheckoutAsync(
        CheckoutRequest request,
        string bearer,
        CancellationToken cancellationToken
    )
    {
        var live = await supabase.RpcAsync(
            "validate_checkout",
            new
            {
                p_area_id = request.AreaId,
                p_lat = request.Lat,
                p_lng = request.Lng,
                p_items = request.Items,
                p_promo_code = request.PromoCode,
                p_reward_code = request.RewardCode,
            },
            bearer,
            cancellationToken
        );
        if (live.Ok && live.Json != null) return (200, live.Json.Value);
        return Failure(live, "Checkout could not be validated.");
    }

    public async Task<(int Status, object Body)> PlaceOrderAsync(
        PlaceOrderRequest request,
        string bearer,
        string customerId,
        CancellationToken cancellationToken
    )
    {
        var key = (request.IdempotencyKey ?? "").Trim();
        if (key.Length == 0)
        {
            return (400, Error("IDEMPOTENCY_KEY_REQUIRED", "validation", "A checkout idempotency key is required."));
        }

        var rpc = request.Prepaid ? "place_prepaid_order" : "place_cod_order";
        var live = await supabase.RpcAsync(
            rpc,
            new
            {
                p_idempotency_key = key,
                p_area_id = request.AreaId,
                p_lat = request.Lat,
                p_lng = request.Lng,
                p_full_address = request.FullAddress,
                p_contact_phone = request.ContactPhone,
                p_instructions = request.Instructions,
                p_items = request.Items,
                p_promo_code = request.PromoCode,
                p_reward_code = request.RewardCode,
            },
            bearer,
            cancellationToken
        );

        if (live.Ok && live.Json != null)
        {
            return (200, live.Json.Value);
        }

        if (live.IsTimeout || live.Failure == SupabaseFailureKind.Outage)
        {
            var reconciled = await LookupByIdempotencyAsync(key, customerId, bearer, cancellationToken);
            if (reconciled != null) return (200, reconciled.Value);
            return (202, new
            {
                outcome = "UNKNOWN",
                status = "UNKNOWN",
                payment_status = "UNKNOWN",
                idempotency_key = key,
                message = "The order result could not be confirmed. Keep this checkout key and check My Orders before trying again.",
            });
        }

        if (live.Failure == SupabaseFailureKind.Validation)
        {
            var reconciled = await LookupByIdempotencyAsync(key, customerId, bearer, cancellationToken);
            if (reconciled != null) return (200, reconciled.Value);
        }

        return Failure(live, "The order could not be placed.");
    }

    public async Task<(int Status, object Body)> ReconcileAsync(
        string idempotencyKey,
        string customerId,
        string bearer,
        CancellationToken cancellationToken
    )
    {
        var key = (idempotencyKey ?? "").Trim();
        if (key.Length == 0)
        {
            return (400, Error("IDEMPOTENCY_KEY_REQUIRED", "validation", "A checkout idempotency key is required."));
        }
        var found = await LookupByIdempotencyAsync(key, customerId, bearer, cancellationToken);
        if (found != null) return (200, found.Value);
        return (202, new
        {
            outcome = "UNKNOWN",
            status = "UNKNOWN",
            payment_status = "UNKNOWN",
            idempotency_key = key,
            message = "No confirmed order was found for this checkout key.",
        });
    }

    public async Task<(int Status, object Body)> ListOrdersAsync(
        string customerId,
        string bearer,
        CancellationToken cancellationToken
    )
    {
        var live = await supabase.GetTableAsync(
            "orders",
            $"select=*,order_items(*)&customer_id=eq.{Uri.EscapeDataString(customerId)}&order=created_at.desc&limit=40",
            bearer,
            cancellationToken
        );
        if (live.Ok && live.Json != null) return (200, live.Json.Value);
        return Failure(live, "Orders could not be loaded.");
    }

    public async Task<(int Status, object Body)> SubmitPaymentProofAsync(
        string orderId,
        PaymentProofRequest request,
        string bearer,
        CancellationToken cancellationToken
    )
    {
        if (!Guid.TryParse(orderId, out _))
        {
            return (400, Error("ORDER_ID_INVALID", "validation", "A confirmed Supabase order id is required."));
        }
        var providerId = string.IsNullOrWhiteSpace(request.ProviderId)
            ? "JAZZCASH"
            : request.ProviderId.Trim();
        var live = await supabase.RpcAsync(
            "submit_customer_payment_proof",
            new
            {
                p_order_id = orderId,
                p_provider = providerId,
                p_transaction_reference = request.TransactionReference,
                p_evidence_path = request.EvidencePath,
            },
            bearer,
            cancellationToken
        );
        if (live.Ok && live.Json != null)
        {
            var payload = live.Json.Value;
            if (payload.ValueKind == JsonValueKind.Object
                && payload.TryGetProperty("payment_status", out var status)
                && status.ValueKind == JsonValueKind.String
                && IsVerified(status.GetString()))
            {
                return (502, Error(
                    "PAYMENT_PROOF_NOT_VERIFICATION",
                    "authorization",
                    "Payment proof submission cannot mark a payment as verified."
                ));
            }
            return (200, payload);
        }
        if (live.IsTimeout || live.Failure == SupabaseFailureKind.Outage)
        {
            return (202, new
            {
                outcome = "UNKNOWN",
                payment_status = "UNKNOWN",
                order_id = orderId,
                message = "Payment proof could not be confirmed. Retry with the same order id. Proof is never treated as verified payment.",
            });
        }
        return Failure(live, "Payment proof could not be submitted.");
    }

    public Task<int> FrozenLocalOrderCountAsync(CancellationToken cancellationToken) =>
        db.Orders.CountAsync(cancellationToken);

    private async Task<JsonElement?> LookupByIdempotencyAsync(
        string key,
        string customerId,
        string bearer,
        CancellationToken cancellationToken
    )
    {
        var live = await supabase.GetTableAsync(
            "orders",
            "select=id,order_code,status,payment_method,payment_status,subtotal_pkr,delivery_fee_pkr,discount_pkr,total_pkr,merchant_display_label,estimated_delivery_label,unpaid_risk_flag,unpaid_risk_label,idempotency_key,customer_id"
            + $"&idempotency_key=eq.{Uri.EscapeDataString(key)}"
            + $"&customer_id=eq.{Uri.EscapeDataString(customerId)}"
            + "&limit=1",
            bearer,
            cancellationToken
        );
        if (!live.Ok || live.Json is not { ValueKind: JsonValueKind.Array } array || array.GetArrayLength() == 0)
        {
            return null;
        }
        var row = array[0];
        if (row.TryGetProperty("customer_id", out var owner)
            && owner.ValueKind == JsonValueKind.String
            && !string.Equals(owner.GetString(), customerId, StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }
        return JsonSerializer.SerializeToElement(new
        {
            order_id = Read(row, "id"),
            order_code = Read(row, "order_code"),
            status = Read(row, "status"),
            payment_method = Read(row, "payment_method"),
            payment_status = Read(row, "payment_status"),
            unpaid_risk_flag = row.TryGetProperty("unpaid_risk_flag", out var flag) && flag.ValueKind == JsonValueKind.True,
            unpaid_risk_label = Read(row, "unpaid_risk_label"),
            subtotal_pkr = ReadInt(row, "subtotal_pkr"),
            delivery_fee_pkr = ReadInt(row, "delivery_fee_pkr"),
            discount_pkr = ReadInt(row, "discount_pkr"),
            total_pkr = ReadInt(row, "total_pkr"),
            merchant_display_label = Read(row, "merchant_display_label"),
            estimated_delivery_label = Read(row, "estimated_delivery_label"),
            duplicate = true,
            reconciled = true,
        });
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
        return (status, Error(
            result.Failure.ToString().ToUpperInvariant(),
            classification,
            string.IsNullOrWhiteSpace(result.Message) ? fallback : result.Message
        ));
    }

    private static object Error(string code, string classification, string message) => new
    {
        ok = false,
        error = new { code, classification, message },
    };

    private static bool IsVerified(string? status)
    {
        var value = (status ?? "").Trim().ToUpperInvariant();
        return value is "PAYMENT_VERIFIED" or "VERIFIED" or "PREPAID_VERIFIED" or "SETTLED";
    }

    private static string Read(JsonElement row, string key) =>
        row.TryGetProperty(key, out var value) && value.ValueKind != JsonValueKind.Null
            ? value.ToString()
            : "";

    private static int ReadInt(JsonElement row, string key) =>
        row.TryGetProperty(key, out var value) && value.TryGetInt32(out var number) ? number : 0;
}
