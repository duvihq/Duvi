import 'package:material_ui/material_ui.dart';

import '../../l10n/lesson_zh.dart';
import '../../ui/studio.dart';

class Diagram extends StatelessWidget {
  const Diagram({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    image: true,
    label: LessonZh.diagram,
    child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xfffff7de),
        borderRadius: BorderRadius.circular(18),
      ),
      alignment: Alignment.center,
      child: const AspectRatio(
        aspectRatio: 320 / 182,
        child: CustomPaint(painter: _Triangle()),
      ),
    ),
  );
}

class _Triangle extends CustomPainter {
  const _Triangle();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 320, size.height / 182);
    final pen = Paint()
      ..color = const Color(0xfff2eacf)
      ..strokeWidth = .7;
    for (var i = 0.0; i < 320; i += 18) {
      canvas.drawLine(Offset(i, 0), Offset(i, 182), pen);
      if (i < 182) canvas.drawLine(Offset(0, i), Offset(320, i), pen);
    }
    const a = Offset(102.67, 42.22),
        b = Offset(36, 142),
        c = Offset(276, 142),
        d = Offset(126, 142),
        m = Offset(156, 142);
    final shape = Path()..addPolygon([a, b, c], true);
    canvas.drawPath(shape, Paint()..color = const Color(0xccfffefa));
    canvas.drawPath(
      Path()..addPolygon([a, b, d], true),
      Paint()..color = const Color(0x6064ebcb),
    );
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = ink
        ..strokeJoin = StrokeJoin.round,
    );
    pen
      ..strokeWidth = 2
      ..color = violet;
    for (var i = 0; i < 14; i++) {
      canvas.drawLine(
        Offset.lerp(a, m, i / 14)!,
        Offset.lerp(a, m, (i + .54) / 14)!,
        pen,
      );
    }
    canvas.drawLine(
      a,
      d,
      pen
        ..color = teal
        ..strokeWidth = 3,
    );
    canvas.drawArc(
      Rect.fromCircle(center: a, radius: 24),
      .523,
      1.637,
      false,
      Paint()
        ..color = teal
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    for (final (p, label, x, y, color) in [
      (a, 'A', -7, -26, ink),
      (b, 'B', -15, 2, ink),
      (c, 'C', 4, 2, ink),
      (d, 'D', -7, 5, teal),
      (m, 'M', -6, 5, violet),
      (a, '3', -52, 25, ink),
      (a, '5', 95, 24, ink),
    ]) {
      if (label != '3' && label != '5') {
        canvas.drawCircle(p, 3.4, pen..color = color);
      }
      (TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: 'Duvi Sans',
            fontSize: 16,
            fontWeight: FontWeight.w700,
            fontStyle: FontStyle.italic,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout()).paint(canvas, p + Offset(x.toDouble(), y.toDouble()));
    }
  }

  @override
  bool shouldRepaint(_Triangle oldDelegate) => false;
}
