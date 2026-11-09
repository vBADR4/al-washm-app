import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'admin.dart';
import 'data.dart';
import 'screens.dart';
import 'widgets.dart';
import 'store.dart';

class AlwashmApp extends StatelessWidget {
  const AlwashmApp({super.key, required this.repository});
  final ContentRepository repository;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'الوشم | شقراء',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) => ColoredBox(
      color: ClubColors.background,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: LayoutBuilder(
            builder: (context, constraints) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                size: Size(constraints.maxWidth, constraints.maxHeight),
              ),
              child: ClipRect(child: child ?? const SizedBox.shrink()),
            ),
          ),
        ),
      ),
    ),
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Tajawal',
      scaffoldBackgroundColor: ClubColors.background,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: ClubColors.orange,
            brightness: Brightness.dark,
          ).copyWith(
            primary: ClubColors.orange,
            onPrimary: ClubColors.navy,
            secondary: ClubColors.orange,
            onSecondary: ClubColors.navy,
            surface: ClubColors.surface,
            onSurface: ClubColors.text,
            onSurfaceVariant: ClubColors.muted,
            surfaceContainerLow: ClubColors.surfaceRaised,
          ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          height: 1.35,
        ),
        headlineMedium: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        headlineSmall: TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        titleMedium: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          height: 1.45,
        ),
        titleSmall: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        bodyLarge: TextStyle(fontSize: 16, height: 1.65),
        bodyMedium: TextStyle(fontSize: 14, height: 1.6),
        bodySmall: TextStyle(
          fontSize: 12,
          height: 1.5,
          color: ClubColors.muted,
        ),
        labelLarge: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        labelMedium: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
      ).apply(bodyColor: ClubColors.text, displayColor: ClubColors.text),
      appBarTheme: const AppBarTheme(
        backgroundColor: ClubColors.background,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontFamily: 'Tajawal',
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: ClubColors.surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: ClubColors.line),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: ClubColors.line,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ClubColors.orange,
          foregroundColor: ClubColors.navy,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          textStyle: const TextStyle(
            fontFamily: 'Tajawal',
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ClubColors.text,
          side: const BorderSide(color: ClubColors.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: ClubColors.orange),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ClubColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 18,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: ClubColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: ClubColors.line),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: ClubColors.surface,
        selectedColor: ClubColors.orange.withValues(alpha: .14),
        side: const BorderSide(color: ClubColors.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: ClubColors.background,
        surfaceTintColor: Colors.transparent,
        height: 76,
        indicatorColor: ClubColors.orange,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: 'Tajawal',
            fontSize: 10,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w400,
            color: states.contains(WidgetState.selected)
                ? ClubColors.orange
                : ClubColors.muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? ClubColors.navy
                : ClubColors.muted,
            size: 24,
          ),
        ),
      ),
    ),
    home: _ClubShell(repository: repository),
  );
}

class _ClubShell extends StatefulWidget {
  const _ClubShell({required this.repository});
  final ContentRepository repository;
  @override
  State<_ClubShell> createState() => _ClubShellState();
}

