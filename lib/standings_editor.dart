import 'package:flutter/material.dart';

const standingsNumericFields = <String, String>{
  'position': 'المركز',
  'played': 'لعب',
  'won': 'فاز',
  'drawn': 'تعادل',
  'lost': 'خسر',
  'goals_for': 'له',
  'goals_against': 'عليه',
  'goal_difference': 'فارق الأهداف',
  'points': 'النقاط',
};

List<Map<String, dynamic>> normalizedStandingRows(
  List<Map<String, dynamic>> rows,
) => rows
    .map(
      (row) => {
        ...row,
        for (final key in standingsNumericFields.keys)
          key: row[key] is int
              ? row[key]
              : int.tryParse(row[key]?.toString() ?? ''),
      },
    )
    .toList();

String? validateStandingRows(
  List<Map<String, dynamic>> rows, {
  required bool published,
}) {
  if (!published) return null;
  if (rows.isEmpty) return 'أضف فرق المجموعة قبل النشر.';
  final positions = <int>{};
  for (final row in rows) {
    if ((row['team']?.toString().trim() ?? '').isEmpty) {
      return 'اسم الفريق مطلوب في كل صف.';
    }
    for (final key in standingsNumericFields.keys) {
      final value = int.tryParse(row[key]?.toString() ?? '');
      if (value == null) return 'أكمل أرقام الترتيب من المصدر قبل النشر.';
      if (!['points', 'goal_difference'].contains(key) && value < 0) {
        return 'توجد قيمة سالبة غير مسموحة في الجدول.';
      }
      if (key == 'position' && (value < 1 || !positions.add(value))) {
        return 'مراكز الفرق يجب أن تكون موجبة وغير مكررة.';
      }
    }
  }
  return null;
}

class StandingsRowsEditor extends StatefulWidget {
  const StandingsRowsEditor({
    super.key,
    required this.initialRows,
    required this.onChanged,
    required this.published,
    required this.enabled,
  });
  final List<Map<String, dynamic>> initialRows;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;
  final bool published, enabled;
  @override
  State<StandingsRowsEditor> createState() => _StandingsRowsEditorState();
}

class _StandingsRowsEditorState extends State<StandingsRowsEditor> {
  late final List<Map<String, dynamic>> _rows = widget.initialRows
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
  late final List<int> _keys = List.generate(_rows.length, (i) => i);
  late int _nextKey = _rows.length;
  void _changed() =>
      widget.onChanged(_rows.map((e) => Map<String, dynamic>.from(e)).toList());
  String? _validator(String key, String value) {
    if (value.trim().isEmpty) {
      return widget.published ? 'أدخل القيمة من المصدر' : null;
    }
    if (key == 'team' || key == 'points_note') return null;
    if (key == 'logo') {
      final uri = Uri.tryParse(value);
      return value.startsWith('assets/') ||
              (uri?.scheme == 'https' && uri!.host.isNotEmpty)
          ? null
          : 'رابط HTTPS مطلوب';
    }
    final number = int.tryParse(value);
    if (number == null) return 'عدد صحيح مطلوب';
    if (key == 'position' && number < 1) return 'المركز يبدأ من 1';
    if (!['points', 'goal_difference'].contains(key) && number < 0) {
      return 'قيمة غير سالبة مطلوبة';
    }
    return null;
  }

  Widget _field(int index, String key, String label, {bool optional = false}) =>
      TextFormField(
        key: ValueKey('${_keys[index]}-$key'),
        initialValue: _rows[index][key]?.toString() ?? '',
        enabled: widget.enabled,
        keyboardType: standingsNumericFields.containsKey(key)
            ? const TextInputType.numberWithOptions(signed: true)
            : TextInputType.text,
        decoration: InputDecoration(labelText: label),
        validator: (v) =>
            optional && (v ?? '').isEmpty ? null : _validator(key, v ?? ''),
        onChanged: (v) {
          _rows[index][key] = v.trim();
          _changed();
        },
      );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('جدول المجموعة', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text(
        'انقل الأرقام كما نشرها الاتحاد. اترك المسودة غير منشورة إذا كانت البيانات ناقصة.',
      ),
      FormField<int>(
        validator: (_) => widget.published && _rows.isEmpty
            ? 'أضف فرق المجموعة قبل النشر'
            : null,
        builder: (state) => state.hasError
            ? Text(
                state.errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            : const SizedBox.shrink(),
      ),
      for (var index = 0; index < _rows.length; index++)
        Card(
          child: ExpansionTile(
            key: ValueKey(_keys[index]),
            title: Text(
              _rows[index]['team']?.toString().isNotEmpty == true
                  ? _rows[index]['team'].toString()
                  : 'فريق ${index + 1}',
            ),
            childrenPadding: const EdgeInsets.all(12),
            children: [
              _field(index, 'team', 'اسم الفريق'),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, box) => Wrap(
                  spacing: 10,
                  runSpacing: 12,
                  children: [
                    for (final entry in standingsNumericFields.entries)
                      SizedBox(
                        width: (box.maxWidth - 10) / 2,
                        child: _field(index, entry.key, entry.value),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _field(index, 'logo', 'رابط الشعار (اختياري)', optional: true),
              const SizedBox(height: 12),
              _field(
                index,
                'points_note',
                'ملاحظة المصدر على النقاط (اختياري)',
                optional: true,
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: !widget.enabled
                      ? null
                      : () => setState(() {
                          _rows.removeAt(index);
                          _keys.removeAt(index);
                          _changed();
                        }),
                  icon: const Icon(Icons.remove_circle_outline),
                  label: const Text('إزالة الفريق من الجدول'),
                ),
              ),
            ],
          ),
        ),
      OutlinedButton.icon(
        onPressed: !widget.enabled
            ? null
            : () => setState(() {
                _rows.add({});
                _keys.add(_nextKey++);
                _changed();
              }),
        icon: const Icon(Icons.add),
        label: const Text('إضافة فريق للجدول'),
      ),
      const SizedBox(height: 18),
    ],
  );
}
