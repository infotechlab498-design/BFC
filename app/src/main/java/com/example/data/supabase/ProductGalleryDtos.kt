package com.example.data.supabase

import androidx.annotation.DrawableRes
import androidx.compose.runtime.Immutable
import com.example.domain.model.CategoryId
import com.example.domain.model.CategoryRelationshipRule
import com.example.domain.model.GalleryAspectRatio
import com.example.domain.model.GalleryImageFit
import com.example.domain.model.GalleryLayoutMode
import com.example.domain.model.ProductGalleryImage
import com.example.domain.model.ProductGalleryStyleConfig
import com.squareup.moshi.Json

@Immutable
data class ProductGalleryImageDto(
  val id: String = "",
  @Json(name = "product_id") val productId: String = "",
  @Json(name = "image_url") val imageUrl: String = "",
  @Json(name = "thumbnail_url") val thumbnailUrl: String? = null,
  @Json(name = "storage_object_path") val storageObjectPath: String? = null,
  val label: String? = null,
  @Json(name = "is_primary") val isPrimary: Boolean = false,
  @Json(name = "sort_order") val sortOrder: Int = 0,
  @Json(name = "is_active") val isActive: Boolean = true,
) {
  fun toDomain(@DrawableRes fallbackResId: Int? = null): ProductGalleryImage =
    ProductGalleryImage(
      id = id.ifBlank { imageUrl },
      imageUrl = imageUrl.trim().takeIf { it.isNotBlank() },
      fallbackResId = fallbackResId,
      thumbnailUrl = thumbnailUrl?.trim()?.takeIf { it.isNotBlank() },
      storageObjectPath = storageObjectPath?.trim()?.takeIf { it.isNotBlank() },
      label = label?.trim()?.takeIf { it.isNotBlank() },
      isPrimary = isPrimary,
      sortOrder = sortOrder,
    )
}

data class ProductGalleryStyleConfigDto(
  @Json(name = "featured_aspect_ratio") val featuredAspectRatio: String = "FIVE_FOUR",
  @Json(name = "corner_radius_dp") val cornerRadiusDp: Int = 20,
  @Json(name = "gallery_layout") val galleryLayout: String = "BOTTOM_STRIP",
  @Json(name = "thumbnail_size_dp") val thumbnailSizeDp: Int = 56,
  @Json(name = "thumbnail_spacing_dp") val thumbnailSpacingDp: Int = 8,
  @Json(name = "max_images_per_product") val maxImagesPerProduct: Int = 6,
  @Json(name = "image_fit") val imageFit: String = "CROP",
  @Json(name = "show_badges") val showBadges: Boolean = true,
  @Json(name = "show_image_labels") val showImageLabels: Boolean = true,
  @Json(name = "show_position_counter") val showPositionCounter: Boolean = true,
  @Json(name = "enable_fullscreen_zoom") val enableFullscreenZoom: Boolean = true,
  @Json(name = "same_category_max_items") val sameCategoryMaxItems: Int = 3,
) {
  fun toDomain(): ProductGalleryStyleConfig = ProductGalleryStyleConfig(
    aspectRatio = GalleryAspectRatio.fromWire(featuredAspectRatio),
    cornerRadiusDp = cornerRadiusDp.coerceIn(0, 32),
    layoutMode = GalleryLayoutMode.fromWire(galleryLayout),
    thumbnailSizeDp = thumbnailSizeDp.coerceIn(40, 88),
    thumbnailSpacingDp = thumbnailSpacingDp.coerceIn(4, 16),
    maxImagesPerProduct = maxImagesPerProduct.coerceIn(1, 12),
    imageFit = GalleryImageFit.fromWire(imageFit),
    showBadges = showBadges,
    showImageLabels = showImageLabels,
    showPositionCounter = showPositionCounter,
    enableFullscreenZoom = enableFullscreenZoom,
    sameCategoryMaxItems = sameCategoryMaxItems.coerceIn(2, 3),
  )

  fun toJsonString(): String =
    """{"featured_aspect_ratio":"$featuredAspectRatio","corner_radius_dp":${cornerRadiusDp.coerceIn(0, 32)},"gallery_layout":"$galleryLayout","thumbnail_size_dp":${thumbnailSizeDp.coerceIn(40, 88)},"thumbnail_spacing_dp":${thumbnailSpacingDp.coerceIn(4, 16)},"max_images_per_product":${maxImagesPerProduct.coerceIn(1, 12)},"image_fit":"$imageFit","show_badges":$showBadges,"show_image_labels":$showImageLabels,"show_position_counter":$showPositionCounter,"enable_fullscreen_zoom":$enableFullscreenZoom,"same_category_max_items":${sameCategoryMaxItems.coerceIn(2, 3)}}"""
}

