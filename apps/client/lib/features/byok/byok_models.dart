import 'dart:convert';

enum ByokProtocol { openAiCompatible, anthropic }

enum ByokPreset {
  workbuddy(
    protocol: ByokProtocol.openAiCompatible,
    defaultEndpoint: 'https://api.openai.com/v1/chat/completions',
    defaultModel: 'gpt-4o',
    supportsImages: true,
    supportsReasoning: true,
    supportsToolCall: true,
  ),
  openai(
    protocol: ByokProtocol.openAiCompatible,
    defaultEndpoint: 'https://api.openai.com/v1/chat/completions',
    defaultModel: 'gpt-4o',
    supportsImages: true,
    supportsReasoning: true,
    supportsToolCall: true,
  ),
  bailian(
    protocol: ByokProtocol.openAiCompatible,
    defaultEndpoint:
        'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions',
    defaultModel: 'qwen-vl-max',
    supportsImages: true,
    supportsReasoning: false,
    supportsToolCall: true,
  ),
  deepseek(
    protocol: ByokProtocol.openAiCompatible,
    defaultEndpoint: 'https://api.deepseek.com/v1/chat/completions',
    defaultModel: 'deepseek-chat',
    supportsImages: false,
    supportsReasoning: true,
    supportsToolCall: true,
  ),
  anthropic(
    protocol: ByokProtocol.anthropic,
    defaultEndpoint: 'https://api.anthropic.com/v1/messages',
    defaultModel: 'claude-sonnet-4-20250514',
    supportsImages: true,
    supportsReasoning: true,
    supportsToolCall: true,
  ),
  gemini(
    protocol: ByokProtocol.openAiCompatible,
    defaultEndpoint:
        'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
    defaultModel: 'gemini-2.5-flash',
    supportsImages: true,
    supportsReasoning: true,
    supportsToolCall: true,
  ),
  ollama(
    protocol: ByokProtocol.openAiCompatible,
    defaultEndpoint: 'http://127.0.0.1:11434/v1/chat/completions',
    defaultModel: 'qwen2.5vl:7b',
    supportsImages: true,
    supportsReasoning: false,
    supportsToolCall: true,
  ),
  custom(
    protocol: ByokProtocol.openAiCompatible,
    defaultEndpoint: 'https://api.example.com/v1/chat/completions',
    defaultModel: 'gpt-4o-mini',
    supportsImages: true,
    supportsReasoning: false,
    supportsToolCall: true,
  );

  const ByokPreset({
    required this.protocol,
    required this.defaultEndpoint,
    required this.defaultModel,
    required this.supportsImages,
    required this.supportsReasoning,
    required this.supportsToolCall,
  });

  final ByokProtocol protocol;
  final String defaultEndpoint;
  final String defaultModel;
  final bool supportsImages;
  final bool supportsReasoning;
  final bool supportsToolCall;
}

bool isLoopbackHost(String host) =>
    const {'localhost', '127.0.0.1', '::1'}.contains(host.toLowerCase());

Uri? validateByokEndpoint(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  if (uri.scheme == 'https') return uri;
  if (uri.scheme == 'http' && isLoopbackHost(uri.host)) return uri;
  return null;
}

Uri resolveCompletionUri(String endpointUrl, ByokProtocol protocol) {
  final uri = Uri.parse(endpointUrl.trim());
  final normalizedPath = uri.path.endsWith('/')
      ? uri.path.substring(0, uri.path.length - 1)
      : uri.path;
  if (protocol == ByokProtocol.anthropic) {
    if (normalizedPath.endsWith('/messages')) return uri;
    final suffix = normalizedPath.endsWith('/v1') ? '/messages' : '/v1/messages';
    return uri.replace(path: '$normalizedPath$suffix');
  }
  if (normalizedPath.endsWith('/chat/completions')) return uri;
  final suffix = normalizedPath.endsWith('/v1')
      ? '/chat/completions'
      : '/v1/chat/completions';
  return uri.replace(path: '$normalizedPath$suffix');
}

