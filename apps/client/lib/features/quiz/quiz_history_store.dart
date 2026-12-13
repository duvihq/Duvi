import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'quiz_models.dart';

abstract interface class QuizHistoryStore {
  Future<List<ScoreRecord>> read();
  Future<void> append(ScoreRecord record);
  Future<void> clear();
}

class QuizHistoryStorageException implements Exception {
  const QuizHistoryStorageException(this.message);
  final String message;
}

class MemoryQuizHistoryStore implements QuizHistoryStore {
  final List<ScoreRecord> _records = [];
  @override
  Future<List<ScoreRecord>> read() async => List.unmodifiable(_records);
  @override
  Future<void> append(ScoreRecord record) async {
    _records.removeWhere((r) => r.id == record.id);
    _records.insert(0, record);
  }

  @override
  Future<void> clear() async => _records.clear();
}

class LocalQuizHistoryStore implements QuizHistoryStore {
  const LocalQuizHistoryStore();
  static const storageKey = 'duvi.quiz.scores.v1';
  static Future<void> _writes = Future.value();

  @override
  Future<List<ScoreRecord>> read() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    final raw = preferences.getString(storageKey);
    if (raw == null) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic> ||
        decoded['version'] != 1 ||
        decoded['records'] is! List<dynamic>) {
      throw const FormatException('Unsupported score history.');
    }
    final records = decoded['records'] as List<dynamic>;
    if (records.length > 50) throw const FormatException('History too large.');
    return List.unmodifiable(records.map((value) => _decodeRecord(value)));
  }

  Future<void> _serialize(Future<void> Function() operation) {
    final result = _writes.then(
      (_) => operation(),
      onError: (Object error) => operation(),
    );
    _writes = result;
    return result;
  }

  @override
  Future<void> append(ScoreRecord record) => _serialize(() async {
    final records = await read();
    final updated = [
      record,
      ...records.where((r) => r.id != record.id),
    ].take(50).map(_encodeRecord).toList();
    final preferences = await SharedPreferences.getInstance();
    final accepted = await preferences.setString(
      storageKey,
      jsonEncode({'version': 1, 'records': updated}),
    );
    if (!accepted) {
      throw const QuizHistoryStorageException('Score history was not saved.');
    }
  });

  @override
  Future<void> clear() => _serialize(() async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.remove(storageKey)) {
      throw const QuizHistoryStorageException('Score history was not cleared.');
    }
  });
}

Map<String, Object> _encodeRecord(ScoreRecord record) => {
  'id': record.id,
  'sequence': record.sequence,
  'completedAt': record.completedAt.toUtc().toIso8601String(),
  'earned': record.earned,
  'maximum': record.maximum,
  'itemCount': record.itemCount,
  'difficulty': record.difficulty,
  'nodes': _encodeScores(record.nodes),
  'steps': _encodeScores(record.steps),
};

Map<String, Object> _encodeScores(Map<String, NodeScore> scores) => {
  for (final entry in scores.entries)
    entry.key: {'earned': entry.value.earned, 'maximum': entry.value.maximum},
};

Map<String, dynamic> _object(Object? value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Expected a history object.');
  }
  return value;
}

int _integer(Object? value, int minimum, int maximum) {
  if (value is! int || value < minimum || value > maximum) {
    throw const FormatException('Invalid score value.');
  }
  return value;
}

String _string(Object? value) {
  if (value is! String || value.isEmpty || value.length > 200) {
    throw const FormatException('Invalid score metadata.');
  }
  return value;
}

Map<String, NodeScore> _decodeScores(Object? value) {
  final map = _object(value);
  if (map.isEmpty || map.length > 100) {
    throw const FormatException('Invalid score breakdown.');
  }
  return map.map((key, value) {
    _string(key);
    final score = _object(value);
    final maximum = _integer(score['maximum'], 1, 10000);
    return MapEntry(
      key,
      NodeScore(_integer(score['earned'], 0, maximum), maximum),
    );
  });
}

ScoreRecord _decodeRecord(Object? value) {
  final map = _object(value);
  final maximum = _integer(map['maximum'], 1, 10000);
  final earned = _integer(map['earned'], 0, maximum);
  final nodes = _decodeScores(map['nodes']);
  final steps = _decodeScores(map['steps']);
  for (final scores in [nodes, steps]) {
    if (scores.values.fold(0, (sum, n) => sum + n.earned) != earned ||
        scores.values.fold(0, (sum, n) => sum + n.maximum) != maximum) {
      throw const FormatException('History totals do not match.');
    }
  }
  return ScoreRecord(
    id: _string(map['id']),
    sequence: _integer(map['sequence'], 0, 1000000),
    completedAt: DateTime.parse(_string(map['completedAt'])),
    earned: earned,
    maximum: maximum,
    itemCount: _integer(map['itemCount'], 1, 100),
    difficulty: _string(map['difficulty']),
    nodes: nodes,
    steps: steps,
  );
}
