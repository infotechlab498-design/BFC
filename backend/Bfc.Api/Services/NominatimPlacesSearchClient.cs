namespace Bfc.Api.Services;

public sealed class NominatimPlacesSearchClient(IHttpClientFactory httpFactory) : IPlacesSearchClient
{
    public async Task<PlacesSearchResult> SearchAsync(string query, CancellationToken cancellationToken)
    {
        try
        {
            var client = httpFactory.CreateClient("osm");
            var url =
                "https://nominatim.openstreetmap.org/search?format=jsonv2&limit=6&q="
                + Uri.EscapeDataString(query.Trim());
            using var request = new HttpRequestMessage(HttpMethod.Get, url);
            request.Headers.TryAddWithoutValidation("User-Agent", "BFC-Fallback-API/1.0");
            using var response = await client.SendAsync(request, cancellationToken);
            var body = await response.Content.ReadAsStringAsync(cancellationToken);
            if (!response.IsSuccessStatusCode)
            {
                return new PlacesSearchResult
                {
                    Ok = false,
                    Message = "Place search is unavailable.",
                };
            }
            return new PlacesSearchResult
            {
                Ok = true,
                PayloadJson = string.IsNullOrWhiteSpace(body) ? "[]" : body,
            };
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            return new PlacesSearchResult { Ok = false, Timeout = true, Message = "Place search timed out." };
        }
        catch (TaskCanceledException)
        {
            return new PlacesSearchResult { Ok = false, Timeout = true, Message = "Place search timed out." };
        }
        catch (HttpRequestException)
        {
            return new PlacesSearchResult { Ok = false, Message = "Place search is unavailable." };
        }
    }
}