final class ByokProfile {
  const ByokProfile({
    required this.id,
    required this.name,
    required this.preset,
    required this.protocol,
    required this.endpointUrl,
    required this.apiKey,
    required this.model,
    this.supportsImages = true,
    this.supportsReasoning = false,
    this.supportsToolCall = true,
  });

  final String id;
  final String name;
  final ByokPreset preset;
  final ByokProtocol protocol;
  final String endpointUrl;
  final String apiKey;
  final String model;
  final bool supportsImages;
  final bool supportsReasoning;
  final bool supportsToolCall;

  bool get isLocalEndpoint {
    final uri = validateByokEndpoint(endpointUrl);
    return uri != null && isLoopbackHost(uri.host);
  }

  bool get hasValidCredentials => apiKey.trim().isNotEmpty || isLocalEndpoint;

  String get maskedKey {
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) return 'local / no-key';
    if (trimmed.length <= 8) return '••••${trimmed.substring(trimmed.length - 2)}';
    return '${trimmed.substring(0, 4)}••••${trimmed.substring(trimmed.length - 4)}';
  }

  ByokProfile copyWith({
    String? id,
    String? name,
    ByokPreset? preset,
    ByokProtocol? protocol,
    String? endpointUrl,
    String? apiKey,
    String? model,
    bool? supportsImages,
    bool? supportsReasoning,
    bool? supportsToolCall,
  }) => ByokProfile(
    id: id ?? this.id,
    name: name ?? this.name,
    preset: preset ?? this.preset,
    protocol: protocol ?? this.protocol,
    endpointUrl: endpointUrl ?? this.endpointUrl,
    apiKey: apiKey ?? this.apiKey,
    model: model ?? this.model,
    supportsImages: supportsImages ?? this.supportsImages,
    supportsReasoning: supportsReasoning ?? this.supportsReasoning,
    supportsToolCall: supportsToolCall ?? this.supportsToolCall,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'preset': preset.name,
    'protocol': protocol.name,
    'endpointUrl': endpointUrl,
    'apiKey': apiKey,
    'model': model,
    'supportsImages': supportsImages,
    'supportsReasoning': supportsReasoning,
    'supportsToolCall': supportsToolCall,
  };

  static ByokProfile? fromJson(Object? raw) {
    if (raw is! Map<String, Object?>) return null;
    final id = raw['id'];
    final name = raw['name'];
    final endpointUrl = raw['endpointUrl'];
    final model = raw['model'];
    if (id is! String ||
        name is! String ||
        endpointUrl is! String ||
        model is! String) {
      return null;
    }
    final presetName = raw['preset'] is String ? raw['preset']! as String : '';
    final preset = ByokPreset.values.firstWhere(
      (p) => p.name == presetName,
      orElse: () => ByokPreset.custom,
    );
    final protocolName =
        raw['protocol'] is String ? raw['protocol']! as String : '';
    final protocol = ByokProtocol.values.firstWhere(
      (p) => p.name == protocolName,
      orElse: () => preset.protocol,
    );
    return ByokProfile(
      id: id,
      name: name,
      preset: preset,
      protocol: protocol,
      endpointUrl: endpointUrl,
      apiKey: raw['apiKey'] is String ? raw['apiKey']! as String : '',
      model: model,
      supportsImages: raw['supportsImages'] as bool? ?? true,
      supportsReasoning: raw['supportsReasoning'] as bool? ?? false,
      supportsToolCall: raw['supportsToolCall'] as bool? ?? true,
    );
  }
}

final class ByokWorkspaceConfig {
  const ByokWorkspaceConfig({
    this.profiles = const [],
    this.activeProfileId,
    this.visionProfileId,
  });

  final List<ByokProfile> profiles;
  final String? activeProfileId;
  final String? visionProfileId;

  ByokProfile? get activeProfile {
    if (profiles.isEmpty) return null;
    if (activeProfileId != null) {
      for (final profile in profiles) {
        if (profile.id == activeProfileId) return profile;
      }
    }
    return profiles.first;
  }

  ByokProfile? get effectiveVisionProfile {
    if (visionProfileId != null) {
      for (final profile in profiles) {
        if (profile.id == visionProfileId) return profile;
      }
    }
    final active = activeProfile;
    if (active != null && active.supportsImages) return active;
    for (final profile in profiles) {
      if (profile.supportsImages) return profile;
    }
    return active;
  }

