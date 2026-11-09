import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:alwashm_app/data.dart';
import 'package:alwashm_app/screens.dart';

Future<ContentRepository> _testRepository(List<ContentItem> fixtures) async {
  SharedPreferences.setMockInitialValues({});
  return ContentRepository(preferences: await SharedPreferences.getInstance())
    ..items = fixtures;
}

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
  theme: ThemeData(splashFactory: NoSplash.splashFactory),
  locale: const Locale('ar'),
  supportedLocales: const [Locale('ar')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(body: child),
);

void _phone(WidgetTester tester, double width, {double height = 1100}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

ContentItem _matchFixture(
  String id,
  String season,
  String status,
  DateTime kickoff,
  String opponent, {
  int? homeScore,
  int? awayScore,
}) => ContentItem(
  id: id,
  kind: 'match',
  title: 'مباراة اختبار: $opponent',
  sourceUrl: 'https://example.com/test-fixtures/$id',
  verifiedAt: DateTime.utc(2026, 11, 2),
  published: true,
  details: {
    'home': 'الوشم',
    'away': opponent,
    'season': season,
    'competition': 'بطولة اختبار',
    'round': 1,
    'kickoff': kickoff.toUtc().toIso8601String(),
    'venue': 'ملعب اختبار',
    'status': status,
    'home_score': homeScore,
    'away_score': awayScore,
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'season choice and finished filter use the selected archive at 320px',
    (tester) async {
      _phone(tester, 320);
      final current = _matchFixture(
        'current-fixture',
        '2026–2027',
        'scheduled',
        DateTime.now().add(const Duration(days: 3)),
        'منافس حالي للاختبار',
      );
      final completed = _matchFixture(
        'archive-finished',
        '2025–2026',
        'finished',
        DateTime.utc(2025, 10, 10, 12),
        'منافس أرشيفي للاختبار',
        homeScore: 2,
        awayScore: 1,
      );
      final postponed = _matchFixture(
        'archive-postponed',
        '2025–2026',
        'postponed',
        DateTime.utc(2025, 10, 15, 12),
        'منافس مؤجل للاختبار',
      );
      final repo = await _testRepository([current, completed, postponed]);
      addTearDown(repo.dispose);
      await tester.pumpWidget(_host(MatchesScreen(repository: repo)));
      await tester.pumpAndSettle();
      expect(find.text('1 مباراة'), findsOneWidget);
      expect(
        tester.widget<MatchCard>(find.byType(MatchCard)).item.id,
        current.id,
      );

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025–2026').last);
      await tester.pumpAndSettle();
      expect(find.text('2 مباراة'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'المنتهية'));
      await tester.pumpAndSettle();
      expect(find.text('1 مباراة'), findsOneWidget);
      final visible = tester.widget<MatchCard>(find.byType(MatchCard));
      expect(visible.item.id, completed.id);
      expect(visible.item.value('status'), 'finished');
      expect(find.text('منافس مؤجل للاختبار'), findsNothing);
      expect(find.text('منافس حالي للاختبار'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'published standings JSON keeps its points and source note at 430px',
    (tester) async {
      _phone(tester, 430);
      final source = await tester.runAsync(
        () => rootBundle.loadString('assets/data/football.json'),
      );
      final records = (jsonDecode(source!) as List)
          .map(
            (value) =>
                ContentItem.fromJson(Map<String, dynamic>.from(value as Map)),
          )
          .where((item) => item.kind == 'standings' && item.published)
          .toList();
      final published = records.firstWhere(
        (item) => (item.details['rows'] as List).whereType<Map>().any(
          (row) => (row['points_note']?.toString() ?? '').isNotEmpty,
        ),
      );
      expect(published.sourceUrl, startsWith('https://www.saff.com.sa/'));
      expect(published.verifiedAt, isNotNull);
      final rows = (published.details['rows'] as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      final sourcePoints = rows
          .map((row) => row['points']?.toString() ?? '—')
          .toList();
      final repo = await _testRepository([published]);
      addTearDown(repo.dispose);
      await tester.pumpWidget(
        _host(
          StandingsScreen(
            repository: repo,
            initialSeason: published.value('season'),
          ),
          scale: 1.4,
        ),
      );
      await tester.pumpAndSettle();
      final table = tester.widget<DataTable>(find.byType(DataTable));
      expect(table.rows.length, rows.length);
      expect(
        table.rows.map((row) => (row.cells.last.child as Text).data).toList(),
        sourcePoints,
      );
      final noted = rows.firstWhere(
        (row) => (row['points_note']?.toString() ?? '').isNotEmpty,
      );
      final note =
          '${noted['team'] ?? noted['name'] ?? 'الفريق'} — ملاحظة المصدر: ${noted['points_note']}';
      await tester.scrollUntilVisible(
        find.text(note),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text(note), findsOneWidget);
      expect(published.details['rows'], rows);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'partial player list discloses its scope and opens a profile with missing fields',
    (tester) async {
      _phone(tester, 430);
      final player = ContentItem.fromJson(
        jsonDecode(r'''
      {"id":"test-player-without-photo","kind":"player","title":"لاعب اختبار بلا صورة",
       "body":"ملف اختبار للواجهة فقط.","published":true,"image_url":null,
       "source_url":"https://example.com/test-fixtures/player","source_date":null,
       "verified_at":"2026-11-02T09:00:00Z",
       "details":{"number":null,"position":null,"nationality":null,
         "season":"2026–2027","roster_scope":"match_participant"}}
    ''') as Map<String, dynamic>,
      );
      final repo = await _testRepository([player]);
      addTearDown(repo.dispose);
      await tester.pumpWidget(_host(TeamScreen(repository: repo), scale: 1.4));
      await tester.pumpAndSettle();
      expect(find.textContaining('هذه قائمة جزئية'), findsOneWidget);
      expect(find.byIcon(Icons.person_rounded), findsOneWidget);
      expect(find.text('#null'), findsNothing);
      await tester.ensureVisible(find.text(player.title));
      await tester.tap(find.text(player.title));
      await tester.pumpAndSettle();
      expect(find.byType(ContentDetailScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('رقم القميص: غير معلن'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('رقم القميص: غير معلن'), findsOneWidget);
      expect(find.text('الجنسية: غير معلن'), findsOneWidget);
      expect(find.textContaining('2026–2027'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
