String speakMathZh(String source) => _MathSpeech(source).read();

final class _MathSpeech {
  _MathSpeech(String source)
    : tokens = RegExp(r'\\[A-Za-z]+|\\.|\S')
          .allMatches(source)
          .map((match) => match[0]!)
          .toList();

  final List<String> tokens;
  int position = 0;
  String? get next => position < tokens.length ? tokens[position] : null;

  String read([String? closing]) {
    final words = <String>[];
    while (next != null && next != closing) {
      words.add(_atom());
    }
    if (next != null) position++;
    return words.join();
  }

  String _argument() {
    if (next == null || next == '}' || next == '|') return '';
    return _atom();
  }

  String _fraction() {
    final numerator = _argument().trim();
    final denominator = _argument().trim();
    if (_compound.hasMatch(numerator) || _compound.hasMatch(denominator)) {
      return '分母$denominator，分子$numerator，分数结束';
    }
    return '${_fractionOperand(denominator)}分之${_fractionOperand(numerator)}';
  }

  static String _fractionOperand(String value) {
    final digit = int.tryParse(value);
    return value.length == 1 && digit != null ? '零一二三四五六七八九'[digit] : value;
  }

  static final _compound = RegExp(
    r'加|减|正负|负正|乘|除以|比|等于|小于|大于|推出|属于|垂直于|平行于|分之|分数结束|，|；|[()]',
  );

  String _magnitude() {
    final value = read('|').trim();
    return '$value${value.startsWith('向量 ') ? '的模' : '的绝对值'}';
  }

  String _superscript() {
    final power = _argument().trim();
    return power == '度' ? power : '的 $power 次方';
  }

  String _atom() {
    final token = tokens[position++];
    return switch (token) {
      '{' => read('}'),
      '|' => _magnitude(),
      r'\frac' => _fraction(),
      r'\vec' || r'\overrightarrow' => '向量 ${_argument()} ',
      r'\sqrt' => '根号 ${_argument()} ',
      r'\text' => _argument(),
      '^' => _superscript(),
      '_' => '下标 ${_argument()} ',
      r'\left' || r'\right' || r'\displaystyle' || r'\,' || r'\!' || '}' => '',
      r'\quad' || r'\qquad' => '；',
      _ => _symbols[token] ?? (token.startsWith(r'\') ? '未识别的数学符号' : token),
    };
  }

  static const _symbols = {
    '=': '等于',
    '≠': '不等于',
    r'\ne': '不等于',
    r'\neq': '不等于',
    r'\approx': '约等于',
    r'\in': '属于',
    '⇒': '推出',
    r'\Rightarrow': '推出',
    r'\parallel': '平行于',
    r'\perp': '垂直于',
    r'\angle': '角',
    r'\triangle': '三角形',
    r'\circ': '度',
    r'\infty': '无穷',
    '+': '加',
    '-': '减',
    r'\pm': '正负',
    r'\mp': '负正',
    '*': '乘',
    r'\cdot': '乘',
    r'\times': '乘',
    '/': '除以',
    r'\div': '除以',
    ':': '比',
    '<': '小于',
    '>': '大于',
    r'\le': '小于等于',
    r'\leq': '小于等于',
    r'\ge': '大于等于',
    r'\geq': '大于等于',
    r'\{': '左花括号',
    r'\}': '右花括号',
    r'\$': '美元',
    ',': '，',
  };
}
