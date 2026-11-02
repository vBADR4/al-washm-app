// Mock HTTP tests validate the Flutter client only, not hosted Supabase RLS.
import 'dart:async';
import 'dart:convert';

import 'package:alwashm_app/data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _publicItem = ContentItem(
  id: 'mock-public',
  kind: 'news',
  title: 'MOCK TEST PUBLIC',
  published: true,
);
const _draftItem = ContentItem(
  id: 'mock-draft',
  kind: 'news',
  title: 'MOCK TEST DRAFT',
);

class _Backend {
  bool adminAllowed = true;
  bool failRpc = false;
  bool failPassword = false;
  int mutationRequests = 0;
  Completer<http.Response>? delayedFeed;
  Completer<void>? feedStarted;
  late final http.Client httpClient = MockClient((request) async {
    final response = await handle(request);
    // Postgrest 2.9 reads response.request.method when parsing successful replies.
    return http.Response.bytes(
      response.bodyBytes,
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  });
  late final SupabaseClient client = SupabaseClient(
    'https://mock-project.invalid',
    'sb_publishable_mock_client_key_for_unit_tests',
    httpClient: httpClient,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
    postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
  );

  http.Response jsonResponse(Object body, [int status = 200]) => http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Map<String, dynamic> sessionBody() {
    const userId = '711d5ff4-cc61-4000-8000-000000000001';
    final expires =
        DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
        1000;
    String encode(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final token =
        '${encode({'alg': 'HS256', 'typ': 'JWT'})}.'
        '${encode({'sub': userId, 'role': 'authenticated', 'exp': expires})}.'
        'bW9jay1zaWduYXR1cmU';
    return {
      'access_token': token,
      'refresh_token': 'mock-refresh-token-only',
      'token_type': 'bearer',
      'expires_in': 3600,
      'user': {
        'id': userId,
        'aud': 'authenticated',
        'email': 'mock@alwashm-test.invalid',
        'app_metadata': <String, dynamic>{},
        // A user's editable metadata must never override the server RPC.
        'user_metadata': {'role': 'admin', 'is_admin': true},
        'created_at': '2026-11-02T00:00:00Z',
      },
    };
  }

  Future<http.Response> handle(http.Request request) async {
    switch (request.url.path) {
      case '/auth/v1/token':
        if (failPassword) {
          return jsonResponse({
            'error': 'invalid_grant',
            'error_description': 'Mock credentials rejected',
          }, 400);
        }
        return jsonResponse(sessionBody());
      case '/auth/v1/logout':
        return jsonResponse(<String, dynamic>{});
      case '/rest/v1/rpc/is_admin':
        if (failRpc) {
          throw http.ClientException('Mock network unavailable', request.url);
        }
        return jsonResponse(adminAllowed);
      case '/rest/v1/content_items':
        if (request.method != 'GET') {
          mutationRequests++;
          return jsonResponse([_draftItem.toJson()]);
        }
        if (delayedFeed != null) {
          if (!(feedStarted?.isCompleted ?? true)) feedStarted!.complete();
          return delayedFeed!.future;
        }
        return jsonResponse([_publicItem.toJson(), _draftItem.toJson()]);
      default:
        throw StateError('Unexpected mocked endpoint: ${request.url.path}');
    }
  }

  Future<void> close() async {
    await client.dispose();
    httpClient.close();
  }
}

Future<ContentRepository> _repository(_Backend backend) async {
  final repo = ContentRepository(
    client: backend.client,
    preferences: await SharedPreferences.getInstance(),
    cacheNamespace: 'mock-project.invalid',
  );
  addTearDown(() async {
    repo.dispose();
    await backend.close();
  });
  return repo;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'RPC denial clears role and drafts despite editable admin metadata',
    () async {
      final backend = _Backend()..adminAllowed = false;
      final repo = await _repository(backend);
      repo.isAdmin = true;
      repo.items = [_publicItem, _draftItem];

      await expectLater(
        repo.signIn('mock@alwashm-test.invalid', 'mock-password-only'),
        throwsStateError,
      );

      expect(repo.isAdmin, isFalse);
      expect(repo.items.map((item) => item.id), [_publicItem.id]);
      expect(backend.client.auth.currentSession, isNull);
      expect(backend.mutationRequests, 0);
    },
  );

  test('password failure cannot preserve a previous admin flag', () async {
    final backend = _Backend()..failPassword = true;
    final repo = await _repository(backend);
    repo.isAdmin = true;
    repo.items = [_draftItem];

    await expectLater(
      repo.signIn('mock@alwashm-test.invalid', 'mock-password-only'),
      throwsStateError,
    );

    expect(repo.isAdmin, isFalse);
    expect(repo.items, isEmpty);
    expect(backend.client.auth.currentSession, isNull);
  });

  test(
    'RPC network failure after login clears the local auth session',
    () async {
      final backend = _Backend()..failRpc = true;
      final repo = await _repository(backend);
      repo.isAdmin = true;
      repo.items = [_draftItem];

      await expectLater(
        repo.signIn('mock@alwashm-test.invalid', 'mock-password-only'),
        throwsA(isA<http.ClientException>()),
      );

      expect(repo.isAdmin, isFalse);
      expect(repo.items, isEmpty);
      expect(backend.client.auth.currentSession, isNull);
    },
  );

  test(
    'admin drafts are readable but only published rows enter the cache',
    () async {
      final backend = _Backend();
      final repo = await _repository(backend);

      await repo.signIn('mock@alwashm-test.invalid', 'mock-password-only');

      expect(repo.isAdmin, isTrue);
      expect(repo.ofKind('news', includeDrafts: true).length, 2);
      expect(repo.ofKind('news').map((item) => item.id), [_publicItem.id]);
      final saved = jsonDecode(
        repo.preferences.getString('alwashm_public_v1_mock-project.invalid')!,
      ) as List;
      expect(saved.map((row) => (row as Map)['id']), [_publicItem.id]);
    },
  );

  test(
    'failed authorization blocks a write and clears existing drafts',
    () async {
      final backend = _Backend();
      final repo = await _repository(backend);
      await repo.signIn('mock@alwashm-test.invalid', 'mock-password-only');
      backend.failRpc = true;

      await expectLater(
        repo.save(_draftItem),
        throwsA(isA<http.ClientException>()),
      );

      expect(repo.isAdmin, isFalse);
      expect(repo.items.map((item) => item.id), [_publicItem.id]);
      expect(backend.mutationRequests, 0);
    },
  );

  test(
    'an auth sign-out clears drafts from an already running feed request',
    () async {
      final backend = _Backend();
      final repo = await _repository(backend);
      await repo.signIn('mock@alwashm-test.invalid', 'mock-password-only');
      backend.delayedFeed = Completer<http.Response>();
      backend.feedStarted = Completer<void>();

      final refreshing = repo.refresh();
      await backend.feedStarted!.future;
      // Bypass repository.signOut to prove the auth subscription handles it.
      await backend.client.auth.signOut(scope: SignOutScope.local);
      await Future<void>.delayed(Duration.zero);
      expect(repo.isAdmin, isFalse);
      expect(repo.items.any((item) => !item.published), isFalse);

      backend.delayedFeed!.complete(
        backend.jsonResponse([_publicItem.toJson(), _draftItem.toJson()]),
      );
      await refreshing;

      expect(repo.isAdmin, isFalse);
      expect(repo.items.map((item) => item.id), [_publicItem.id]);
    },
  );
}
