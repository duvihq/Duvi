import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/learning_progress.dart';
import '../l10n/progress_zh.dart';
import 'studio.dart';

class ProgressNotice extends ConsumerWidget {
  const ProgressNotice({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(progressProvider);
    return ValueListenableBuilder(
      valueListenable: progress.storage,
      child: child,
      builder: (context, state, navigator) {
        final visible = state != ProgressStorage.ready;
        return Column(
          children: [
            if (visible)
              _warning(context, state, progress)
            else
              const SizedBox.shrink(),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: visible,
                // Keep the Navigator's modal barrier from hiding the notice
                // that remains visible above the current route.
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  child: navigator!,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _warning(
    BuildContext context,
    ProgressStorage state,
    LearningProgress progress,
  ) {
    final canRetry = state == ProgressStorage.unsaved;
    final size = MediaQuery.sizeOf(context);
    return Material(
      color: sun,
      child: SafeArea(
        bottom: false,
        minimum: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: size.height * 0.32),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    primary: false,
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        state == ProgressStorage.sessionOnly
                            ? ProgressZh.unavailable
                            : ProgressZh.unsaved,
                        style: caption.copyWith(color: ink),
                      ),
                    ),
                  ),
                ),
                if (state != ProgressStorage.sessionOnly)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: size.width * 0.44),
                    child: SingleChildScrollView(
                      primary: false,
                      child: TextButton(
                        style: TextButton.styleFrom(foregroundColor: ink),
                        onPressed: canRetry ? progress.retry : null,
                        child: Text(
                          canRetry ? ProgressZh.retry : ProgressZh.retrying,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
