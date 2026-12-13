import 'package:material_ui/material_ui.dart';

import '../../l10n/lesson_zh.dart';
import '../../ui/studio.dart';

class Solids extends StatelessWidget {
  const Solids({super.key});

  @override
  Widget build(BuildContext context) => const Panel(
    color: Color(0xfffff9df),
    child: Column(
      children: [
        AspectRatio(
          aspectRatio: 2,
          child: CustomPaint(painter: _SolidsPainter()),
        ),
        gap8,
        Text(LessonZh.solidCaption, style: caption),
      ],
    ),
  );
}

class _SolidsPainter extends CustomPainter {
  const _SolidsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 320);
    final outline = Paint()
      ..color = ink
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    void face(List<Offset> points, Color color) {
      final path = Path()..addPolygon(points, true);
      canvas.drawPath(path, Paint()..color = color);
      canvas.drawPath(path, outline);
    }

    const front = Color(0xffc7f7ed);
    const side = Color(0xff99e0d7);
    const a = Offset(12, 140), b = Offset(97, 140), c = Offset(135, 106);
    const lift = Offset(0, 88);
    face([a, b, b - lift, a - lift], front);
    face([b, c, c - lift, b - lift], side);
    face([a - lift, b - lift, c - lift, const Offset(50, 18)], Colors.white);

    const top = Offset(246, 18), corner = Offset(272, 140);
    face([const Offset(176, 140), corner, top], front);
    face([corner, const Offset(310, 106), top], side);
  }

  @override
  bool shouldRepaint(_SolidsPainter oldDelegate) => false;
}
