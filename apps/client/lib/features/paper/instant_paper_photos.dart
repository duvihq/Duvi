import 'dart:async';

import 'package:flutter/widgets.dart';

import 'intake.dart';

class InstantPaperPhotos extends StatefulWidget {
  const InstantPaperPhotos(this.pages, {super.key, this.onRemove});
  final List<Photo> pages;
  final ValueChanged<int>? onRemove;

  @override
  State<InstantPaperPhotos> createState() => _InstantPaperPhotosState();
}

class _InstantPaperPhotosState extends State<InstantPaperPhotos> {
  void _evict(Iterable<Photo> removed) {
    for (final page in removed) {
      // Match Photos' Image.memory cacheWidth. The cache may otherwise retain
      // the original byte buffer after the draft and its widget are dropped.
      final preview = ResizeImage.resizeIfNeeded(
        1800,
        null,
        MemoryImage(page.bytes),
      );
      unawaited(preview.evict());
    }
  }

  @override
  void didUpdateWidget(InstantPaperPhotos oldWidget) {
    super.didUpdateWidget(oldWidget);
    final kept = {for (final page in widget.pages) page.bytes};
    _evict(oldWidget.pages.where((page) => !kept.contains(page.bytes)));
  }

  @override
  void dispose() {
    _evict(widget.pages);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Photos(widget.pages, onRemove: widget.onRemove);
}
