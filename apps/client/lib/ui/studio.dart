import 'package:material_ui/material_ui.dart';

import 'study_text.dart';

const ink = Color(0xff101d45);
const muted = Color(0xff506082);
const black = Color(0xff090a0d);
const paper = Color(0xfff6f8ff);
const mint = Color(0xff64ebcb);
const sun = Color(0xffffd345);
const edge = Color(0xffe2e8f4);
const teal = Color(0xff076d64);
const violet = Color(0xff5747c6);
const focusSide = BorderSide(width: 3, color: teal);
const _fontFallback = [
  'Duvi Settings',
  'Avenir Next',
  'PingFang SC',
  'Microsoft YaHei',
  'Noto Sans CJK SC',
];
const body = TextStyle(
  fontFamily: 'Duvi Sans',
  fontFamilyFallback: _fontFallback,
  fontSize: 16,
  height: 1.62,
  color: ink,
  fontWeight: FontWeight.w500,
);
const caption = TextStyle(
  fontFamily: 'Duvi Sans',
  fontFamilyFallback: _fontFallback,
  fontSize: 14,
  height: 1.5,
  color: muted,
  fontWeight: FontWeight.w500,
);
const heading = TextStyle(
  fontFamily: 'Duvi Sans',
  fontFamilyFallback: _fontFallback,
  fontSize: 22,
  height: 1.4,
  color: ink,
  fontWeight: FontWeight.w700,
);
const title = TextStyle(
  fontFamily: 'Duvi Sans',
  fontFamilyFallback: _fontFallback,
  fontSize: 32,
  height: 1.31,
  color: ink,
  fontWeight: FontWeight.w800,
);
const strong = TextStyle(
  fontFamily: 'Duvi Sans',
  fontFamilyFallback: _fontFallback,
  fontSize: 17,
  height: 1.45,
  color: ink,
  fontWeight: FontWeight.w700,
);
const gap8 = SizedBox(height: 8, width: 8);
const gap16 = SizedBox(height: 16, width: 16);
const gap24 = SizedBox(height: 24, width: 24);

ThemeData studioTheme() {
  final base = ThemeData(
    fontFamily: 'Duvi Sans',
    fontFamilyFallback: _fontFallback,
    scaffoldBackgroundColor: paper,
    colorScheme: ColorScheme.fromSeed(seedColor: ink).copyWith(
      primary: black,
      onPrimary: Colors.white,
      surface: Colors.white,
      onSurface: ink,
      outlineVariant: edge,
    ),
    dividerColor: edge,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: heading,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            minimumSize: const Size(48, 50),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            textStyle: body.copyWith(fontWeight: FontWeight.w700),
          ).copyWith(
            side: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.focused) ? focusSide : null,
            ),
          ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: ink,
        textStyle: caption.copyWith(fontWeight: FontWeight.bold),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: ink,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: paper,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      bodyMedium: body,
      bodyLarge: body,
      titleLarge: heading,
    ),
  );
}

class Glyph extends StatelessWidget {
  const Glyph(this.name, {super.key, this.size = 24});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/icons/$name.png',
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.color = Colors.white,
    this.padding = 24,
  });
  final Widget child;
  final Color color;
  final double padding;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: edge),
      boxShadow: const [
        BoxShadow(
          color: Color(0x06101d45),
          blurRadius: 14,
          offset: Offset(0, 5),
        ),
      ],
    ),
    padding: EdgeInsets.all(
      MediaQuery.sizeOf(context).width < 480 ? padding * .75 : padding,
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class Label extends StatelessWidget {
  const Label(
    this.text, {
    super.key,
    this.color = paper,
    this.foreground = ink,
  });
  final String text;
  final Color color, foreground;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      style: caption.copyWith(color: foreground, fontWeight: FontWeight.w700),
    ),
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(
    this.text, {
    super.key,
    this.style = heading,
    this.level = 2,
  });

  final String text;
  final TextStyle? style;
  final int level;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    header: true,
    headingLevel: level,
    child: Text(text, style: style),
  );
}

class Pair extends StatefulWidget {
  const Pair({super.key, required this.main, required this.side});
  final Widget main, side;
  static bool canSplit(BuildContext context, double width) =>
      width >= 840 && MediaQuery.textScalerOf(context).scale(16) < 24;

  @override
  State<Pair> createState() => _PairState();
}

class _PairState extends State<Pair> {
  final _scrollStorage = PageStorageBucket();
  final _contentStorage = PageStorageBucket();

  @override
  Widget build(BuildContext context) => PageStorage(
    bucket: _scrollStorage,
    child: LayoutBuilder(builder: _layout),
  );

  Widget _layout(BuildContext context, BoxConstraints box) {
    Widget content(Widget child) =>
        PageStorage(bucket: _contentStorage, child: child);

    Widget pane(Widget child, String name) {
      return ListView(
        key: PageStorageKey(name),
        primary: false,
        padding: const EdgeInsets.all(24),
        children: [content(child)],
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: Pair.canSplit(context, box.maxWidth)
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: pane(widget.main, 'main')),
                  const VerticalDivider(width: 1, color: edge),
                  Expanded(flex: 2, child: pane(widget.side, 'side')),
                ],
              )
            : ListView(
                key: const PageStorageKey('single'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 20,
                ),
                children: [content(widget.main), gap24, content(widget.side)],
              ),
      ),
    );
  }
}

class Detail extends StatelessWidget {
  const Detail(
    this.name, {
    super.key,
    required this.child,
    this.actions,
    this.bottom,
  });
  final String name;
  final Widget child;
  final List<Widget>? actions;
  final Widget? bottom;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: SectionHeading(name, style: null, level: 1),
      excludeHeaderSemantics: true,
      actions: actions,
    ),
    bottomNavigationBar: bottom,
    body: SafeArea(child: child),
  );
}

class Tile extends StatelessWidget {
  const Tile(
    this.icon,
    this.name,
    this.description,
    this.onTap, {
    super.key,
    this.tint = paper,
    this.trailing,
  });
  final String icon, name, description;
  final VoidCallback onTap;
  final Color tint;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Glyph(icon),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StudyText(name, style: strong),
                  const SizedBox(height: 4),
                  StudyText(description, style: caption),
                ],
              ),
            ),
            const SizedBox(width: 4),
            trailing ?? const Icon(Icons.chevron_right_rounded, color: muted),
          ],
        ),
      ),
    ),
  );
}
