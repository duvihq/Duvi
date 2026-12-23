import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final progressProvider = Provider<LearningProgress>((_) => LearningProgress());

class LearningProgress {
  LearningProgress([this._preferences]);

  final SharedPreferences? _preferences;
  final _cache = <String, Map<String, Object?>>{};
  Future<void> _pending = Future.value();

  static Future<LearningProgress> open() async {
    try {
      return LearningProgress(await SharedPreferences.getInstance());
    } on Object {
      debugPrint('Learning progress is available for this session only.');
      return LearningProgress();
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
    final preferences = _preferences;
    if (preferences == null) return;
    final encoded = jsonEncode(data);
    _pending = _pending.then((_) async {
      try {
        if (await preferences.setString('duvi.progress.v1.$section', encoded)) {
          return;
        }
      } on Object {
        debugPrint('Learning progress storage is unavailable.');
      }
      debugPrint('Learning progress was retained in memory only.');
    });
  }

  Future<void> flush() => _pending;
}

T enumOr<T extends Enum>(Iterable<T> values, Object? name, T fallback) =>
    values.where((value) => value.name == name).firstOrNull ?? fallback;
