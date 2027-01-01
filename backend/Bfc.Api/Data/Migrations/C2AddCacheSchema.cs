using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Bfc.Api.Data.Migrations;

[DbContext(typeof(BfcDbContext))]
[Migration("20261230223000_C2AddCacheSchema")]
public partial class C2AddCacheSchema : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        // Existing CatalogCache, PaymentAccounts, SupportContacts and Orders
        // are preserved. This migration only adds cache tables and indexes.
        migrationBuilder.Sql(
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
            """
        );
        migrationBuilder.Sql(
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
            """
        );
        migrationBuilder.Sql(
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
            """
        );
    }

    protected override void Down(MigrationBuilder migrationBuilder)
    {
        // Down is intentionally empty. C2 does not drop cache or existing tables.
    }
}
