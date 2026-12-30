import 'package:flutter/material.dart';

import '../branding/bfc_brand.dart';
import '../theme/bfc_colors.dart';

class BfcClocheIcon extends StatelessWidget {
  const BfcClocheIcon({
    super.key,
    this.color = BfcColors.white,
    this.accentColor = BfcColors.gold,
    this.size = 62,
  });

  final Color color;
  final Color accentColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _ClochePainter(color: color, accentColor: accentColor),
    );
  }
}

class _ClochePainter extends CustomPainter {
  const _ClochePainter({required this.color, required this.accentColor});

  final Color color;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final fill = Paint()..color = color;
    canvas.drawCircle(Offset(w / 2, h * 0.18), w * 0.08, fill);

    final dome = Path()
      ..moveTo(w * 0.12, h * 0.65)
      ..cubicTo(w * 0.12, h * 0.25, w * 0.88, h * 0.25, w * 0.88, h * 0.65)
      ..close();
    canvas.drawPath(dome, fill);

    final shine = Path()
      ..moveTo(w * 0.28, h * 0.56)
      ..quadraticBezierTo(w * 0.34, h * 0.38, w * 0.48, h * 0.35);
    canvas.drawPath(
      shine,
      Paint()
        ..color = color.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.045
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.06, h * 0.71, w * 0.88, h * 0.10),
        Radius.circular(h * 0.05),
      ),
      fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.22, h * 0.86, w * 0.56, h * 0.07),
        Radius.circular(h * 0.035),
      ),
      Paint()..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(covariant _ClochePainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.accentColor != accentColor;
  }
}

class BfcBrandMark extends StatelessWidget {
  const BfcBrandMark({
    super.key,
    this.iconSize = 62,
    this.wordmarkSize = 54,
    this.taglineVisible = true,
    this.tint = BfcColors.white,
    this.useProvidedLogo = true,
  });

  final double iconSize;
  final double wordmarkSize;
  final bool taglineVisible;
  final Color tint;
  final bool useProvidedLogo;

  @override
  Widget build(BuildContext context) {
    if (useProvidedLogo) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BfcLogo(height: iconSize + 18, onDark: tint == BfcColors.white),
          if (taglineVisible) ...[
            const SizedBox(height: 4),
            Text(
              'Food Delivered. Smarter.',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontStyle: FontStyle.italic,
                color: tint.withValues(alpha: 0.92),
              ),
            ),
          ],
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        BfcClocheIcon(
          size: iconSize,
          color: tint,
          accentColor: tint == BfcColors.white ? BfcColors.gold : BfcColors.red,
        ),
        Text(
          'BFC',
          style: TextStyle(
            fontFamily: 'BarlowCondensed',
            fontWeight: FontWeight.w700,
            fontStyle: FontStyle.italic,
            fontSize: wordmarkSize,
            height: 1,
            letterSpacing: 2,
            color: tint,
          ),
        ),
        if (taglineVisible)
          Text(
            'Food Delivered. Smarter.',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              fontStyle: FontStyle.italic,
              color: tint.withValues(alpha: 0.92),
            ),
          ),
      ],
    );
  }
}

class BfcDoodleOverlay extends StatelessWidget {
  const BfcDoodleOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return const CustomPaint(
      painter: _DoodlePainter(),
      child: SizedBox.expand(),
    );
  }
}

class _DoodlePainter extends CustomPainter {
  const _DoodlePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = Colors.white.withValues(alpha: 0.07);
    const cols = 4;
    const rows = 6;
    final stepX = size.width / cols;
    final stepY = size.height / rows;
    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= cols; c++) {
        final x = c * stepX + (r.isEven ? 20.0 : -10.0);
        final y = r * stepY + 28.0;
        switch ((r + c) % 4) {
          case 0:
            final p = Path()
              ..moveTo(x, y - 16)
              ..lineTo(x + 22, y + 20)
              ..lineTo(x - 16, y + 18)
              ..close();
            canvas.drawPath(p, line);
          case 1:
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(x - 18, y - 8, 36, 10),
                const Radius.circular(6),
              ),
              line,
            );
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(x - 18, y + 6, 36, 8),
                const Radius.circular(4),
              ),
              line,
            );
          case 2:
            canvas.drawCircle(Offset(x, y), 16, line);
            canvas.drawCircle(Offset(x, y), 8, line);
          default:
            canvas.drawCircle(Offset(x, y), 4, fill);
            canvas.drawCircle(Offset(x + 12, y - 10), 12, line);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
