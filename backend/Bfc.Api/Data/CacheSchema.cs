using Microsoft.EntityFrameworkCore;

namespace Bfc.Api.Data;

public static class CacheSchema
{
    public const string MigrationId = "20261230223000_C2AddCacheSchema";

    public static async Task ApplyAdditiveAsync(BfcDbContext db, CancellationToken cancellationToken)
    {
        if (db.Database.IsSqlite())
        {
            await db.Database.EnsureCreatedAsync(cancellationToken);
            return;
        }

        await db.Database.ExecuteSqlRawAsync(
            """
            IF OBJECT_ID(N'dbo.CacheDocuments', N'U') IS NULL
            BEGIN
                CREATE TABLE dbo.CacheDocuments (
                    CacheKey nvarchar(200) NOT NULL,
                    DocumentType nvarchar(40) NOT NULL,
                    PayloadJson nvarchar(max) NOT NULL,
                    Source nvarchar(40) NOT NULL,
                    FetchedAtUtc datetime2 NOT NULL,
                    FreshUntilUtc datetime2 NOT NULL,
                    StaleUntilUtc datetime2 NOT NULL,
                    Version bigint NOT NULL,
                    ContentHash nvarchar(64) NOT NULL,
                    UpdatedAtUtc datetime2 NOT NULL,
                    CONSTRAINT PK_CacheDocuments PRIMARY KEY (CacheKey)
                );
            END
            """,
            cancellationToken
        );
        await db.Database.ExecuteSqlRawAsync(
            """
            IF OBJECT_ID(N'dbo.CacheSyncRuns', N'U') IS NULL
            BEGIN
                CREATE TABLE dbo.CacheSyncRuns (
                    Id bigint IDENTITY(1,1) NOT NULL,
                    CacheKey nvarchar(200) NOT NULL,
                    [Trigger] nvarchar(40) NOT NULL,
                    StartedAtUtc datetime2 NOT NULL,
                    CompletedAtUtc datetime2 NULL,
                    DurationMs int NOT NULL,
                    Outcome nvarchar(40) NOT NULL,
                    Message nvarchar(400) NOT NULL,
                    VersionAfter bigint NULL,
                    CONSTRAINT PK_CacheSyncRuns PRIMARY KEY (Id)
                );
            END
            """,
            cancellationToken
        );
        await db.Database.ExecuteSqlRawAsync(
            """
            IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_CacheDocuments_DocumentType' AND object_id = OBJECT_ID(N'dbo.CacheDocuments'))
                CREATE INDEX IX_CacheDocuments_DocumentType ON dbo.CacheDocuments (DocumentType);
            IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_CacheDocuments_FreshUntilUtc' AND object_id = OBJECT_ID(N'dbo.CacheDocuments'))
                CREATE INDEX IX_CacheDocuments_FreshUntilUtc ON dbo.CacheDocuments (FreshUntilUtc);
            IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_CacheDocuments_DocumentType_FetchedAtUtc' AND object_id = OBJECT_ID(N'dbo.CacheDocuments'))
                CREATE INDEX IX_CacheDocuments_DocumentType_FetchedAtUtc ON dbo.CacheDocuments (DocumentType, FetchedAtUtc);
            IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_CacheSyncRuns_StartedAtUtc' AND object_id = OBJECT_ID(N'dbo.CacheSyncRuns'))
                CREATE INDEX IX_CacheSyncRuns_StartedAtUtc ON dbo.CacheSyncRuns (StartedAtUtc);
            IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_CacheSyncRuns_CacheKey_StartedAtUtc' AND object_id = OBJECT_ID(N'dbo.CacheSyncRuns'))
                CREATE INDEX IX_CacheSyncRuns_CacheKey_StartedAtUtc ON dbo.CacheSyncRuns (CacheKey, StartedAtUtc);
            """,
            cancellationToken
        );
        await db.Database.ExecuteSqlRawAsync(
            """
            IF OBJECT_ID(N'dbo.__EFMigrationsHistory', N'U') IS NULL
            BEGIN
                CREATE TABLE dbo.__EFMigrationsHistory (
                    MigrationId nvarchar(150) NOT NULL,
                    ProductVersion nvarchar(32) NOT NULL,
                    CONSTRAINT PK___EFMigrationsHistory PRIMARY KEY (MigrationId)
                );
            END
            IF NOT EXISTS (SELECT 1 FROM dbo.__EFMigrationsHistory WHERE MigrationId = N'20261230223000_C2AddCacheSchema')
                INSERT INTO dbo.__EFMigrationsHistory (MigrationId, ProductVersion)
                VALUES (N'20261230223000_C2AddCacheSchema', N'10.0.1');
            """,
            cancellationToken
        );
    }
}
