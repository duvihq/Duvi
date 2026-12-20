import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'byok_client.dart';
import 'byok_models.dart';
import 'byok_store.dart';
import 'l10n/byok_zh.dart';

final byokStoreProvider = Provider<ByokConfigStore>(
  (ref) => const LocalByokConfigStore(),
);

final byokHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final byokGatewayProvider = Provider<StudyAiGateway>(
  (ref) => HttpByokAiGateway(ref.watch(byokHttpClientProvider)),
);

final class ByokControllerState {
  const ByokControllerState({
    this.config = const ByokWorkspaceConfig(),
    this.connection = const ByokConnectionIdle(),
    this.loaded = false,
  });

  final ByokWorkspaceConfig config;
  final ByokConnectionState connection;
  final bool loaded;

  ByokControllerState copyWith({
    ByokWorkspaceConfig? config,
    ByokConnectionState? connection,
    bool? loaded,
  }) => ByokControllerState(
    config: config ?? this.config,
    connection: connection ?? this.connection,
    loaded: loaded ?? this.loaded,
  );
}

final byokProvider = NotifierProvider<ByokController, ByokControllerState>(
  ByokController.new,
);

class ByokController extends Notifier<ByokControllerState> {
  int _epoch = 0;
  Future<void> _settled = Future<void>.value();

  Future<void> get settled => _settled;

  @override
  ByokControllerState build() {
    ref.onDispose(() => _epoch++);
    final store = ref.watch(byokStoreProvider);
    final epoch = ++_epoch;
    _settled = _load(store, epoch);
    return const ByokControllerState();
  }

  Future<void> _load(ByokConfigStore store, int epoch) async {
    if (!_widgetsReady) return;
    final ByokWorkspaceConfig loaded;
    try {
      loaded = await store.read();
    } on Object {
      return;
    }
    if (epoch != _epoch || !ref.mounted) return;
    if (state.config.profiles.isNotEmpty) {
      state = state.copyWith(loaded: true);
      return;
    }
    state = state.copyWith(config: loaded, loaded: true);
  }

  Future<void> _persist(ByokWorkspaceConfig next) async {
    _epoch++;
    state = state.copyWith(config: next, loaded: true);
    if (!_widgetsReady) return;
    try {
      await ref.read(byokStoreProvider).save(next);
    } on Object {
      // Keep in-memory state if local storage is unavailable in test shells.
    }
  }

  Future<void> saveProfile(ByokProfile profile) async {
    final existing = state.config.profiles;
    final index = existing.indexWhere((p) => p.id == profile.id);
    final updated = index >= 0
        ? [
            for (var i = 0; i < existing.length; i++)
              i == index ? profile : existing[i],
          ]
        : [...existing, profile];
    final activeId = state.config.activeProfileId ?? profile.id;
    await _persist(
      ByokWorkspaceConfig(
        profiles: List.unmodifiable(updated),
        activeProfileId: activeId,
        visionProfileId: state.config.visionProfileId,
      ),
    );
  }

  Future<void> deleteProfile(String id) async {
    final remaining = [
      for (final p in state.config.profiles)
        if (p.id != id) p,
    ];
    final activeId = state.config.activeProfileId == id
        ? (remaining.isEmpty ? null : remaining.first.id)
        : state.config.activeProfileId;
    final visionId = state.config.visionProfileId == id
        ? null
        : state.config.visionProfileId;
    state = state.copyWith(connection: const ByokConnectionIdle());
    await _persist(
      ByokWorkspaceConfig(
        profiles: List.unmodifiable(remaining),
        activeProfileId: activeId,
        visionProfileId: visionId,
      ),
    );
  }

  Future<void> selectActiveProfile(String id) async {
    await _persist(
      ByokWorkspaceConfig(
        profiles: state.config.profiles,
        activeProfileId: id,
        visionProfileId: state.config.visionProfileId,
      ),
    );
  }

  Future<void> selectVisionProfile(String? id) async {
    await _persist(
      ByokWorkspaceConfig(
        profiles: state.config.profiles,
        activeProfileId: state.config.activeProfileId,
        visionProfileId: id,
      ),
    );
  }

  Future<int> importWorkBuddyJson(String raw) async {
    final parsed = parseWorkBuddyModelsJson(raw);
    if (parsed.isEmpty) return 0;
    final byId = {for (final p in state.config.profiles) p.id: p};
    for (final profile in parsed) {
      byId[profile.id] = profile;
    }
    final merged = List<ByokProfile>.unmodifiable(byId.values);
    await _persist(
      ByokWorkspaceConfig(
        profiles: merged,
        activeProfileId: state.config.activeProfileId ?? parsed.first.id,
        visionProfileId: state.config.visionProfileId,
      ),
    );
    return parsed.length;
  }

  Future<void> testConnection(ByokProfile profile) async {
    final epoch = ++_epoch;
    state = state.copyWith(connection: ByokConnectionTesting(profile.id));
    try {
      final result = await ref.read(byokGatewayProvider).testConnection(profile);
      if (epoch != _epoch || !ref.mounted) return;
      state = state.copyWith(
        connection: ByokConnectionVerified(
          profileId: profile.id,
          latencyMs: result.latencyMs,
          model: result.model,
        ),
      );
    } on ByokGatewayException catch (error) {
      if (epoch != _epoch || !ref.mounted) return;
      state = state.copyWith(
        connection: ByokConnectionFailed(
          profileId: profile.id,
          message: error.message,
        ),
      );
    } on Object {
      if (epoch != _epoch || !ref.mounted) return;
      state = state.copyWith(
        connection: ByokConnectionFailed(
          profileId: profile.id,
          message: ByokZh.errorUnknown,
        ),
      );
    }
  }

  Future<void> clearAll() async {
    _epoch++;
    state = const ByokControllerState(loaded: true);
    if (!_widgetsReady) return;
    try {
      await ref.read(byokStoreProvider).clear();
    } on Object {
      // Ignore storage errors when clearing in test shells.
    }
  }
}

bool get _widgetsReady {
  Object? binding;
  try {
    binding = WidgetsBinding.instance;
  } on Object {
    binding = null;
  }
  return binding != null;
}
