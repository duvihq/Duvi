import 'concept_notes.dart';

enum MatchKind { all, identity, title, alias, explanation, related }

typedef ConceptMatch = ({ConceptNote note, MatchKind kind, String term});

const maxQueryLength = 80;

final _separator = RegExp(r'[\s，。？！、,?!：:（）()]+');

String _fold(String input) => input.toLowerCase().replaceAll(_separator, '');

Set<String> _pairs(String text) {
  final chars = text.runes.toList();
  return {
    for (var i = 1; i < chars.length; i++)
      String.fromCharCodes([chars[i - 1], chars[i]]),
  };
}

List<ConceptMatch> searchConcepts(String input) {
  if (input.trim().isEmpty) {
    return [
      for (final note in conceptNotes)
        (note: note, kind: MatchKind.all, term: ''),
    ];
  }
  if (input.length > maxQueryLength * 2) return const [];
  final query = _fold(input);
  if (query.isEmpty || query.runes.length > maxQueryLength) return const [];
  final pairs = _pairs(query);
  final matches = <({int rank, ConceptMatch hit})>[];
  for (final note in conceptNotes) {
    void add(int rank, MatchKind kind, String term) {
      matches.add((rank: rank, hit: (note: note, kind: kind, term: term)));
    }

    if (query == note.nodeId || query == note.slug) {
      add(0, MatchKind.identity, note.nodeId);
      continue;
    }
    if (query == note.title || note.aliases.contains(query)) {
      add(1, query == note.title ? MatchKind.title : MatchKind.alias, query);
      continue;
    }
    if (note.title.contains(query) || query.contains(note.title)) {
      add(2, MatchKind.title, note.title);
      continue;
    }
    final alias = note.aliases
        .where((a) => a.contains(query) || query.contains(a))
        .firstOrNull;
    if (alias != null) {
      add(3, MatchKind.alias, alias);
      continue;
    }

    final body = _fold('${note.principle} ${note.example}');
    if (query.runes.length > 1 && body.contains(query)) {
      add(4, MatchKind.explanation, note.title);
      continue;
    }
    // Require at least two shared bigrams. Show the matched words to
    // distinguish a lexical suggestion from an exact concept lookup.
    if (pairs.length < 2) continue;
    final terms = [note.title, ...note.aliases, body];
    final shared = pairs.where((p) => terms.any((s) => s.contains(p))).toList();
    if (shared.length >= 2) {
      add(100 - shared.length, MatchKind.related, shared.take(3).join(' · '));
    }
  }
  matches.sort((a, b) {
    final priority = a.rank.compareTo(b.rank);
    return priority != 0
        ? priority
        : a.hit.note.slug.compareTo(b.hit.note.slug);
  });
  return [for (final match in matches) match.hit];
}
