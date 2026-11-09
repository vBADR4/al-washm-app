import 'package:alwashm_app/data.dart';
import 'package:alwashm_app/live_match.dart';
import 'package:alwashm_app/screens.dart';
import 'package:alwashm_app/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SourceRepository extends ContentRepository {
  _SourceRepository({required super.preferences});
  int retries = 0;

  @override
  bool get isLocal => false;

  @override
  Future<void> refreshLiveMatch() async {
    retries++;
    currentMatchStatus = CurrentMatchStatus.none;
    liveCheckedAt = DateTime.now().toUtc();
    liveError = null;
    notifyListeners();
  }
}

Future<_SourceRepository> _repository(CurrentMatchStatus status) async {
  SharedPreferences.setMockInitialValues({});
  return _SourceRepository(preferences: await SharedPreferences.getInstance())
    ..currentMatchStatus = status;
}

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: const [Locale('ar')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  theme: ThemeData.dark().copyWith(
    scaffoldBackgroundColor: ClubColors.background,
    cardTheme: const CardThemeData(color: ClubColors.surface),
  ),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 950);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('idle source check is static and local previews can settle', (
    tester,
  ) async {
    _phone(tester);
    final repository = await _repository(CurrentMatchStatus.idle);
    addTearDown(repository.dispose);
    await tester.pumpWidget(_host(CurrentMatchSection(repository: repository)));
    await tester.pumpAndSettle();
    expect(find.text('جارٍ التحقق من المباراة الحالية'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('لا توجد مباراة حالية'), findsNothing);
  });

  testWidgets('confirmed none is different from failure and unsupported', (
    tester,
  ) async {
    _phone(tester);
    final repository = await _repository(CurrentMatchStatus.none);
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      _host(CurrentMatchSection(repository: repository), scale: 2),
    );
    await tester.pumpAndSettle();
    expect(find.text('لا توجد مباراة حالية'), findsOneWidget);
    expect(find.text('تعذّر تحديث حالة المباراة'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);

    repository.currentMatchStatus = CurrentMatchStatus.unsupported;
    await tester.pumpWidget(
      _host(CurrentMatchSection(repository: repository), scale: 2),
    );
    await tester.pumpAndSettle();
    expect(find.text('المتابعة المباشرة عبر SAFF+'), findsOneWidget);
    expect(find.text('تابع على SAFF+'), findsOneWidget);
    expect(find.text('لا توجد مباراة حالية'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed check exposes retry and uses the next confirmed state', (
    tester,
  ) async {
    _phone(tester);
    final repository = await _repository(CurrentMatchStatus.error);
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      _host(
        ListenableBuilder(
          listenable: repository,
          builder: (_, _) => CurrentMatchSection(repository: repository),
        ),
        scale: 2,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('تعذّر تحديث حالة المباراة'), findsOneWidget);
    expect(find.text('لا توجد مباراة حالية'), findsNothing);
    expect(find.text('تابع على SAFF+'), findsOneWidget);
    final retry = find.text('إعادة المحاولة');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(repository.retries, 1);
    expect(find.text('لا توجد مباراة حالية'), findsOneWidget);
    expect(find.text('تعذّر تحديث حالة المباراة'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('live fixture retains its published score minute and scorer', (
    tester,
  ) async {
    _phone(tester);
    final repository = await _repository(CurrentMatchStatus.live);
    addTearDown(repository.dispose);
    repository.items = [
      ContentItem(
        id: 'synthetic-live-section',
        kind: 'match',
        title: 'مباراة اختبار فقط',
        published: true,
        verifiedAt: DateTime.now().toUtc(),
        details: const {
          'status': 'live',
          'home': 'الوشم',
          'away': 'فريق الاختبار',
          'home_id': '24',
          'away_id': '99',
          'home_score': 1,
          'away_score': 0,
          'live_minute': '37:12',
          'live_phase': 'الشوط الأول',
          'live_events': [
            {
              'team_id': '24',
              'type': 'goal',
              'player': 'مسجل الاختبار',
              'minute': '21',
            },
          ],
        },
      ),
    ];
    await tester.pumpWidget(_host(CurrentMatchSection(repository: repository)));
    await tester.pumpAndSettle();
    expect(find.byType(LiveMatchCard), findsOneWidget);
    expect(find.text('0 : 1'), findsOneWidget);
    expect(find.text('37:12'), findsOneWidget);
    expect(find.textContaining('مسجل الاختبار'), findsOneWidget);
    expect(find.text('لا توجد مباراة حالية'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only a loading request animates while its result is pending', (
    tester,
  ) async {
    final repository = await _repository(CurrentMatchStatus.loading);
    addTearDown(repository.dispose);
    await tester.pumpWidget(_host(CurrentMatchSection(repository: repository)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('جارٍ التحقق من المباراة الحالية'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('expired countdown requests source once and never invents live', (
    tester,
  ) async {
    var calls = 0;
    final kickoff = DateTime.now().subtract(const Duration(seconds: 1));
    Widget countdown() => MatchCountdown(
      key: const ValueKey('countdown-under-test'),
      kickoff: kickoff,
      onExpired: () => calls++,
    );
    await tester.pumpWidget(_host(countdown()));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(
      find.text('حان موعد المباراة • جارٍ التحقق من المصدر'),
      findsOneWidget,
    );
    expect(find.byType(LiveMatchCard), findsNothing);
    await tester.pumpWidget(_host(countdown()));
    await tester.pump(const Duration(seconds: 5));
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });
}
