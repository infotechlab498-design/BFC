using System.Text.Json;

namespace Bfc.Api.Services;

public interface ISupabaseGateway
{
    bool IsConfigured { get; }
    string ProjectUrl { get; }

    Task<SupabaseCallResult> GetTableAsync(
        string table,
        string query,
        string? bearer,
        CancellationToken cancellationToken
    );

    Task<SupabaseCallResult> RpcAsync(
        string name,
        object? body,
        string? bearer,
        CancellationToken cancellationToken
    );
}
