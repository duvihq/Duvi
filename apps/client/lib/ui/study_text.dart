import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/paper_zh.dart';

class StudyText extends StatelessWidget {
  const StudyText(this.value, {super.key, this.style, this.maxLines})
    : _selectable = false;
  const StudyText.selectable(this.value, {super.key, this.style})
    : _selectable = true,
      maxLines = null;
  final int? maxLines;
  final bool _selectable;
  final String value;
  final TextStyle? style;

  // Imported questions can mix delimited math with bare commands in CJK prose.
  static final _math = RegExp(
    r'\$\$([\s\S]+?)\$\$|\$([^$\n]+)\$|\\\((.+?)\\\)|\\\[([\s\S]+?)\\\]|'
    r'(\\[a-zA-Z]+[a-zA-Z0-9\\{}^_=+\-*:/|.,;<>!() \[\]]*)',
  );

  static final _symbol = RegExp(r'\\(triangle|angle)(?![a-zA-Z])\s*');
  static final _simple = RegExp(r'^[A-Za-z0-9△∠ +*/:=.,()<>-]+$');

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    final prose = StringBuffer();
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    var start = 0;
    for (final match in _math.allMatches(value)) {
      prose.write(value.substring(start, match.start));
      start = match.end;
      final formula = match.groups([1, 2, 3, 4, 5]).whereType<String>().first;
      final inline = formula.replaceAllMapped(
        _symbol,
        (m) => m[1] == 'triangle' ? '△' : '∠',
      );
      if (_simple.hasMatch(inline)) {
        prose.write(inline);
        continue;
      }
      spans.add(TextSpan(text: prose.toString()));
      prose.clear();
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Equation(formula.trim(), style: style),
        ),
      );
      if (formula.endsWith(' ')) prose.write(' ');
    }
    prose.write(value.substring(start));
    final text = prose.toString();
    if (spans.isEmpty) {
      return _selectable
          ? SelectableText(text, style: style)
          : Text(text, style: style, maxLines: maxLines, overflow: overflow);
    }
    spans.add(TextSpan(text: text));
    final rich = Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: maxLines,
      overflow: overflow,
    );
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
