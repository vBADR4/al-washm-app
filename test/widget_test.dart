import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alwashm_app/app.dart';
import 'package:alwashm_app/data.dart';

Future<ContentRepository> localRepo() async {
  SharedPreferences.setMockInitialValues({});
  final repo = ContentRepository(
    preferences: await SharedPreferences.getInstance(),
  );
  await repo.initialize();
  return repo;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Saudi display uses UTC+3 across midnight', () {
    final time = saudiTime(DateTime.parse('2026-11-02T22:30:00Z'));
    expect(time.day, 3);
    expect(time.hour, 1);
    expect(time.minute, 30);
    expect(
      dateLabel(DateTime.parse('2026-11-03T12:15:00Z'), withTime: true),
      contains('15:15'),
    );
  });
  test('server keys and editable user roles are rejected', () {
    String jwt(String role) =>
        'header.${base64Url.encode(utf8.encode(jsonEncode({'role': role})))}.sig';
    expect(isPublicClientKey('sb_secret_this_must_never_ship'), isFalse);
    expect(isPublicClientKey(jwt('service_role')), isFalse);
    expect(isPublicClientKey(jwt('authenticated')), isFalse);
    expect(isPublicClientKey(jwt('anon')), isTrue);
    expect(isPublicClientKey('sb_publishable_public_example_key'), isTrue);
    expect(isPublicClientKey(''), isFalse);
  });
  test('bundled records are sourced and never invent match scores', () async {
    final repo = await localRepo();
    expect(repo.items, isNotEmpty);
    expect(repo.items.map((e) => e.id).toSet().length, repo.items.length);
    for (final item in repo.items) {
      expect(item.sourceUrl, startsWith('https://'));
      expect(item.verifiedAt, isNotNull);
      expect(contentKinds.containsKey(item.kind), isTrue);
      if (item.kind == 'match') {
        expect(item.value('season'), isNotEmpty);
        expect(item.kickoff, isNotNull);
        if (item.value('status') == 'finished') {
          expect(item.details['home_score'], isA<int>());
          expect(item.details['away_score'], isA<int>());
        }
        if (item.value('status') != 'finished') {
          expect(item.details['home_score'], isNull);
          expect(item.details['away_score'], isNull);
        }
      }
    }
    expect(repo.seasons, contains('2026–2027'));
    expect(
      repo.ofKind('match').where((e) => e.value('status') == 'finished'),
      isNotEmpty,
    );
    repo.dispose();
  });
  test(
    'local admin CRUD persists separately and hides drafts from fans',
    () async {
      final repo = await localRepo();
      const draft = ContentItem(
        id: 'test-local-draft',
        kind: 'news',
        title: 'محتوى اختبار محلي',
        published: false,
      );
      await expectLater(repo.save(draft), throwsStateError);
      repo.enableLocalEditor();
      await repo.save(draft);
      expect(repo.ofKind('news').any((e) => e.id == draft.id), isFalse);
      expect(
        repo.ofKind('news', includeDrafts: true).any((e) => e.id == draft.id),
        isTrue,
      );
      final second = ContentRepository(preferences: repo.preferences);
      await second.initialize();
      expect(second.items.any((e) => e.id == draft.id), isTrue);
      expect(
        second.ofKind('news', includeDrafts: true).any((e) => e.id == draft.id),
        isFalse,
      );
      second.enableLocalEditor();
      await second.delete(draft);
      expect(second.items.any((e) => e.id == draft.id), isFalse);
      await second.resetLocal();
      expect(second.items.length, greaterThan(0));
      second.dispose();
      repo.dispose();
    },
  );
  testWidgets('phone navigation and local admin work in RTL', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = (await tester.runAsync(localRepo))!;
    await tester.pumpWidget(AlwashmApp(repository: repo));
    await tester.pumpAndSettle();
    expect(
      Directionality.of(tester.element(find.byType(NavigationBar))),
      TextDirection.rtl,
    );
    expect(find.textContaining('نسخة محلية للاستعراض'), findsOneWidget);
    for (final label in ['المباريات', 'الفريق', 'النادي', 'الرئيسية']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byTooltip('إدارة المحتوى'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بدء تجربة الإدارة المحلية'));
    await tester.pumpAndSettle();
    expect(find.text('إضافة محتوى'), findsOneWidget);
    await tester.tap(find.text('إضافة محتوى'));
    await tester.pumpAndSettle();
    expect(
      find.text('تجربة محلية: الحفظ والصور على هذا الجهاز فقط.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });
  testWidgets('small phone with large Arabic text has no layout errors', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = (await tester.runAsync(localRepo))!;
    await tester.pumpWidget(AlwashmApp(repository: repo));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(NavigationBar));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(MediaQuery.sizeOf(context).width, 320);
    for (final label in ['الرئيسية', 'المباريات', 'الفريق', 'النادي']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    repo.dispose();
  });
}
