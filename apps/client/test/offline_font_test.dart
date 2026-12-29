import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

// Read the Unicode BMP table shipped in Duvi's OpenType subsets. A rendered
// text test alone can silently pass with a host font or a downloaded fallback.
// https://learn.microsoft.com/en-us/typography/opentype/spec/cmap#format-4-segment-mapping-to-delta-values
Set<int> _supportedCharacters(File file) {
  final bytes = ByteData.sublistView(file.readAsBytesSync());
  final u16 = bytes.getUint16;
  final u32 = bytes.getUint32;
  final table = Iterable<int>.generate(
    u16(4),
    (i) => 12 + 16 * i,
  ).singleWhere((offset) => u32(offset) == 0x636d6170); // cmap
  final cmap = u32(table + 8);
  final record = Iterable<int>.generate(u16(cmap + 2), (i) => cmap + 4 + 8 * i)
      .firstWhere(
        (offset) => u16(offset) == 0 && u16(cmap + u32(offset + 4)) == 4,
      );
  final start = cmap + u32(record + 4);
  final count = u16(start + 6) ~/ 2;
  final ends = start + 14;
  final starts = ends + count * 2 + 2;
  final deltas = starts + count * 2;
  final ranges = deltas + count * 2;
  final supported = <int>{};
  for (var i = 0; i < count; i++) {
    final first = u16(starts + 2 * i);
    final last = u16(ends + 2 * i);
    final delta = u16(deltas + 2 * i);
    final offset = ranges + 2 * i;
    final range = u16(offset);
    for (var code = first; code <= last; code++) {
      final glyph = range == 0
          ? code
          : u16(offset + range + 2 * (code - first));
      if (range != 0 && glyph == 0) continue;
      if ((glyph + delta) & 0xffff != 0) supported.add(code);
    }
  }
  return supported;
}

void main() {
  final characters = <int>{};
  for (final file in Directory(
    'lib',
  ).listSync(recursive: true, followLinks: false).whereType<File>()) {
    if (!file.path.endsWith('.dart')) continue;
    characters.addAll(
      file.readAsStringSync().runes.where((rune) => rune >= 32),
    );
  }
  for (final name in ['Regular', 'Bold']) {
    test('$name embeds the shipped lesson and interface text offline', () {
      final covered = _supportedCharacters(File('assets/fonts/$name.otf'));
      expect(characters, containsAll('学习规划'.runes));
      final missing = characters.difference(covered).toList()..sort();
      expect(
        missing,
        isEmpty,
        reason:
            'Missing glyphs: ${String.fromCharCodes(missing)}. See assets/fonts/README.md.',
      );
    });
  }
}
