import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'backend_config.dart';
import 'data.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final configuration = await loadBackendConfiguration();
  final url = configuration.url;
  SupabaseClient? client;
  String? notice = configuration.notice;
  if (configuration.isConfigured) {
    try {
      await Supabase.initialize(
        url: url,
        publishableKey: configuration.publishableKey,
      );
      client = Supabase.instance.client;
    } catch (_) {
      notice =
          'تعذر الاتصال بالبيانات المشتركة. التعديل متوقف حتى استعادة الاتصال.';
    }
  }
  final repo = ContentRepository(
    client: client,
    cacheNamespace: Uri.tryParse(url)?.host ?? 'local',
    preferences: await SharedPreferences.getInstance(),
    startupNotice: notice,
    allowLocalEditing: configuration.localDemo,
  );
  runApp(AlwashmApp(repository: repo));
  await repo.initialize();
}
