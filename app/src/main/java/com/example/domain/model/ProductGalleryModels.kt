package com.example.domain.model

import androidx.annotation.DrawableRes
import androidx.compose.runtime.Immutable

@Immutable
data class ProductGalleryImage(
  val id: String,
  val imageUrl: String? = null,
  @DrawableRes val fallbackResId: Int? = null,
  val thumbnailUrl: String? = null,
  val storageObjectPath: String? = null,
  val label: String? = null,
  val isPrimary: Boolean = false,
  val sortOrder: Int = 0,
) {
  val effectiveThumbnailUrl: String?
    get() = thumbnailUrl?.takeIf { it.isNotBlank() } ?: imageUrl?.takeIf { it.isNotBlank() }
}

enum class GalleryAspectRatio(val wireKey: String, val label: String, val ratio: Float) {
  SQUARE("SQUARE", "1:1 Square", 1f),
  FIVE_FOUR("FIVE_FOUR", "5:4 Studio", 1.25f),
  FOUR_THREE("FOUR_THREE", "4:3 Balanced", 4f / 3f),
  SIXTEEN_TEN("SIXTEEN_TEN", "16:10 Cinema", 1.6f);

  companion object {
    fun fromWire(value: String?): GalleryAspectRatio =
      entries.firstOrNull { it.wireKey.equals(value?.trim(), ignoreCase = true) } ?: FIVE_FOUR
  }
}

enum class GalleryLayoutMode(val wireKey: String, val label: String) {
  BOTTOM_STRIP("BOTTOM_STRIP", "Thumbnails Below"),
  SIDE_STRIP("SIDE_STRIP", "Thumbnails Beside");

  companion object {
    fun fromWire(value: String?): GalleryLayoutMode =
      entries.firstOrNull { it.wireKey.equals(value?.trim(), ignoreCase = true) } ?: BOTTOM_STRIP
  }
}

enum class GalleryImageFit(val wireKey: String, val label: String) {
  CROP("CROP", "Fill & Crop"),
  FIT("FIT", "Fit Entire Dish");

  companion object {
    fun fromWire(value: String?): GalleryImageFit =
      entries.firstOrNull { it.wireKey.equals(value?.trim(), ignoreCase = true) } ?: CROP
  }
}

@Immutable
data class ProductGalleryStyleConfig(
  val aspectRatio: GalleryAspectRatio = GalleryAspectRatio.FIVE_FOUR,
  val cornerRadiusDp: Int = 20,
  val layoutMode: GalleryLayoutMode = GalleryLayoutMode.BOTTOM_STRIP,
  val thumbnailSizeDp: Int = 56,
  val thumbnailSpacingDp: Int = 8,
  val maxImagesPerProduct: Int = 6,
  val imageFit: GalleryImageFit = GalleryImageFit.CROP,
  val showBadges: Boolean = true,
  val showImageLabels: Boolean = true,
  val showPositionCounter: Boolean = true,
  val enableFullscreenZoom: Boolean = true,
  val sameCategoryMaxItems: Int = 3,
)

@Immutable
data class CategoryRelationshipRule(
  val id: String,
  val sourceCategoryId: CategoryId,
  val relatedCategoryId: CategoryId,
  val relatedCategoryName: String = relatedCategoryId.title,
  val displayOrder: Int = 0,
  val isEnabled: Boolean = true,
  val maxProductsToDisplay: Int = 3,
  val sectionTitleOverride: String? = null,
  val displayImageUrl: String? = null,
)

@Immutable
data class RelatedCategorySection(
  val key: String,
  val title: String,
  val categoryId: CategoryId,
  val displayImageUrl: String? = null,
  val products: List<Product>,
)

/**
 * Pure deterministic selector for Product Details related-category scrollers.
 * Preserves customer-safe visibility rules, prevents duplicates across sections,
 * limits each section to 2-3 products, and omits empty sections.
 */
object RelatedProductsSelector {

  fun buildSections(
    currentProduct: Product,
    allProducts: List<Product>,
    relationships: List<CategoryRelationshipRule>,
    sameCategoryLimit: Int = 3,
  ): List<RelatedCategorySection> {
    val cohort = currentProduct.merchantCohortKey?.takeIf { it.isNotBlank() }

    val eligible = allProducts.filter { candidate ->
      candidate.id != currentProduct.id &&
        candidate.isAvailable &&
        candidate.isCatalogVisible &&
        candidate.startingPricePkr >= 0
    }

    if (eligible.isEmpty()) return emptyList()

    fun List<Product>.rankForCohortAndQuality(): List<Product> = sortedWith(
      compareByDescending<Product> { cohort != null && it.merchantCohortKey == cohort }
        .thenByDescending { it.hasApprovedMerchantInArea }
        .thenByDescending { it.isBestSeller }
        .thenByDescending { it.isPopular }
        .thenByDescending { it.isRecommended }
        .thenByDescending { it.rating },
    )

    val seenProductIds = mutableSetOf(currentProduct.id)
    val sections = mutableListOf<RelatedCategorySection>()
    val cappedSameLimit = sameCategoryLimit.coerceIn(2, 3)

    // 1. Same category products first ("Explore More from <Category>")
    val sameCategoryProducts = eligible
      .filter { it.categoryId == currentProduct.categoryId }
      .rankForCohortAndQuality()
      .take(cappedSameLimit)

    if (sameCategoryProducts.isNotEmpty()) {
      sameCategoryProducts.forEach { seenProductIds += it.id }
      sections += RelatedCategorySection(
        key = "same_${currentProduct.categoryId.name}",
        title = "Explore More from ${currentProduct.categoryId.title}",
        categoryId = currentProduct.categoryId,
        products = sameCategoryProducts,
      )
    }

    // 2. Super Admin configured related categories for source category (in displayOrder)
    val activeRules = relationships
      .filter { it.sourceCategoryId == currentProduct.categoryId && it.isEnabled && it.relatedCategoryId != currentProduct.categoryId }
      .sortedBy { it.displayOrder }

    for (rule in activeRules) {
      val limit = rule.maxProductsToDisplay.coerceIn(2, 3)
      val relatedItems = eligible
        .filter { it.categoryId == rule.relatedCategoryId && it.id !in seenProductIds }
        .rankForCohortAndQuality()
        .take(limit)

      if (relatedItems.isNotEmpty()) {
        relatedItems.forEach { seenProductIds += it.id }
        val heading = rule.sectionTitleOverride
          ?.trim()
          ?.takeIf { it.isNotBlank() }
          ?: "You May Also Like — ${rule.relatedCategoryName.ifBlank { rule.relatedCategoryId.title }}"
        sections += RelatedCategorySection(
          key = "rel_${rule.id}_${rule.relatedCategoryId.name}",
          title = heading,
          categoryId = rule.relatedCategoryId,
          displayImageUrl = rule.displayImageUrl,
          products = relatedItems,
        )
      }
    }

    return sections
  }
}
