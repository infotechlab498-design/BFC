import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/bfc_responsive.dart';

/// Centers page content and caps width on large screens.
class BfcPageConstraint extends StatelessWidget {
  const BfcPageConstraint({super.key, required this.child, this.maxWidth});

  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final resp = BfcResponsive.fromContext(context);
    final cap = maxWidth ?? resp.contentMaxWidth;
    if (cap == null) return child;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: cap),
        child: child,
      ),
    );
  }
}

/// Stacks children on compact viewports and places them side by side when the
/// available width can support two panes.
class BfcAdaptiveSplit extends StatelessWidget {
  const BfcAdaptiveSplit({
    super.key,
    required this.primary,
    required this.secondary,
    this.primaryFlex = 3,
    this.secondaryFlex = 2,
    this.spacing = 16,
    this.forceColumn = false,
  });

  final Widget primary;
  final Widget secondary;
  final int primaryFlex;
  final int secondaryFlex;
  final double spacing;
  final bool forceColumn;

  @override
  Widget build(BuildContext context) {
    final resp = BfcResponsive.fromContext(context);
    if (forceColumn || !resp.useTwoPane) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          primary,
          SizedBox(height: spacing),
          secondary,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: primaryFlex, child: primary),
        SizedBox(width: spacing),
        Expanded(flex: secondaryFlex, child: secondary),
      ],
    );
  }
}

/// Scrollable form body that keeps fields reachable above the keyboard.
class BfcKeyboardScroll extends StatelessWidget {
  const BfcKeyboardScroll({
    super.key,
    required this.child,
    this.padding,
    this.controller,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context);
    final resolved =
        (padding ?? EdgeInsets.zero).add(EdgeInsets.only(bottom: insets.bottom));
    return SingleChildScrollView(
      controller: controller,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: resolved,
      child: child,
    );
  }
}

double bfcDialogWidth(BuildContext context, double preferred) {
  return BfcResponsive.clampDialogWidth(context, preferred);
}

double bfcSplashPlateSize({
  required double width,
  required double height,
}) {
  final short = height < 520;
  if (short) {
    return math.min(width * 0.34, height * 0.36).clamp(88.0, 140.0);
  }
  if (width >= 1100) return 240;
  if (width >= 600) return 200;
  return 184;
}
