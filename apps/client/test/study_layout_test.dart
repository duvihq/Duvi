import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/desk.dart';
import 'package:duvi_client/features/desk/plan.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('first visit balances the desk and keeps one school entry', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 900);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: studioTheme(), home: const Desk()),
      ),
    );
    await t.pumpAndSettle();
    expect(
      t.getCenter(find.text(Zh.school)).dx,
      lessThan(t.getCenter(find.text(Zh.review)).dx),
    );
    t.view.physicalSize = const Size(390, 844);
    await t.pumpAndSettle();
    expect(find.text(Zh.school), findsOneWidget);
    expect(
      find.text(Zh.chapter(Chapter.vectors)).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('budget selection stays aligned and settles on reduced motion', (
    t,
  ) async {
    final reduce = ValueNotifier(false);
    addTearDown(reduce.dispose);
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: reduce,
            builder: (context, value, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: value),
              child: const PlanScreen(),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final text = find.text(Zh.duration(60));
    final chip = find.widgetWithText(RawRadio<int>, Zh.duration(60));
    final start = t.getRect(chip);
    expect(t.getCenter(text).dy, closeTo(start.center.dy, 1));
    Color? fill() =>
        (t
                    .widget<Container>(
                      find
                          .descendant(
                            of: chip,
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration!
                as ShapeDecoration)
            .color;
    await t.tap(chip);
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(fill(), isNot(anyOf(Colors.white, mint)));
    expect(t.getRect(chip), start);
    reduce.value = true;
    await t.pump();
    expect(fill(), mint);
    expect(t.getRect(chip), start);
  });
}
