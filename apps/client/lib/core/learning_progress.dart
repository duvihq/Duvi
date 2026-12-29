import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'preference_queue.dart';

final progressProvider = Provider<LearningProgress>((_) => LearningProgress());

enum ProgressStorage { ready, sessionOnly, unsaved, retrying }

class LearningProgress {
  LearningProgress([this._preferences]);

  final SharedPreferences? _preferences;
  final _cache = <String, Map<String, Object?>>{};
  Future<void> _pending = Future.value();
  final _status = ValueNotifier(ProgressStorage.ready);
  final _outstanding = <String, String>{};
  final _failed = <String>{};

  ValueListenable<ProgressStorage> get storage => _status;

  static Future<LearningProgress> open({
    Future<SharedPreferences> Function() load = SharedPreferences.getInstance,
  }) async {
    try {
      return LearningProgress(await load());
    } on Object {
      debugPrint('Learning progress is available for this session only.');
      // We could not read existing data. A blind retry of initial defaults
      // could overwrite another session's progress when access is restored.
      return LearningProgress().._status.value = ProgressStorage.sessionOnly;
    }
  }

  Map<String, Object?> read(String section) {
    final cached = _cache[section];
    if (cached != null) return cached;
    final raw = _preferences?.get('duvi.progress.v1.$section');
    if (raw is String && raw.length <= 32768) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, Object?>) return decoded;
      } on FormatException {
        debugPrint('Ignoring malformed learning progress.');
      }
    }
    return const {};
  }

  void save(String section, Map<String, Object?> data) {
    _cache[section] = data;
    if (_preferences == null) return;
    final encoded = jsonEncode(data);
    _outstanding[section] = encoded;
    _pending = _pending.then((_) => _write(section, encoded));
  }

  Future<void> _write(String section, String encoded) async {
    // Coalesce updates from quick edits. A queued retry must never replay
    // an older snapshot over the most recent user action.
    if (_outstanding[section] != encoded) return;
    var saved = false;
    try {
      saved = await withPreferenceCache(
        _preferences!,
        (cache) => cache.setString('duvi.progress.v1.$section', encoded),
      );
    } on Object {
      debugPrint('Learning progress storage is unavailable.');
    }
    if (_outstanding[section] != encoded) return;
    if (saved) {
      _outstanding.remove(section);
      _failed.remove(section);
    } else {
      _failed.add(section);
    }
    if (_status.value != ProgressStorage.retrying) _report();
  }

  void _report() {
    _status.value = _failed.isEmpty
        ? ProgressStorage.ready
        : ProgressStorage.unsaved;
  }

  Future<void> retry() {
    if (_status.value != ProgressStorage.unsaved) return _pending;
    _status.value = ProgressStorage.retrying;
    final batch = {for (final key in _failed) key: _outstanding[key]!};
    _pending = _pending.then((_) async {
      for (final entry in batch.entries) {
        await _write(entry.key, entry.value);
      }
      _report();
    });
    return _pending;
  }

  Future<void> flush() => _pending;
}

T enumOr<T extends Enum>(Iterable<T> values, Object? name, T fallback) =>
    values.where((value) => value.name == name).firstOrNull ?? fallback;