fun ProductGalleryStyleConfig.toDto(): ProductGalleryStyleConfigDto = ProductGalleryStyleConfigDto(
  featuredAspectRatio = aspectRatio.wireKey,
  cornerRadiusDp = cornerRadiusDp,
  galleryLayout = layoutMode.wireKey,
  thumbnailSizeDp = thumbnailSizeDp,
  thumbnailSpacingDp = thumbnailSpacingDp,
  maxImagesPerProduct = maxImagesPerProduct,
  imageFit = imageFit.wireKey,
  showBadges = showBadges,
  showImageLabels = showImageLabels,
  showPositionCounter = showPositionCounter,
  enableFullscreenZoom = enableFullscreenZoom,
  sameCategoryMaxItems = sameCategoryMaxItems,
)

@Immutable
data class CategoryRelationshipDto(
  val id: String = "",
  @Json(name = "source_category_id") val sourceCategoryId: String = "",
  @Json(name = "source_category_name") val sourceCategoryName: String = "",
  @Json(name = "related_category_id") val relatedCategoryId: String = "",
  @Json(name = "related_category_name") val relatedCategoryName: String = "",
  @Json(name = "display_order") val displayOrder: Int = 0,
  @Json(name = "is_enabled") val isEnabled: Boolean = true,
  @Json(name = "max_products_to_display") val maxProductsToDisplay: Int = 3,
  @Json(name = "section_title_override") val sectionTitleOverride: String? = null,
  @Json(name = "display_image_url") val displayImageUrl: String? = null,
) {
  fun toDomainOrNull(): CategoryRelationshipRule? {
    val src = CategoryId.entries.firstOrNull { it.name.equals(sourceCategoryId, ignoreCase = true) } ?: return null
    val rel = CategoryId.entries.firstOrNull { it.name.equals(relatedCategoryId, ignoreCase = true) } ?: return null
    return CategoryRelationshipRule(
      id = id.ifBlank { "${src.name}_${rel.name}" },
      sourceCategoryId = src,
      relatedCategoryId = rel,
      relatedCategoryName = relatedCategoryName.ifBlank { rel.title },
      displayOrder = displayOrder,
      isEnabled = isEnabled,
      maxProductsToDisplay = maxProductsToDisplay.coerceIn(2, 3),
      sectionTitleOverride = sectionTitleOverride?.trim()?.takeIf { it.isNotBlank() },
      displayImageUrl = displayImageUrl?.trim()?.takeIf { it.isNotBlank() },
    )
  }
}

data class PublicProductExperienceConfigDto(
  @Json(name = "gallery_config") val galleryConfig: ProductGalleryStyleConfigDto = ProductGalleryStyleConfigDto(),
  @Json(name = "category_relationships") val categoryRelationships: List<CategoryRelationshipDto> = emptyList(),
)

data class RpcProductIdRequest(
  @Json(name = "p_product_id") val productId: String,
)

data class GalleryImageWriteEntryDto(
  val id: String? = null,
  @Json(name = "image_url") val imageUrl: String,
  @Json(name = "thumbnail_url") val thumbnailUrl: String? = null,
  @Json(name = "storage_object_path") val storageObjectPath: String? = null,
  val label: String? = null,
  @Json(name = "is_primary") val isPrimary: Boolean = false,
  @Json(name = "sort_order") val sortOrder: Int = 0,
)

data class RpcAdminSaveProductGalleryRequest(
  @Json(name = "p_product_id") val productId: String,
  @Json(name = "p_images") val images: List<GalleryImageWriteEntryDto>,
  @Json(name = "p_reason") val reason: String = "Admin product gallery update",
)

data class RpcAdminUpsertCategoryRelationshipRequest(
  @Json(name = "p_id") val id: String? = null,
  @Json(name = "p_source_category_id") val sourceCategoryId: String,
  @Json(name = "p_related_category_id") val relatedCategoryId: String,
  @Json(name = "p_display_order") val displayOrder: Int = 0,
  @Json(name = "p_is_enabled") val isEnabled: Boolean = true,
  @Json(name = "p_max_products_to_display") val maxProductsToDisplay: Int = 3,
  @Json(name = "p_section_title_override") val sectionTitleOverride: String? = null,
  @Json(name = "p_display_image_url") val displayImageUrl: String? = null,
  @Json(name = "p_reason") val reason: String = "Admin category relationship update",
)

data class RpcAdminDeleteCategoryRelationshipRequest(
  @Json(name = "p_id") val id: String,
  @Json(name = "p_reason") val reason: String = "Removed category relationship",
)

data class RpcAdminReorderCategoryRelationshipsRequest(
  @Json(name = "p_source_category_id") val sourceCategoryId: String,
  @Json(name = "p_ordered_ids") val orderedIds: List<String>,
  @Json(name = "p_reason") val reason: String = "Reordered related categories",
)
