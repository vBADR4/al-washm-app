import 'package:alwashm_app/data.dart';
import 'package:alwashm_app/live_match.dart';
import 'package:alwashm_app/screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ContentItem _fixture({
  String status = 'live',
  String? minute = '37:12',
  String? phase = 'الشوط الأول',
  DateTime? verified,
  bool stale = false,
  List<Map<String, dynamic>>? events,
}) => ContentItem(
  id: 'synthetic-live-fixture',
  kind: 'match',
  title: 'مباراة اختبار الواجهة',
  sourceUrl: 'https://www.saff.com.sa/championship.php?id=417',
  verifiedAt: verified ?? DateTime.now().toUtc(),
  published: true,
  details: {
    'home': 'الوشم',
    'away': 'منافس الاختبار',
    'home_id': '24',
    'away_id': '99',
    'home_score': 1,
    'away_score': 1,
    'status': status,
    'competition': 'بطولة اختبار الواجهة',
    'live_minute': minute,
    'live_phase': phase,
    'live_stale': stale,
    'live_events':
        events ??
        [
          {
            'id': 'one',
            'team_id': '24',
            'player': 'لاعب اختبار أ',
            'minute': '21',
            'type': 'goal',
          },
          {
            'id': 'two',
            'team_id': '99',
            'player': 'لاعب اختبار ب',
            'minute': '34',
            'type': 'penalty_goal',
          },
        ],
  },
);

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: const [Locale('ar')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void _phone(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test(
    'source live state and verification age control freshness, never kickoff',
    () {
      final now = DateTime.utc(2026, 11, 8, 12, 37);
      expect(liveSnapshotIsFresh(_fixture(verified: now), now: now), isTrue);
      expect(
        liveSnapshotIsFresh(
          _fixture(verified: now.subtract(const Duration(minutes: 4))),
          now: now,
        ),
        isFalse,
      );
      expect(
        liveSnapshotIsFresh(_fixture(verified: now, stale: true), now: now),
        isFalse,
      );
      expect(
        currentLiveMatches([
          _fixture(status: 'scheduled'),
          _fixture(status: 'unconfirmed'),
          _fixture(status: 'finished'),
        ]),
        isEmpty,
      );
      expect(
        currentLiveMatches([_fixture(verified: now)], now: now),
        hasLength(1),
      );
      expect(
        currentLiveMatches([
          _fixture(verified: now.subtract(const Duration(minutes: 5))),
        ], now: now),
        hasLength(1),
      );
      expect(
        currentLiveMatches([
          _fixture(verified: now.subtract(const Duration(hours: 24))),
          _fixture(verified: now.add(const Duration(minutes: 1))),
        ], now: now),
        isEmpty,
      );
    },
  );

  testWidgets(
    'shows exact official minute and both scorer lists at 320px without ticking',
    (tester) async {
      _phone(tester, 320);
      await tester.pumpWidget(_host(LiveMatchCard(item: _fixture())));
      await tester.pumpAndSettle();
      expect(find.text('مباشر من المصدر'), findsOneWidget);
      expect(find.text('37:12'), findsOneWidget);
      expect(find.text('الشوط الأول'), findsOneWidget);
      expect(find.textContaining('لاعب اختبار أ'), findsOneWidget);
      expect(find.textContaining('لاعب اختبار ب'), findsOneWidget);
      expect(find.textContaining('(جزاء)'), findsOneWidget);
      expect(find.byKey(const ValueKey('live-score')), findsOneWidget);
      await tester.pump(const Duration(seconds: 35));
      expect(find.text('37:12'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'stale snapshot is labeled and missing official minute is never inferred at large text',
    (tester) async {
      _phone(tester, 320);
      await tester.pumpWidget(
        _host(
          LiveMatchCard(
            item: _fixture(
              minute: null,
              phase: null,
              verified: DateTime.now().subtract(const Duration(minutes: 5)),
              events: [],
            ),
          ),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('مباشر من المصدر'), findsNothing);
      expect(find.textContaining('آخر تحديث محفوظ'), findsOneWidget);
      expect(find.text('وقت المباراة غير معلن'), findsOneWidget);
      expect(find.text('الأسماء غير معلنة'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'explicit team identity prevents duplicated scorers and empty IDs keep distinct goals',
    (tester) async {
      _phone(tester, 320);
      await tester.pumpWidget(
        _host(
          LiveMatchCard(
            item: _fixture(
              events: [
                {
                  'id': '',
                  'team_id': '24',
                  'side': 'away',
                  'player': 'مسجل اختبار أول طويل الاسم',
                  'minute': '45+2',
                  'type': 'goal',
                },
                {
                  'id': '',
                  'team_id': '99',
                  'side': 'home',
                  'player': 'مسجل اختبار ثان طويل الاسم',
                  'minute': '51',
                  'type': 'penalty_goal',
                },
                {
                  'id': 'unassigned',
                  'team_id': 'not-a-team-in-this-match',
                  'side': 'home',
                  'player': 'حدث لا ينسب بالتخمين',
                  'minute': '53',
                  'type': 'goal',
                },
              ],
            ),
          ),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('مسجل اختبار أول'), findsOneWidget);
      expect(find.textContaining('مسجل اختبار ثان'), findsOneWidget);
      expect(find.textContaining('45+2'), findsOneWidget);
      expect(find.textContaining('حدث لا ينسب'), findsNothing);
      expect(find.textContaining('بعض أحداث المصدر'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'finished scorers show a final result without stale warnings or an invented clock',
    (tester) async {
      _phone(tester, 320);
      await tester.pumpWidget(_host(LiveMatchCard(item: _fixture()), scale: 2));
      await tester.pumpAndSettle();
      expect(find.text('مباشر من المصدر'), findsOneWidget);
      await tester.pumpWidget(
        _host(
          LiveMatchCard(
            item: _fixture(
              status: 'finished',
              phase: 'انتهت',
              minute: null,
              stale: true,
              verified: DateTime.now().subtract(const Duration(days: 5)),
            ),
          ),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('انتهت المباراة'), findsOneWidget);
      expect(find.text('انتهت'), findsOneWidget);
      expect(find.textContaining('المتابعة غير مؤكدة'), findsNothing);
      expect(find.text('وقت المباراة غير معلن'), findsNothing);
      expect(find.text('الوقت والنتيجة عند آخر تحقق'), findsNothing);
      expect(find.text('مباشر من المصدر'), findsNothing);
      expect(find.byKey(const ValueKey('official-match-clock')), findsNothing);
      expect(
        find.byKey(const ValueKey('official-match-final-state')),
        findsOneWidget,
      );
      expect(find.textContaining('لاعب اختبار أ'), findsOneWidget);
      expect(find.textContaining('لاعب اختبار ب'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              (widget.properties.label?.startsWith('النتيجة النهائية:') ??
                  false),
        ),
        findsOneWidget,
      );
      expect(find.text('90'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'home puts live above upcoming then preserves final scorers without a current heading',
    (tester) async {
      _phone(tester, 430);
      SharedPreferences.setMockInitialValues({});
      final repo =
          ContentRepository(preferences: await SharedPreferences.getInstance())
            ..items = [
              _fixture(),
              ContentItem(
                id: 'upcoming-fixture',
                kind: 'match',
                title: 'الموعد القادم للاختبار',
                published: true,
                details: {
                  'status': 'scheduled',
                  'home': 'الوشم',
                  'away': 'منافس الموعد القادم',
                  'kickoff': DateTime.now()
                      .add(const Duration(days: 3))
                      .toUtc()
                      .toIso8601String(),
                },
              ),
            ];
      addTearDown(repo.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(body: HomeScreen(repository: repo)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('المباراة الحالية'));
      await tester.pumpAndSettle();
      final body = tester.widget<ListView>(find.byType(ListView).first);
      final children =
          (body.childrenDelegate as SliverChildListDelegate).children;
      final liveIndex = children.indexWhere(
        (widget) => widget is CurrentMatchSection,
      );
      final upcomingIndex = children.indexWhere(
        (widget) => widget is MatchCard,
      );
      expect(liveIndex, greaterThanOrEqualTo(0));
      expect(upcomingIndex, greaterThanOrEqualTo(0));
      expect(liveIndex, lessThan(upcomingIndex));
      expect(find.text('المباراة الحالية'), findsOneWidget);

      repo.items = [_fixture(status: 'finished', phase: 'انتهت', minute: null)];
      repo.currentMatchStatus = CurrentMatchStatus.none;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(body: HomeScreen(repository: repo)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('المباراة الحالية'), findsOneWidget);
      expect(find.text('لا توجد مباراة حالية'), findsOneWidget);
      await tester.ensureVisible(find.text('آخر نتيجة مؤكدة'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveMatchCard), findsOneWidget);
      expect(find.text('انتهت المباراة'), findsOneWidget);
      expect(find.textContaining('لاعب اختبار أ'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
