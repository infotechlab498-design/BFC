import 'package:flutter/material.dart';

class BfcBrand {
  const BfcBrand._();

  static const String logo = 'assets/branding/bfc_logo.png';
  static const String logoOnDark = 'assets/branding/bfc_logo_on_dark.png';
  static const String appIcon = 'assets/branding/bfc_app_icon.png';
}

class BfcLogo extends StatelessWidget {
  const BfcLogo({super.key, this.height = 72, this.onDark = false});

  final double height;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      onDark ? BfcBrand.logoOnDark : BfcBrand.logo,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      semanticLabel: 'BFC',
    );
  }
}
