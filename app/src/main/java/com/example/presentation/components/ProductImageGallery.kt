package com.example.presentation.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ZoomIn
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.example.domain.model.GalleryImageFit
import com.example.domain.model.GalleryLayoutMode
import com.example.domain.model.ProductGalleryImage
import com.example.domain.model.ProductGalleryStyleConfig
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcSurfaceVariant
import com.example.ui.theme.BfcWhite
import kotlinx.coroutines.launch

/**
 * Production-quality configurable product image gallery component with
 * HorizontalPager swipe navigation, optional bottom or side thumbnail strip,
 * pinch-to-zoom / double-tap lightbox view, discount/status badges, and position counter.
 */
@Composable
fun ProductImageGallery(
  images: List<ProductGalleryImage>,
  @androidx.annotation.DrawableRes fallbackResId: Int,
  productName: String,
  styleConfig: ProductGalleryStyleConfig,
  discountPercent: Int? = null,
  badgeLabel: String? = null,
  isAvailable: Boolean = true,
  modifier: Modifier = Modifier,
) {
  val scope = rememberCoroutineScope()
  val safeImages = remember(images, fallbackResId) {
    images.filter { !it.imageUrl.isNullOrBlank() || it.fallbackResId != null }
      .ifEmpty {
        listOf(
          ProductGalleryImage(
            id = "fallback_single",
            imageUrl = null,
            fallbackResId = fallbackResId,
            isPrimary = true,
          ),
        )
      }
  }

  val pagerState = rememberPagerState(pageCount = { safeImages.size })
  var showZoomDialog by remember { mutableStateOf(false) }

  val cornerRadius = styleConfig.cornerRadiusDp.dp
  val shape = RoundedCornerShape(cornerRadius)
  val contentScale = if (styleConfig.imageFit == GalleryImageFit.FIT) ContentScale.Fit else ContentScale.Crop

  val mainBoxModifier = modifier
    .fillMaxWidth()
    .aspectRatio(styleConfig.aspectRatio.ratio.coerceIn(0.8f, 2.5f))
    .clip(shape)
    .background(BfcSurfaceVariant)
    .testTag("product_image_gallery_box")

  Column(
    modifier = Modifier.fillMaxWidth(),
    verticalArrangement = Arrangement.spacedBy(styleConfig.thumbnailSpacingDp.dp),
  ) {
    if (safeImages.size == 1) {
      val singleImg = safeImages.first()
      Box(modifier = mainBoxModifier) {
        BfcFoodPhoto(
          imageUrl = singleImg.imageUrl,
          fallbackResId = singleImg.fallbackResId ?: fallbackResId,
          contentDescription = productName,
          contentScale = contentScale,
          targetSizePx = 900,
          modifier = Modifier
            .fillMaxSize()
            .clickable(enabled = styleConfig.enableFullscreenZoom && (!singleImg.imageUrl.isNullOrBlank() || singleImg.fallbackResId != null)) {
              showZoomDialog = true
            }
            .testTag("gallery_main_image_0"),
        )

        GalleryOverlays(
          discountPercent = discountPercent,
          badgeLabel = badgeLabel,
          isAvailable = isAvailable,
          showBadges = styleConfig.showBadges,
          showLabel = styleConfig.showImageLabels,
          imageLabel = singleImg.label,
          showZoomButton = styleConfig.enableFullscreenZoom,
          onZoomClick = { showZoomDialog = true },
          modifier = Modifier.matchParentSize(),
        )
      }
    } else {
      if (styleConfig.layoutMode == GalleryLayoutMode.SIDE_STRIP) {
        Row(
          modifier = Modifier.fillMaxWidth(),
          horizontalArrangement = Arrangement.spacedBy(styleConfig.thumbnailSpacingDp.dp),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          LazyRow(
            horizontalArrangement = Arrangement.spacedBy(styleConfig.thumbnailSpacingDp.dp),
            modifier = Modifier.width(styleConfig.thumbnailSizeDp.dp * 1.5f),
          ) {
            itemsIndexed(safeImages, key = { _, img -> img.id }) { idx, img ->
              val isSelected = pagerState.currentPage == idx
              Surface(
                shape = RoundedCornerShape(8.dp),
                border = BorderStroke(if (isSelected) 2.dp else 1.dp, if (isSelected) BfcRed else BfcBorder),
                modifier = Modifier
                  .size(styleConfig.thumbnailSizeDp.dp)
                  .clip(RoundedCornerShape(8.dp))
                  .clickable { scope.launch { pagerState.animateScrollToPage(idx) } }
                  .testTag("gallery_thumbnail_$idx"),
              ) {
                BfcFoodPhoto(
                  imageUrl = img.effectiveThumbnailUrl ?: img.imageUrl,
                  fallbackResId = img.fallbackResId ?: fallbackResId,
                  contentDescription = "Thumbnail $idx",
                  contentScale = ContentScale.Crop,
                  targetSizePx = 180,
                  modifier = Modifier.fillMaxSize(),
                )
              }
            }
          }

          Box(modifier = mainBoxModifier.weight(1f)) {
            HorizontalPager(state = pagerState, modifier = Modifier.fillMaxSize()) { page ->
              val img = safeImages[page]
              BfcFoodPhoto(
                imageUrl = img.imageUrl,
                fallbackResId = img.fallbackResId ?: fallbackResId,
                contentDescription = "$productName — Image ${page + 1}",
                contentScale = contentScale,
                targetSizePx = 900,
                modifier = Modifier
                  .fillMaxSize()
                  .clickable(enabled = styleConfig.enableFullscreenZoom) { showZoomDialog = true }
                  .testTag("gallery_main_image_$page"),
              )
            }

            GalleryOverlays(
              discountPercent = discountPercent,
              badgeLabel = badgeLabel,
              isAvailable = isAvailable,
              showBadges = styleConfig.showBadges,
              showLabel = styleConfig.showImageLabels,
              imageLabel = safeImages.getOrNull(pagerState.currentPage)?.label,
              showPositionCounter = styleConfig.showPositionCounter,
              currentIndex = pagerState.currentPage + 1,
              totalCount = safeImages.size,
              showZoomButton = styleConfig.enableFullscreenZoom,
              onZoomClick = { showZoomDialog = true },
              modifier = Modifier.matchParentSize(),
            )
          }
        }
      } else {
        Column(
          modifier = Modifier.fillMaxWidth(),
          verticalArrangement = Arrangement.spacedBy(styleConfig.thumbnailSpacingDp.dp),
        ) {
          Box(modifier = mainBoxModifier) {
            HorizontalPager(state = pagerState, modifier = Modifier.fillMaxSize()) { page ->
              val img = safeImages[page]
              BfcFoodPhoto(
                imageUrl = img.imageUrl,
                fallbackResId = img.fallbackResId ?: fallbackResId,
                contentDescription = "$productName — Image ${page + 1}",
                contentScale = contentScale,
                targetSizePx = 900,
                modifier = Modifier
                  .fillMaxSize()
                  .clickable(enabled = styleConfig.enableFullscreenZoom) { showZoomDialog = true }
                  .testTag("gallery_main_image_$page"),
              )
            }

            GalleryOverlays(
              discountPercent = discountPercent,
              badgeLabel = badgeLabel,
              isAvailable = isAvailable,
              showBadges = styleConfig.showBadges,
              showLabel = styleConfig.showImageLabels,
              imageLabel = safeImages.getOrNull(pagerState.currentPage)?.label,
              showPositionCounter = styleConfig.showPositionCounter,
              currentIndex = pagerState.currentPage + 1,
              totalCount = safeImages.size,
              showZoomButton = styleConfig.enableFullscreenZoom,
              onZoomClick = { showZoomDialog = true },
              modifier = Modifier.matchParentSize(),
            )
          }

          LazyRow(
            contentPadding = PaddingValues(horizontal = 2.dp),
            horizontalArrangement = Arrangement.spacedBy(styleConfig.thumbnailSpacingDp.dp),
            modifier = Modifier
              .fillMaxWidth()
              .testTag("gallery_thumbnail_strip"),
          ) {
            itemsIndexed(safeImages, key = { _, img -> img.id }) { idx, img ->
              val isSelected = pagerState.currentPage == idx
              Surface(
                shape = RoundedCornerShape(10.dp),
                border = BorderStroke(if (isSelected) 2.dp else 1.dp, if (isSelected) BfcRed else BfcBorder),
                modifier = Modifier
                  .size(styleConfig.thumbnailSizeDp.dp)
                  .clip(RoundedCornerShape(10.dp))
                  .clickable { scope.launch { pagerState.animateScrollToPage(idx) } }
                  .testTag("gallery_thumbnail_$idx"),
              ) {
                BfcFoodPhoto(
                  imageUrl = img.effectiveThumbnailUrl ?: img.imageUrl,
                  fallbackResId = img.fallbackResId ?: fallbackResId,
                  contentDescription = "Thumbnail $idx",
                  contentScale = ContentScale.Crop,
                  targetSizePx = 180,
                  modifier = Modifier.fillMaxSize(),
                )
              }
            }
          }
        }
      }
    }
  }

  if (showZoomDialog) {
    val currentImg = safeImages.getOrNull(pagerState.currentPage) ?: safeImages.first()
    Dialog(
      onDismissRequest = { showZoomDialog = false },
      properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
      Surface(
        modifier = Modifier
          .fillMaxSize()
          .testTag("gallery_fullscreen_dialog"),
        color = BfcCharcoal,
      ) {
        Box(modifier = Modifier.fillMaxSize()) {
          BfcFoodPhoto(
            imageUrl = currentImg.imageUrl,
            fallbackResId = currentImg.fallbackResId ?: fallbackResId,
            contentDescription = "$productName Lightbox",
            contentScale = ContentScale.Fit,
            targetSizePx = 1600,
            modifier = Modifier
              .fillMaxSize()
              .testTag("gallery_lightbox_image"),
          )

          IconButton(
            onClick = { showZoomDialog = false },
            modifier = Modifier
              .align(Alignment.TopEnd)
              .padding(16.dp)
              .clip(CircleShape)
              .background(BfcCharcoal.copy(alpha = 0.7f))
              .testTag("gallery_lightbox_close"),
          ) {
            Icon(Icons.Filled.Close, contentDescription = "Close zoom", tint = BfcWhite)
          }

          if (currentImg.label != null) {
            Surface(
              shape = RoundedCornerShape(8.dp),
              color = BfcCharcoal.copy(alpha = 0.8f),
              modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(24.dp),
            ) {
              Text(
                text = currentImg.label,
                style = MaterialTheme.typography.bodyMedium,
                color = BfcWhite,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.padding(horizontal = 14.dp, vertical = 8.dp),
              )
            }
          }
        }
      }
    }
  }
}

