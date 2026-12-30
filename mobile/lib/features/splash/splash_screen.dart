import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/bfc_colors.dart';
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
              SafeArea(child: kIsWeb ? _webSplash(context) : _phoneSplash()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _phoneSplash() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: Column(
        children: [
          const SizedBox(height: 10),
          _brand(iconSize: 78, siteSize: 12),
          const Spacer(),
          _hero(plateSize: 184, spinnerSize: 26, tapSize: 11),
        ],
      ),
    );
  }

  Widget _webSplash(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final tablet = width >= 600 && width < 1100;
        final desktop = width >= 1100;
        final compact = width < 600;
        final short = height < 720;
        final iconSize = desktop
            ? (short ? 92.0 : 112.0)
            : tablet
            ? (short ? 80.0 : 96.0)
            : 78.0;
        final plateSize = desktop
            ? (short ? 200.0 : 260.0)
            : tablet
            ? (short ? 176.0 : 220.0)
            : (width * 0.46).clamp(156.0, 184.0);
        final maxContentWidth = desktop
            ? 520.0
            : tablet
            ? 460.0
            : width;
        final verticalPad = short ? 16.0 : 28.0;
        final gap = desktop
            ? (short ? 28.0 : 48.0)
            : tablet
            ? (short ? 22.0 : 36.0)
            : 0.0;

        if (compact) {
          return SizedBox(
            width: width,
            height: height,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 20,
                vertical: verticalPad,
              ),
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  _brand(iconSize: iconSize, siteSize: 12),
                  const Spacer(),
                  _hero(plateSize: plateSize, spinnerSize: 26, tapSize: 11),
                ],
              ),
            ),
          );
        }

        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxContentWidth,
              maxHeight: height,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tablet ? 24 : 28,
                vertical: verticalPad,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _brand(iconSize: iconSize, siteSize: tablet ? 14 : 15),
                  SizedBox(height: gap),
                  _hero(
                    plateSize: plateSize,
                    spinnerSize: tablet ? 30 : 34,
                    tapSize: tablet ? 13 : 14,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _brand({required double iconSize, required double siteSize}) {
    return FadeTransition(
      opacity: _logo,
      child: ScaleTransition(
        scale: Tween<double>(
          begin: 0.82,
          end: 1,
        ).animate(CurvedAnimation(parent: _logo, curve: Curves.easeOutBack)),
        child: Column(
          children: [
            BfcBrandMark(iconSize: iconSize, tint: BfcColors.white),
            const SizedBox(height: 6),
            Text(
              'BFCpak.com • Pakistan',
              style: TextStyle(
                color: const Color(0xD9FFFFFF),
                fontSize: siteSize,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _hero({
    required double plateSize,
    required double spinnerSize,
    required double tapSize,
  }) {
    return FadeTransition(
      opacity: _logo,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.90, end: 1).animate(_plate),
        child: Column(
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
            const SizedBox(height: 14),
            SizedBox(
              width: spinnerSize,
              height: spinnerSize,
              child: const CircularProgressIndicator(
                color: BfcColors.white,
                strokeWidth: 2.6,
              ),
            ),
            const SizedBox(height: 14),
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
