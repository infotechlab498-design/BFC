import 'package:flutter/material.dart';

/// Breakpoints for the merchant Create New Deal form.
///
/// Phones stay full screen. Tablets, laptops, and desktops open a centered
/// popup whose width and height follow the current viewport.
class DealFormLayout {
  const DealFormLayout._();

  static const phoneMaxWidth = 600.0;

  static bool isPopup(double width) => width >= phoneMaxWidth;

  static double popupWidth(double screenWidth) {
    final inset = screenWidth < 900 ? 32.0 : 48.0;
    final available = screenWidth - (inset * 2);
    final cap = screenWidth < 900
        ? 560.0
        : screenWidth < 1200
        ? 640.0
        : 720.0;
    if (available < 320) return screenWidth;
    return available < cap ? available : cap;
  }

  static double popupHeight(double screenHeight) {
    final available = screenHeight - 32;
    if (available < 360) return screenHeight;
    return available;
  }
}

class DealPopupFrame extends StatelessWidget {
  const DealPopupFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    if (!DealFormLayout.isPopup(size.width)) return child;

    final width = DealFormLayout.popupWidth(size.width);
    final height = DealFormLayout.popupHeight(size.height);
    return Material(
      type: MaterialType.transparency,
      child: ColoredBox(
        color: const Color(0xB8F8FAFC),
        child: SafeArea(
          child: Center(
            child: SizedBox(
              width: width,
              height: height,
              child: Material(
                color: Colors.white,
                elevation: 18,
                shadowColor: const Color(0x330F172A),
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
