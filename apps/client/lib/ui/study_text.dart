import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/paper_zh.dart';

class StudyText extends StatelessWidget {
  const StudyText(this.value, {super.key, this.style}) : _selectable = false;
  const StudyText.selectable(this.value, {super.key, this.style})
    : _selectable = true;
  final bool _selectable;
  final String value;
  final TextStyle? style;

  // Imported questions can mix delimited math with bare commands in CJK prose.
  static final _math = RegExp(
    r'\$\$([\s\S]+?)\$\$|\$([^$\n]+)\$|\\\((.+?)\\\)|\\\[([\s\S]+?)\\\]|'
    r'(\\[a-zA-Z]+[a-zA-Z0-9\\{}^_=+\-*:/|.,;<>!() \[\]]*)',
  );

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    var start = 0;
    for (final match in _math.allMatches(value)) {
      if (match.start > start) {
        spans.add(TextSpan(text: value.substring(start, match.start)));
      }
      final formula = match.groups([1, 2, 3, 4, 5]).whereType<String>().first;
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Equation(formula.trim(), style: style),
        ),
      );
      if (formula.endsWith(' ')) spans.add(const TextSpan(text: ' '));
      start = match.end;
    }
    if (spans.isEmpty) {
      return _selectable
          ? SelectableText(value, style: style)
          : Text(value, style: style);
    }
    spans.add(TextSpan(text: value.substring(start)));
    final rich = Text.rich(TextSpan(children: spans), style: style);
    return _selectable ? SelectionArea(child: rich) : rich;
  }
}

class Equation extends StatelessWidget {
  const Equation(this.source, {super.key, this.style});
  final String source;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    const fallback = Text(PaperZh.formulaError);
    if (source.length > 1024) return fallback;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        child: Math.tex(
          source,
          textStyle: TextStyle(fontSize: base.fontSize, color: base.color),
          onErrorFallback: (_) => fallback,
        ),
      ),
    );
  }
}
