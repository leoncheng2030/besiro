import 'package:flutter/material.dart';

/// The primary Besiro app mark: a B monogram built from two connected screens.
class BesiroMark extends StatelessWidget {
  const BesiroMark({super.key, this.size = 40, this.radius});

  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _BesiroMarkPainter(radius ?? size * 236 / 1024),
      ),
    );
  }
}

class _BesiroMarkPainter extends CustomPainter {
  const _BesiroMarkPainter(this.radius);

  static const _field = Color(0xFF0B141E);
  static const _border = Color(0xFF172B39);
  static const _spine = Color(0xFFF2F8FB);
  static const _upperScreen = Color(0xFF44B1D0);
  static const _lowerScreen = Color(0xFF3DCFC1);

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 1024;
    Rect scaledRect(double left, double top, double width, double height) {
      return Rect.fromLTWH(
        left * scale,
        top * scale,
        width * scale,
        height * scale,
      );
    }

    RRect rounded(Rect rect, double cornerRadius) {
      return RRect.fromRectAndRadius(
        rect,
        Radius.circular(cornerRadius * scale),
      );
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      Paint()..color = _field,
    );
    canvas.drawRRect(
      rounded(scaledRect(56, 56, 912, 912), 228),
      Paint()
        ..color = _border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8 * scale,
    );

    canvas.drawRRect(
      rounded(scaledRect(252, 238, 112, 548), 56),
      Paint()..color = _spine,
    );

    final upper = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(rounded(scaledRect(324, 238, 404, 250), 96))
      ..addRRect(rounded(scaledRect(396, 316, 264, 94), 47));
    canvas.drawPath(upper, Paint()..color = _upperScreen);

    final lower = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(rounded(scaledRect(324, 528, 446, 258), 104))
      ..addRRect(rounded(scaledRect(396, 602, 306, 110), 55));
    canvas.drawPath(lower, Paint()..color = _lowerScreen);
  }

  @override
  bool shouldRepaint(_BesiroMarkPainter oldDelegate) =>
      oldDelegate.radius != radius;
}
