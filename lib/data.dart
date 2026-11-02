import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const contentKinds = <String, String>{
  'news': 'الأخبار',
  'match': 'المباريات',
  'player': 'اللاعبون',
  'achievement': 'الإنجازات',
  'album': 'ألبومات الصور',
  'video': 'الفيديو',
  'club': 'عن النادي',
};

class ContentItem {
  const ContentItem({
    required this.id,
    required this.kind,
    required this.title,
    this.body = '',
    this.imageUrl,
    this.sourceUrl,
    this.sourceDate,
    this.verifiedAt,
    this.published = false,
    this.details = const {},
  });
  final String id, kind, title, body;
  final String? imageUrl, sourceUrl;
  final DateTime? sourceDate, verifiedAt;
  final bool published;
  final Map<String, dynamic> details;
  String value(String key) => details[key]?.toString() ?? '';
  DateTime? get kickoff => DateTime.tryParse(value('kickoff'));
  factory ContentItem.fromJson(Map<String, dynamic> json) => ContentItem(
    id: json['id'] as String,
    kind: json['kind'] as String,
    title: json['title'] as String,
    body: json['body'] as String? ?? '',
    imageUrl: json['image_url'] as String?,
    sourceUrl: json['source_url'] as String?,
    sourceDate: DateTime.tryParse(json['source_date']?.toString() ?? ''),
    verifiedAt: DateTime.tryParse(json['verified_at']?.toString() ?? ''),
    published: json['published'] == true,
    details: Map<String, dynamic>.from(json['details'] as Map? ?? {}),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'title': title,
    'body': body,
    'image_url': imageUrl,
    'source_url': sourceUrl,
    'source_date': sourceDate?.toUtc().toIso8601String(),
    'verified_at': verifiedAt?.toUtc().toIso8601String(),
    'published': published,
    'details': details,
  };
}

DateTime saudiTime(DateTime date) => date.toUtc().add(const Duration(hours: 3));
String dateLabel(DateTime? date, {bool withTime = false}) {
  if (date == null) return 'غير محدد';
  final d = saudiTime(date);
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${d.year}/${pad(d.month)}/${pad(d.day)}'
      '${withTime ? ' • ${pad(d.hour)}:${pad(d.minute)} بتوقيت السعودية' : ''}';
}

/// Never accepts a server key in a distributed client, including legacy JWTs.
bool isPublicClientKey(String key) {
  if (key.startsWith('sb_publishable_')) return key.length > 20;
  try {
    final parts = key.split('.');
    if (parts.length != 3) return false;
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return payload is Map && payload['role'] == 'anon';
  } catch (_) {
    return false;
  }
}

