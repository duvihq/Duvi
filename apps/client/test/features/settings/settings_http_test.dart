import 'dart:convert';

import 'package:duvi_client/features/settings/settings_http.dart';
import 'package:duvi_client/features/settings/settings_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'device sign-in uses the realm endpoints and returns only the access token',
    () async {
      final issuer = Uri.https('auth.example.org', '/realms/duvi');
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.origin, issuer.origin);
        expect(request.bodyFields['client_id'], 'duvi-app');
        expect(request.bodyFields.containsKey('client_secret'), isFalse);
        switch (request.url.path) {
          case '/realms/duvi/protocol/openid-connect/auth/device':
            return http.Response(
              jsonEncode({
                'verification_uri': '${issuer.origin}/realms/duvi/device',
                'device_code': 'device-code',
                'user_code': 'ABCD-EFGH',
                'expires_in': 60,
                'interval': 1,
              }),
              200,
            );
          case '/realms/duvi/protocol/openid-connect/token':
            expect(request.bodyFields['device_code'], 'device-code');
            expect(
              request.bodyFields['grant_type'],
              'urn:ietf:params:oauth:grant-type:device_code',
            );
            return http.Response(
              jsonEncode({
                'access_token': 'access-token',
                'refresh_token': 'unused',
                'token_type': 'Bearer',
              }),
              200,
            );
          default:
            fail('Unexpected endpoint ${request.url}');
        }
      });
      final flow = KeycloakDeviceSignIn(client, issuer, 'duvi-app');
      final device = await flow.start();
      expect(device.userCode, 'ABCD-EFGH');
      final token = await flow.finish(
        DeviceSignIn(
          deviceCode: device.deviceCode,
          userCode: device.userCode,
          verificationUri: device.verificationUri,
          expiresAt: device.expiresAt,
          interval: Duration.zero,
        ),
        () => true,
      );
      expect(token, 'access-token');
    },
  );

  test('identity calls carry the bearer and preserve export bytes and API decisions', () async {
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer access-token');
      switch (request.url.path) {
        case '/v1/identity/me':
          return http.Response('{"detail":"profile_not_found"}', 404);
        case '/v1/identity/me/consent':
          expect(request.method, 'PUT');
          expect(jsonDecode(request.body), {
            'version': '2',
            'decision': 'withdrawn',
          });
          return http.Response('{"detail":"consent_version_mismatch"}', 409);
        case '/v1/identity/me/export':
          expect(request.method, 'GET');
          return http.Response.bytes(
            utf8.encode('{"display_name":"林同学"}'),
            200,
          );
        default:
          fail('Unexpected endpoint ${request.url}');
      }
    });
    final account = HttpIdentityAccount(
      client,
      Uri.https('api.example.org'),
      'access-token',
    );
    expect(await account.profile(), isNull);
    expect(
      utf8.decode(await account.exportIdentity()),
      '{"display_name":"林同学"}',
    );
    await expectLater(
      account.studentConsent('2', ConsentDecision.withdrawn),
      throwsA(
        isA<SettingsProblem>().having(
          (error) => error.code,
          'code',
          'consent_version_mismatch',
        ),
      ),
    );
  });
}
