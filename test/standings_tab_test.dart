import 'package:alwashm_app/data.dart';
import 'package:alwashm_app/standings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: const [Locale('ar')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.4)),
    child: child!,
  ),
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('standings destination preserves each season and source points', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final currentRows = [
      {
        'position': 1,
        'team': 'الوشم',
        'team_id': '24',
        'played': 4,
        'won': 2,
        'drawn': 1,
        'lost': 1,
        'goals_for': 6,
        'goals_against': 4,
        'goal_difference': 2,
        'points': 7,
      },
    ];
    final records = [
      ContentItem(
        id: 'current-standing',
        kind: 'standings',
        title: 'جدول اختبار حالي',
        sourceUrl: 'https://www.saff.com.sa/championship.php?id=417#standing',
        verifiedAt: DateTime.utc(2026, 11, 8, 9, 15),
        published: true,
        details: {
          'season': '2026–2027',
          'competition': 'دوري الدرجة الثانية',
          'group': 'مجموعة اختبار',
          'rows': currentRows,
        },
      ),
      ContentItem(
        id: 'archive-standing',
        kind: 'standings',
        title: 'جدول اختبار أرشيفي',
        sourceUrl: 'https://www.saff.com.sa/championship.php?id=322#standing',
        verifiedAt: DateTime.utc(2026, 10, 20),
        published: true,
        details: const {
          'season': '2025–2026',
          'rows': [
            {
              'position': 3,
              'team': 'فريق الأرشيف',
              'played': 30,
              'goal_difference': -2,
              'points': 32,
              'points_note': '-3',
            },
          ],
        },
      ),
    ];
    final repository = ContentRepository(
      preferences: await SharedPreferences.getInstance(),
    )..items = records;
    addTearDown(repository.dispose);
    await tester.pumpWidget(_host(StandingsScreen(repository: repository)));
    await tester.pumpAndSettle();

    DataTable table() => tester.widget<DataTable>(find.byType(DataTable));
    expect(table().columns.length, 5);
    expect((table().rows.single.cells.last.child as Text).data, '7');
    expect(find.textContaining('2026/11/08'), findsOneWidget);
    expect(find.textContaining('12:15'), findsOneWidget);
    await tester.ensureVisible(find.text('عرض الإحصائيات كاملة'));
    await tester.tap(find.text('عرض الإحصائيات كاملة'));
    await tester.pumpAndSettle();
    expect(table().columns.length, 10);
    expect((table().rows.single.cells.last.child as Text).data, '7');

    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025–2026').last);
    await tester.pumpAndSettle();
    expect((table().rows.single.cells.last.child as Text).data, '32');
    expect(find.text('فريق الأرشيف — ملاحظة المصدر: -3'), findsOneWidget);
    expect(records.first.details['rows'], currentRows);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty standings destination shows no invented teams or points', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = ContentRepository(
      preferences: await SharedPreferences.getInstance(),
    );
    addTearDown(repository.dispose);
    await tester.pumpWidget(_host(StandingsScreen(repository: repository)));
    await tester.pumpAndSettle();
    expect(find.text('الترتيب غير متاح حاليًا'), findsOneWidget);
    expect(find.byType(DataTable), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
