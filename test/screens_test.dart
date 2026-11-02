import 'package:alwashm_app/data.dart';
import 'package:alwashm_app/screens.dart';
import 'package:alwashm_app/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ContentRepository> _repository(List<ContentItem> items) async {
  SharedPreferences.setMockInitialValues({});
  return ContentRepository(preferences: await SharedPreferences.getInstance())
    ..items = items;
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

ContentItem _fixture(
  String id,
  String status,
  DateTime kickoff, {
  int? homeScore,
  int? awayScore,
}) => ContentItem(
  id: id,
  kind: 'match',
  title: 'مباراة اختبار',
  published: true,
  details: {
    'home': 'الوشم',
    'away': 'منافس للاختبار',
    'season': 'موسم اختبار',
    'status': status,
    'kickoff': kickoff.toUtc().toIso8601String(),
    'home_score': homeScore,
    'away_score': awayScore,
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('source day stays correct at Saudi midnight', (tester) async {
    final item = ContentItem(
      id: 'date-test',
      kind: 'achievement',
      title: 'اختبار التاريخ',
      sourceDate: DateTime.parse('2023-06-04T00:00:00+03:00'),
    );
    await tester.pumpWidget(_host(SourceCard(item: item)));
    expect(find.text('تاريخ المحتوى: 4 يونيو 2023'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('match UI uses Saudi timezone when UTC crosses midnight', () {
    expect(
      saudiMatchDate(DateTime.parse('2026-11-02T22:30:00Z')),
      '3 نوفمبر 2026 · 1:30 ص',
    );
  });

  test(
    'next match excludes past and provisional fixtures even with a date',
    () {
      final now = DateTime.now();
      final first = _fixture(
        'first',
        'scheduled',
        now.add(const Duration(days: 2)),
      );
      final second = _fixture(
        'second',
        'scheduled',
        now.add(const Duration(days: 3)),
      );
      final provisional = _fixture(
        'provisional',
        'unconfirmed',
        now.add(const Duration(days: 1)),
      );
      final cancelled = _fixture(
        'cancelled',
        'cancelled',
        now.add(const Duration(hours: 1)),
      );
      final past = _fixture(
        'past',
        'scheduled',
        now.subtract(const Duration(days: 1)),
      );
      final completed = _fixture(
        'completed',
        'finished',
        now.add(const Duration(days: 1)),
      );
      expect(
        upcomingMatches([
          second,
          provisional,
          cancelled,
          completed,
          past,
          first,
        ]).map((item) => item.id),
        ['first', 'second'],
      );
    },
  );

  testWidgets(
    'finished match score follows its teams in RTL and has a spoken label',
    (tester) async {
      final semantics = tester.ensureSemantics();

      final item = _fixture(
        'result',
        'finished',
        DateTime.utc(2026, 1, 1),
        homeScore: 2,
        awayScore: 1,
      );
      final repo = await _repository([item]);
      addTearDown(repo.dispose);
      await tester.pumpWidget(
        _host(
          SingleChildScrollView(
            child: MatchCard(item: item, repository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.text('الوشم')).dx,
        greaterThan(tester.getCenter(find.text('منافس للاختبار')).dx),
      );
      // The home team is on the right, and so is its score.
      expect(find.text('1 : 2'), findsOneWidget);
      expect(
        find.bySemanticsLabel('النتيجة: الوشم 2، منافس للاختبار 1'),
        findsOneWidget,
      );
      semantics.dispose();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unconfirmed match never exposes provisional scores', (
    tester,
  ) async {
    final item = _fixture(
      'pending',
      'unconfirmed',
      DateTime.now().add(const Duration(days: 3)),
      homeScore: 7,
      awayScore: 8,
    );
    final repo = await _repository([item]);
    addTearDown(repo.dispose);
    await tester.pumpWidget(
      _host(
        SingleChildScrollView(
          child: MatchCard(item: item, repository: repo),
        ),
      ),
    );
    expect(find.text('قيد التحقق'), findsOneWidget);
    expect(find.text('8 : 7'), findsNothing);
    expect(find.text('ضد'), findsOneWidget);
  });

  testWidgets(
    'news collection opens details with source and separate verification date',
    (tester) async {
      final item = ContentItem(
        id: 'test-news',
        kind: 'news',
        title: 'خبر لاختبار التصفح',
        body: 'نص مخصص للاختبار فقط.',
        published: true,
        sourceUrl: 'https://alwashmclub.sa/home/',
        verifiedAt: DateTime.utc(2026, 11, 2),
      );
      final repo = await _repository([item]);
      addTearDown(repo.dispose);
      await tester.pumpWidget(
        _host(
          CollectionScreen(
            repository: repo,
            kind: 'news',
            title: 'أخبار للاختبار',
          ),
        ),
      );
      await tester.tap(find.text(item.title));
      await tester.pumpAndSettle();
      expect(find.byType(ContentDetailScreen), findsOneWidget);
      expect(find.text(item.body), findsOneWidget);
      expect(find.text('تاريخ النشر غير متاح'), findsOneWidget);
      expect(find.text('آخر تحقق: 2 نوفمبر 2026'), findsOneWidget);
      expect(find.text('موقع نادي الوشم'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('أخبار للاختبار'), findsOneWidget);
    },
  );

  testWidgets('club sections remain usable at 320px with large Arabic text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final club = ContentItem(
      id: 'test-club',
      kind: 'club',
      title: 'نادي الوشم',
      body: 'نبذة مخصصة لاختبار تخطيط الواجهة.',
      published: true,
      details: const {'email': 'club-example@example.com'},
    );
    final repo = await _repository([club]);
    addTearDown(repo.dispose);
    await tester.pumpWidget(_host(ClubScreen(repository: repo), scale: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('مصادر المحتوى'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('مصادر المحتوى'));
    await tester.pumpAndSettle();
    expect(find.byType(SourcesScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid media shows an explicit image placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SizedBox(
          height: 120,
          child: ClubImage(url: 'http://insecure.example.invalid/image.jpg'),
        ),
      ),
    );
    expect(find.byIcon(Icons.photo_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
