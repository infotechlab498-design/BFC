using System.Security.Claims;
using System.Text.Json;
using System.Threading.RateLimiting;
using Bfc.Api.Auth;
using Bfc.Api.Cache;
using Bfc.Api.Data;
using Bfc.Api.Errors;
using Bfc.Api.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers().AddJsonOptions(options =>
{
    options.JsonSerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower;
    options.JsonSerializerOptions.PropertyNameCaseInsensitive = true;
});
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();
builder.Services.AddHttpClient();
builder.Services.AddHttpClient<ISupabaseGateway, SupabaseGateway>(client =>
{
    client.Timeout = TimeSpan.FromSeconds(12);
});
builder.Services.AddHttpClient("osm", client =>
{
    client.Timeout = TimeSpan.FromSeconds(8);
});
builder.Services.Configure<CacheOptions>(builder.Configuration.GetSection(CacheOptions.SectionName));
builder.Services.AddMemoryCache();
builder.Services.AddSingleton<CacheMetrics>();
builder.Services.AddSingleton<CacheRuntime>();
builder.Services.AddSingleton<IPlacesSearchClient, NominatimPlacesSearchClient>();
builder.Services.AddSingleton<PublicCacheService>();
builder.Services.AddHostedService<CacheRefreshHostedService>();
builder.Services.AddScoped<BfcFallbackService>();
builder.Services.AddScoped<OrderSafetyService>();
builder.Services.AddScoped<RpcProxyService>();
builder.Services.AddScoped<IProfileDirectory, SupabaseProfileDirectory>();

var supabaseUrl = FirstNonEmpty(
    builder.Configuration["Supabase:Url"],
    Environment.GetEnvironmentVariable("SUPABASE_URL"),
    "https://cweyhahqcggeeujvxbwd.supabase.co"
).TrimEnd('/');
var issuer = FirstNonEmpty(builder.Configuration["Supabase:Issuer"], $"{supabaseUrl}/auth/v1");
var audience = FirstNonEmpty(builder.Configuration["Supabase:Audience"], "authenticated");
var jwksUri = FirstNonEmpty(
    builder.Configuration["Supabase:JwksUri"],
    $"{supabaseUrl}/auth/v1/.well-known/jwks.json"
);

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.MapInboundClaims = false;
        options.RequireHttpsMetadata = !builder.Environment.IsDevelopment()
            && !builder.Environment.IsEnvironment("Testing");
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidIssuer = issuer,
            ValidateAudience = true,
            ValidAudience = audience,
            ValidateLifetime = true,
            ValidateIssuerSigningKey = true,
            RequireExpirationTime = true,
            RequireSignedTokens = true,
            ClockSkew = TimeSpan.FromSeconds(30),
            ValidAlgorithms = ["ES256", "ES384", "ES512", "RS256"],
            NameClaimType = "sub",
            RoleClaimType = "bfc_role",
        };
        options.Events = new JwtBearerEvents
        {
            OnChallenge = async context =>
            {
                context.HandleResponse();
                context.Response.StatusCode = StatusCodes.Status401Unauthorized;
                context.Response.ContentType = "application/json";
                await context.Response.WriteAsJsonAsync(
                    ApiError.Body("AUTH_REQUIRED", "authentication", "A valid signed-in session is required.")
                );
            },
            OnForbidden = async context =>
            {
                context.Response.StatusCode = StatusCodes.Status403Forbidden;
                context.Response.ContentType = "application/json";
                await context.Response.WriteAsJsonAsync(
                    ApiError.Body("FORBIDDEN", "authorization", "This account cannot perform that operation.")
                );
            },
        };

        var staticJwks = builder.Configuration["Auth:StaticJwks"];
        if (!string.IsNullOrWhiteSpace(staticJwks))
        {
            var keys = new JsonWebKeySet(staticJwks).GetSigningKeys();
            options.TokenValidationParameters.IssuerSigningKeys = keys;
        }
        else
        {
            options.Authority = issuer;
            options.MetadataAddress = $"{issuer}/.well-known/openid-configuration";
        }
    });

