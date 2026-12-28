package com.example.ui.theme

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * Mirrors the Flutter BfcBreakpoints / BfcResponsive utility:
 * - SmallPhone:    320 - 359 dp
 * - StandardPhone: 360 - 399 dp
 * - LargePhone:    400 - 599 dp
 * - Tablet:        600 - 899 dp
 * - LargeTablet:   900+ dp
 */
enum class BfcDeviceClass {
  SMALL_PHONE,
  STANDARD_PHONE,
  LARGE_PHONE,
  TABLET,
  LARGE_TABLET,
}

@Immutable
data class BfcResponsiveSpec(
  val width: Dp,
  val deviceClass: BfcDeviceClass,
  val productGridColumns: Int,
  val categoryGridColumns: Int,
  val offerGridColumns: Int,
  val horizontalPadding: Dp,
  val gridSpacing: Dp,
  val contentMaxWidth: Dp,
  val useNavigationRail: Boolean,
  val isCompactWidth: Boolean,
  val isTabletOrLarger: Boolean,
)

fun computeResponsiveSpec(availableWidth: Dp): BfcResponsiveSpec {
  val deviceClass = when {
    availableWidth < 360.dp -> BfcDeviceClass.SMALL_PHONE
    availableWidth < 400.dp -> BfcDeviceClass.STANDARD_PHONE
    availableWidth < 600.dp -> BfcDeviceClass.LARGE_PHONE
    availableWidth < 900.dp -> BfcDeviceClass.TABLET
    else -> BfcDeviceClass.LARGE_TABLET
  }
  return when (deviceClass) {
    BfcDeviceClass.SMALL_PHONE -> BfcResponsiveSpec(
      width = availableWidth,
      deviceClass = deviceClass,
      productGridColumns = 2,
      categoryGridColumns = 3,
      offerGridColumns = 1,
      horizontalPadding = 10.dp,
      gridSpacing = 8.dp,
      contentMaxWidth = Dp.Unspecified,
      useNavigationRail = false,
      isCompactWidth = true,
      isTabletOrLarger = false,
    )
    BfcDeviceClass.STANDARD_PHONE -> BfcResponsiveSpec(
      width = availableWidth,
      deviceClass = deviceClass,
      productGridColumns = 2,
      categoryGridColumns = 4,
      offerGridColumns = 1,
      horizontalPadding = 12.dp,
      gridSpacing = 10.dp,
      contentMaxWidth = Dp.Unspecified,
      useNavigationRail = false,
      isCompactWidth = false,
      isTabletOrLarger = false,
    )
    BfcDeviceClass.LARGE_PHONE -> BfcResponsiveSpec(
      width = availableWidth,
      deviceClass = deviceClass,
      productGridColumns = if (availableWidth >= 460.dp) 3 else 2,
      categoryGridColumns = 4,
      offerGridColumns = 1,
      horizontalPadding = 14.dp,
      gridSpacing = 10.dp,
      contentMaxWidth = Dp.Unspecified,
      useNavigationRail = false,
      isCompactWidth = false,
      isTabletOrLarger = false,
    )
    BfcDeviceClass.TABLET -> BfcResponsiveSpec(
      width = availableWidth,
      deviceClass = deviceClass,
      productGridColumns = 3,
      categoryGridColumns = 4,
      offerGridColumns = 2,
      horizontalPadding = 24.dp,
      gridSpacing = 16.dp,
      contentMaxWidth = 860.dp,
      useNavigationRail = true,
      isCompactWidth = false,
      isTabletOrLarger = true,
    )
    BfcDeviceClass.LARGE_TABLET -> BfcResponsiveSpec(
      width = availableWidth,
      deviceClass = deviceClass,
      productGridColumns = 4,
      categoryGridColumns = 4,
      offerGridColumns = 2,
      horizontalPadding = 28.dp,
      gridSpacing = 16.dp,
      contentMaxWidth = 1120.dp,
      useNavigationRail = true,
      isCompactWidth = false,
      isTabletOrLarger = true,
    )
  }
}

val LocalBfcResponsive = staticCompositionLocalOf {
  computeResponsiveSpec(390.dp)
}

@Composable
fun currentResponsive(): BfcResponsiveSpec = LocalBfcResponsive.current
