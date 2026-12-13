import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'settings_http.dart';
import 'settings_models.dart';

final class DuviRuntimeEndpoints {
  const DuviRuntimeEndpoints({
    required this.apiOrigin,
    required this.keycloakIssuer,
    required this.keycloakClientId,
  });

  factory DuviRuntimeEndpoints.fromEnvironment() {
    const configuredApi = String.fromEnvironment('DUVI_API_ORIGIN');
    final api = secureEndpoint(
      configuredApi.isEmpty && kIsWeb ? Uri.base.origin : configuredApi,
    );
    final issuer = secureEndpoint(
      const String.fromEnvironment('DUVI_KEYCLOAK_ISSUER'),
    );
    const clientId = String.fromEnvironment('DUVI_KEYCLOAK_CLIENT_ID');
    return DuviRuntimeEndpoints(
      apiOrigin: api,
      keycloakIssuer: issuer,
      keycloakClientId: clientId,
    );
  }

  final Uri? apiOrigin;
  final Uri? keycloakIssuer;
  final String keycloakClientId;

  bool get isConfigured =>
      apiOrigin != null &&
      keycloakIssuer != null &&
      keycloakClientId.isNotEmpty;
}

sealed class AuthSessionState {
  const AuthSessionState();

  String? get accessToken => switch (this) {
    AuthSessionSignedOut() => null,
    AuthSessionSignedIn(:final accessToken) => accessToken,
  };
}

final class AuthSessionSignedOut extends AuthSessionState {
  const AuthSessionSignedOut();
}

final class AuthSessionSignedIn extends AuthSessionState {
  const AuthSessionSignedIn({required this.accessToken});

  @override
  final String accessToken;
}

class AuthSessionController extends Notifier<AuthSessionState> {
  @override
  AuthSessionState build() => const AuthSessionSignedOut();

  void signIn(String token) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) return;
    state = AuthSessionSignedIn(accessToken: trimmed);
  }

  void signOut() {
    if (state is AuthSessionSignedOut) return;
    state = const AuthSessionSignedOut();
  }
}

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final runtimeEndpointsProvider = Provider<DuviRuntimeEndpoints>(
  (_) => DuviRuntimeEndpoints.fromEnvironment(),
);

final authSessionProvider =
    NotifierProvider<AuthSessionController, AuthSessionState>(
      AuthSessionController.new,
    );

final settingsSignInProvider = Provider<SettingsSignIn?>((ref) {
  final endpoints = ref.watch(runtimeEndpointsProvider);
  if (!endpoints.isConfigured) return null;
  return KeycloakDeviceSignIn(
    ref.watch(httpClientProvider),
    endpoints.keycloakIssuer!,
    endpoints.keycloakClientId,
  );
});

typedef IdentityAccountFactory = IdentityAccount Function(String accessToken);

final identityAccountFactoryProvider = Provider<IdentityAccountFactory>((ref) {
  final endpoints = ref.watch(runtimeEndpointsProvider);
  final client = ref.watch(httpClientProvider);
  return (token) {
    final origin = endpoints.apiOrigin;
    if (origin == null) {
      throw const SettingsProblem('unconfigured');
    }
    return HttpIdentityAccount(client, origin, token);
  };
});
