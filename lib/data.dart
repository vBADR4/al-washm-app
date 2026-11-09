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
  'standings': 'ترتيب المجموعة',
  'product': 'المنتجات',
};

enum CurrentMatchStatus { idle, loading, live, none, error, unsupported }

class LocalTransferConflict implements Exception {
  const LocalTransferConflict(this.local, this.remote);
  final ContentItem local, remote;
}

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
    this.allowLocalEditing = true,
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
  final bool allowLocalEditing;
  StreamSubscription<AuthState>? _authSubscription;
  int _authorizationVersion = 0;
  bool _disposed = false;
  bool _liveRefreshing = false;
  CurrentMatchStatus currentMatchStatus = CurrentMatchStatus.idle;
  String? liveError;
  DateTime? liveCheckedAt;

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

  final Map<String, ContentItem> _localOverrides = {};
  final Set<String> _localDeleted = {};
  static const _localVersionKey = 'alwashm_local_v2';

  DateTime? get lastContentUpdated {
    final dates =
        items
            .where((e) => e.published && e.verifiedAt != null)
            .map((e) => e.verifiedAt!)
            .toList()
          ..sort();
    return dates.isEmpty ? null : dates.last;
  }

  List<String> get seasons {
    final values = ofKind('match')
        .map((e) => e.value('season'))
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    values.sort((a, b) => b.compareTo(a));
    return values;
  }

  Future<List<ContentItem>> _seed() async => _decode(
    jsonDecode(await rootBundle.loadString('assets/data/content.json')),
  );

  dynamic _canonical(dynamic value) {
    if (value is Map) {
      final keys = value.keys.map((e) => e.toString()).toList()..sort();
      return {for (final key in keys) key: _canonical(value[key])};
    }
    if (value is List) return value.map(_canonical).toList();
    return value;
  }

  String _fixtureIdentity(ContentItem item) {
    if (item.kind != 'match') return '';
    final date = saudiTime(item.kickoff ?? DateTime.utc(1900));
    String norm(String s) => s
        .replaceAll(RegExp(r'[إأآ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'\s+'), '')
        .trim();
    return '${norm(item.value('home'))}|${norm(item.value('away'))}|${date.year}-${date.month}-${date.day}';
  }

  String _updatedId(
    String oldId,
    Map<String, ContentItem> legacy,
    List<ContentItem> seed,
  ) {
    if (seed.any((e) => e.id == oldId)) return oldId;
    final original = legacy[oldId];
    if (original == null) return oldId;
    if (original.kind != 'match') {
      String source(String? url) => Uri.decodeFull(
        Uri.tryParse(url ?? '')?.replace(fragment: '').toString() ?? '',
      ).replaceAll(RegExp(r'/+$'), '');
      final same = seed
          .where(
            (e) =>
                e.kind == original.kind &&
                source(e.sourceUrl).isNotEmpty &&
                source(e.sourceUrl) == source(original.sourceUrl),
          )
          .toList();
      return same.length == 1 ? same.first.id : oldId;
    }
    final identity = _fixtureIdentity(original);
    final matches = seed
        .where((e) => e.kind == 'match' && _fixtureIdentity(e) == identity)
        .toList();
    return matches.length == 1 ? matches.first.id : oldId;
  }

  Future<void> _persistLocal() async {
    final ok = await preferences.setString(
      _localVersionKey,
      jsonEncode({
        'overrides': _localOverrides.values.map((e) => e.toJson()).toList(),
        'deleted': _localDeleted.toList(),
      }),
    );
    if (!ok) throw StateError('تعذر حفظ التعديلات على الجهاز.');
  }

  Future<void> _loadLocal() async {
    final seed = await _seed();
    _localOverrides.clear();
    _localDeleted.clear();
    final state = preferences.getString(_localVersionKey);
    if (state != null) {
      final saved = jsonDecode(state) as Map<String, dynamic>;
      for (final item in _decode(saved['overrides'] ?? [])) {
        _localOverrides[item.id] = item;
      }
      _localDeleted.addAll((saved['deleted'] as List? ?? []).cast<String>());
    } else {
      final old = preferences.getString('alwashm_local_v1');
      if (old != null) {
        // Keep human edits while replacing unchanged, obsolete bundled records.
        final previous = _decode(jsonDecode(old));
        final baseline = _decode(
          jsonDecode(await rootBundle.loadString('assets/data/legacy_v1.json')),
        );
        final legacy = {for (final item in baseline) item.id: item};
        final previousIds = previous.map((e) => e.id).toSet();
        for (final item in previous) {
          final original = legacy[item.id];
          if (original == null ||
              jsonEncode(_canonical(original.toJson())) !=
                  jsonEncode(_canonical(item.toJson()))) {
            final id = _updatedId(item.id, legacy, seed);
            _localOverrides[id] = ContentItem.fromJson({
              ...item.toJson(),
              'id': id,
            });
          }
        }
        for (final original in baseline) {
          if (!previousIds.contains(original.id)) {
            _localDeleted.add(_updatedId(original.id, legacy, seed));
          }
        }
      }
      await _persistLocal();
    }
    final merged = {for (final item in seed) item.id: item, ..._localOverrides};
    for (final id in _localDeleted) {
      merged.remove(id);
    }
    items = merged.values.toList();
  }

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
    if (isLocal) {
      currentMatchStatus = items.any((item) => item.value('status') == 'live')
          ? CurrentMatchStatus.live
          : CurrentMatchStatus.unsupported;
    }
  }

  /// Polls the official-source gateway and always reloads the public feed.
  /// Failed source requests preserve the last verified match snapshot.
  Future<void> refreshLiveMatch() async {
    if (_disposed || _liveRefreshing) return;
    if (isLocal) {
      currentMatchStatus = items.any((item) => item.value('status') == 'live')
          ? CurrentMatchStatus.live
          : CurrentMatchStatus.unsupported;
      liveError = 'المتابعة المباشرة غير متاحة دون اتصال بالخادم.';
      notifyListeners();
      return;
    }
    _liveRefreshing = true;
    if (currentMatchStatus == CurrentMatchStatus.idle ||
        currentMatchStatus == CurrentMatchStatus.error) {
      currentMatchStatus = CurrentMatchStatus.loading;
      notifyListeners();
    }
    try {
      final response = await client!.functions
          .invoke('saff-live', body: const <String, dynamic>{})
          .timeout(const Duration(seconds: 35));
      final data = response.data;
      if (data is! Map || response.status >= 400) {
        throw StateError('تعذّر تحديث حالة المباراة');
      }
      final status = data['status'] == 'cached'
          ? data['last_known_status']
          : data['status'];
      final checked = DateTime.tryParse(
        (data['checked_at'] ?? data['last_checked_at'] ?? '').toString(),
      );
      if (checked != null) liveCheckedAt = checked;
      currentMatchStatus = switch (status) {
        'live' => CurrentMatchStatus.live,
        'none' => CurrentMatchStatus.none,
        'unsupported' => CurrentMatchStatus.unsupported,
        _ => CurrentMatchStatus.error,
      };
      liveError = currentMatchStatus == CurrentMatchStatus.error
          ? 'تعذّر تحديث حالة المباراة'
          : null;
      // A cached absence from an old check is not a fresh confirmation.
      if (checked == null ||
          DateTime.now().toUtc().difference(checked) >
              const Duration(minutes: 3)) {
        currentMatchStatus = CurrentMatchStatus.error;
        liveError = 'تعذّر تحديث حالة المباراة';
      }
    } catch (_) {
      currentMatchStatus = CurrentMatchStatus.error;
      liveError = 'تعذّر تحديث حالة المباراة';
    } finally {
      if (!_disposed) await refresh(silent: true);
      _liveRefreshing = false;
    }
  }

  Future<void> refresh({bool silent = false}) async {
    if (_disposed || loading) return;
    loading = true;
    notice = startupNotice;
    if (!silent) notifyListeners();
    try {
      if (isLocal) {
        try {
          await _loadLocal();
        } catch (_) {
          final unreadable =
              preferences.getString(_localVersionKey) ??
              preferences.getString('alwashm_local_v1');
          if (unreadable != null) {
            try {
              await preferences.setString(
                '${_localVersionKey}_unreadable_backup',
                unreadable,
              );
            } catch (_) {}
          }
          items = await _seed();
          notice =
              'تعذر قراءة التعديلات المحلية؛ عُرضت النسخة الموثّقة المرفقة.';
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
      if (!_disposed) notifyListeners();
    }
  }

  void enableLocalEditor() {
    if (!isLocal) {
      throw StateError('التحرير المحلي متاح في النسخة المحلية فقط.');
    }
    if (!allowLocalEditing) {
      throw StateError(
        'النسخة المشتركة غير متصلة. أعد الاتصال قبل إضافة المحتوى لحفظه لجميع الأجهزة.',
      );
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
      if (!allowLocalEditing) {
        throw StateError('أعد الاتصال بالنسخة المشتركة قبل حفظ المحتوى.');
      }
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
      final previous = _localOverrides[item.id];
      final wasDeleted = _localDeleted.remove(item.id);
      _localOverrides[item.id] = item;
      try {
        await _persistLocal();
      } catch (_) {
        if (previous == null) {
          _localOverrides.remove(item.id);
        } else {
          _localOverrides[item.id] = previous;
        }
        if (wasDeleted) _localDeleted.add(item.id);
        rethrow;
      }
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
      final previous = _localOverrides.remove(item.id);
      final wasDeleted = _localDeleted.contains(item.id);
      _localDeleted.add(item.id);
      try {
        await _persistLocal();
      } catch (_) {
        if (previous != null) _localOverrides[item.id] = previous;
        if (!wasDeleted) _localDeleted.remove(item.id);
        rethrow;
      }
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

  String get _transferKey => 'alwashm_local_transfer_v1_$cacheNamespace';
  final Set<String> _transferringLocalIds = {};

  String _itemSignature(ContentItem item) =>
      jsonEncode(_canonical(item.toJson()));

  bool _sameSharedContent(ContentItem first, ContentItem second) {
    Map<String, dynamic> comparable(ContentItem item) => {
      ...item.toJson(),
      'details': {...item.details}..remove('editor_modified'),
    };
    return jsonEncode(_canonical(comparable(first))) ==
        jsonEncode(_canonical(comparable(second)));
  }

  Map<String, dynamic> _transferState() {
    final raw = preferences.getString(_transferKey);
    return raw == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<void> _saveTransferState(Map<String, dynamic> state) async {
    if (!await preferences.setString(_transferKey, jsonEncode(state))) {
      throw StateError('تعذر حفظ سجل النقل؛ تبقى الإضافات المحلية محفوظة.');
    }
  }

  /// Only intentional local overrides are candidates. Bundled content and local
  /// deletion markers are never replayed into the shared database.
  Future<List<ContentItem>> localTransferCandidates() async {
    if (isLocal) return [];
    var raw = preferences.getString(_localVersionKey);
    if (raw == null && preferences.getString('alwashm_local_v1') != null) {
      final local = ContentRepository(preferences: preferences);
      try {
        await local._loadLocal();
      } finally {
        local.dispose();
      }
      raw = preferences.getString(_localVersionKey);
    }
    if (raw == null) return [];
    final saved = jsonDecode(raw) as Map<String, dynamic>;
    final overrides = _decode(saved['overrides'] ?? []);
    final progress = _transferState();
    return overrides.where((item) {
      final entry = progress[item.id];
      return entry is! Map ||
          entry['complete'] != true ||
          entry['source'] != _itemSignature(item);
    }).toList();
  }

  /// Transfers a single reviewed override using the signed-in administrator.
  /// Insert-only writes protect new IDs; updates use the read row's timestamp
  /// so a concurrent edit cannot be silently overwritten.
  Future<void> transferLocalItem(
    ContentItem item, {
    ContentItem? replaceRemote,
  }) async {
    if (isLocal) {
      throw StateError('اتصل بالنسخة المشتركة وسجّل دخول المسؤول أولًا.');
    }
    if (_transferringLocalIds.isNotEmpty ||
        !_transferringLocalIds.add(item.id)) {
      throw StateError('يجري نقل هذا العنصر بالفعل.');
    }
    try {
      await _authorize();
      final candidates = await localTransferCandidates();
      if (!candidates.any(
        (candidate) =>
            candidate.id == item.id &&
            _itemSignature(candidate) == _itemSignature(item),
      )) {
        throw StateError(
          'تغيّرت النسخة المحلية أو نُقلت بالفعل. حدّث القائمة.',
        );
      }
      final original = preferences.getString(_localVersionKey)!;
      const backupKey = 'alwashm_local_transfer_original_v2';
      if (preferences.getString(backupKey) == null &&
          !await preferences.setString(backupKey, original)) {
        throw StateError('تعذر حفظ نسخة احتياطية من الإضافات؛ لم يبدأ النقل.');
      }

      final remoteRow = await client!
          .from('content_items')
          .select()
          .eq('id', item.id)
          .maybeSingle()
          .timeout(const Duration(seconds: 15));
      final remote = remoteRow == null ? null : ContentItem.fromJson(remoteRow);
      final state = _transferState();
      final previous = state[item.id];
      final source = _itemSignature(item);
      final prepared = previous is Map && previous['source'] == source
          ? previous['prepared']
          : null;
      var shared = prepared is Map
          ? ContentItem.fromJson(Map<String, dynamic>.from(prepared))
          : ContentItem.fromJson({
              ...item.toJson(),
              'details': {...item.details, 'editor_modified': true},
            });

      // Review conflicts before uploading an image or changing a shared row.
      if (remote != null && !_sameSharedContent(remote, shared)) {
        if (replaceRemote == null ||
            !_sameSharedContent(remote, replaceRemote)) {
          throw LocalTransferConflict(item, remote);
        }
      }

      if (prepared == null && (item.imageUrl?.startsWith('data:') ?? false)) {
        final image = Uri.parse(item.imageUrl!).data;
        if (image == null || !image.mimeType.startsWith('image/')) {
          throw StateError('تعذر قراءة صورة العنصر؛ اختر الصورة من جديد.');
        }
        final url = await uploadImage(
          XFile.fromData(image.contentAsBytes(), name: 'local-transfer-image'),
        );
        shared = ContentItem.fromJson({...shared.toJson(), 'image_url': url});
      }
      if (shared.imageUrl?.startsWith('blob:') ?? false) {
        throw StateError('اختر صورة العنصر من جديد قبل نقلها للأجهزة الأخرى.');
      }
      state[item.id] = {
        'source': source,
        'prepared': shared.toJson(),
        'complete': false,
      };
      // Retain the uploaded URL before writing the row, so a retry does not
      // upload another image after a database/network failure.
      await _saveTransferState(state);
      await _authorize();
      if (remote == null) {
        try {
          await client!
              .from('content_items')
              .insert(shared.toJson())
              .select()
              .single()
              .timeout(const Duration(seconds: 15));
        } on PostgrestException catch (error) {
          if (error.code != '23505') rethrow;
          final competing = await client!
              .from('content_items')
              .select()
              .eq('id', item.id)
              .single()
              .timeout(const Duration(seconds: 15));
          throw LocalTransferConflict(item, ContentItem.fromJson(competing));
        }
      } else if (!_sameSharedContent(remote, shared)) {
        final version = remoteRow!['updated_at'];
        if (version is! String || version.isEmpty) {
          throw StateError('تعذر التحقق من آخر تعديل مشترك؛ أعد المحاولة.');
        }
        final written = await client!
            .from('content_items')
            .update(shared.toJson())
            .eq('id', item.id)
            .eq('updated_at', version)
            .select()
            .maybeSingle()
            .timeout(const Duration(seconds: 15));
        if (written == null) {
          throw StateError(
            'تغيّرت النسخة المشتركة أثناء النقل؛ راجعها مجددًا.',
          );
        }
      }
      state[item.id] = {
        'source': source,
        'prepared': shared.toJson(),
        'complete': true,
      };
      await _saveTransferState(state);
      await refresh(silent: true);
    } finally {
      _transferringLocalIds.remove(item.id);
    }
  }

  Future<void> resetLocal() async {
    if (!isLocal || !localEditor) {
      throw StateError('الاستعادة خاصة بالتجربة المحلية.');
    }
    _localOverrides.clear();
    _localDeleted.clear();
    await _persistLocal();
    await refresh();
  }
}
