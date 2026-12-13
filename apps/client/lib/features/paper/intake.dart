import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/paper_zh.dart' as copy;
import '../../ui/studio.dart';

typedef Photo = ({Uint8List bytes, DateTime time, String device});

Future<List<Photo>> readPhotos(ImageSource source, int remaining) async {
  final picker = ImagePicker();
  final List<XFile> files;
  if (source == ImageSource.camera) {
    final image = await picker.pickImage(source: source, maxWidth: 2400);
    files = [?image];
  } else {
    files = await picker.pickMultiImage(maxWidth: 2400);
  }
  if (files.length > remaining) throw const FormatException();
  final photos = <Photo>[];
  for (final file in files) {
    if (await file.length() > 8 * 1024 * 1024) throw const FormatException();
    photos.add((
      bytes: await file.readAsBytes(),
      time: DateTime.now(),
      device: defaultTargetPlatform.name,
    ));
  }
  return photos;
}

class Photos extends StatelessWidget {
  const Photos(this.pages, {super.key, this.onRemove});
  final List<Photo> pages;
  final ValueChanged<int>? onRemove;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (i, page) in pages.indexed) ...[
        Row(
          children: [
            Expanded(
              child: Text(
                '${copy.PaperZh.page(i + 1)} · ${page.device} · ${TimeOfDay.fromDateTime(page.time).format(context)}',
                style: caption,
              ),
            ),
            if (onRemove != null)
              IconButton(
                onPressed: () => onRemove!(i),
                tooltip: copy.PaperZh.remove,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        InkWell(
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => Dialog.fullscreen(
              child: Scaffold(
                appBar: AppBar(leading: const CloseButton()),
                body: Center(
                  child: InteractiveViewer(maxScale: 8, child: _photo(page)),
                ),
              ),
            ),
          ),
          child: Semantics(
            label: copy.PaperZh.zoom,
            child: SizedBox(height: 220, child: _photo(page)),
          ),
        ),
        gap16,
      ],
    ],
  );
  Widget _photo(Photo page) => Image.memory(
    page.bytes,
    fit: BoxFit.contain,
    cacheWidth: 1800,
    errorBuilder: (_, _, _) => const Text(copy.PaperZh.failed),
  );
}