class _ClubShellState extends State<_ClubShell> with WidgetsBindingObserver {
  int index = 0;
  Timer? _refreshTimer;
  bool _foreground = true;
  bool _refreshing = false;
  bool _liveRefreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _scheduleRefresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshVisibleContent());
    });
  }

  @override
  void didUpdateWidget(covariant _ClubShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) _scheduleRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasForeground = _foreground;
    _foreground = state == AppLifecycleState.resumed;
    _scheduleRefresh();
    if (_foreground && !wasForeground) unawaited(_refreshVisibleContent());
  }

  void _scheduleRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    if (!_foreground || widget.repository.isLocal) return;
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(_refreshVisibleContent()),
    );
  }

  Future<void> _refreshVisibleContent() async {
    if (!mounted || !_foreground || widget.repository.isLocal) {
      return;
    }
    // Match-source requests can take longer than the content polling interval.
    // Keep products and club information fresh independently of that gateway.
    unawaited(_refreshLiveMatch());
    if (_refreshing) return;
    _refreshing = true;
    try {
      await widget.repository.refresh(silent: true);
    } catch (_) {
      // A periodic failure keeps the existing content available. The repository
      // reports connection failures without interrupting the current screen.
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _refreshLiveMatch() async {
    if (_liveRefreshing) return;
    _liveRefreshing = true;
    try {
      await widget.repository.refreshLiveMatch();
    } catch (_) {
      // Source failures must not stop the independent content refresh.
    } finally {
      _liveRefreshing = false;
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.repository,
    builder: (context, _) {
      final repo = widget.repository;
      return Scaffold(
        appBar: AppBar(
          backgroundColor: ClubColors.background,
          foregroundColor: ClubColors.text,
          shape: const Border(
            bottom: BorderSide(color: ClubColors.orange, width: 2),
          ),
          toolbarHeight: MediaQuery.textScalerOf(context)
              .scale(48)
              .clamp(76, double.infinity)
              .toDouble(),
          titleSpacing: 18,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: ClubColors.orange),
                ),
                child: Image.asset(
                  'assets/images/club_logo.png',
                  width: 44,
                  height: 44,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الوشم',
                      maxLines: 1,
                      style: TextStyle(
                        color: ClubColors.text,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'شقراء • 1967',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: ClubColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'تحديث الآن',
              onPressed: repo.loading
                  ? null
                  : repo.isLocal
                  ? repo.refresh
                  : repo.refreshLiveMatch,
              icon: const Icon(Icons.refresh_rounded),
              disabledColor: ClubColors.muted,
            ),
            IconButton(
              tooltip: 'إدارة المحتوى',
              icon: const Icon(Icons.manage_accounts_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AdminScreen(repository: repo),
                ),
              ),
            ),
            const SizedBox(width: 5),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (repo.loading)
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: ClubColors.orange,
                  backgroundColor: ClubColors.navy,
                ),
              if (repo.isLocal || repo.offline || repo.notice != null)
                Container(
                  width: double.infinity,
                  color: ClubColors.surfaceRaised,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 7,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.cloud_off_outlined,
                          size: 15,
                          color: ClubColors.orange,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          repo.notice ??
                              (repo.isLocal
                                  ? (repo.localEditor
                                        ? 'تجربة إدارة محلية • الحفظ على هذا الجهاز فقط'
                                        : 'نسخة محلية للاستعراض • غير متصلة بالخادم')
                                  : 'نعرض آخر محتوى محفوظ دون اتصال'),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: ClubColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: IndexedStack(
                  index: index,
                  children: [
                    HomeScreen(repository: repo),
                    MatchesScreen(repository: repo),
                    StandingsScreen(repository: repo),
                    TeamScreen(repository: repo),
                    StoreScreen(repository: repo),
                    ClubScreen(repository: repo),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: ClubColors.line)),
          ),
          child: NavigationBar(
            selectedIndex: index,
            onDestinationSelected: (value) => setState(() => index = value),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'الرئيسية',
              ),
              NavigationDestination(
                icon: Icon(Icons.sports_soccer_outlined),
                label: 'المباريات',
              ),
              NavigationDestination(
                icon: Icon(Icons.leaderboard_outlined),
                selectedIcon: Icon(Icons.leaderboard_rounded),
                label: 'الترتيب',
              ),
              NavigationDestination(
                icon: Icon(Icons.groups_outlined),
                selectedIcon: Icon(Icons.groups_rounded),
                label: 'الفريق',
              ),
              NavigationDestination(
                icon: Icon(Icons.storefront_outlined),
                selectedIcon: Icon(Icons.storefront_rounded),
                label: 'المتجر',
              ),
              NavigationDestination(
                icon: Icon(Icons.shield_outlined),
                selectedIcon: Icon(Icons.shield_rounded),
                label: 'النادي',
              ),
            ],
          ),
        ),
      );
    },
  );
}
