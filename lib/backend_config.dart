import 'dart:convert';

import 'package:flutter/services.dart';

import 'data.dart';

class BackendConfiguration {
  const BackendConfiguration({
    this.url = '',
    this.publishableKey = '',
    this.localDemo = false,
    this.notice,
  });

  final String url;
  final String publishableKey;
  final bool localDemo;
  final String? notice;
  bool get isConfigured => url.isNotEmpty && publishableKey.isNotEmpty;
}

/// The ignored client configuration is bundled for both web and Android.
/// Explicit build definitions take precedence; local editing is opt-in.
Future<BackendConfiguration> loadBackendConfiguration({
  AssetBundle? bundle,
  String configuredUrl = const String.fromEnvironment('SUPABASE_URL'),
  String configuredKey = const String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  ),
  bool localDemo = const bool.fromEnvironment('ALWASHM_LOCAL_DEMO'),
}) async {
  if (localDemo) return const BackendConfiguration(localDemo: true);
  var url = configuredUrl.trim();
  var key = configuredKey.trim();
  if (url.isEmpty && key.isEmpty) {
    try {
      final raw = await (bundle ?? rootBundle).loadString(
        'config/supabase.local.json',
      );
      final json = jsonDecode(raw) as Map<String, dynamic>;
      if (json.keys.any(
        (name) =>
            !const {'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'}.contains(name),
      )) {
        throw const FormatException('Only public client settings are allowed.');
      }
      url = (json['SUPABASE_URL'] as String).trim();
      key = (json['SUPABASE_PUBLISHABLE_KEY'] as String).trim();
    } catch (_) {
      return const BackendConfiguration(
        notice: 'تعذر إعداد الاتصال بالبيانات المشتركة. تواصل مع مسؤول التطبيق؛ التعديل المحلي غير مفعّل.',
      );
    }
  }
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      !isPublicClientKey(key)) {
    return const BackendConfiguration(
      notice:
          'إعدادات الاتصال غير صالحة. لا يمكن حفظ تغييرات حتى إصلاح الاتصال.',
    );
  }
  return BackendConfiguration(url: url, publishableKey: key);
}
