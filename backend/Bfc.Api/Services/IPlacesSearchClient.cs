namespace Bfc.Api.Services;

public interface IPlacesSearchClient
{
    Task<PlacesSearchResult> SearchAsync(string query, CancellationToken cancellationToken);
}

public sealed class PlacesSearchResult
{
    public bool Ok { get; init; }
    public string PayloadJson { get; init; } = "[]";
    public string Message { get; init; } = "";
    public bool Timeout { get; init; }
}
