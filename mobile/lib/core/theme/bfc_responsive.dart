import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Central width/height breakpoints for BFC layouts.
///
/// Compact phone: below 360.
/// Standard phone: 360–599.
/// Large phone / small tablet: 600–839.
/// Tablet: 840–1199.
/// Large screens: 1200 and above.
enum BfcBreakpoint { compact, phone, largePhone, tablet, desktop }

class BfcResponsive {
  const BfcResponsive({
    required this.width,
    required this.height,
    required this.breakpoint,
    required this.productGridColumns,
    required this.categoryGridColumns,
    required this.horizontalPadding,
    required this.gridSpacing,
    required this.useNavigationRail,
    required this.useMerchantRail,
    required this.useTwoPane,
    required this.isCompactWidth,
    required this.isTabletOrLarger,
    required this.isLandscape,
    required this.isShort,
    required this.offerStripHeight,
    required this.recommendedStripHeight,
    required this.dealStripHeight,
    required this.dialogMaxWidth,
    this.contentMaxWidth,
  });

  static const compactMax = 360.0;
  static const phoneMax = 600.0;
  static const largePhoneMax = 840.0;
  static const tabletMax = 1200.0;
  static const shortHeight = 500.0;
  static const railMinHeight = 520.0;
  static const merchantRailMinHeight = 600.0;

  final double width;
  final double height;
  final BfcBreakpoint breakpoint;
  final int productGridColumns;
  final int categoryGridColumns;
  final double horizontalPadding;
  final double gridSpacing;
  final bool useNavigationRail;
  final bool useMerchantRail;
  final bool useTwoPane;
  final bool isCompactWidth;
  final bool isTabletOrLarger;
  final bool isLandscape;
  final bool isShort;
  final double offerStripHeight;
  final double recommendedStripHeight;
  final double dealStripHeight;
  final double dialogMaxWidth;
  final double? contentMaxWidth;

  bool get isPhone =>
      breakpoint == BfcBreakpoint.compact || breakpoint == BfcBreakpoint.phone;

  factory BfcResponsive.fromContext(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return BfcResponsive.of(size.width, height: size.height);
  }

  /// Width-only callers stay compatible. Height defaults to a tall viewport so
  /// older `of(width)` sites keep the previous rail/grid decisions.
  factory BfcResponsive.of(double width, {double height = 800}) {
    final breakpoint = _breakpointFor(width);
    final isLandscape = width > height;
    final isShort = height < shortHeight;
    final compact = width < compactMax;
    final useRail = width >= phoneMax && height >= railMinHeight;
    final useMerchantRail =
        width >= largePhoneMax && height >= merchantRailMinHeight;
    // Two panes only on a tablet or larger screen that also has enough height.
    // Landscape phones stay on the original stacked layouts.
    final useTwoPane = width >= 900 && height >= 640;

    final productColumns = width < 360
        ? 2
        : width < 460
        ? 2
        : width < 600
        ? 3
        : width < 900
        ? 3
        : 4;

    final categoryColumns = width < 600 ? 2 : 4;

    final padding = switch (breakpoint) {
      BfcBreakpoint.compact => 10.0,
      BfcBreakpoint.phone => width < 400 ? 12.0 : 14.0,
      BfcBreakpoint.largePhone => 20.0,
      BfcBreakpoint.tablet => 24.0,
      BfcBreakpoint.desktop => 28.0,
    };

    final spacing = switch (breakpoint) {
      BfcBreakpoint.compact => 8.0,
      BfcBreakpoint.phone => 10.0,
      _ => 16.0,
    };

    final maxContent = width < phoneMax
        ? null
        : width < 900
        ? 860.0
        : 1120.0;

    final offerHeight = isShort ? 208.0 : 268.0;
    final recommendedHeight = isShort ? 200.0 : 268.0;
    final dealHeight = isShort ? 128.0 : 156.0;
    final dialogWidth = math.min(420.0, math.max(240.0, width - 32));

    return BfcResponsive(
      width: width,
      height: height,
      breakpoint: breakpoint,
      productGridColumns: productColumns,
      categoryGridColumns: categoryColumns,
      horizontalPadding: padding,
      gridSpacing: spacing,
      useNavigationRail: useRail,
      useMerchantRail: useMerchantRail,
      useTwoPane: useTwoPane,
      isCompactWidth: compact,
      isTabletOrLarger: width >= phoneMax,
      isLandscape: isLandscape,
      isShort: isShort,
      offerStripHeight: offerHeight,
      recommendedStripHeight: recommendedHeight,
      dealStripHeight: dealHeight,
      dialogMaxWidth: dialogWidth,
      contentMaxWidth: maxContent,
    );
  }

  static BfcBreakpoint _breakpointFor(double width) {
    if (width < compactMax) return BfcBreakpoint.compact;
    if (width < phoneMax) return BfcBreakpoint.phone;
    if (width < largePhoneMax) return BfcBreakpoint.largePhone;
    if (width < tabletMax) return BfcBreakpoint.tablet;
    return BfcBreakpoint.desktop;
  }

  static double clampDialogWidth(BuildContext context, double preferred) {
    final width = MediaQuery.sizeOf(context).width;
    return math.min(preferred, math.max(240.0, width - 32));
  }
}
