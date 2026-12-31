import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/math_zh.dart';
import '../l10n/paper_zh.dart';
import '../l10n/reference_zh.dart';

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

  static int _bareLength(String source) {
    var depth = 0;
    for (var i = 0; i < source.length; i++) {
      final char = source[i];
      if ('{(['.contains(char)) depth++;
      if ('})]'.contains(char) && depth > 0) depth--;
      if (depth == 0 && ',;'.contains(char) && source[i - 1] != r'\') return i;
    }
    return source.length;
  }

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    final prose = StringBuffer();
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    var start = 0;
    while (start < value.length) {
      final match = _math.allMatches(value, start).firstOrNull;
      if (match == null) break;
      prose.write(value.substring(start, match.start));
      final bare = match[5];
      start = bare == null ? match.end : match.start + _bareLength(bare);
      final formula = bare == null
          ? match.groups([1, 2, 3, 4]).whereType<String>().first
          : value.substring(match.start, start);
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
    if (spans.isEmpty && (!_selectable || text == value)) {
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
    if (!_selectable) return rich;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectionArea(child: rich),
        TextButton(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            var status = GuideZh.copied;
            try {
              await Clipboard.setData(ClipboardData(text: value));
            } on PlatformException {
              status = GuideZh.copyFailed;
            }
            if (context.mounted) {
              messenger.showSnackBar(SnackBar(content: Text(status)));
            }
          },
          child: const Text(GuideZh.copy),
        ),
      ],
    );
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
    final math = Math.tex(
      source,
      textStyle: TextStyle(fontSize: base.fontSize, color: base.color),
      onErrorFallback: (_) => fallback,
    );
    if (math.parseError != null) return fallback;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        primary: false,
        child: Semantics(
          container: true,
          excludeSemantics: true,
          label: speakMathZh(source).trim(),
          child: math,
        ),
      ),
    );
  }
}
