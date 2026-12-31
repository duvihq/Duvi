import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'byok_models.dart';

abstract interface class ByokConfigStore {
  Future<ByokWorkspaceConfig> read();
  Future<void> save(ByokWorkspaceConfig config);
  Future<void> clear();
}

final class LocalByokConfigStore implements ByokConfigStore {
  const LocalByokConfigStore();

  static const _storageKey = 'duvi.byok.workspace.v1';

  @override
  Future<ByokWorkspaceConfig> read() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const ByokWorkspaceConfig();
    try {
      return ByokWorkspaceConfig.fromJson(jsonDecode(raw));
    } on FormatException {
      return const ByokWorkspaceConfig();
    }
  }

  @override
  Future<void> save(ByokWorkspaceConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(config.toJson()));
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}

final class MemoryByokConfigStore implements ByokConfigStore {
  MemoryByokConfigStore([ByokWorkspaceConfig initial = const ByokWorkspaceConfig()])
    : _config = initial;

  ByokWorkspaceConfig _config;

  @override
  Future<ByokWorkspaceConfig> read() async => _config;

  @override
  Future<void> save(ByokWorkspaceConfig config) async {
    _config = config;
  }

  @override
  Future<void> clear() async {
    _config = const ByokWorkspaceConfig();
  }
}
