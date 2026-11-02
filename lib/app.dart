import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'admin.dart';
import 'data.dart';
import 'screens.dart';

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
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: 'Tajawal',
      scaffoldBackgroundColor: const Color(0xFFF5F7FA),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF104A8F),
        primary: const Color(0xFF104A8F),
        secondary: const Color(0xFFF47712),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF5F7FA),
        foregroundColor: Color(0xFF133357),
        centerTitle: false,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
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

class _ClubShellState extends State<_ClubShell> {
  int index = 0;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.repository,
    builder: (context, _) {
      final repo = widget.repository;
      final screens = <Widget>[
        HomeScreen(repository: repo),
        MatchesScreen(repository: repo),
        TeamScreen(repository: repo),
        ClubScreen(repository: repo),
      ];
      return Scaffold(
        appBar: AppBar(
          toolbarHeight: MediaQuery.textScalerOf(context)
              .scale(56)
              .clamp(76, double.infinity)
              .toDouble(),
          title: Row(
            children: [
              Image.asset('assets/images/club_logo.png', height: 42, width: 42),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الوشم',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 23,
                      ),
                    ),
                    Text(
                      'من شقراء… لكل محب',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'تحديث المحتوى',
              onPressed: repo.loading ? null : repo.refresh,
              icon: const Icon(Icons.refresh_rounded),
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
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (repo.loading) const LinearProgressIndicator(minHeight: 2),
              if (repo.isLocal || repo.offline || repo.notice != null)
                Container(
                  width: double.infinity,
                  color: const Color(0xFFFFF0DF),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Text(
                    repo.notice ??
                        (repo.isLocal
                            ? (repo.localEditor
                                  ? 'تجربة إدارة محلية — التعديلات على هذا الجهاز فقط.'
                                  : 'نسخة محلية للاستعراض — غير متصلة بالخادم.')
                            : 'نسخة محفوظة دون اتصال.'),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF744116),
                    ),
                  ),
                ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: IndexedStack(index: index, children: screens),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  'تطبيق مستقل للمشجعين • غير معتمد رسميًا من النادي',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 10, color: Color(0xFF627086)),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (value) => setState(() => index = value),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'الرئيسية',
            ),
            NavigationDestination(
              icon: Icon(Icons.sports_soccer_outlined),
              label: 'المباريات',
            ),
            NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              label: 'الفريق',
            ),
            NavigationDestination(
              icon: Icon(Icons.shield_outlined),
              label: 'النادي',
            ),
          ],
        ),
      );
    },
  );
}
