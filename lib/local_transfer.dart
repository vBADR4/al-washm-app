import 'dart:async';

import 'package:flutter/material.dart';

import 'data.dart';

/// Offers the browser's existing local additions only to a connected admin.
class LocalTransferCard extends StatefulWidget {
  const LocalTransferCard({super.key, required this.repository});
  final ContentRepository repository;

  @override
  State<LocalTransferCard> createState() => _LocalTransferCardState();
}

class _LocalTransferCardState extends State<LocalTransferCard> {
  List<ContentItem>? _pending;
  final Map<String, LocalTransferConflict> _conflicts = {};
  final Map<String, String> _errors = {};
  String? _loadError;
  bool _busy = false;
  int _transferred = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant LocalTransferCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _pending = null;
      _conflicts.clear();
      _errors.clear();
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    try {
      final pending = await widget.repository.localTransferCandidates();
      if (mounted) {
        setState(() {
          _pending = pending;
          _loadError = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadError =
              'تعذّر قراءة الإضافات المحلية. النسخة الأصلية ما زالت محفوظة.';
        });
      }
    }
  }

  Future<void> _transfer(
    List<ContentItem> items, {
    ContentItem? replaceRemote,
  }) async {
    setState(() => _busy = true);
    try {
      for (final item in items) {
        try {
          await widget.repository.transferLocalItem(
            item,
            replaceRemote: replaceRemote,
          );
          if (!mounted) return;
          setState(() {
            _transferred++;
            _conflicts.remove(item.id);
            _errors.remove(item.id);
          });
        } on LocalTransferConflict catch (conflict) {
          if (!mounted) return;
          setState(() => _conflicts[item.id] = conflict);
        } catch (error) {
          if (!mounted) return;
          setState(() {
            _errors[item.id] = error is StateError ? error.message.toString() : 'تعذّر النقل. تحقق من الاتصال ثم أعد المحاولة؛ الإضافة المحلية محفوظة.';
          });
        }
      }
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _replace(LocalTransferConflict conflict) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('استبدال المحتوى المشترك؟'),
        content: Text(
          'توجد نسخة مشتركة بعنوان «${conflict.remote.title}».'
          '\nهل تريد استبدالها بالإضافة المحلية «${conflict.local.title}»؟'
          '\nسيظهر التغيير على بقية الأجهزة وفق حالة النشر.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('استبدال هذه النسخة'),
          ),
        ],
      ),
    );
    if (approved == true && mounted) {
      await _transfer([conflict.local], replaceRemote: conflict.remote);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.repository.isLocal || !widget.repository.isAdmin) {
      return const SizedBox.shrink();
    }
    if (_pending?.isEmpty == true && _transferred == 0) {
      return const SizedBox.shrink();
    }
    return Card(
      key: const ValueKey('local-transfer-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _pending?.isEmpty == true
                  ? 'تم نقل الإضافات إلى النسخة المشتركة'
                  : 'إضافات محفوظة على هذا المتصفح',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'انقل المنتجات والمعلومات وصورها إلى الحساب المشترك. '
              'تظهر العناصر المنشورة على بقية الأجهزة، وتبقى المسودات في الإدارة. '
              'لن تُنقل عمليات الحذف المحلية.',
            ),
            if (_pending == null && _loadError == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: LinearProgressIndicator(),
              ),
            if (_loadError != null) ...[
              const SizedBox(height: 8),
              Text(_loadError!),
              TextButton(onPressed: _load, child: const Text('إعادة القراءة')),
            ],
            if (_pending != null) ...[
              const SizedBox(height: 8),
              Text('المتبقي: ${_pending!.length} • نُقل الآن: $_transferred'),
              for (final item in _pending!)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item.title} • ${item.published ? 'منشور' : 'مسودة'}',
                      ),
                      if (_conflicts[item.id] case final conflict?) ...[
                        const Text(
                          'توجد نسخة مشتركة مختلفة؛ بقيت كما هي للمراجعة.',
                        ),
                        OutlinedButton(
                          key: ValueKey('local-transfer-replace-${item.id}'),
                          onPressed: _busy ? null : () => _replace(conflict),
                          child: const Text('مراجعة الاستبدال'),
                        ),
                      ],
                      if (_errors[item.id] case final error?) Text(error),
                    ],
                  ),
                ),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: LinearProgressIndicator(),
                ),
              if (_pending!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FilledButton.icon(
                    key: const ValueKey('local-transfer-all'),
                    onPressed: _busy ? null : () => _transfer([..._pending!]),
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: Text(
                      _busy ? 'جارٍ النقل…' : 'نقل الإضافات للأجهزة الأخرى',
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
