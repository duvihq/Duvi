import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import 'l10n/planner_zh.dart';
import 'planner_models.dart';

class ConceptAnimationPlayer extends StatefulWidget {
  const ConceptAnimationPlayer({
    super.key,
    required this.kind,
    this.initialStep = 0,
    this.onStepChanged,
  });

  final ConceptAnimationKind kind;
  final int initialStep;
  final ValueChanged<int>? onStepChanged;

  @override
  State<ConceptAnimationPlayer> createState() => _ConceptAnimationPlayerState();
}

class _ConceptAnimationPlayerState extends State<ConceptAnimationPlayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  )..addListener(_handleTick);
  int _lastReportedStep = 0;

  @override
  void initState() {
    super.initState();
    _jumpToStep(widget.initialStep);
  }

  @override
  void didUpdateWidget(covariant ConceptAnimationPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind ||
        oldWidget.initialStep != widget.initialStep) {
      _controller.stop();
      _jumpToStep(widget.initialStep);
    }
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_handleTick)
      ..dispose();
    super.dispose();
  }

  void _handleTick() {
    final step = _stepIndex;
    if (step != _lastReportedStep) {
      _lastReportedStep = step;
      widget.onStepChanged?.call(step);
    }
  }

  int get _stepIndex => (_controller.value * 4).floor().clamp(0, 3);

  void _jumpToStep(int step) {
    final clamped = step.clamp(0, 3);
    _lastReportedStep = clamped;
    _controller.value = (clamped + 0.15) / 4;
  }

  void _togglePlay(bool reduceMotion) {
    if (reduceMotion) {
      final next = (_stepIndex + 1) % 4;
      setState(() => _jumpToStep(next));
      widget.onStepChanged?.call(next);
      return;
    }
    if (_controller.isAnimating) {
      setState(() => _controller.stop());
    } else {
      setState(() => _controller.repeat());
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion && _controller.isAnimating) {
      _controller.stop();
    }
    final steps = PlannerZh.animationSteps(widget.kind);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final step = _stepIndex;
        final playing = _controller.isAnimating;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              container: true,
              image: true,
              label: '${PlannerZh.animationTitle(widget.kind)} · ${steps[step]}',
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xfff4f8ff),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: edge),
                ),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: CustomPaint(
                    painter: _ConceptCanvasPainter(
                      kind: widget.kind,
                      progress: _controller.value,
                      step: step,
                    ),
                  ),
                ),
              ),
            ),
            gap16,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xffe7f6f4),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    PlannerZh.animationStepLabel(step, steps.length),
                    style: caption.copyWith(
                      color: teal,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(steps[step], style: body),
                ],
              ),
            ),
            gap8,
            Slider(
              value: _controller.value,
              onChanged: (v) {
                _controller.stop();
                setState(() => _controller.value = v);
                widget.onStepChanged?.call(_stepIndex);
              },
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => _togglePlay(reduceMotion),
                  icon: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
                  label: Text(
                    playing
                        ? PlannerZh.pauseAnimation
                        : PlannerZh.playAnimation,
                  ),
                ),
                OutlinedButton(
                  onPressed: step > 0
                      ? () {
                          _controller.stop();
                          setState(() => _jumpToStep(step - 1));
                          widget.onStepChanged?.call(step - 1);
                        }
                      : null,
                  child: const Text(PlannerZh.prevStep),
                ),
                OutlinedButton(
                  onPressed: step < steps.length - 1
                      ? () {
                          _controller.stop();
                          setState(() => _jumpToStep(step + 1));
                          widget.onStepChanged?.call(step + 1);
                        }
                      : null,
                  child: const Text(PlannerZh.nextStep),
                ),
              ],
            ),
            if (reduceMotion) ...[
              gap8,
              const Text(PlannerZh.reduceMotionNote, style: caption),
            ],
          ],
        );
      },
    );
  }
}

class _ConceptCanvasPainter extends CustomPainter {
  const _ConceptCanvasPainter({
    required this.kind,
    required this.progress,
    required this.step,
  });

