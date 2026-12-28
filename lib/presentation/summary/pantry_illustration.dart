import 'package:despensa_semanal/presentation/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

final class PantryIllustration extends StatelessWidget {
  const PantryIllustration({super.key, this.size = 118});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: 'Ilustración de una canasta con productos de despensa',
      child: ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size * 0.92,
          child: const CustomPaint(painter: _PantryPainter()),
        ),
      ),
    );
  }
}

final class _PantryPainter extends CustomPainter {
  const _PantryPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 120, size.height / 110);

    canvas.drawCircle(
      const Offset(60, 54),
      50,
      Paint()..color = const Color(0xFFE4EEE4),
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(60, 101), width: 82, height: 8),
      Paint()..color = const Color(0x22174D3C),
    );

    final handle = Paint()
      ..color = const Color(0xFF7D3A22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final handlePath = Path()
      ..moveTo(27, 62)
      ..cubicTo(30, 26, 90, 26, 93, 62);
    canvas.drawPath(handlePath, handle);

    final tortillaPaint = Paint()..color = const Color(0xFFF2E2B8);
    final tortillaLine = Paint()
      ..color = AppColors.ochre
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (var index = 0; index < 4; index++) {
      final rect = Rect.fromCenter(
        center: Offset(37, 60 - index * 4.2),
        width: 34 - index * 0.8,
        height: 10,
      );
      canvas.drawOval(rect, tortillaPaint);
      canvas.drawOval(rect, tortillaLine);
    }

    canvas.save();
    canvas.translate(70, 48);
    canvas.rotate(-0.22);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 26, height: 34),
      Paint()..color = const Color(0xFF3B745B),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: 18, height: 25),
      Paint()..color = const Color(0xFFE9D8A6),
    );
    canvas.drawCircle(Offset.zero, 5.5, Paint()..color = AppColors.clay);
    canvas.restore();

    canvas.drawCircle(
      const Offset(91, 61),
      10,
      Paint()..color = const Color(0xFFC4593B),
    );
    canvas.drawCircle(
      const Offset(88, 58),
      3.2,
      Paint()..color = const Color(0x55FFF6E8),
    );
    final leafPaint = Paint()..color = AppColors.deepGreen;
    final leaves = Path()
      ..moveTo(91, 52)
      ..lineTo(86, 47)
      ..lineTo(91, 49)
      ..lineTo(95, 45)
      ..lineTo(94, 51)
      ..lineTo(98, 52)
      ..close();
    canvas.drawPath(leaves, leafPaint);
    canvas.drawLine(
      const Offset(91, 52),
      const Offset(91, 44),
      Paint()
        ..color = AppColors.deepGreen
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );

    final basket = Path()
      ..moveTo(23, 64)
      ..lineTo(97, 64)
      ..lineTo(86, 95)
      ..quadraticBezierTo(60, 101, 34, 95)
      ..close();
    canvas.drawPath(basket, Paint()..color = AppColors.terracotta);

    canvas.save();
    canvas.clipPath(basket);
    final weave = Paint()
      ..color = const Color(0x55FFF1DF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7;
    for (var x = 29.0; x <= 94; x += 11) {
      canvas.drawLine(Offset(x, 66), Offset(x - 6, 99), weave);
    }
    for (var y = 74.0; y <= 94; y += 8) {
      canvas.drawLine(Offset(20, y), Offset(100, y - 2), weave);
    }
    canvas.restore();

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(19, 57, 82, 12),
        const Radius.circular(6),
      ),
      Paint()..color = const Color(0xFF8E3F25),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(23, 58, 74, 4),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0x66FFF1DF),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PantryPainter oldDelegate) => false;
}
