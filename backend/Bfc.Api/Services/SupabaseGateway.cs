using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;

namespace Bfc.Api.Services;

public sealed class SupabaseGateway : ISupabaseGateway
{
    private readonly HttpClient _http;
    private readonly string _url;
    private readonly string _anonKey;

    public SupabaseGateway(HttpClient http, IConfiguration config)
    {
        _http = http;
        _url = FirstNonEmpty(
            config["Supabase:Url"],
            Environment.GetEnvironmentVariable("SUPABASE_URL"),
            ReadLocalConfig("SUPABASE_URL"),
            "https://cweyhahqcggeeujvxbwd.supabase.co"
        ).TrimEnd('/');
        _anonKey = FirstNonEmpty(
            config["Supabase:AnonKey"],
            Environment.GetEnvironmentVariable("SUPABASE_ANON_KEY"),
            ReadLocalConfig("SUPABASE_ANON_KEY")
        );
        if (_http.Timeout == Timeout.InfiniteTimeSpan || _http.Timeout > TimeSpan.FromSeconds(20))
        {
            _http.Timeout = TimeSpan.FromSeconds(12);
        }
    }

    public bool IsConfigured => _anonKey.Length > 20;
    public string ProjectUrl => _url;

    public async Task<SupabaseCallResult> GetTableAsync(
        string table,
        string query,
        string? bearer,
        CancellationToken cancellationToken
    )
    {
        if (!IsConfigured)
        {
            return SupabaseCallResult.Fail(
                SupabaseFailureKind.NotConfigured,
                "Supabase is not configured."
            );
        }
        var request = CreateRequest(HttpMethod.Get, $"/rest/v1/{table}?{query}", bearer);
        return await SendAsync(request, cancellationToken);
    }

    public async Task<SupabaseCallResult> RpcAsync(
        string name,
        object? body,
        string? bearer,
        CancellationToken cancellationToken
    )
    {
        if (!IsConfigured)
        {
            return SupabaseCallResult.Fail(
                SupabaseFailureKind.NotConfigured,
                "Supabase is not configured."
            );
        }
        var request = CreateRequest(HttpMethod.Post, $"/rest/v1/rpc/{name}", bearer);
        request.Content = new StringContent(
            JsonSerializer.Serialize(body ?? new { }),
            Encoding.UTF8,
            "application/json"
        );
        return await SendAsync(request, cancellationToken);
    }

    private HttpRequestMessage CreateRequest(HttpMethod method, string path, string? bearer)
    {
        var request = new HttpRequestMessage(method, _url + path);
        request.Headers.TryAddWithoutValidation("apikey", _anonKey);
        request.Headers.Authorization = new AuthenticationHeaderValue(
            "Bearer",
            string.IsNullOrWhiteSpace(bearer) ? _anonKey : bearer
        );
        request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/json"));
        return request;
    }

    private async Task<SupabaseCallResult> SendAsync(
        HttpRequestMessage request,
        CancellationToken cancellationToken
    )
    {
        try
        {
            using var response = await _http.SendAsync(request, cancellationToken);
            var text = await response.Content.ReadAsStringAsync(cancellationToken);
            JsonElement? json = null;
            if (!string.IsNullOrWhiteSpace(text))
            {
                try
                {
                    using var doc = JsonDocument.Parse(text);
                    json = doc.RootElement.Clone();
                }
                catch (JsonException)
                {
                    json = null;
                }
            }

            if (response.IsSuccessStatusCode)
            {
                return SupabaseCallResult.Success(
                    json ?? JsonSerializer.SerializeToElement(new { }),
                    (int)response.StatusCode
                );
            }

            return SupabaseCallResult.Fail(
                Classify(response.StatusCode, text),
                ExtractMessage(json, text, response.StatusCode),
                (int)response.StatusCode,
                json
            );
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            return SupabaseCallResult.Fail(SupabaseFailureKind.Timeout, "Supabase request timed out.");
        }
        catch (TaskCanceledException)
        {
            return SupabaseCallResult.Fail(SupabaseFailureKind.Timeout, "Supabase request timed out.");
        }
        catch (HttpRequestException)
        {
            return SupabaseCallResult.Fail(SupabaseFailureKind.Outage, "Supabase is unavailable.");
        }
        finally
        {
            request.Dispose();
        }
    }

    private static SupabaseFailureKind Classify(HttpStatusCode status, string body)
    {
        var code = (int)status;
        if (code == 401) return SupabaseFailureKind.Authentication;
        if (code == 403) return SupabaseFailureKind.Authorization;
        if (code == 408 || code == 504) return SupabaseFailureKind.Timeout;
        if (code == 400 || code == 404 || code == 409 || code == 422) return SupabaseFailureKind.Validation;
        if (code >= 500) return SupabaseFailureKind.Outage;
        if (body.Contains("JWT", StringComparison.OrdinalIgnoreCase)) return SupabaseFailureKind.Authentication;
        return SupabaseFailureKind.Validation;
    }

    private static string ExtractMessage(JsonElement? json, string text, HttpStatusCode status)
    {
        if (json is { ValueKind: JsonValueKind.Object } obj)
        {
            foreach (var key in new[] { "message", "error_description", "hint", "msg" })
            {
                if (obj.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.String)
                {
                    var message = value.GetString();
                    if (!string.IsNullOrWhiteSpace(message)) return message;
                }
            }
        }
        return string.IsNullOrWhiteSpace(text) ? $"Supabase returned {(int)status}." : text;
    }

    private static string FirstNonEmpty(params string?[] values)
    {
        foreach (var value in values)
        {
            if (!string.IsNullOrWhiteSpace(value)) return value.Trim();
        }
        return "";
    }

    private static string ReadLocalConfig(string key)
    {
        var candidates = new[]
        {
            Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", "mobile", "assets", "config", "supabase.local.json")),
            Path.GetFullPath(Path.Combine(Directory.GetCurrentDirectory(), "..", "mobile", "assets", "config", "supabase.local.json")),
            Path.GetFullPath(Path.Combine(Directory.GetCurrentDirectory(), "..", "..", "mobile", "assets", "config", "supabase.local.json")),
        };
        foreach (var path in candidates)
        {
            if (!File.Exists(path)) continue;
            try
            {
                using var doc = JsonDocument.Parse(File.ReadAllText(path));
                if (doc.RootElement.TryGetProperty(key, out var value))
                {
                    return value.GetString() ?? "";
                }
            }
            catch
            {
                // Local developer config is optional.
            }
        }
        return "";
    }
}
