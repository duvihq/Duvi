import 'package:material_ui/material_ui.dart';

import '../../l10n/live_paper_zh.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/motion.dart';
import '../../ui/studio.dart';
import 'live_paper_models.dart';

class LiveDraftPagesList extends StatelessWidget {
  const LiveDraftPagesList({
    super.key,
    required this.pages,
    this.onRemove,
    this.onReorder,
  });

  final List<LocalPage> pages;
  final ValueChanged<int>? onRemove;
  final void Function(int from, int to)? onReorder;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (i, page) in pages.indexed) ...[
        MotionStateBox(
          color: paper,
          borderColor: edge,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${PaperZh.page(i + 1)} · ${LivePaperZh.originLabel(page.origin)} · ${page.device} · ${TimeOfDay.fromDateTime(page.capturedAt.toLocal()).format(context)}',
                      style: caption,
                    ),
                  ),
                  if (onReorder != null && i > 0)
                    IconButton(
                      onPressed: () => onReorder!(i, i - 1),
                      tooltip: LivePaperZh.moveUp,
                      icon: const Icon(Icons.arrow_upward_rounded),
                    ),
                  if (onReorder != null && i < pages.length - 1)
                    IconButton(
                      onPressed: () => onReorder!(i, i + 1),
                      tooltip: LivePaperZh.moveDown,
                      icon: const Icon(Icons.arrow_downward_rounded),
                    ),
                  if (onRemove != null)
                    IconButton(
                      onPressed: () => onRemove!(i),
                      tooltip: PaperZh.remove,
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
              gap8,
              InkWell(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => Dialog.fullscreen(
                    child: Scaffold(
                      appBar: AppBar(leading: const CloseButton()),
                      body: Center(
                        child: InteractiveViewer(
                          maxScale: 8,
                          child: Image.memory(
                            page.bytes,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) =>
                                const Text(PaperZh.failed),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                child: Semantics(
                  label: '${PaperZh.page(i + 1)} ${PaperZh.zoom}',
                  child: SizedBox(
                    height: 160,
                    width: double.infinity,
                    child: Image.memory(
                      page.bytes,
                      fit: BoxFit.contain,
                      cacheWidth: 1200,
                      errorBuilder: (_, _, _) => const Text(PaperZh.failed),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        gap8,
      ],
    ],
  );
}
