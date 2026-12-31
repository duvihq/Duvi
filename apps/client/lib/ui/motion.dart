import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'studio.dart';

const motionStateDuration = Duration(milliseconds: 160);
const motionRevealDuration = Duration(milliseconds: 200);
const motionSpinnerDelay = Duration(milliseconds: 150);

class DelayedProgressIndicator extends StatefulWidget {
  const DelayedProgressIndicator({
    super.key,
    required this.statusLabel,
    this.linear = false,
  });

  final String statusLabel;
  final bool linear;

  @override
  State<DelayedProgressIndicator> createState() =>
      _DelayedProgressIndicatorState();
}

class _DelayedProgressIndicatorState extends State<DelayedProgressIndicator> {
  Timer? _timer;
  bool _showVisual = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(motionSpinnerDelay, () {
      if (mounted) setState(() => _showVisual = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_showVisual && !reduce && !widget.linear) ...[
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                gap8,
              ],
              Flexible(child: Text(widget.statusLabel, style: body)),
            ],
          ),
        ),
        if (_showVisual && !reduce && widget.linear) ...[
          gap8,
          LinearProgressIndicator(semanticsLabel: widget.statusLabel),
        ],
      ],
    );
  }
}

class MotionReveal extends StatefulWidget {
  const MotionReveal({super.key, required this.child});

  final Widget child;

  @override
  State<MotionReveal> createState() => _MotionRevealState();
}

class _MotionRevealState extends State<MotionReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: motionRevealDuration,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) {
      _controller.value = 1;
      _started = true;
    } else if (!_started) {
      _started = true;
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce) return widget.child;
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    return AnimatedBuilder(
      animation: curved,
      builder: (context, child) => Opacity(
        opacity: curved.value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - curved.value)),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

class MotionStateBox extends StatelessWidget {
  const MotionStateBox({
    super.key,
    required this.color,
    required this.borderColor,
    required this.child,
    this.borderWidth = 1,
    this.radius = 16,
    this.padding = const EdgeInsets.all(12),
  });

  final Color color;
  final Color borderColor;
  final double borderWidth;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      key: ValueKey(reduce),
      duration: reduce ? Duration.zero : motionStateDuration,
      curve: Curves.easeOut,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
