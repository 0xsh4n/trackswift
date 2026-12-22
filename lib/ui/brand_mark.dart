// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32});
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'TrackSwift',
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _MarkPainter()),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 108, size.height / 108);
    final paint = Paint()..color = const Color(0xff123b35);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, 108, 108),
        const Radius.circular(24),
      ),
      paint,
    );
    void shape(List<Offset> points, Color color) {
      final path = Path()..addPolygon(points, true);
      canvas.drawPath(path, paint..color = color);
    }

    shape(const [
      Offset(24, 33),
      Offset(84, 33),
      Offset(77, 44),
      Offset(61, 44),
      Offset(49, 76),
      Offset(36, 76),
      Offset(48, 44),
      Offset(18, 44),
    ], Colors.white);
    shape(const [
      Offset(70, 48),
      Offset(82, 48),
      Offset(65, 66),
      Offset(73, 66),
      Offset(51, 85),
      Offset(59, 62),
      Offset(51, 62),
    ], const Color(0xff65e6b4));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MarkPainter oldDelegate) => false;
}
