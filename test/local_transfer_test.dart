import 'dart:convert';

import 'package:alwashm_app/data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jJxkAAAAASUVORK5CYII=';

class _SharedBackend {
  final rows = <String, Map<String, dynamic>>{};
  int uploads = 0, mutations = 0, deletes = 0;
  bool failInsert = false, allowed = true, raceUpdate = false;
  int version = 0;

  Map<String, dynamic> session() {
    const id = '711d5ff4-cc61-4000-8000-000000000001';
    String enc(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final token =
        '${enc({'alg': 'HS256', 'typ': 'JWT'})}.${enc({'sub': id, 'role': 'authenticated', 'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600})}.bW9jaw';
    return {
      'access_token': token,
      'refresh_token': 'mock-refresh-only',
      'token_type': 'bearer',
      'expires_in': 3600,
      'user': {
        'id': id,
        'aud': 'authenticated',
        'email': 'mock@example.invalid',
        'app_metadata': {},
        'user_metadata': {},
        'created_at': '2026-11-09T00:00:00Z',
      },
    };
  }

  SupabaseClient client() {
    final transport = MockClient((request) async {
      Object payload;
      var status = 200;
      final path = request.url.path;
      final signedIn =
          (request.headers['authorization'] ?? '').split('.').length == 3;
      if (path == '/auth/v1/token') {
        payload = session();
      } else if (path == '/auth/v1/logout') {
        payload = <String, dynamic>{};
      } else if (path == '/rest/v1/rpc/is_admin') {
        payload = allowed && signedIn;
      } else if (path.startsWith('/storage/v1/object/club-media/')) {
        expect(signedIn && allowed, isTrue);
        expect(
          latin1
              .decode(request.bodyBytes)
              .contains(latin1.decode(base64Decode(_png))),
          isTrue,
        );
        uploads++;
        payload = {'Key': path.replaceFirst('/storage/v1/object/', '')};
      } else if (path == '/rest/v1/content_items') {
        final filter = request.url.queryParameters['id'];
        final id = filter?.replaceFirst('eq.', '');
        if (request.method == 'GET') {
          payload = rows.values
              .where(
                (row) =>
                    (id == null || row['id'] == id) &&
                    (signedIn && allowed || row['published'] == true),
              )
              .toList();
        } else if (!signedIn || !allowed) {
          status = 403;
          payload = {'code': '42501', 'message': 'Denied'};
        } else if (request.method == 'DELETE') {
          deletes++;
          payload = <Object>[];
        } else {
          final item = Map<String, dynamic>.from(
            jsonDecode(request.body) as Map,
          );
          final itemId = item['id'] as String;
          final updating = request.method == 'PATCH';
          if (failInsert && !updating) {
            status = 503;
            payload = {
              'code': 'MOCK_OFFLINE',
              'message': 'Mock connection failure',
            };
          } else if (updating && raceUpdate) {
            payload = <Object>[];
          } else if (!updating &&
              rows.containsKey(itemId) &&
              !request.headers.containsKey('prefer')) {
            status = 409;
            payload = {'code': '23505', 'message': 'Existing row'};
          } else {
            if (updating) {
              expect(
                request.url.queryParameters['updated_at'],
                'eq.${rows[itemId]!['updated_at']}',
              );
            }
            item['updated_at'] = DateTime.utc(
              2026,
              11,
              9,
              0,
              0,
              ++version,
            ).toIso8601String();
            rows[itemId] = item;
            mutations++;
            payload = [item];
          }
        }
        if (status < 400 &&
            (request.headers['accept'] ?? '').contains('vnd.pgrst.object') &&
            payload is List) {
          payload = payload.single;
        }
      } else {
        throw StateError('Unexpected mock endpoint $path');
      }
      return http.Response(
        jsonEncode(payload),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: request,
      );
    });
    final result = SupabaseClient(
      'https://shared-test.invalid',
      'sb_publishable_mock_client_key_for_unit_tests',
      httpClient: transport,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
    );
    addTearDown(() async {
      await result.dispose();
      transport.close();
    });
    return result;
  }
}

ContentItem _product(int index) => ContentItem(
  id: 'local-product-$index',
  kind: 'product',
  title: 'Local product $index',
  body: 'Product description',
  published: true,
  imageUrl: 'data:image/png;base64,$_png',
  details: {
    'price_halalas': 1000 + index,
    'available': true,
    'purchase_url': 'https://example.invalid/product/$index',
  },
);

