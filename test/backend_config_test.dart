import 'dart:convert';

import 'package:alwashm_app/backend_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _ConfigurationBundle extends CachingAssetBundle {
  _ConfigurationBundle(this.content);
  final String? content;
  int reads = 0;
  @override
  Future<ByteData> load(String key) async {
    reads++;
    if (content == null) throw FlutterError('Missing local client settings');
    expect(key, 'config/supabase.local.json');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(content!)));
  }
}

const _publicKey = 'sb_publishable_mock_client_key_for_unit_tests';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'ordinary launches use bundled shared settings on every platform',
    () async {
      final bundle = _ConfigurationBundle(
        jsonEncode({
          'SUPABASE_URL': 'https://shared-project.invalid',
          'SUPABASE_PUBLISHABLE_KEY': _publicKey,
        }),
      );
      final config = await loadBackendConfiguration(bundle: bundle);
      expect(config.url, 'https://shared-project.invalid');
      expect(config.publishableKey, _publicKey);
      expect(config.isConfigured, isTrue);
      expect(config.localDemo, isFalse);
    },
  );
  test('explicit project definitions override the bundled project', () async {
    final bundle = _ConfigurationBundle(null);
    final config = await loadBackendConfiguration(
      bundle: bundle,
      configuredUrl: 'https://another-project.invalid',
      configuredKey: _publicKey,
    );
    expect(config.isConfigured, isTrue);
    expect(config.url, 'https://another-project.invalid');
    expect(bundle.reads, 0);
  });
  test('missing or invalid connection never enables local editing', () async {
    for (final content in [
      null,
      '{invalid',
      jsonEncode({
        'SUPABASE_URL': 'https://shared-project.invalid',
        'SUPABASE_PUBLISHABLE_KEY': 'sb_secret_mock_rejected_value',
      }),
    ]) {
      final config = await loadBackendConfiguration(
        bundle: _ConfigurationBundle(content),
      );
      expect(config.isConfigured, isFalse);
      expect(config.localDemo, isFalse);
      expect(config.notice, isNotEmpty);
    }
  });
  test(
    'partial build definitions do not fall back to another database',
    () async {
      final bundle = _ConfigurationBundle(null);
      final config = await loadBackendConfiguration(
        bundle: bundle,
        configuredUrl: 'https://other-project.invalid',
      );
      expect(config.isConfigured, isFalse);
      expect(config.localDemo, isFalse);
      expect(bundle.reads, 0);
    },
  );
  test(
    'local demonstration requires explicit opt-in and ignores cloud settings',
    () async {
      final bundle = _ConfigurationBundle(null);
      final config = await loadBackendConfiguration(
        bundle: bundle,
        localDemo: true,
      );
      expect(config.localDemo, isTrue);
      expect(config.isConfigured, isFalse);
      expect(bundle.reads, 0);
    },
  );
}