builder.Services.AddAuthorization();
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    options.OnRejected = async (context, token) =>
    {
        context.HttpContext.Response.Headers.RetryAfter = "15";
        context.HttpContext.Response.ContentType = "application/json";
        await context.HttpContext.Response.WriteAsJsonAsync(
            ApiError.Body(
                "RATE_LIMITED",
                "rate_limit",
                "Too many requests. Wait a few seconds and try again."
            ),
            token
        );
    };
    options.AddPolicy("public", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            RateLimitKey(context, preferUser: false),
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 120,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
            }
        )
    );
    options.AddPolicy("sensitive", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            RateLimitKey(context, preferUser: true),
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 30,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
            }
        )
    );
    // Dashboard reads and role RPCs share this bucket. The previous sensitive
    // 30/min policy was too small for admin notification polling plus merchant
    // order refresh, and every local browser tab shared one IP partition.
    options.AddPolicy("rpc", context =>
        RateLimitPartition.GetFixedWindowLimiter(
            RateLimitKey(context, preferUser: true),
            _ => new FixedWindowRateLimiterOptions
            {
                PermitLimit = 300,
                Window = TimeSpan.FromMinutes(1),
                QueueLimit = 0,
            }
        )
    );
});

var corsOrigins = builder.Configuration.GetSection("Cors:Origins").Get<string[]>()
    ?? ["http://localhost:8085", "http://127.0.0.1:8085"];
builder.Services.AddCors(options =>
{
    options.AddDefaultPolicy(policy =>
        policy.WithOrigins(corsOrigins)
            .AllowAnyHeader()
            .AllowAnyMethod()
    );
});

var cacheOptions = builder.Configuration.GetSection(CacheOptions.SectionName).Get<CacheOptions>() ?? new CacheOptions();
cacheOptions.Validate();
var sqlServer = builder.Configuration.GetConnectionString("BfcSqlServer")
    ?? "Server=.\\SQLEXPRESS;Database=BfcFallback;Trusted_Connection=True;TrustServerCertificate=True;Connect Timeout=3";
var sqlitePath = FirstNonEmpty(
    cacheOptions.SqlitePath,
    builder.Configuration["Cache:SqlitePath"],
    Path.Combine(builder.Environment.ContentRootPath, "bfc-fallback.db")
);
builder.Services.AddDbContext<BfcDbContext>(options =>
{
    if (!builder.Environment.IsEnvironment("Testing") && TryUseSqlServer(sqlServer))
    {
        options.UseSqlServer(sqlServer);
    }
    else
    {
        options.UseSqlite($"Data Source={sqlitePath}");
    }
});

var app = builder.Build();

app.UseCors();
if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}
app.UseAuthentication();
app.UseMiddleware<BfcProfileMiddleware>();
if (!app.Environment.IsEnvironment("Testing"))
{
    app.UseRateLimiter();
}
app.UseAuthorization();
app.MapControllers();
app.MapGet("/", () => Results.Redirect(app.Environment.IsDevelopment() ? "/swagger" : "/health"));

using (var scope = app.Services.CreateScope())
{
    var fallback = scope.ServiceProvider.GetRequiredService<BfcFallbackService>();
    await fallback.EnsureSeededAsync(CancellationToken.None);
}

app.Run();

static string FirstNonEmpty(params string?[] values)
{
    foreach (var value in values)
    {
        if (!string.IsNullOrWhiteSpace(value)) return value.Trim();
    }
    return "";
}

static bool TryUseSqlServer(string connectionString)
{
    try
    {
        var builder = new Microsoft.Data.SqlClient.SqlConnectionStringBuilder(connectionString);
        var database = string.IsNullOrWhiteSpace(builder.InitialCatalog)
            ? "BfcFallback"
            : builder.InitialCatalog;
        if (!database.All(ch => char.IsLetterOrDigit(ch) || ch is '_' or '-'))
        {
            return false;
        }
        builder.InitialCatalog = "master";
        using (var master = new Microsoft.Data.SqlClient.SqlConnection(builder.ConnectionString))
        {
            master.Open();
            using var command = master.CreateCommand();
            command.CommandText =
                $"IF DB_ID(N'{database}') IS NULL CREATE DATABASE [{database}];";
            command.ExecuteNonQuery();
        }
        using var connection = new Microsoft.Data.SqlClient.SqlConnection(connectionString);
        connection.Open();
        return true;
    }
    catch
    {
        return false;
    }
}

static string RateLimitKey(HttpContext context, bool preferUser)
{
    if (preferUser)
    {
        var userId = context.User.FindFirstValue(ClaimTypes.NameIdentifier)
            ?? context.User.FindFirstValue("sub");
        if (!string.IsNullOrWhiteSpace(userId)) return "user:" + userId;
    }
    return "ip:" + (context.Connection.RemoteIpAddress?.ToString() ?? "unknown");
}

public partial class Program;
