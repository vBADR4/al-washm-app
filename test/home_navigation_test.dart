import 'package:alwashm_app/app.dart';
import 'package:alwashm_app/data.dart';
import 'package:alwashm_app/screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ContentRepository> _localRepository() async {
  SharedPreferences.setMockInitialValues({});
  final repository = ContentRepository(
    preferences: await SharedPreferences.getInstance(),
  );
  await repository.initialize();
  return repository;
}

void _viewport(WidgetTester tester, Size size, {double textScale = 1}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<ContentRepository> _openApp(WidgetTester tester) async {
  final repository = (await tester.runAsync(_localRepository))!;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });
  await tester.pumpWidget(AlwashmApp(repository: repository));
  await tester.pumpAndSettle();
  return repository;
}

Finder _mobileDestination(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> _selectMobile(WidgetTester tester, String label) async {
  await tester.tap(_mobileDestination(label));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'phone has a dedicated standings destination and no extra home match section',
    (tester) async {
      _viewport(tester, const Size(390, 844));
      final repository = await _openApp(tester);
      final navigation = tester.widget<NavigationBar>(
        find.byType(NavigationBar),
      );
      expect(navigation.destinations, hasLength(6));
      for (final label in [
        'الرئيسية',
        'المباريات',
        'الترتيب',
        'الفريق',
        'المتجر',
        'النادي',
      ]) {
        expect(_mobileDestination(label), findsOneWidget);
      }
      expect(find.byType(DataTable), findsNothing);

      // Walk the whole home page so a removed section cannot hide below the fold.
      final homeScroll = find
          .descendant(
            of: find.byType(HomeScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      final footer = find.text('الوشم… انتماء يجمعنا');
      for (var page = 0; page < 20; page++) {
        expect(find.text('أكثر من مباراة'), findsNothing);
        if (footer.hitTestable().evaluate().isNotEmpty) break;
        await tester.drag(homeScroll, const Offset(0, -400));
        await tester.pumpAndSettle();
      }
      expect(footer.hitTestable(), findsOneWidget);

      await _selectMobile(tester, 'المباريات');
      expect(find.byType(MatchesScreen), findsOneWidget);
      expect(find.byType(DataTable), findsNothing);

      await _selectMobile(tester, 'الترتيب');
      expect(find.text('ترتيب الدوري'), findsOneWidget);
      final table = tester.widget<DataTable>(find.byType(DataTable));
      final standings = repository.ofKind('standings');
      final currentSeason = standings
          .map((item) => item.value('season'))
          .reduce((a, b) => a.compareTo(b) > 0 ? a : b);
      final source = standings.firstWhere(
        (item) => item.value('season') == currentSeason,
      );
      expect(table.rows, hasLength((source.details['rows'] as List).length));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'player arrows reveal more players and return to an openable profile',
    (tester) async {
      _viewport(tester, const Size(390, 844));
      final repository = await _openApp(tester);
      final players = repository.ofKind('player');
      expect(players.length, greaterThan(2));

      await _selectMobile(tester, 'الفريق');
      final next = find.byTooltip('المزيد من اللاعبين');
      final previous = find.byTooltip('اللاعبون السابقون');
      await tester.ensureVisible(next);
      await tester.pumpAndSettle();
      final firstPlayer = find.text(players.first.title);
      expect(firstPlayer.hitTestable(), findsOneWidget);
      final visibleBefore = players
          .where(
            (player) =>
                find.text(player.title).hitTestable().evaluate().isNotEmpty,
          )
          .map((player) => player.id)
          .toSet();

      await tester.tap(next);
      await tester.pumpAndSettle();
      final visibleAfter = players
          .where(
            (player) =>
                find.text(player.title).hitTestable().evaluate().isNotEmpty,
          )
          .map((player) => player.id)
          .toSet();
      expect(visibleAfter.difference(visibleBefore), isNotEmpty);
      expect(firstPlayer.hitTestable(), findsNothing);

      await tester.tap(previous);
      await tester.pumpAndSettle();
      expect(firstPlayer.hitTestable(), findsOneWidget);
      await tester.tap(firstPlayer);
      await tester.pumpAndSettle();
      expect(find.byType(ContentDetailScreen), findsOneWidget);
      expect(find.text('ملف اللاعب'), findsOneWidget);
      expect(find.text(players.first.title), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('desktop keeps a centered phone shell with bottom destinations', (
    tester,
  ) async {
    _viewport(tester, const Size(1200, 900));
    await _openApp(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    final shell = tester.getRect(find.byType(Scaffold).first);
    expect(shell.width, 500);
    expect(shell.center.dx, 600);
    expect(tester.getSize(find.byType(AppBar)).width, 500);
    expect(tester.getSize(find.byType(NavigationBar)).width, 500);

    for (final label in [
      'الرئيسية',
      'المباريات',
      'الترتيب',
      'الفريق',
      'المتجر',
      'النادي',
    ]) {
      expect(_mobileDestination(label).hitTestable(), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.widgetWithText(TextButton, label),
        ),
        findsNothing,
      );
    }
    await _selectMobile(tester, 'الترتيب');
    expect(find.byType(DataTable), findsOneWidget);
    expect(find.text('ترتيب الدوري'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px and double text size keep all six destinations usable', (
    tester,
  ) async {
    _viewport(tester, const Size(320, 740), textScale: 2);
    await _openApp(tester);
    expect(tester.takeException(), isNull);
    for (final label in [
      'الرئيسية',
      'المباريات',
      'الترتيب',
      'الفريق',
      'المتجر',
      'النادي',
    ]) {
      await _selectMobile(tester, label);
      expect(tester.takeException(), isNull, reason: label);
    }

    await _selectMobile(tester, 'الترتيب');
    final standingsScroll = find
        .descendant(
          of: find.byType(StandingsScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    final fullStatistics = find.text('عرض الإحصائيات كاملة');
    await tester.scrollUntilVisible(
      fullStatistics,
      200,
      scrollable: standingsScroll,
    );
    await tester.tap(fullStatistics);
    await tester.pumpAndSettle();
    expect(find.text('الجدول المختصر'), findsOneWidget);
    expect(find.text('فاز'), findsOneWidget);
    expect(find.text('تعادل'), findsOneWidget);
    expect(find.text('خسر'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
