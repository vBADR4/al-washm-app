import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'data.dart';
import 'widgets.dart';

/// The standings destination uses the shell's app bar and navigation.
class StandingsScreen extends StatefulWidget {
  const StandingsScreen({
    super.key,
    required this.repository,
    this.initialSeason,
  });

  final ContentRepository repository;
  final String? initialSeason;

  @override
  State<StandingsScreen> createState() => _StandingsScreenState();
}

class _StandingsScreenState extends State<StandingsScreen> {
  final _horizontalScroll = ScrollController();
  String? _season;
  bool _showDetails = false;

  @override
  void initState() {
    super.initState();
    _season = widget.initialSeason;
  }

  @override
  void dispose() {
    _horizontalScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.repository,
    builder: (context, _) {
      final repository = widget.repository;
      final records = repository.ofKind('standings');
      final seasons =
          records
              .map((item) => item.value('season'))
              .where((season) => season.isNotEmpty)
              .toSet()
              .toList()
            ..sort((a, b) => b.compareTo(a));
      final selected = seasons.contains(_season)
          ? _season
          : seasons.firstOrNull;
      final candidates =
          records
              .where(
                (item) => selected == null || item.value('season') == selected,
              )
              .toList()
            ..sort(
              (a, b) => (b.verifiedAt ?? DateTime(1900)).compareTo(
                a.verifiedAt ?? DateTime(1900),
              ),
            );
      final current = candidates.firstOrNull;
      final rawRows = current?.details['rows'];
      final rows = rawRows is List
          ? rawRows
                .whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList()
          : <Map<String, dynamic>>[];
      final club = rows.where(_isAlwashm).firstOrNull;

      return RefreshIndicator(
        onRefresh: repository.refresh,
        color: ClubColors.orange,
        child: SingleChildScrollView(
          key: const PageStorageKey('standings-page'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _StandingsHeader(item: current, club: club),
              const SizedBox(height: 22),
              if (seasons.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  key: ValueKey(selected),
                  initialValue: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'الموسم',
                    prefixIcon: Icon(Icons.calendar_month_outlined),
                  ),
                  items: seasons
                      .map(
                        (season) => DropdownMenuItem(
                          value: season,
                          child: Text(season, textDirection: TextDirection.ltr),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _season = value),
                ),
                const SizedBox(height: 18),
              ],
              if (current?.verifiedAt != null)
                _VerificationLine(
                  text:
                      'آخر تحقق من الترتيب: ${dateLabel(current!.verifiedAt, withTime: true)}',
                ),
              if (repository.offline)
                const _VerificationLine(
                  icon: Icons.cloud_off_outlined,
                  text: 'تعذر التحديث. نعرض آخر جدول محفوظ.',
                )
              else if (repository.isLocal)
                const _VerificationLine(
                  icon: Icons.inventory_2_outlined,
                  text: 'نسخة محفوظة من المصدر بتاريخ التحقق الموضح.',
                ),
              if (!repository.isLocal)
                const _VerificationLine(
                  icon: Icons.autorenew_rounded,
                  text: 'تظهر تحديثات الترتيب تلقائيًا أثناء فتح التطبيق.',
                ),
              const SizedBox(height: 14),
              if (rows.isEmpty)
                EmptyContent(
                  title: repository.loading
                      ? 'جارٍ تحميل الترتيب'
                      : 'الترتيب غير متاح حاليًا',
                  message: 'سيظهر جدول المجموعة عند توفر ترتيب موثق من الاتحاد السعودي.',
                  icon: Icons.leaderboard_outlined,
                )
              else ...[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  children: [
                    Text(
                      '${rows.length} فريقًا',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() {
                        _showDetails = !_showDetails;
                        if (_horizontalScroll.hasClients) {
                          _horizontalScroll.jumpTo(0);
                        }
                      }),
                      icon: Icon(
                        _showDetails
                            ? Icons.view_compact_outlined
                            : Icons.table_chart_outlined,
                      ),
                      label: Text(
                        _showDetails
                            ? 'الجدول المختصر'
                            : 'عرض الإحصائيات كاملة',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _buildTable(context, rows),
                const SizedBox(height: 12),
                const _VerificationLine(
                  icon: Icons.info_outline_rounded,
                  text: 'لعب: المباريات · الفارق: فارق الأهداف · نقاط: رصيد الفريق',
                ),
                if (_showDetails)
                  const _VerificationLine(
                    icon: Icons.swipe_outlined,
                    text: 'اسحب الجدول يمينًا ويسارًا لعرض جميع الإحصائيات.',
                  ),
                for (final row in rows.where(
                  (row) =>
                      (row['points_note']?.toString() ?? '').trim().isNotEmpty,
                ))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _VerificationLine(
                      icon: Icons.assignment_outlined,
                      text:
                          '${row['team'] ?? row['name'] ?? 'الفريق'} — ملاحظة المصدر: ${row['points_note']}',
                    ),
                  ),
              ],
              if (current != null) SourceCard(item: current),
              const SizedBox(height: 12),
              Center(
                child: OutlinedButton.icon(
                  onPressed: repository.loading ? null : repository.refresh,
                  icon: repository.loading
                      ? const SizedBox(
                          height: 17,
                          width: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                  label: Text(
                    repository.loading ? 'جارٍ التحديث' : 'تحديث الترتيب',
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _buildTable(
    BuildContext context,
    List<Map<String, dynamic>> rows,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: ClubColors.surface,
          border: Border.all(color: ClubColors.line),
          borderRadius: BorderRadius.circular(18),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17),
          child: Scrollbar(
            controller: _horizontalScroll,
            thumbVisibility: _showDetails,
            notificationPredicate: (notification) => notification.depth == 0,
            child: SingleChildScrollView(
              controller: _horizontalScroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.only(bottom: _showDetails ? 10 : 0),
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth - 2),
                child: DataTable(
                  headingRowColor: const WidgetStatePropertyAll(
                    ClubColors.surfaceRaised,
                  ),
                  headingRowHeight: math.max(48, 38 * scale),
                  headingTextStyle: const TextStyle(
                    fontFamily: 'Tajawal',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ClubColors.orange,
                  ),
                  dataTextStyle: const TextStyle(
                    fontFamily: 'Tajawal',
                    fontSize: 13,
                    color: ClubColors.text,
                  ),
                  horizontalMargin: 10,
                  columnSpacing: 10,
                  dividerThickness: .6,
                  dataRowMinHeight: 62,
                  dataRowMaxHeight: math.max(62, 54 * scale),
                  columns: [
                    const DataColumn(label: Text('#')),
                    const DataColumn(label: Text('الفريق')),
                    const DataColumn(label: Text('لعب'), numeric: true),
                    if (_showDetails) ...const [
                      DataColumn(label: Text('فاز'), numeric: true),
                      DataColumn(label: Text('تعادل'), numeric: true),
                      DataColumn(label: Text('خسر'), numeric: true),
                      DataColumn(label: Text('له'), numeric: true),
                      DataColumn(label: Text('عليه'), numeric: true),
                    ],
                    const DataColumn(label: Text('الفارق'), numeric: true),
                    const DataColumn(label: Text('نقاط'), numeric: true),
                  ],
                  rows: rows.map((row) {
                    final ours = _isAlwashm(row);
                    final name = (row['team'] ?? row['name'] ?? '—').toString();
                    String cell(String key) => row[key]?.toString() ?? '—';
                    return DataRow(
                      color: ours
                          ? const WidgetStatePropertyAll(Color(0xFF493D38))
                          : null,
                      cells: [
                        DataCell(
                          Text(
                            cell('position'),
                            style: TextStyle(
                              fontWeight: ours
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                              color: ours
                                  ? ClubColors.orange
                                  : ClubColors.muted,
                            ),
                          ),
                        ),
                        DataCell(
                          SizedBox(
                            width: math.max(94, 86 * scale),
                            child: Row(
                              children: [
                                TeamEmblem(
                                  name: name,
                                  url: row['logo']?.toString(),
                                  size: 25,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: ours
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        DataCell(Text(cell('played'))),
                        if (_showDetails)
                          for (final key in [
                            'won',
                            'drawn',
                            'lost',
                            'goals_for',
                            'goals_against',
                          ])
                            DataCell(Text(cell(key))),
                        DataCell(
                          Text(
                            cell('goal_difference'),
                            textDirection: TextDirection.ltr,
                          ),
                        ),
                        DataCell(
                          Text(
                            cell('points'),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: ours ? ClubColors.orange : ClubColors.text,
                            ),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

bool _isAlwashm(Map<String, dynamic> row) =>
    row['team_id']?.toString() == '24' ||
    (row['team'] ?? row['name'] ?? '').toString().contains('الوشم');

class _StandingsHeader extends StatelessWidget {
  const _StandingsHeader({required this.item, required this.club});
  final ContentItem? item;
  final Map<String, dynamic>? club;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: ClubColors.surface,
      borderRadius: BorderRadius.circular(22),
      boxShadow: const [
        BoxShadow(color: ClubColors.orange, offset: Offset(0, 3)),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.emoji_events_outlined,
          color: ClubColors.orange,
          size: 30,
        ),
        const SizedBox(height: 12),
        const Text(
          'ترتيب الدوري',
          style: TextStyle(
            color: ClubColors.text,
            fontSize: 27,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          [
            item?.value('competition'),
            item?.value('group'),
          ].whereType<String>().where((value) => value.isNotEmpty).join(' · '),
          style: const TextStyle(color: ClubColors.muted, fontSize: 13),
        ),
        if (club != null) ...[
          const SizedBox(height: 20),
          const Divider(color: ClubColors.line),
          const SizedBox(height: 15),
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              _ClubMetric(label: 'مركز الوشم', value: club!['position']),
              _ClubMetric(label: 'النقاط', value: club!['points']),
              _ClubMetric(label: 'مباريات لعبت', value: club!['played']),
            ],
          ),
        ],
      ],
    ),
  );
}

class _ClubMetric extends StatelessWidget {
  const _ClubMetric({required this.label, required this.value});
  final String label;
  final Object? value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value?.toString() ?? '—',
        style: const TextStyle(
          color: ClubColors.orange,
          fontSize: 25,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        label,
        style: const TextStyle(color: ClubColors.muted, fontSize: 11),
      ),
    ],
  );
}

class _VerificationLine extends StatelessWidget {
  const _VerificationLine({
    required this.text,
    this.icon = Icons.verified_outlined,
  });
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 16, color: ClubColors.muted),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              height: 1.6,
              color: ClubColors.muted,
            ),
          ),
        ),
      ],
    ),
  );
}
