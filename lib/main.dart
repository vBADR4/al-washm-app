import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'data.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  SupabaseClient? client;
  String? notice;
  if (url.isNotEmpty || key.isNotEmpty) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        !isPublicClientKey(key)) {
      notice = 'إعدادات الاتصال غير صالحة. تعمل نسخة محلية؛ استخدم رابط HTTPS ومفتاحًا عامًا فقط.';
    } else {
      try {
        await Supabase.initialize(url: url, publishableKey: key);
        client = Supabase.instance.client;
      } catch (_) {
        notice = 'تعذر تهيئة Supabase؛ تعمل نسخة محلية غير متصلة بالخادم.';
      }
    }
  }
  final repo = ContentRepository(
    client: client,
    cacheNamespace: Uri.tryParse(url)?.host ?? 'local',
    preferences: await SharedPreferences.getInstance(),
    startupNotice: notice,
  );
  runApp(AlwashmApp(repository: repo));
  await repo.initialize();
}
