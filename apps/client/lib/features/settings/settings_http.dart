import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'settings_models.dart';

const _deadline = Duration(seconds: 10);

Uri? secureEndpoint(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.userInfo.isNotEmpty ||
      uri.host.isEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  if (uri.scheme == 'https' ||
      (uri.scheme == 'http' &&
          const {'localhost', '127.0.0.1', '::1'}.contains(uri.host))) {
    return uri;
  }
  return null;
}

Future<http.Response> _send(http.Client client, http.Request request) async {
  request.followRedirects = false;
  try {
    return await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(_deadline);
  } on Exception {
    throw const SettingsProblem('network');
  }
}

class KeycloakDeviceSignIn implements SettingsSignIn {
  const KeycloakDeviceSignIn(this.client, this.issuer, this.clientId);

  final http.Client client;
  final Uri issuer;
  final String clientId;

  Future<http.Response> _form(String endpoint, Map<String, String> fields) =>
      _send(
        client,
        http.Request(
          'POST',
          Uri.parse('$issuer/protocol/openid-connect/$endpoint'),
        )..bodyFields = {'client_id': clientId, ...fields},
      );

  @override
  Future<DeviceSignIn> start() async {
    final response = await _form('auth/device', {'scope': 'openid'});
    if (response.statusCode != 200) {
      throw const SettingsProblem('sign_in_failed');
    }
    final data = jsonDecode(response.body) as Json;
    final verification = secureEndpoint(data['verification_uri']! as String);
    if (verification == null || verification.origin != issuer.origin) {
      throw const SettingsProblem('sign_in_failed');
    }
    return DeviceSignIn(
      deviceCode: data['device_code']! as String,
      userCode: data['user_code']! as String,
      verificationUri: verification,
      expiresAt: DateTime.now().add(
        Duration(seconds: data['expires_in']! as int),
      ),
      interval: Duration(
        seconds: ((data['interval'] as int?) ?? 5).clamp(1, 120),
      ),
    );
  }

  @override
  Future<String?> finish(DeviceSignIn signIn, bool Function() active) async {
    var interval = signIn.interval;
    while (active() && DateTime.now().isBefore(signIn.expiresAt)) {
      await Future<void>.delayed(interval);
      if (!active() || !DateTime.now().isBefore(signIn.expiresAt)) break;
      final response = await _form('token', {
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
        'device_code': signIn.deviceCode,
      });
      final data = jsonDecode(response.body) as Json;
      if (response.statusCode == 200 &&
          (data['token_type'] as String?)?.toLowerCase() == 'bearer') {
        return data['access_token']! as String;
      }
      switch (data['error']) {
        case 'authorization_pending':
          continue;
        case 'slow_down':
          interval += const Duration(seconds: 5);
        default:
          throw const SettingsProblem('sign_in_failed');
      }
    }
    return null;
  }
}

class HttpIdentityAccount implements IdentityAccount {
  const HttpIdentityAccount(this.client, this.origin, this.accessToken);

  final http.Client client;
  final Uri origin;
  final String accessToken;

  Future<http.Response> _request(
    String method,
    String path, {
    Json? body,
    bool allowNotFound = false,
  }) async {
    final request = http.Request(method, origin.resolve('/v1/identity$path'));
    request.headers['Authorization'] = 'Bearer $accessToken';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _send(client, request);
    if (response.statusCode >= 200 && response.statusCode < 300 ||
        allowNotFound && response.statusCode == 404) {
      return response;
    }
    if (response.statusCode == 401) {
      throw const SettingsProblem('authentication_required');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const SettingsProblem('server_error');
    }
    final detail = decoded is Json ? decoded['detail'] : null;
    throw SettingsProblem(detail is String ? detail : 'server_error');
  }

  Object? _json(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes));

  @override
  Future<IdentityPolicy> policy() async =>
      IdentityPolicy.fromJson(_json(await _request('GET', '/policy'))! as Json);

  @override
  Future<StudentProfile?> profile() async {
    final response = await _request('GET', '/me', allowNotFound: true);
    return response.statusCode == 404
        ? null
        : StudentProfile.fromJson(_json(response)! as Json);
  }

  @override
  Future<StudentProfile> saveProfile(String displayName) async =>
      StudentProfile.fromJson(
        _json(
              await _request('PUT', '/me', body: {'display_name': displayName}),
            )!
            as Json,
      );

  @override
  Future<GuardianInvite> createInvite() async => GuardianInvite.fromJson(
    _json(await _request('POST', '/me/guardian-invite'))! as Json,
  );

  @override
  Future<void> cancelInvite() async {
    await _request('DELETE', '/me/guardian-invite');
  }

  @override
  Future<void> revokeGuardian(String bindingId) async {
    await _request('DELETE', '/me/guardians/${Uri.encodeComponent(bindingId)}');
  }

  @override
  Future<void> acceptInvite(String code) async {
    await _request('POST', '/guardian/students', body: {'code': code});
  }

  @override
  Future<List<LinkedStudent>> linkedStudents() async =>
      (_json(await _request('GET', '/guardian/students'))! as List<Object?>)
          .map((entry) => LinkedStudent.fromJson(entry! as Json))
          .toList();

  @override
  Future<void> revokeStudent(String bindingId) async {
    await _request(
      'DELETE',
      '/guardian/students/${Uri.encodeComponent(bindingId)}',
    );
  }

  @override
  Future<void> studentConsent(String version, ConsentDecision decision) async {
    await _request(
      'PUT',
      '/me/consent',
      body: {'version': version, 'decision': decision.name},
    );
  }

  @override
  Future<void> guardianConsent(
    String bindingId,
    String version,
    ConsentDecision decision,
  ) async {
    await _request(
      'PUT',
      '/guardian/students/${Uri.encodeComponent(bindingId)}/consent',
      body: {'version': version, 'decision': decision.name},
    );
  }

  @override
  Future<Uint8List> exportIdentity() async =>
      (await _request('GET', '/me/export')).bodyBytes;

  @override
  Future<void> deleteIdentity() async {
    await _request('DELETE', '/me');
  }
}