class ContentRepository extends ChangeNotifier {
  ContentRepository({
    this.client,
    required this.preferences,
    this.startupNotice,
    this.cacheNamespace = 'local',
  }) {
    _authSubscription = client?.auth.onAuthStateChange.listen(
      (state) {
        if (state.event == AuthChangeEvent.signedOut || state.session == null) {
          _clearAdminAccess();
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        _clearAdminAccess();
      },
    );
  }
  final SupabaseClient? client;
  final SharedPreferences preferences;
  final String? startupNotice;
  final String cacheNamespace;
  StreamSubscription<AuthState>? _authSubscription;
  int _authorizationVersion = 0;
  bool _disposed = false;

  void _clearAdminAccess() {
    _authorizationVersion++;
    isAdmin = false;
    items = items.where((item) => item.published).toList();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _authorizationVersion++;
    unawaited(_authSubscription?.cancel());
    _authSubscription = null;
    super.dispose();
  }

  List<ContentItem> items = [];
  bool loading = false, offline = false, isAdmin = false, localEditor = false;
  String? notice;
  DateTime? lastSynced;
  bool get isLocal => client == null;
  String get _cacheKey =>
      isLocal ? 'alwashm_local_v1' : 'alwashm_public_v1_$cacheNamespace';

  List<ContentItem> ofKind(String kind, {bool includeDrafts = false}) {
    final list = items
        .where(
          (e) =>
              e.kind == kind &&
              (e.published || (includeDrafts && (isAdmin || localEditor))),
        )
        .toList();
    list.sort(
      (a, b) => kind == 'match'
          ? (a.kickoff ?? DateTime(2200)).compareTo(b.kickoff ?? DateTime(2200))
          : (b.sourceDate ?? DateTime(1900)).compareTo(
              a.sourceDate ?? DateTime(1900),
            ),
    );
    return list;
  }

  Future<List<ContentItem>> _seed() async => _decode(
    jsonDecode(await rootBundle.loadString('assets/data/content.json')),
  );
  List<ContentItem> _decode(dynamic rows) => (rows as List)
      .map((e) => ContentItem.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();

  Future<void> initialize() async {
    if (client?.auth.currentSession != null) {
      try {
        await _authorize();
      } catch (_) {
        // Failed authorization has already cleared role and in-memory drafts.
      }
    } else if (!isLocal) {
      _clearAdminAccess();
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    notice = startupNotice;
    notifyListeners();
    try {
      if (isLocal) {
        final raw = preferences.getString(_cacheKey);
        if (raw != null) {
          try {
            items = _decode(jsonDecode(raw));
          } catch (_) {
            items = await _seed();
            notice = 'تعذر قراءة التعديلات المحلية؛ عُرضت النسخة المرفقة.';
          }
        } else {
          items = await _seed();
        }
        offline = false;
      } else {
        final all = <ContentItem>[];
        for (int offset = 0; ; offset += 500) {
          final rows = await client!
              .from('content_items')
              .select()
              .order('id')
              .range(offset, offset + 499)
              .timeout(const Duration(seconds: 15));
          all.addAll(_decode(rows));
          if (rows.length < 500) break;
        }
        // A response started before sign-out may still contain admin drafts.
        items = all.where((item) => item.published || isAdmin).toList();
        offline = false;
        lastSynced = DateTime.now().toUtc();
        // Only published content is persisted; drafts never enter the public cache.
        try {
          await preferences.setString(
            _cacheKey,
            jsonEncode(
              items.where((e) => e.published).map((e) => e.toJson()).toList(),
            ),
          );
          await preferences.setString(
            '${_cacheKey}_at',
            lastSynced!.toIso8601String(),
          );
        } catch (_) {
          notice = 'تم جلب المحتوى؛ تعذر حفظ نسخة للاستخدام دون إنترنت.';
        }
      }
    } catch (_) {
      offline = true;
      if (items.isEmpty) {
        try {
          final raw = preferences.getString(_cacheKey);
          items = raw == null ? await _seed() : _decode(jsonDecode(raw));
          lastSynced = DateTime.tryParse(
            preferences.getString('${_cacheKey}_at') ?? '',
          );
        } catch (_) {
          items = await _seed();
        }
      }
      notice = 'تعذر الاتصال بالخادم. المعروض نسخة محفوظة وقد لا تعكس آخر التحديثات.';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void enableLocalEditor() {
    if (!isLocal) {
      throw StateError('التحرير المحلي متاح في النسخة المحلية فقط.');
    }
    localEditor = true;
    notifyListeners();
  }

  Future<void> signIn(String email, String password) async {
    if (isLocal) throw StateError('Supabase غير متصل.');
    _clearAdminAccess();
    try {
      await client!.auth
          .signInWithPassword(email: email.trim(), password: password)
          .timeout(const Duration(seconds: 15));
      await _authorize();
      await refresh();
    } catch (error) {
      _clearAdminAccess();
      try {
        // This SDK removes the local session before attempting the HTTP logout.
        await client!.auth
            .signOut(scope: SignOutScope.local)
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // Preserve the original error; no failed cleanup restores admin access.
      }
      if (error is AuthException) {
        throw StateError('تعذر تسجيل الدخول. تحقق من البيانات والاتصال.');
      }
      rethrow;
    } finally {
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> signOut() async {
    localEditor = false;
    _clearAdminAccess();
    if (client != null) await client!.auth.signOut();
    await refresh();
  }

  Future<void> _authorize() async {
    if (isLocal) {
      if (!localEditor) throw StateError('فعّل تجربة الإدارة المحلية أولًا.');
    } else {
      final version = _authorizationVersion;
      final userId = client!.auth.currentUser?.id;
      try {
        final allowed =
            client!.auth.currentSession != null &&
            await client!
                    .rpc('is_admin')
                    .timeout(const Duration(seconds: 10)) ==
                true;
        if (!allowed ||
            _disposed ||
            version != _authorizationVersion ||
            userId == null ||
            client!.auth.currentUser?.id != userId ||
            client!.auth.currentSession == null) {
          throw StateError('لا تملك صلاحية الإدارة.');
        }
        isAdmin = true;
      } catch (_) {
        _clearAdminAccess();
        rethrow;
      }
    }
  }

  Future<void> save(ContentItem item) async {
    await _authorize();
    if (client != null) {
      await client!
          .from('content_items')
          .upsert(item.toJson())
          .select()
          .single()
          .timeout(const Duration(seconds: 15));
    } else {
      final next = [...items.where((e) => e.id != item.id), item];
      final ok = await preferences.setString(
        _cacheKey,
        jsonEncode(next.map((e) => e.toJson()).toList()),
      );
      if (!ok) throw StateError('تعذر الحفظ على الجهاز.');
      items = next;
    }
    await refresh();
  }

  Future<void> delete(ContentItem item) async {
    await _authorize();
    if (client != null) {
      final rows = await client!
          .from('content_items')
          .delete()
          .eq('id', item.id)
          .select('id')
          .timeout(const Duration(seconds: 15));
      if (rows.isEmpty) throw StateError('لم يتم الحذف؛ راجع صلاحيات الحساب.');
    } else {
      final next = items.where((e) => e.id != item.id).toList();
      final ok = await preferences.setString(
        _cacheKey,
        jsonEncode(next.map((e) => e.toJson()).toList()),
      );
      if (!ok) throw StateError('تعذر الحفظ على الجهاز.');
      items = next;
    }
    await refresh();
  }

  Future<String> uploadImage(XFile file) async {
    await _authorize();
    final bytes = await file.readAsBytes();
    if (bytes.length > 8 * 1024 * 1024) {
      throw StateError('الحد الأعلى للصورة 8 ميجابايت.');
    }
    String? ext;
    if (bytes.length > 8 &&
        bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71) {
      ext = 'png';
    }
    if (bytes.length > 3 &&
        bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[2] == 255) {
      ext = 'jpg';
    }
    if (bytes.length > 12 &&
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP') {
      ext = 'webp';
    }
    if (ext == null) throw StateError('اختر صورة PNG أو JPG أو WebP.');
    final mime = 'image/${ext == 'jpg' ? 'jpeg' : ext}';
    if (isLocal) return 'data:$mime;base64,${base64Encode(bytes)}';
    final path = 'content/${DateTime.now().microsecondsSinceEpoch}.$ext';
    await client!.storage
        .from('club-media')
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime))
        .timeout(const Duration(seconds: 30));
    return client!.storage.from('club-media').getPublicUrl(path);
  }

  Future<void> resetLocal() async {
    if (!isLocal || !localEditor) {
      throw StateError('الاستعادة خاصة بالتجربة المحلية.');
    }
    await preferences.remove(_cacheKey);
    await refresh();
  }
}
