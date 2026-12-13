import 'package:material_ui/material_ui.dart';

class Accordion extends StatelessWidget {
  const Accordion({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.initiallyExpanded = false,
    this.maintainState = false,
    this.shape,
  });

  final Widget title;
  final Widget? subtitle;
  final List<Widget> children;
  final bool initiallyExpanded;
  final bool maintainState;
  final ShapeBorder? shape;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: Builder(
      builder: (context) {
        final controller = ExpansibleController.of(context);
        return ListenableBuilder(
          listenable: controller,
          builder: (context, child) =>
              Semantics(expanded: controller.isExpanded, child: child),
          child: title,
        );
      },
    ),
    subtitle: subtitle,
    tilePadding: EdgeInsets.zero,
    initiallyExpanded: initiallyExpanded,
    maintainState: maintainState,
    shape: shape,
    collapsedShape: shape,
    internalAddSemanticForOnTap: true,
    children: children,
  );
}
