using Microsoft.Extensions.Options;

namespace Bfc.Api.Cache;

public sealed class CacheRefreshHostedService(
    IServiceScopeFactory scopes,
    IOptions<CacheOptions> options,
    IHostEnvironment environment,
    ILogger<CacheRefreshHostedService> logger
) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!options.Value.EnableBackgroundRefresh || environment.IsEnvironment("Testing"))
        {
            return;
        }

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                using var scope = scopes.CreateScope();
                var cache = scope.ServiceProvider.GetRequiredService<PublicCacheService>();
                await cache.RefreshPublicAsync("background", force: false, stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                logger.LogWarning(ex, "Background cache refresh failed.");
            }

            try
            {
                await Task.Delay(TimeSpan.FromSeconds(options.Value.BackgroundRefreshSeconds), stoppingToken);
            }
            catch (OperationCanceledException)
            {
                break;
            }
        }
    }
}
