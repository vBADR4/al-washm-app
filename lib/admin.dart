import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'data.dart';
import 'widgets.dart';
import 'standings_editor.dart';
import 'product_editor.dart';
import 'local_transfer.dart';

String _friendly(Object error) => error is StateError
    ? error.message.toString()
    : 'تعذر إتمام العملية. تحقق من الاتصال وصلاحية الحساب ثم أعد المحاولة.';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.repository});
  final ContentRepository repository;
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  final _email = TextEditingController(), _password = TextEditingController();
  String _kind = 'news';
  bool _busy = false;
  String? _error;
  ContentRepository get repo => widget.repository;
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await repo.signIn(_email.text, _password.text);
      _password.clear();
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit([ContentItem? item]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ContentEditor(repository: repo, kind: _kind, item: item),
      ),
    );
  }

  Future<void> _delete(ContentItem item) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف المحتوى؟'),
        content: Text(item.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await repo.delete(item);
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repo,
    builder: (context, _) {
      final canEdit = repo.isAdmin || (repo.isLocal && repo.localEditor);
      return Scaffold(
        appBar: AppBar(
          title: const Text('إدارة المحتوى'),
          actions: [
            if (canEdit)
              IconButton(
                tooltip: 'خروج من الإدارة',
                icon: const Icon(Icons.logout),
                onPressed: _busy
                    ? null
                    : () async {
                        try {
                          await repo.signOut();
                        } catch (e) {
                          if (mounted) setState(() => _error = _friendly(e));
                        }
                      },
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (repo.isLocal)
                    _Notice(
                      repo.allowLocalEditing
                          ? 'تجربة محلية: جميع التعديلات والصور على هذا الجهاز فقط، ولا تُنشر للجمهور.'
                          : 'الحفظ المشترك غير متاح الآن. التعديل متوقف لحماية بياناتك من الحفظ على هذا الجهاز فقط.',
                    ),
                  if (_error != null) _Notice(_error!, error: true),
                  if (!canEdit) ...[
                    const SizedBox(height: 24),
                    Image.asset('assets/images/club_logo.png', height: 100),
                    const SizedBox(height: 20),
                    const Text(
                      'مساحة إدارة النادي',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      repo.isLocal
                          ? (repo.allowLocalEditing
                                ? 'استعرض إضافة المحتوى وتعديله محليًا.'
                                : 'تعذر الاتصال بالبيانات المشتركة. أعد المحاولة بعد استعادة الاتصال.')
                          : 'سجّل دخولك بحساب مسؤول معتمد. الاعتماد يتم من قاعدة البيانات بواسطة مالك المشروع.',
                    ),
                    const SizedBox(height: 24),
                    if (repo.isLocal)
                      FilledButton.icon(
                        onPressed: repo.allowLocalEditing
                            ? repo.enableLocalEditor
                            : null,
                        icon: const Icon(Icons.edit_note),
                        label: const Text('بدء تجربة الإدارة المحلية'),
                      )
                    else ...[
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        textDirection: TextDirection.ltr,
                        autofillHints: const [AutofillHints.username],
                        decoration: const InputDecoration(
                          labelText: 'البريد الإلكتروني',
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _password,
                        obscureText: true,
                        textDirection: TextDirection.ltr,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) {
                          if (!_busy) _login();
                        },
                        decoration: const InputDecoration(
                          labelText: 'كلمة المرور',
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _busy ? null : _login,
                        child: Text(_busy ? 'جارٍ التحقق…' : 'تسجيل الدخول'),
                      ),
                    ],
                  ] else ...[
                    if (!repo.isLocal) LocalTransferCard(repository: repo),
                    Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.storefront_rounded,
                          color: ClubColors.orange,
                        ),
                        title: const Text('إدارة المنتجات'),
                        subtitle: const Text(
                          'إضافة المنتجات والصور والأسعار والنشر',
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                ProductManagementScreen(repository: repo),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _kind,
                      decoration: const InputDecoration(
                        labelText: 'نوع المحتوى',
                      ),
                      items: contentKinds.entries
                          .where((entry) => entry.key != 'product')
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                          )
                          .toList(),
                      onChanged: _busy
                          ? null
                          : (v) => setState(() => _kind = v!),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _edit(),
                      icon: const Icon(Icons.add),
                      label: const Text('إضافة محتوى'),
                    ),
                    const SizedBox(height: 16),
                    if (repo.loading || _busy) const LinearProgressIndicator(),
                    if (repo.ofKind(_kind, includeDrafts: true).isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('لا يوجد محتوى في هذا القسم بعد.'),
                      ),
                    ...repo
                        .ofKind(_kind, includeDrafts: true)
                        .map(
                          (item) => Card(
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              title: Text(item.title),
                              subtitle: Text(
                                item.published ? 'منشور' : 'مسودة',
                              ),
                              onTap: _busy ? null : () => _edit(item),
                              trailing: PopupMenuButton<String>(
                                enabled: !_busy,
                                onSelected: (v) =>
                                    v == 'edit' ? _edit(item) : _delete(item),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text('تعديل'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('حذف'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    if (repo.isLocal)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                final yes = await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: const Text(
                                      'استعادة المحتوى المرفق؟',
                                    ),
                                    content: const Text(
                                      'ستُحذف تعديلات التجربة المحلية على هذا الجهاز.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, false),
                                        child: const Text('إلغاء'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('استعادة'),
                                      ),
                                    ],
                                  ),
                                );
                                if (yes == true) {
                                  try {
                                    await repo.resetLocal();
                                  } catch (e) {
                                    if (mounted) {
                                      setState(() => _error = _friendly(e));
                                    }
                                  }
                                }
                              },
                        child: const Text('استعادة المحتوى المحلي الأصلي'),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.error = false});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: error ? const Color(0xFF512B3B) : ClubColors.surface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: error ? const Color(0xFFFFC0BE) : ClubColors.text,
      ),
    ),
  );
}

const _kindFields = <String, Map<String, String>>{
  'match': {
    'home': 'الفريق المستضيف',
    'away': 'الفريق الضيف',
    'competition': 'البطولة',
    'season': 'الموسم',
    'round': 'الجولة',
    'home_logo': 'رابط شعار صاحب الأرض (اختياري)',
    'away_logo': 'رابط شعار الضيف (اختياري)',
    'kickoff': 'الموعد بتوقيت السعودية (2026-11-03 15:15)',
    'venue': 'الملعب',
    'home_score': 'أهداف المستضيف',
    'away_score': 'أهداف الضيف',
  },
  'player': {
    'number': 'رقم القميص',
    'position': 'المركز',
    'season': 'الموسم المؤكد للقائمة',
    'roster_evidence_url': 'رابط إعلان حديث يثبت الانتماء للفريق',
    'photo_source_url': 'مصدر صورة اللاعب (اختياري)',
    'photo_license': 'حق استخدام الصورة أو تصريحها (اختياري)',
    'nationality': 'الجنسية',
    'birth_date': 'تاريخ الميلاد (اختياري)',
  },
  'standings': {
    'competition': 'البطولة',
    'season': 'الموسم',
    'group': 'المجموعة',
  },
  'news': {
    'category': 'تصنيف الخبر',
    'photo_source_url': 'مصدر صورة الخبر (اختياري)',
    'photo_license': 'حق استخدام الصورة أو تصريحها (اختياري)',
  },
  'achievement': {'year': 'سنة الإنجاز'},
  'album': {'images': 'روابط صور الألبوم؛ كل رابط HTTPS في سطر'},
  'video': {'url': 'رابط الفيديو HTTPS'},
  'club': {
    'founded': 'سنة التأسيس',
    'stadium': 'الملعب',
    'address': 'العنوان',
    'phone': 'هاتف التواصل',
    'email': 'البريد الإلكتروني',
    'website': 'الموقع الإلكتروني',
    'social_x_url': 'رابط حساب X (اختياري)',
    'social_x_evidence_url': 'رابط إثبات ارتباط حساب X بالنادي',
    'social_instagram_url': 'رابط Instagram (اختياري)',
    'social_instagram_evidence_url': 'رابط إثبات ارتباط Instagram بالنادي',
  },
};
const _statusLabels = <String, String>{
  'scheduled': 'مجدولة',
  'live': 'جارية — نتيجة مؤقتة',
  'finished': 'انتهت — نتيجة مؤكدة',
  'postponed': 'مؤجلة',
  'cancelled': 'ملغاة',
  'unconfirmed': 'الموعد أو الحالة غير مؤكدين',
};

class ContentEditor extends StatefulWidget {
  const ContentEditor({
    super.key,
    required this.repository,
    required this.kind,
    this.item,
  });
  final ContentRepository repository;
  final String kind;
  final ContentItem? item;
  @override
  State<ContentEditor> createState() => _ContentEditorState();
}

class _ContentEditorState extends State<ContentEditor> {
  final _form = GlobalKey<FormState>();
  final _fields = <String, TextEditingController>{};
  late bool _published, _verified;
  late String _status;
  List<Map<String, dynamic>> _standingRows = [];
  bool _busy = false;
  String? _error;
  String get kind => widget.item?.kind ?? widget.kind;
  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _standingRows = (item?.details['rows'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final base = <String, String>{
      'title': item?.title ?? '',
      'body': item?.body ?? '',
      'image_url': item?.imageUrl ?? '',
      'source_url': item?.sourceUrl ?? '',
      'source_date': item?.sourceDate == null
          ? ''
          : saudiTime(item!.sourceDate!).toIso8601String().substring(0, 10),
    };
    for (final entry in base.entries) {
      _fields[entry.key] = TextEditingController(text: entry.value);
    }
    for (final key in (_kindFields[kind] ?? {}).keys) {
      String text = item?.value(key) ?? '';
      if (kind == 'club' && key.startsWith('social_')) {
        final links = (item?.details['social_links'] as List? ?? [])
            .whereType<Map>();
        final instagram = key.startsWith('social_instagram_');
        final link = links.where((link) {
          final url = Uri.tryParse(link['url']?.toString() ?? '');
          return instagram
              ? (url?.host.contains('instagram.com') ?? false)
              : ([
                  'x.com',
                  'twitter.com',
                  'www.x.com',
                  'www.twitter.com',
                ].contains(url?.host));
        }).firstOrNull;
        text =
            link?[key.endsWith('_evidence_url') ? 'evidence_url' : 'url']
                ?.toString() ??
            text;
      }
      if (key == 'images') {
        text = (item?.details['images'] as List? ?? []).join('\n');
      }
      if (key == 'kickoff' && item?.kickoff != null) {
        final d = saudiTime(item!.kickoff!);
        text = d.toIso8601String().substring(0, 16).replaceFirst('T', ' ');
      }
      _fields[key] = TextEditingController(text: text);
    }
    _published = item?.published ?? false;
    _verified = false;
    final status = item?.value('status') ?? 'scheduled';
    _status = _statusLabels.containsKey(status) ? status : 'scheduled';
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  String text(String key) => _fields[key]?.text.trim() ?? '';
  bool https(String value) {
    final u = Uri.tryParse(value);
    return u?.scheme == 'https' && u!.host.isNotEmpty;
  }

  String? _validate(String key, String value) {
    if (key == 'title' && value.isEmpty) return 'أدخل العنوان';
    if (key.startsWith('social_') && value.isNotEmpty && !https(value)) {
      return 'أدخل رابط HTTPS';
    }
    if (key == 'source_url' &&
        ((_published && value.isEmpty) ||
            (value.isNotEmpty && !https(value)))) {
      return 'أدخل رابط المصدر بصيغة HTTPS';
    }
    if (key == 'image_url' &&
        value.isNotEmpty &&
        !https(value) &&
        !value.startsWith('assets/') &&
        !(widget.repository.isLocal && value.startsWith('data:image/'))) {
      return 'أدخل رابط صورة HTTPS أو ارفع صورة';
    }
    if (key == 'source_date' &&
        value.isNotEmpty &&
        (DateTime.tryParse(value) == null || !_validDate(value))) {
      return 'أدخل تاريخًا صحيحًا: YYYY-MM-DD';
    }
    if (kind == 'match') {
      if (['home', 'away', 'competition', 'season', 'venue'].contains(key) &&
          value.isEmpty) {
        return 'هذا الحقل مطلوب';
      }
      if (key == 'round' &&
          value.isNotEmpty &&
          (int.tryParse(value) == null || int.parse(value) < 1)) {
        return 'رقم الجولة يجب أن يكون موجبًا';
      }
      if (key == 'kickoff') {
        if (value.isEmpty &&
            ['scheduled', 'live', 'finished'].contains(_status)) {
          return 'موعد المباراة مطلوب';
        }
        if (value.isNotEmpty && _parseKickoff(value) == null) {
          return 'أدخل موعدًا صحيحًا: YYYY-MM-DD HH:mm';
        }
      }
      if (['home_score', 'away_score'].contains(key)) {
        if (['live', 'finished'].contains(_status) &&
            (int.tryParse(value) == null || int.parse(value) < 0)) {
          return 'النتيجة المؤكدة مطلوبة: عدد صحيح غير سالب';
        }
        if (!['live', 'finished'].contains(_status) && value.isNotEmpty) {
          return 'النتيجة متاحة للمباراة الجارية أو المنتهية فقط';
        }
      }
    }
    if (kind == 'player' &&
        ['season', 'roster_evidence_url'].contains(key) &&
        _published &&
        value.isEmpty) {
      return 'أدخل بيانات القائمة المؤكدة قبل النشر';
    }
    if (kind == 'player' &&
        key == 'number' &&
        value.isNotEmpty &&
        (int.tryParse(value) == null || int.parse(value) < 0)) {
      return 'أدخل رقمًا صحيحًا غير سالب';
    }
    if (kind == 'achievement' && key == 'year' && _published && value.isEmpty) {
      return 'سنة الإنجاز مطلوبة';
    }
    if (kind == 'standings' &&
        _published &&
        ['competition', 'season', 'group'].contains(key) &&
        value.isEmpty) {
      return 'هذا الحقل مطلوب قبل النشر';
    }
    if ([
          'home_logo',
          'away_logo',
          'roster_evidence_url',
          'photo_source_url',
        ].contains(key) &&
        value.isNotEmpty &&
        !https(value) &&
        !value.startsWith('assets/')) {
      return 'أدخل رابط HTTPS موثّقًا';
    }
    if (key == 'url' && (!https(value))) return 'أدخل رابط الفيديو HTTPS';
    if (key == 'images' &&
        value.isNotEmpty &&
        value
            .split('\n')
            .any(
              (s) =>
                  s.trim().isNotEmpty &&
                  !https(s.trim()) &&
                  !s.trim().startsWith('assets/') &&
                  !(widget.repository.isLocal &&
                      s.trim().startsWith('data:image/')),
            )) {
      return 'استخدم رابط HTTPS لكل صورة';
    }
    return null;
  }

  bool _validDate(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
    final date = DateTime.tryParse(value);
    return date != null && date.toIso8601String().startsWith(value);
  }

  DateTime? _parseKickoff(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$').hasMatch(value)) {
      return null;
    }
    if (!_validDate(value.substring(0, 10))) return null;
    final hour = int.tryParse(value.substring(11, 13)),
        minute = int.tryParse(value.substring(14, 16));
    if (hour == null || minute == null || hour > 23 || minute > 59) return null;
    return DateTime.tryParse('${value.replaceFirst(' ', 'T')}:00+03:00');
  }

  Future<void> _upload({bool album = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 2000,
        imageQuality: 85,
      );
      if (file == null) return;
      final url = await widget.repository.uploadImage(file);
      if (mounted) {
        setState(() {
          if (album) {
            final old = text('images');
            _fields['images']!.text = old.isEmpty ? url : '$old\n$url';
          } else {
            _fields['image_url']!.text = url;
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (kind == 'standings') {
      final problem = validateStandingRows(
        _standingRows,
        published: _published,
      );
      if (problem != null) {
        setState(() => _error = problem);
        return;
      }
    }
    if (_published && !_verified) {
      setState(() => _error = 'أكد مراجعة المصدر وصحة المحتوى قبل النشر.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final details = Map<String, dynamic>.from(widget.item?.details ?? {});
      details['editor_modified'] = true;
      for (final key in (_kindFields[kind] ?? {}).keys) {
        final v = text(key);
        if (key == 'images') {
          details[key] = v
              .split('\n')
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList();
        } else if ([
          'number',
          'round',
          'home_score',
          'away_score',
        ].contains(key)) {
          details[key] = v.isEmpty ? null : int.parse(v);
        } else if (key == 'kickoff') {
          details[key] = v.isEmpty
              ? null
              : _parseKickoff(v)!.toUtc().toIso8601String();
        } else {
          details[key] = v;
        }
      }
      if (kind == 'club') {
        final previous = (details['social_links'] as List? ?? [])
            .whereType<Map>();
        final links = <Map<String, dynamic>>[
          for (final link in previous)
            if (![
              'x.com',
              'twitter.com',
              'www.x.com',
              'www.twitter.com',
              'instagram.com',
              'www.instagram.com',
            ].contains(Uri.tryParse(link['url']?.toString() ?? '')?.host))
              Map<String, dynamic>.from(link),
        ];
        for (final platform in ['x', 'instagram']) {
          final url = text('social_${platform}_url');
          if (url.isNotEmpty) {
            final evidence = text('social_${platform}_evidence_url');
            links.add({
              'label': platform == 'x' ? 'X' : 'Instagram',
              'url': url,
              'evidence_url': evidence,
              'verified': evidence.isNotEmpty && _verified,
            });
          }
        }
        details['social_links'] = links;
        for (final key
            in details.keys
                .where(
                  (key) => key.startsWith('social_') && key != 'social_links',
                )
                .toList()) {
          details.remove(key);
        }
      }
      if (kind == 'match') details['status'] = _status;
      if (kind == 'standings') {
        details['rows'] = normalizedStandingRows(_standingRows);
      }
      final item = ContentItem(
        id:
            widget.item?.id ??
            'manual-${DateTime.now().microsecondsSinceEpoch}',
        kind: kind,
        title: text('title'),
        body: text('body'),
        imageUrl: text('image_url').isEmpty ? null : text('image_url'),
        sourceUrl: text('source_url').isEmpty ? null : text('source_url'),
        sourceDate: text('source_date').isEmpty
            ? null
            : DateTime.parse('${text('source_date')}T00:00:00+03:00'),
        verifiedAt: _verified
            ? DateTime.now().toUtc()
            : widget.item?.verifiedAt,
        published: _published,
        details: details,
      );
      await widget.repository.save(item);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.repository.isLocal
                  ? 'تم الحفظ على هذا الجهاز فقط.'
                  : 'تم حفظ المحتوى في Supabase.',
            ),
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) setState(() => _error = _friendly(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _input(String key, String label, {int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      controller: _fields[key],
      enabled: !_busy,
      minLines: lines,
      maxLines: key == 'body' ? 10 : lines,
      keyboardType: lines > 1
          ? TextInputType.multiline
          : ['number', 'round', 'home_score', 'away_score'].contains(key)
          ? TextInputType.number
          : TextInputType.text,
      textDirection:
          [
            'source_url',
            'source_date',
            'image_url',
            'kickoff',
            'images',
            'url',
            'website',
            'email',
          ].contains(key)
          ? TextDirection.ltr
          : null,
      decoration: InputDecoration(
        labelText: label,
        alignLabelWithHint: lines > 1,
      ),
      validator: (v) => _validate(key, v?.trim() ?? ''),
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        '${widget.item == null ? 'إضافة' : 'تعديل'} • ${contentKinds[kind]}',
      ),
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (widget.repository.isLocal)
                  const _Notice(
                    'تجربة محلية: الحفظ والصور على هذا الجهاز فقط.',
                  ),
                if (_error != null) _Notice(_error!, error: true),
                _input('title', kind == 'player' ? 'اسم اللاعب' : 'العنوان'),
                _input('body', 'التفاصيل', lines: 4),
                if (text('image_url').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: ClubImage(url: text('image_url'), height: 170),
                    ),
                  ),
                _input('image_url', 'رابط الصورة الرئيسية (اختياري)'),
                Wrap(
                  spacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _upload(),
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: const Text('رفع صورة'),
                    ),
                    if (text('image_url').isNotEmpty)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () =>
                                  setState(() => _fields['image_url']!.clear()),
                        child: const Text('إزالة الصورة من المحتوى'),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                if (kind == 'match')
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: DropdownButtonFormField<String>(
                      initialValue: _status,
                      decoration: const InputDecoration(
                        labelText: 'حالة المباراة',
                      ),
                      items: _statusLabels.entries
                          .map(
                            (e) => DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                          )
                          .toList(),
                      onChanged: _busy
                          ? null
                          : (v) => setState(() => _status = v!),
                    ),
                  ),
                ...(_kindFields[kind] ?? {}).entries.map(
                  (e) =>
                      _input(e.key, e.value, lines: e.key == 'images' ? 4 : 1),
                ),
                if (kind == 'standings')
                  StandingsRowsEditor(
                    initialRows: _standingRows,
                    onChanged: (rows) => _standingRows = rows,
                    published: _published,
                    enabled: !_busy,
                  ),
                if (kind == 'album')
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _upload(album: true),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('رفع صورة وإضافتها للألبوم'),
                  ),
                const SizedBox(height: 8),
                _input('source_url', 'رابط المصدر الموثّق HTTPS'),
                _input('source_date', 'تاريخ نشر المصدر YYYY-MM-DD (إن توفر)'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _verified,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _verified = v!),
                  title: const Text(
                    'راجعت المصدر وتأكدت من صحة المحتوى وحداثته',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _published,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _published = v),
                  title: const Text('نشر للمشجعين'),
                  subtitle: const Text('المسودة تظهر للمسؤول المعتمد فقط.'),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _busy ? null : _save,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(
                    _busy
                        ? 'جارٍ الحفظ…'
                        : widget.repository.isLocal
                        ? 'حفظ محلي'
                        : 'حفظ المحتوى',
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
