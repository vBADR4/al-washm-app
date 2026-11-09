import 'dart:async';

import 'package:alwashm_app/app.dart';
import 'package:alwashm_app/data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PollingRepository extends ContentRepository {
  _PollingRepository({required super.preferences, this.local = false});

  final bool local;
  int liveRefreshes = 0;
  Completer<void>? pendingRefresh;

  @override
  bool get isLocal => local;

  @override
  Future<void> refreshLiveMatch() async {
    liveRefreshes++;
    await pendingRefresh?.future;
  }
}

void _resume(WidgetTester tester) {
  final binding = tester.binding;
  if (binding.lifecycleState == AppLifecycleState.paused) {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  }
  if (binding.lifecycleState == AppLifecycleState.hidden) {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  }
  if (binding.lifecycleState != AppLifecycleState.resumed) {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }
}

void _background(WidgetTester tester, AppLifecycleState state) {
  final binding = tester.binding;
  binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  if (state == AppLifecycleState.inactive) return;
  binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  if (state == AppLifecycleState.hidden) return;
  binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
  if (state == AppLifecycleState.paused) return;
  binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
}

Future<_PollingRepository> _openShell(
  WidgetTester tester, {
  bool local = false,
  Completer<void>? pending,
}) async {
  SharedPreferences.setMockInitialValues({});
  final repository = _PollingRepository(
    preferences: await SharedPreferences.getInstance(),
    local: local,
  )..pendingRefresh = pending;
  _resume(tester);
  addTearDown(() async {
    _resume(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });
  await tester.pumpWidget(AlwashmApp(repository: repository));
  await tester.pumpAndSettle();
  return repository;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cloud refresh runs every 20 seconds and stops after disposal', (
    tester,
  ) async {
    final repository = await _openShell(tester);
    expect(repository.liveRefreshes, 1);
    await tester.pump(const Duration(seconds: 19));
    expect(repository.liveRefreshes, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(repository.liveRefreshes, 2);
    await tester.pump(const Duration(seconds: 20));
    expect(repository.liveRefreshes, 3);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 1));
    expect(repository.liveRefreshes, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'background states stop polling and resume refreshes immediately',
    (tester) async {
      final repository = await _openShell(tester);
      var expectedRefreshes = 1;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.detached,
      ]) {
        _background(tester, state);
        await tester.pump(const Duration(minutes: 1));
        expect(repository.liveRefreshes, expectedRefreshes, reason: '$state');
        _resume(tester);
        await tester.pump();
        expect(repository.liveRefreshes, ++expectedRefreshes);
        await tester.pump(const Duration(seconds: 20));
        expect(repository.liveRefreshes, ++expectedRefreshes);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a slow refresh is not duplicated by later timer ticks', (
    tester,
  ) async {
    final pending = Completer<void>();
    final repository = await _openShell(tester, pending: pending);
    await tester.pump(const Duration(seconds: 20));
    expect(repository.liveRefreshes, 1);
    await tester.pump(const Duration(minutes: 1));
    expect(repository.liveRefreshes, 1);

    pending.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(repository.liveRefreshes, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('local preview never starts automatic cloud refresh', (
    tester,
  ) async {
    final repository = await _openShell(tester, local: true);
    await tester.pump(const Duration(minutes: 2));
    _background(tester, AppLifecycleState.paused);
    await tester.pump();
    _resume(tester);
    await tester.pump(const Duration(minutes: 1));
    expect(repository.liveRefreshes, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pushed pages retain the centered phone width on desktop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _openShell(tester, local: true);
    await tester.tap(find.byTooltip('إدارة المحتوى'));
    await tester.pumpAndSettle();
    final page = tester.getRect(find.byType(Scaffold).last);
    expect(page.width, 500);
    expect(page.center.dx, 600);
    expect(tester.takeException(), isNull);
  });
}