  bool get isConfigured => activeProfile != null;
  bool get hasVisionConfigured => effectiveVisionProfile?.supportsImages ?? false;

  Map<String, Object?> toJson() => {
    'profiles': [for (final p in profiles) p.toJson()],
    'activeProfileId': activeProfileId,
    'visionProfileId': visionProfileId,
  };

  static ByokWorkspaceConfig fromJson(Object? raw) {
    if (raw is! Map<String, Object?>) return const ByokWorkspaceConfig();
    final rawProfiles = raw['profiles'];
    final profiles = <ByokProfile>[];
    if (rawProfiles is List<Object?>) {
      for (final item in rawProfiles) {
        final parsed = ByokProfile.fromJson(item);
        if (parsed != null) profiles.add(parsed);
      }
    }
    return ByokWorkspaceConfig(
      profiles: List.unmodifiable(profiles),
      activeProfileId: raw['activeProfileId'] is String
          ? raw['activeProfileId']! as String
          : null,
      visionProfileId: raw['visionProfileId'] is String
          ? raw['visionProfileId']! as String
          : null,
    );
  }
}

sealed class ByokConnectionState {
  const ByokConnectionState();
}

final class ByokConnectionIdle extends ByokConnectionState {
  const ByokConnectionIdle();
}

final class ByokConnectionTesting extends ByokConnectionState {
  const ByokConnectionTesting(this.profileId);
  final String profileId;
}

final class ByokConnectionVerified extends ByokConnectionState {
  const ByokConnectionVerified({
    required this.profileId,
    required this.latencyMs,
    required this.model,
  });
  final String profileId;
  final int latencyMs;
  final String model;
}

final class ByokConnectionFailed extends ByokConnectionState {
  const ByokConnectionFailed({
    required this.profileId,
    required this.message,
  });
  final String profileId;
  final String message;
}

/// Parses WorkBuddy's `~/.workbuddy/models.json` format (single object or array).
List<ByokProfile> parseWorkBuddyModelsJson(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw.trim());
  } on FormatException {
    return const [];
  }
  final entries = <Map<String, Object?>>[];
  if (decoded is List<Object?>) {
    for (final item in decoded) {
      if (item is Map<String, Object?>) entries.add(item);
    }
  } else if (decoded is Map<String, Object?>) {
    if (decoded['models'] is List<Object?>) {
      for (final item in decoded['models']! as List<Object?>) {
        if (item is Map<String, Object?>) entries.add(item);
      }
    } else {
      entries.add(decoded);
    }
  }
  final result = <ByokProfile>[];
  for (var i = 0; i < entries.length; i++) {
    final map = entries[i];
    final url = map['url'] ?? map['endpoint'] ?? map['baseUrl'];
    final model = map['id'] ?? map['model'] ?? map['modelName'];
    if (url is! String || model is! String) continue;
    final validated = validateByokEndpoint(url);
    if (validated == null || model.trim().isEmpty) continue;
    final name = map['name'] is String && (map['name']! as String).trim().isNotEmpty
        ? (map['name']! as String).trim()
        : 'WorkBuddy · ${model.trim()}';
    final apiKey = (map['apiKey'] ?? map['api_key'] ?? '') is String
        ? ((map['apiKey'] ?? map['api_key'] ?? '') as String).trim()
        : '';
    final isAnthropic = validated.host.contains('anthropic') ||
        validated.path.endsWith('/messages');
    result.add(
      ByokProfile(
        id: 'wb-${model.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '-')}-$i',
        name: name,
        preset: ByokPreset.workbuddy,
        protocol: isAnthropic
            ? ByokProtocol.anthropic
            : ByokProtocol.openAiCompatible,
        endpointUrl: validated.toString(),
        apiKey: apiKey,
        model: model.trim(),
        supportsImages: map['supportsImages'] as bool? ?? true,
        supportsReasoning: map['supportsReasoning'] as bool? ?? false,
        supportsToolCall: map['supportsToolCall'] as bool? ?? true,
      ),
    );
  }
  return List.unmodifiable(result);
}