Future<ContentRepository> _admin(
  _SharedBackend backend,
  List<ContentItem> items,
) async {
  SharedPreferences.setMockInitialValues({
    'alwashm_local_v2': jsonEncode({
      'overrides': items.map((item) => item.toJson()).toList(),
      'deleted': ['never-delete-shared-content'],
    }),
  });
  final repo = ContentRepository(
    client: backend.client(),
    preferences: await SharedPreferences.getInstance(),
    cacheNamespace: 'shared-test.invalid',
  );
  addTearDown(repo.dispose);
  await repo.signIn('mock@example.invalid', 'mock-password-only');
  return repo;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('six local products and images reach a separate client; shared updates and hiding propagate', () async {
    final backend = _SharedBackend();
    final products = List.generate(6, _product);
    final admin = await _admin(backend, products);
    final original = admin.preferences.getString('alwashm_local_v2');
    SharedPreferences.setMockInitialValues({});
    final viewer = ContentRepository(
      client: backend.client(),
      preferences: await SharedPreferences.getInstance(),
      cacheNamespace: 'independent-viewer',
    );
    addTearDown(viewer.dispose);
    await viewer.initialize();
    expect(viewer.items, isEmpty);
    for (final item in await admin.localTransferCandidates()) {
      await admin.transferLocalItem(item);
    }
    await viewer.refresh();
    expect(viewer.ofKind('product'), hasLength(6));
    expect(
      viewer.items.every(
        (item) => item.imageUrl!.startsWith(
          'https://shared-test.invalid/storage/v1/object/public/club-media/',
        ),
      ),
      isTrue,
    );
    expect(backend.uploads, 6);
    expect(backend.deletes, 0);
    expect(await admin.localTransferCandidates(), isEmpty);
    expect(admin.preferences.getString('alwashm_local_v2'), original);
    expect(
      admin.preferences.getString('alwashm_local_transfer_original_v2'),
      original,
    );
    final first = viewer.items.first;
    await admin.save(
      ContentItem.fromJson({
        ...first.toJson(),
        'title': 'Changed on another device',
        'details': {...first.details, 'price_halalas': 5500},
      }),
    );
    await viewer.refresh();
    expect(
      viewer.items.firstWhere((item) => item.id == first.id).title,
      'Changed on another device',
    );
    expect(
      viewer.items
          .firstWhere((item) => item.id == first.id)
          .details['price_halalas'],
      5500,
    );
    await admin.save(
      ContentItem.fromJson({...first.toJson(), 'published': false}),
    );
    await viewer.refresh();
    expect(viewer.ofKind('product'), hasLength(5));
  });

  test('failed database write retains local original and reuses uploaded image on retry', () async {
    final backend = _SharedBackend();
    final item = _product(1);
    final admin = await _admin(backend, [item]);
    final original = admin.preferences.getString('alwashm_local_v2');
    backend.failInsert = true;
    await expectLater(
      admin.transferLocalItem(item),
      throwsA(isA<PostgrestException>()),
    );
    expect(backend.rows, isEmpty);
    expect(backend.uploads, 1);
    expect(admin.preferences.getString('alwashm_local_v2'), original);
    expect(await admin.localTransferCandidates(), hasLength(1));
    backend.failInsert = false;
    await admin.transferLocalItem(item);
    expect(backend.uploads, 1);
    expect(backend.rows, hasLength(1));
    expect(await admin.localTransferCandidates(), isEmpty);
  });

  test('conflicting shared data needs explicit review and concurrent changes are protected', () async {
    final backend = _SharedBackend();
    final local = _product(2);
    final remote = ContentItem.fromJson({
      ...local.toJson(),
      'title': 'Existing shared product',
      'image_url': 'https://example.invalid/photo.png',
    });
    backend.rows[local.id] = {
      ...remote.toJson(),
      'updated_at': '2026-11-09T00:00:00.000Z',
    };
    final admin = await _admin(backend, [local]);
    await expectLater(
      admin.transferLocalItem(local),
      throwsA(isA<LocalTransferConflict>()),
    );
    expect(backend.mutations, 0);
    expect(backend.uploads, 0);
    backend.raceUpdate = true;
    await expectLater(
      admin.transferLocalItem(local, replaceRemote: remote),
      throwsStateError,
    );
    expect(backend.rows[local.id]!['title'], remote.title);
    backend.raceUpdate = false;
    await admin.transferLocalItem(local, replaceRemote: remote);
    expect(backend.rows[local.id]!['title'], local.title);
    expect(backend.uploads, 1);
  });

  test(
    'authorization failure cannot transfer or silently save to local storage',
    () async {
      final backend = _SharedBackend();
      final item = _product(3);
      final admin = await _admin(backend, [item]);
      final original = admin.preferences.getString('alwashm_local_v2');
      backend.allowed = false;
      await expectLater(admin.transferLocalItem(item), throwsStateError);
      expect(backend.uploads, 0);
      expect(backend.mutations, 0);
      expect(admin.preferences.getString('alwashm_local_v2'), original);
      final local = ContentRepository(
        preferences: admin.preferences,
        allowLocalEditing: false,
      );
      addTearDown(local.dispose);
      expect(local.enableLocalEditor, throwsStateError);
      local.localEditor = true;
      await expectLater(local.save(item), throwsStateError);
    },
  );
}