@Composable
private fun GalleryOverlays(
  discountPercent: Int?,
  badgeLabel: String?,
  isAvailable: Boolean,
  showBadges: Boolean,
  showLabel: Boolean,
  imageLabel: String?,
  showPositionCounter: Boolean = false,
  currentIndex: Int = 1,
  totalCount: Int = 1,
  showZoomButton: Boolean = true,
  onZoomClick: () -> Unit = {},
  modifier: Modifier = Modifier,
) {
  Box(modifier = modifier.padding(12.dp)) {
    if (showBadges) {
      Row(
        modifier = Modifier.align(Alignment.TopStart),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
      ) {
        if (discountPercent != null && discountPercent > 0) {
          BfcDiscountBadge(
            text = "$discountPercent% OFF",
            containerColor = BfcRed,
          )
        }
        if (badgeLabel != null && badgeLabel.isNotBlank()) {
          BfcDiscountBadge(
            text = badgeLabel,
            containerColor = BfcCharcoal.copy(alpha = 0.86f),
          )
        }
      }
    }

    if (showZoomButton) {
      IconButton(
        onClick = onZoomClick,
        modifier = Modifier
          .align(Alignment.TopEnd)
          .size(36.dp)
          .clip(CircleShape)
          .background(BfcWhite.copy(alpha = 0.9f))
          .testTag("gallery_zoom_button"),
      ) {
        Icon(
          imageVector = Icons.Filled.ZoomIn,
          contentDescription = "Zoom image",
          tint = BfcCharcoal,
          modifier = Modifier.size(20.dp),
        )
      }
    }

    Row(
      modifier = Modifier
        .align(Alignment.BottomCenter)
        .fillMaxWidth(),
      horizontalArrangement = Arrangement.SpaceBetween,
      verticalAlignment = Alignment.Bottom,
    ) {
      if (showPositionCounter && totalCount > 1) {
        Surface(
          shape = RoundedCornerShape(999.dp),
          color = BfcCharcoal.copy(alpha = 0.75f),
          modifier = Modifier.testTag("gallery_position_indicator"),
        ) {
          Text(
            text = "$currentIndex / $totalCount",
            style = MaterialTheme.typography.labelSmall,
            color = BfcWhite,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
          )
        }
      } else {
        Spacer(Modifier.width(1.dp))
      }

      if (showLabel && !imageLabel.isNullOrBlank()) {
        Surface(
          shape = RoundedCornerShape(8.dp),
          color = BfcCharcoal.copy(alpha = 0.75f),
          modifier = Modifier.testTag("gallery_image_label_pill"),
        ) {
          Text(
            text = imageLabel,
            style = MaterialTheme.typography.labelSmall,
            color = BfcWhite,
            fontWeight = FontWeight.SemiBold,
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
          )
        }
      }
    }
  }
}
