import 'dart:async';
import 'dart:typed_data';

import 'package:duvi_client/features/byok/byok_controller.dart';
import 'package:duvi_client/features/byok/byok_store.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/paper/instant_paper_controller.dart';
import 'package:duvi_client/features/paper/instant_paper_section.dart';
import 'package:duvi_client/features/paper/intake.dart';
import 'package:duvi_client/features/paper/l10n/instant_paper_zh.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/l10n/paper_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_paper_fakes.dart';

Photo _photo() =>
    (bytes: Uint8List.fromList(validPngBytes), time: testNow, device: 'test');

void main() {
  testWidgets('removing and clearing photos evicts only the instant previews', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
        byokStoreProvider.overrideWithValue(MemoryByokConfigStore()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const InstantPaperSection(),
                  Photos([_photo()]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final controller = container.read(instantPaperProvider.notifier);
    controller.addPhotos([_photo(), _photo()]);
    await tester.pumpAndSettle();
    final previews = tester.widgetList<Image>(
      find.descendant(of: find.byType(Photos), matching: find.byType(Image)),
    );
    final keys = <Object>[];
    for (final preview in previews) {
      final key = await preview.image.obtainKey(ImageConfiguration.empty);
      // Seed the observed key with an in-flight decode independently of
      // platform-specific codec scheduling in the Flutter test binding.
      imageCache.evict(key);
      imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(Completer<ImageInfo>().future),
      );
      addTearDown(() => imageCache.evict(key));
      keys.add(key);
    }
    expect(keys.toSet(), hasLength(3));
    List<bool> cached() => [
      for (final key in keys) imageCache.statusForKey(key).tracked,
    ];
    expect(cached(), [true, true, true]);

    final remove = find.byTooltip(PaperZh.remove).first;
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(cached(), [false, true, true]);
    final clear = find.text(InstantPaperZh.clearDraft);
    await tester.ensureVisible(clear);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(cached(), [false, false, true]);
  });
}
