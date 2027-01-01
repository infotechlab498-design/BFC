import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/widgets/bfc_adaptive.dart';
import '../../core/widgets/bfc_food_art.dart';
import '../../core/widgets/food_image.dart';
import '../../state/app_controller.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  Timer? _timer;
  late final AnimationController _logo = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final AnimationController _plate = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    _logo.forward();
    _plate.forward();
    _timer = Timer(const Duration(milliseconds: 1520), _finish);
  }

  void _finish() {
    if (!mounted) return;
    ref.read(appControllerProvider.notifier).finishSplash();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _logo.dispose();
    _plate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: _finish,
      child: SizedBox.expand(
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [BfcColors.redBright, BfcColors.red, BfcColors.redDark],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const BfcDoodleOverlay(),
              SafeArea(child: _adaptiveSplash()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _adaptiveSplash() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final short = height < 520;
        final wide = width >= 600;
        final desktop = width >= 1100;
        final iconSize = short
            ? 52.0
            : desktop
            ? 104.0
            : wide
            ? 88.0
            : 78.0;
        final plateSize = bfcSplashPlateSize(width: width, height: height);
        final spinnerSize = short ? 22.0 : (wide ? 30.0 : 26.0);
        final tapSize = short ? 11.0 : (wide ? 13.0 : 11.0);
        final verticalPad = short ? 8.0 : 20.0;
        final maxContentWidth = desktop
            ? 520.0
            : wide
            ? 460.0
            : width;

        final content = Padding(
          padding: EdgeInsets.symmetric(horizontal: 20, vertical: verticalPad),
          child: Column(
            mainAxisAlignment: short
                ? MainAxisAlignment.center
                : MainAxisAlignment.spaceBetween,
            children: [
              _brand(iconSize: iconSize),
              if (short) SizedBox(height: short ? 12 : 24),
              _hero(
                plateSize: plateSize,
                spinnerSize: spinnerSize,
                tapSize: tapSize,
                compact: short,
              ),
            ],
          ),
        );

        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxContentWidth,
              minHeight: height,
              maxHeight: height,
            ),
            child: short
                ? SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: height),
                      child: content,
                    ),
                  )
                : SizedBox(width: width, height: height, child: content),
          ),
        );
      },
    );
  }

  Widget _brand({required double iconSize}) {
    return FadeTransition(
      opacity: _logo,
      child: ScaleTransition(
        scale: Tween<double>(
          begin: 0.82,
          end: 1,
        ).animate(CurvedAnimation(parent: _logo, curve: Curves.easeOutBack)),
        child: BfcBrandMark(iconSize: iconSize, tint: BfcColors.white),
      ),
    );
  }

  Widget _hero({
    required double plateSize,
    required double spinnerSize,
    required double tapSize,
    required bool compact,
  }) {
    return FadeTransition(
      opacity: _logo,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.90, end: 1).animate(_plate),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: plateSize,
              height: plateSize,
              decoration: BoxDecoration(
                color: BfcColors.white,
                shape: BoxShape.circle,
                border: Border.all(
                  color: BfcColors.white.withValues(alpha: 0.35),
                  width: 4,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 18,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: const FoodImage(visualKind: 'PIZZA_TIKKA'),
            ),
            SizedBox(height: compact ? 8 : 14),
            SizedBox(
              width: spinnerSize,
              height: spinnerSize,
              child: const CircularProgressIndicator(
                color: BfcColors.white,
                strokeWidth: 2.6,
              ),
            ),
            SizedBox(height: compact ? 8 : 14),
            Text(
              'Tap to continue',
              style: TextStyle(
                color: BfcColors.white.withValues(alpha: 0.72),
                fontSize: tapSize,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
