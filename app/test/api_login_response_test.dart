import 'dart:async';
import 'dart:convert';

import 'package:farmmantra/core/constants/api_endpoints.dart';
import 'package:farmmantra/core/exceptions/app_exception.dart';
import 'package:farmmantra/services/api/http_api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('website and dashboard URLs use the hosted API base', () {
    for (final url in [
      'https://app.farmmantra.ug',
      'https://app.farmmantra.ug/dashboard/',
      'https://app.farmmantra.ug/dashboard?from=home',
      'https://app.farmmantra.ug/api/v1/',
    ]) {
      expect(
        ApiEndpoints.normalizeBaseUrl(url),
        'https://app.farmmantra.ug/api/v1',
      );
    }
    expect(
      ApiEndpoints.normalizeBaseUrl('http://10.0.2.2:8000'),
      'http://10.0.2.2:8000/api/v1',
    );
  });

  test('release builds cannot use a stale API override', () {
    for (final override in [
      '',
      'http://192.168.1.20:8000',
      'https://retired-host.example.invalid/api/v1',
      'http://app.farmmantra.ug/api/v1',
    ]) {
      expect(
        ApiEndpoints.resolveBaseUrl(override, release: true),
        'https://app.farmmantra.ug/api/v1',
      );
    }
    expect(
      ApiEndpoints.resolveBaseUrl('http://10.0.2.2:8000', release: false),
      'http://10.0.2.2:8000/api/v1',
    );
  });

  test('website sign-in follows the configured API host and port', () {
    final base = Uri.parse(ApiEndpoints.baseUrl);
    expect(
      ApiEndpoints.websiteUri('/login').toString(),
      '${base.origin}/login',
    );
    if (!const bool.hasEnvironment('API_BASE_URL')) {
      expect(base.toString(), 'https://app.farmmantra.ug/api/v1');
    }
  });

  test(
    'login decodes a UTF-8 JSON response even with a wrong media type',
    () async {
      final api = HttpApiService(
        client: MockClient((request) async {
          expect(request.followRedirects, isFalse);
          expect(request.headers['authorization'], isNull);
          expect(jsonDecode(request.body)['password'], 'test-only');
          return http.Response.bytes(
            utf8.encode(
              '\uFEFF{"token":"test-token","user":{"id":1,"name":"Aïcha"}}',
            ),
            200,
            headers: {'content-type': 'text/plain; charset=iso-8859-1'},
          );
        }),
      )..setToken('stale-token');
      final result = await api.login('test@example.invalid', 'test-only');
      expect(result['token'], 'test-token');
      expect(result['user']['name'], 'Aïcha');
    },
  );

  test('login retries once after a connection handoff failure', () async {
    var attempts = 0;
    final api = HttpApiService(
      client: MockClient((request) async {
        attempts++;
        if (attempts == 1) throw http.ClientException('Connection reset');
        expect(request.method, 'POST');
        expect(request.url.toString(), '${ApiEndpoints.baseUrl}/login');
        return http.Response(
          jsonEncode({
            'token': 'test-token',
            'user': {'id': 1, 'name': 'Test'},
          }),
          200,
        );
      }),
    );

    final result = await api.login('test@example.invalid', 'test-only');

    expect(attempts, 2);
    expect(result['token'], 'test-token');
  });

  test(
    'login retains redirect and hosting status on an HTML response',
    () async {
      for (final (status, code) in [
        (200, 'UNREADABLE_RESPONSE'),
        (302, 'UNEXPECTED_REDIRECT'),
        (401, 'UNREADABLE_RESPONSE'),
        (403, 'UNREADABLE_RESPONSE'),
        (419, 'UNREADABLE_RESPONSE'),
        (502, 'SERVER_ERROR'),
      ]) {
        final api = HttpApiService(
          client: MockClient(
            (_) async => http.Response(
              '<html>Host page</html>',
              status,
              headers: {'content-type': 'text/html'},
            ),
          ),
        );
        await expectLater(
          api.login('test@example.invalid', 'test-only'),
          throwsA(
            isA<ServerException>()
                .having((error) => error.statusCode, 'status', status)
                .having((error) => error.code, 'code', code),
          ),
        );
      }
    },
  );

  test(
    'login distinguishes a timeout, DNS and secure connection failures',
    () async {
      for (final (failure, code) in [
        (TimeoutException('sign-in timed out'), 'REQUEST_TIMEOUT'),
        (
          http.ClientException("Failed host lookup: 'app.farmmantra.ug'"),
          'HOST_LOOKUP_FAILED',
        ),
        (
          http.ClientException('Certificate verify failed'),
          'SECURE_CONNECTION_FAILED',
        ),
        (http.ClientException('Connection reset'), 'CONNECTION_FAILED'),
      ]) {
        final api = HttpApiService(
          client: MockClient((_) async => throw failure),
        );
        await expectLater(
          api.login('test@example.invalid', 'test-only'),
          throwsA(
            isA<NetworkException>().having((error) => error.code, 'code', code),
          ),
        );
      }
    },
  );

  test(
    'saved session retries one transport failure without losing its token',
    () async {
      var attempts = 0;
      final api = HttpApiService(
        client: MockClient((request) async {
          attempts++;
          expect(request.headers['authorization'], 'Bearer saved-token');
          expect(request.followRedirects, isFalse);
          if (attempts == 1) throw http.ClientException('Connection reset');
          return http.Response('{"user":{"id":1,"name":"Test"}}', 200);
        }),
      )..setToken('saved-token');

      final user = await api.getProfile();
      expect(user.id, '1');
      expect(attempts, 2);
    },
  );

  test('a saved session needs an identifiable server account', () async {
    final api = HttpApiService(
      client: MockClient((_) async => http.Response('{"user":{}}', 200)),
    );
    await expectLater(
      api.getProfile(),
      throwsA(
        isA<ServerException>().having(
          (error) => error.code,
          'code',
          'INCOMPLETE_PROFILE',
        ),
      ),
    );
  });

  test(
    'a hosting verification page is distinct from invalid credentials',
    () async {
      final api = HttpApiService(
        client: MockClient(
          (_) async => http.Response(
            '<html>Verifying that you are not a robot...</html>',
            200,
            headers: {'content-type': 'text/html'},
          ),
        ),
      );
      final blocked = isA<ServerException>().having(
        (error) => error.code,
        'code',
        'HOSTING_VERIFICATION_REQUIRED',
      );
      await expectLater(
        api.login('test@example.invalid', 'test-only'),
        throwsA(blocked),
      );
      await expectLater(api.getProfile(), throwsA(blocked));
    },
  );

  test('saved sessions do not follow a redirect to web sign-in', () async {
    final api = HttpApiService(
      client: MockClient((request) async {
        expect(request.followRedirects, isFalse);
        expect(request.headers['authorization'], 'Bearer saved-token');
        return http.Response('', 302, headers: {'location': '/login'});
      }),
    )..setToken('saved-token');
    await expectLater(
      api.getProfile(),
      throwsA(
        isA<ServerException>().having(
          (error) => error.code,
          'code',
          'UNEXPECTED_REDIRECT',
        ),
      ),
    );
  });

  test(
    'only a readable API authorization response invalidates a session',
    () async {
      var attempts = 0;
      final api = HttpApiService(
        client: MockClient((_) async {
          attempts++;
          return http.Response('{"message":"Unauthenticated."}', 401);
        }),
      );
      await expectLater(
        api.getProfile(),
        throwsA(
          isA<AuthException>().having(
            (error) => error.statusCode,
            'status',
            401,
          ),
        ),
      );
      expect(attempts, 1);
    },
  );

  test(
    'login rejects a JSON success missing its session credentials',
    () async {
      final api = HttpApiService(
        client: MockClient(
          (_) async => http.Response('{"user":{"id":1}}', 200),
        ),
      );
      await expectLater(
        api.login('test@example.invalid', 'test-only'),
        throwsA(
          isA<ServerException>().having(
            (error) => error.code,
            'code',
            'INCOMPLETE_LOGIN',
          ),
        ),
      );
    },
  );
}
