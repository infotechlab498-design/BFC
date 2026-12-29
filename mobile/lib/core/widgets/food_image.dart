import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../theme/bfc_colors.dart';
import '../utils/formatters.dart';

class FoodImage extends StatelessWidget {
  const FoodImage({
    super.key,
    required this.visualKind,
    this.imageUrl,
    this.fit = BoxFit.cover,
  });

  final String visualKind;
  final String? imageUrl;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final fallback = Image.asset(
      visualAssetPath(visualKind),
      fit: fit,
      errorBuilder: (_, _, _) => const ColoredBox(color: BfcColors.redSoft),
    );
    final url = imageUrl?.trim();
    if (url == null || url.isEmpty) return fallback;
    if (url.startsWith('assets/')) {
      return Image.asset(url, fit: fit, errorBuilder: (_, _, _) => fallback);
    }
    return CachedNetworkImage(
      imageUrl: url,
      fit: fit,
      placeholder: (_, _) => fallback,
      errorWidget: (_, _, _) => fallback,
    );
  }
}