  final ConceptAnimationKind kind;
  final double progress;
  final int step;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 320, size.height / 180);
    _drawGrid(canvas);
    switch (kind) {
      case ConceptAnimationKind.vectors:
        _drawVectors(canvas);
      case ConceptAnimationKind.polynomials:
        _drawPolynomials(canvas);
      case ConceptAnimationKind.angleBisector:
        _drawBisector(canvas);
    }
  }

  void _drawGrid(Canvas canvas) {
    final pen = Paint()
      ..color = const Color(0xffe5ecfb)
      ..strokeWidth = 0.8;
    for (var x = 0.0; x <= 320; x += 20) {
      canvas.drawLine(Offset(x, 0), Offset(x, 180), pen);
    }
    for (var y = 0.0; y <= 180; y += 20) {
      canvas.drawLine(Offset(0, y), Offset(320, y), pen);
    }
  }

  void _drawVectors(Canvas canvas) {
    final localT = ((progress * 4) - step).clamp(0.0, 1.0);
    const origin = Offset(60, 140);
    const vecA = Offset(110, -20);
    final angle = step == 3 ? -math.pi / 3 - localT * 0.45 : -math.pi / 3;
    final vecB = Offset(82 * math.cos(angle), 82 * math.sin(angle));
    final tipA = origin + vecA;
    final tipB = origin + vecB;
    final tipSum = tipA + vecB;

    _drawArrow(canvas, origin, tipA, ink, 'a');
    _drawArrow(canvas, origin, tipB, violet, 'b');

    if (step >= 1) {
      final slide = step == 1 ? localT : 1.0;
      final shiftedStart = Offset.lerp(origin, tipA, slide)!;
      final shiftedEnd = shiftedStart + vecB;
      _drawArrow(
        canvas,
        shiftedStart,
        shiftedEnd,
        violet.withValues(alpha: 0.55),
        '',
      );
      if (slide > 0.7 || step >= 2) {
        _drawArrow(canvas, origin, tipSum, teal, 'a+b');
      }
    }

    if (step >= 2) {
      final projPaint = Paint()
        ..color = sun
        ..strokeWidth = 2.4;
      canvas.drawLine(origin, Offset(tipSum.dx, origin.dy), projPaint);
      canvas.drawLine(
        Offset(tipSum.dx, origin.dy),
        tipSum,
        projPaint..color = const Color(0xff0f9d8c),
      );
      _paintText(canvas, 'x', Offset(tipSum.dx - 16, origin.dy + 4), ink);
      _paintText(canvas, 'y', Offset(tipSum.dx + 6, (origin.dy + tipSum.dy) / 2), teal);
    }
  }

  void _drawPolynomials(Canvas canvas) {
    final localT = ((progress * 4) - step).clamp(0.0, 1.0);
    const xSize = 72.0;
    const aSize = 44.0;
    const bSize = 32.0;
    const topLeft = Offset(72, 32);
    final split = step == 0 ? 0.0 : (step == 1 ? localT * 8 : 8.0);

    _drawRect(
      canvas,
      Rect.fromLTWH(topLeft.dx, topLeft.dy, xSize, xSize),
      const Color(0xffd7f8ef),
      'x²',
    );
    _drawRect(
      canvas,
      Rect.fromLTWH(topLeft.dx + xSize + split, topLeft.dy, aSize, xSize),
      const Color(0xffe8e7ff),
      'ax',
    );
    _drawRect(
      canvas,
      Rect.fromLTWH(topLeft.dx, topLeft.dy + xSize + split, xSize, bSize),
      const Color(0xfffff2c6),
      'bx',
    );
    _drawRect(
      canvas,
      Rect.fromLTWH(
        topLeft.dx + xSize + split,
        topLeft.dy + xSize + split,
        aSize,
        bSize,
      ),
      const Color(0xffcfe8ff),
      'ab',
    );

    if (step >= 2) {
      _paintText(canvas, '(x+a)(x+b)', const Offset(206, 56), teal);
      if (step == 3) {
        final strike = Paint()
          ..color = const Color(0xffb42318)
          ..strokeWidth = 2.2;
        canvas.drawLine(
          const Offset(208, 92),
          Offset(208 + 56 * localT, 82),
          strike,
        );
        _paintText(canvas, 'x ≠ -a', const Offset(208, 108), violet);
      }
    }
  }

  void _drawBisector(Canvas canvas) {
    final localT = ((progress * 4) - step).clamp(0.0, 1.0);
    const a = Offset(104, 34);
    const b = Offset(42, 144);
    const c = Offset(272, 144);
    const d = Offset(128, 144);
    const m = Offset(157, 144);

    final tri = Path()..addPolygon([a, b, c], true);
    canvas.drawPath(tri, Paint()..color = const Color(0xccffffff));
    canvas.drawPath(
      tri,
      Paint()
        ..color = ink
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke,
    );

    final medianEnd = step == 0 ? Offset.lerp(a, m, localT)! : m;
    canvas.drawLine(
      a,
      medianEnd,
      Paint()
        ..color = violet
        ..strokeWidth = 2.2,
    );
    _paintText(canvas, 'M', m + const Offset(-5, 6), violet);

    if (step >= 1) {
      final bisectorEnd = step == 1 ? Offset.lerp(a, d, localT)! : d;
      canvas.drawLine(
        a,
        bisectorEnd,
        Paint()
          ..color = teal
          ..strokeWidth = 3,
      );
      _paintText(canvas, 'D', d + const Offset(-5, 6), teal);
    }

    if (step >= 2) {
      _paintText(canvas, 'BD : DC = 3 : 5', const Offset(172, 52), teal);
    }
    _paintText(canvas, 'A', a + const Offset(-6, -20), ink);
    _paintText(canvas, 'B', b + const Offset(-14, 4), ink);
    _paintText(canvas, 'C', c + const Offset(4, 4), ink);
  }

  void _drawRect(Canvas canvas, Rect rect, Color fill, String label) {
    canvas.drawRect(rect, Paint()..color = fill);
    canvas.drawRect(
      rect,
      Paint()
        ..color = ink
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke,
    );
    _paintText(
      canvas,
      label,
      rect.center - Offset(label.length * 4.5, 9),
      ink,
    );
  }

  void _drawArrow(
    Canvas canvas,
    Offset start,
    Offset end,
    Color color,
    String label,
  ) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(start, end, paint);
    final angle = math.atan2(end.dy - start.dy, end.dx - start.dx);
    const head = 8.0;
    canvas.drawLine(
      end,
      end - Offset(head * math.cos(angle - 0.45), head * math.sin(angle - 0.45)),
      paint,
    );
    canvas.drawLine(
      end,
      end - Offset(head * math.cos(angle + 0.45), head * math.sin(angle + 0.45)),
      paint,
    );
    if (label.isNotEmpty) {
      _paintText(canvas, label, end + const Offset(5, -14), color);
    }
  }

  void _paintText(Canvas canvas, String text, Offset offset, Color color) {
    (TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Duvi Sans',
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout()).paint(canvas, offset);
  }

  @override
  bool shouldRepaint(_ConceptCanvasPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.progress != progress ||
      oldDelegate.step != step;
}
