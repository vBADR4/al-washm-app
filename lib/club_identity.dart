import 'package:flutter/material.dart';

/// The orange fort motif used by Alwashm, drawn crisply at every screen width.
class ClubCastleBand extends StatelessWidget {
  const ClubCastleBand({super.key, this.height = 48});
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _CastlePainter()),
    ),
  );
}

class _CastlePainter extends CustomPainter {
  static const _ink = Color(0xFF112440);
  static const _orange = Color(0xFFFF9B43);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / 48;
    canvas.save();
    canvas.scale(scale);
    final width = size.width / scale;
    final fill = Paint()..color = _orange;
    final line = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.1
      ..strokeJoin = StrokeJoin.round;
    final wall = Path()
      ..moveTo(0, 20)
      ..lineTo(width, 20)
      ..lineTo(width, 48)
      ..lineTo(0, 48)
      ..close();
    canvas.drawPath(wall, fill);
    canvas.drawPath(wall, line);
    for (final y in [32.0, 41.0]) {
      canvas.drawLine(Offset(0, y), Offset(width, y), line);
    }
    for (double x = 0; x < width; x += 10) {
      final tooth = Path()
        ..moveTo(x, 22)
        ..lineTo(x + 5, 27)
        ..lineTo(x + 10, 22);
      canvas.drawPath(tooth, line..strokeWidth = 1.2);
    }
    line.strokeWidth = 2.1;
    for (double x = 12; x < width + 30; x += 132) {
      canvas.save();
      canvas.translate(x, 0);
      final tower = Path()
        ..moveTo(-19, 48)
        ..lineTo(-13, 10)
        ..lineTo(-12, 3)
        ..lineTo(-7, 2)
        ..lineTo(-5, 7)
        ..lineTo(0, 6)
        ..lineTo(2, 1)
        ..lineTo(7, 1)
        ..lineTo(10, 7)
        ..lineTo(14, 6)
        ..lineTo(16, 3)
        ..lineTo(20, 5)
        ..lineTo(22, 12)
        ..lineTo(28, 48)
        ..close();
      canvas.drawPath(tower, fill);
      canvas.drawPath(tower, line);
      for (final y in [16.0, 25.0, 35.0]) {
        final inset = (48 - y) * .15;
        final band = Path()
          ..moveTo(-19 + inset, y + 2)
          ..quadraticBezierTo(4, y - 3, 28 - inset, y + 2);
        canvas.drawPath(band, line);
      }
      for (double dx = -7; dx <= 14; dx += 7) {
        final window = Path()
          ..moveTo(dx, 28)
          ..lineTo(dx - 1.6, 31.5)
          ..lineTo(dx + 2, 31.5)
          ..close();
        canvas.drawPath(window, Paint()..color = _ink);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CastlePainter oldDelegate) => false;
}
