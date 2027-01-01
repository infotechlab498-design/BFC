using Microsoft.EntityFrameworkCore;

namespace Bfc.Api.Data;

public sealed class BfcDbContext(DbContextOptions<BfcDbContext> options) : DbContext(options)
{
    public DbSet<CatalogCacheRow> CatalogCache => Set<CatalogCacheRow>();
    public DbSet<PaymentAccountRow> PaymentAccounts => Set<PaymentAccountRow>();
    public DbSet<FallbackOrderRow> Orders => Set<FallbackOrderRow>();
    public DbSet<SupportContactRow> SupportContacts => Set<SupportContactRow>();
    public DbSet<CacheDocumentRow> CacheDocuments => Set<CacheDocumentRow>();
    public DbSet<CacheSyncRunRow> CacheSyncRuns => Set<CacheSyncRunRow>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        modelBuilder.Entity<CatalogCacheRow>().ToTable("CatalogCache").HasKey(row => row.Id);
        modelBuilder.Entity<CatalogCacheRow>().Property(row => row.Id).ValueGeneratedNever();
        modelBuilder.Entity<PaymentAccountRow>().ToTable("PaymentAccounts").HasKey(row => row.ProviderId);
        modelBuilder.Entity<FallbackOrderRow>().ToTable("Orders").HasKey(row => row.Id);
        modelBuilder.Entity<SupportContactRow>().ToTable("SupportContacts").HasKey(row => row.Id);
        modelBuilder.Entity<SupportContactRow>().Property(row => row.Id).ValueGeneratedNever();

        modelBuilder.Entity<CacheDocumentRow>().ToTable("CacheDocuments").HasKey(row => row.CacheKey);
        modelBuilder.Entity<CacheDocumentRow>().Property(row => row.CacheKey).HasMaxLength(200);
        modelBuilder.Entity<CacheDocumentRow>().Property(row => row.DocumentType).HasMaxLength(40);
        modelBuilder.Entity<CacheDocumentRow>().Property(row => row.Source).HasMaxLength(40);
        modelBuilder.Entity<CacheDocumentRow>().Property(row => row.ContentHash).HasMaxLength(64);
        modelBuilder.Entity<CacheDocumentRow>().HasIndex(row => row.DocumentType);
        modelBuilder.Entity<CacheDocumentRow>().HasIndex(row => row.FreshUntilUtc);
        modelBuilder.Entity<CacheDocumentRow>().HasIndex(row => new { row.DocumentType, row.FetchedAtUtc });

        modelBuilder.Entity<CacheSyncRunRow>().ToTable("CacheSyncRuns").HasKey(row => row.Id);
        modelBuilder.Entity<CacheSyncRunRow>().Property(row => row.Id).ValueGeneratedOnAdd();
        modelBuilder.Entity<CacheSyncRunRow>().Property(row => row.CacheKey).HasMaxLength(200);
        modelBuilder.Entity<CacheSyncRunRow>().Property(row => row.Trigger).HasColumnName("Trigger").HasMaxLength(40);
        modelBuilder.Entity<CacheSyncRunRow>().Property(row => row.Outcome).HasMaxLength(40);
        modelBuilder.Entity<CacheSyncRunRow>().Property(row => row.Message).HasMaxLength(400);
        modelBuilder.Entity<CacheSyncRunRow>().HasIndex(row => row.StartedAtUtc);
        modelBuilder.Entity<CacheSyncRunRow>().HasIndex(row => new { row.CacheKey, row.StartedAtUtc });
    }
}
