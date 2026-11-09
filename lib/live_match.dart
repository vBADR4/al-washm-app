import 'dart:async';

import 'package:flutter/material.dart';

import 'data.dart';
import 'widgets.dart';

DateTime? liveVerificationTime(ContentItem item) =>
    DateTime.tryParse(item.value('live_verified_at')) ?? item.verifiedAt;

bool liveSnapshotIsFresh(ContentItem item, {DateTime? now}) {
  if (item.value('status') != 'live' || item.details['live_stale'] == true) {
    return false;
  }
  final verified = liveVerificationTime(item);
  if (verified == null) return false;
  final age = (now ?? DateTime.now()).difference(verified);
  return age >= const Duration(seconds: -30) &&
      age <= const Duration(minutes: 3);
}

/// Source status is the only evidence of an ongoing match; kickoff is never
/// used to manufacture live state, a match minute, or a score.
List<ContentItem> currentLiveMatches(List<ContentItem> items, {DateTime? now}) {
  final checkedAt = now ?? DateTime.now();
  return items.where((item) {
    if (item.value('status') != 'live') return false;
    final verified = liveVerificationTime(item);
    if (verified == null) return false;
    final age = checkedAt.difference(verified);
    // Retain short source outages as clearly labeled saved snapshots, but do
    // not keep presenting an abandoned match from a previous day as current.
    // Expiring this display never changes the source's match status or score.
    return age >= const Duration(seconds: -30) &&
        age < const Duration(hours: 24);
  }).toList()..sort(
    (a, b) => (liveVerificationTime(b) ?? DateTime(1900)).compareTo(
      liveVerificationTime(a) ?? DateTime(1900),
    ),
  );
}

const saffPlusTeamUrl =
    'https://saffplus.sa/ar/entity/team/n1p30_fBgWKFceNGSH3zY';

/// A missing live fixture and a failed source request are separate UI states.
class CurrentMatchSection extends StatelessWidget {
  const CurrentMatchSection({super.key, required this.repository, this.onOpen});
  final ContentRepository repository;
  final ValueChanged<ContentItem>? onOpen;

  @override
  Widget build(BuildContext context) {
    final current = currentLiveMatches(repository.ofKind('match')).firstOrNull;
    final status = repository.currentMatchStatus;
    final error = status == CurrentMatchStatus.error;
    final unsupported = status == CurrentMatchStatus.unsupported;
    final confirmedNone = status == CurrentMatchStatus.none;
    final showLive = current != null && !confirmedNone && !unsupported;
    final waiting =
        status == CurrentMatchStatus.idle ||
        status == CurrentMatchStatus.loading ||
        (status == CurrentMatchStatus.live && current == null);

    Widget sourceButton() => OutlinedButton.icon(
      onPressed: () => openContentUrl(context, saffPlusTeamUrl),
      icon: const Icon(Icons.open_in_new_rounded, size: 17),
      label: const Text('تابع على SAFF+'),
    );

    if (showLive && !error) {
      return LiveMatchCard(
        item: current,
        onTap: onOpen == null ? null : () => onOpen!(current),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('current-match-state'),
          padding: const EdgeInsets.all(19),
          decoration: BoxDecoration(
            color: ClubColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: error || unsupported ? ClubColors.orange : ClubColors.line,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (status == CurrentMatchStatus.loading)
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: ClubColors.orange,
                      ),
                    )
                  else
                    Icon(
                      error
                          ? Icons.cloud_off_rounded
                          : unsupported
                          ? Icons.open_in_new_rounded
                          : Icons.sports_soccer_rounded,
                      color: ClubColors.orange,
                      size: 23,
                    ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      error
                          ? 'تعذّر تحديث حالة المباراة'
                          : unsupported
                          ? 'المتابعة المباشرة عبر SAFF+'
                          : waiting
                          ? 'جارٍ التحقق من المباراة الحالية'
                          : 'لا توجد مباراة حالية',
                      style: const TextStyle(
                        color: ClubColors.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                error
                    ? 'لم نتمكن من تأكيد الحالة الآن. أعد المحاولة أو افتح المصدر.'
                    : unsupported
                    ? 'البيانات المباشرة غير متاحة للقراءة حاليًا. يمكنك متابعة صفحة الوشم في المصدر.'
                    : waiting
                    ? 'نبحث عن حالة مؤكدة من SAFF+.'
                    : 'سيظهر اللقاء هنا تلقائيًا عندما يؤكد المصدر بدايته.',
                style: const TextStyle(
                  color: ClubColors.muted,
                  fontSize: 12,
                  height: 1.7,
                ),
              ),
              if (repository.liveCheckedAt != null && !waiting) ...[
                const SizedBox(height: 6),
                Text(
                  'آخر تحقق: ${dateLabel(repository.liveCheckedAt, withTime: true)}',
                  style: const TextStyle(color: ClubColors.muted, fontSize: 10),
                ),
              ],
              if (error) ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => unawaited(repository.refreshLiveMatch()),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('إعادة المحاولة'),
                ),
              ],
              if (error || unsupported) ...[
                const SizedBox(height: 9),
                sourceButton(),
              ],
            ],
          ),
        ),
        if (showLive && error) ...[
          const SizedBox(height: 12),
          LiveMatchCard(
            item: ContentItem.fromJson({
              ...current.toJson(),
              'details': {...current.details, 'live_stale': true},
            }),
            onTap: onOpen == null ? null : () => onOpen!(current),
          ),
        ],
      ],
    );
  }
}

class LiveMatchCard extends StatefulWidget {
  const LiveMatchCard({super.key, required this.item, this.onTap});
  final ContentItem item;
  final VoidCallback? onTap;

  @override
  State<LiveMatchCard> createState() => _LiveMatchCardState();
}

class _LiveMatchCardState extends State<LiveMatchCard> {
  Timer? _freshnessTimer;

  @override
  void initState() {
    super.initState();
    _scheduleFreshnessCheck();
  }

  @override
  void didUpdateWidget(covariant LiveMatchCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.value('status') != widget.item.value('status')) {
      _scheduleFreshnessCheck();
    }
  }

  void _scheduleFreshnessCheck() {
    _freshnessTimer?.cancel();
    _freshnessTimer = null;
    if (widget.item.value('status') != 'live') return;
    // Rechecks only the freshness label. The displayed match clock is always
    // the exact source text and never advances from a local timer.
    _freshnessTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _freshnessTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final finished = item.value('status') == 'finished';
    final fresh = liveSnapshotIsFresh(item);
    final statusColor = finished
        ? ClubColors.text
        : fresh
        ? ClubColors.ink
        : ClubColors.orange;
    final scoreLabel = finished
        ? 'النتيجة النهائية'
        : fresh
        ? 'النتيجة الحالية'
        : 'آخر نتيجة منشورة';
    final home = item.value('home').isEmpty ? 'صاحب الأرض' : item.value('home');
    final away = item.value('away').isEmpty
        ? 'الفريق الضيف'
        : item.value('away');
    final homeScore = int.tryParse(item.value('home_score'));
    final awayScore = int.tryParse(item.value('away_score'));
    final hasScores =
        const {'live', 'finished'}.contains(item.value('status')) &&
        homeScore != null &&
        awayScore != null &&
        homeScore >= 0 &&
        awayScore >= 0;
    final minute = item.value('live_minute').trim();
    final phase = item.value('live_phase').trim();
    final events = _goals(item);
    final verified = liveVerificationTime(item);
    final sourceUrl = item.value('live_source_url').isNotEmpty
        ? item.value('live_source_url')
        : item.sourceUrl;
    final sourceHost = Uri.tryParse(sourceUrl ?? '')?.host;
    final official = const {
      'saff.com.sa',
      'www.saff.com.sa',
      'saffplus.sa',
      'www.saffplus.sa',
    }.contains(sourceHost);
    return Card(
      key: const ValueKey('live-match-card'),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: finished
              ? ClubColors.line
              : fresh
              ? ClubColors.orange
              : ClubColors.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            color: finished
                ? ClubColors.surfaceRaised
                : fresh
                ? ClubColors.orange
                : ClubColors.surfaceRaised,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Icon(
                    finished
                        ? Icons.task_alt_rounded
                        : fresh
                        ? Icons.sensors_rounded
                        : Icons.history_rounded,
                    size: 17,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    finished
                        ? 'انتهت المباراة'
                        : fresh
                        ? 'مباشر من المصدر'
                        : 'آخر تحديث محفوظ • المتابعة غير مؤكدة الآن',
                    style: TextStyle(
                      fontSize: 12,
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              child: Column(
                children: [
                  if (item.value('competition').isNotEmpty) ...[
                    Text(
                      item.value('competition'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        color: ClubColors.muted,
                      ),
                    ),
                    const SizedBox(height: 13),
                  ],
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: _LiveTeam(
                          name: home,
                          logo: item.value('home_logo'),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Semantics(
                          label: hasScores
                              ? '$scoreLabel: $home $homeScore، $away $awayScore'
                              : 'النتيجة غير معلنة',
                          child: ExcludeSemantics(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                hasScores ? '$awayScore : $homeScore' : '—',
                                key: const ValueKey('live-score'),
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w700,
                                  color: ClubColors.orange,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: _LiveTeam(
                          name: away,
                          logo: item.value('away_logo'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    key: ValueKey(
                      finished
                          ? 'official-match-final-state'
                          : 'official-match-clock',
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: ClubColors.background,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        if (finished || phase.isNotEmpty)
                          Text(
                            phase.isNotEmpty ? phase : 'انتهت المباراة',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        if (!finished)
                          Text(
                            minute.isEmpty ? 'وقت المباراة غير معلن' : minute,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              color: ClubColors.orange,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        if (!finished && !fresh)
                          const Text(
                            'الوقت والنتيجة عند آخر تحقق',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              color: ClubColors.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Divider(),
                  const SizedBox(height: 11),
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'مسجلو الأهداف',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _Scorers(
                          team: home,
                          goals: events
                              .where(
                                (event) => _forTeam(
                                  event,
                                  item.value('home_id'),
                                  'home',
                                ),
                              )
                              .toList(),
                          score: hasScores ? homeScore : null,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: _Scorers(
                          team: away,
                          goals: events
                              .where(
                                (event) => _forTeam(
                                  event,
                                  item.value('away_id'),
                                  'away',
                                ),
                              )
                              .toList(),
                          score: hasScores ? awayScore : null,
                        ),
                      ),
                    ],
                  ),
                  if (events.any(
                    (event) =>
                        !_forTeam(event, item.value('home_id'), 'home') &&
                        !_forTeam(event, item.value('away_id'), 'away'),
                  )) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'بعض أحداث المصدر لم يُحدّد فريقها؛ لا تُنسب إلى فريق بالتخمين.',
                      style: TextStyle(fontSize: 10, color: ClubColors.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(13, 8, 13, 10),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: ClubColors.line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  verified == null
                      ? 'وقت التحقق غير متاح'
                      : 'آخر تحقق: ${dateLabel(verified, withTime: true)}',
                  style: const TextStyle(fontSize: 10, color: ClubColors.muted),
                ),
                if (sourceUrl != null && sourceUrl.isNotEmpty)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 40),
                      foregroundColor: ClubColors.orange,
                      alignment: AlignmentDirectional.centerStart,
                    ),
                    onPressed: () => openContentUrl(context, sourceUrl),
                    icon: const Icon(Icons.open_in_new_rounded, size: 13),
                    label: Text(
                      sourceHost?.contains('saffplus.sa') == true
                          ? 'تابع على SAFF+'
                          : official
                          ? 'المصدر: الاتحاد السعودي'
                          : 'مصدر المباراة',
                      style: const TextStyle(fontSize: 10),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveTeam extends StatelessWidget {
  const _LiveTeam({required this.name, required this.logo});
  final String name, logo;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TeamEmblem(name: name, url: logo, size: 43),
      const SizedBox(height: 8),
      Text(
        name,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
    ],
  );
}

List<Map<String, dynamic>> _goals(ContentItem item) {
  final raw = item.details['live_events'];
  if (raw is! List) return [];
  final unique = <String, Map<String, dynamic>>{};
  for (final event in raw.whereType<Map>()) {
    final goal = Map<String, dynamic>.from(event);
    if (!const {'goal', 'own_goal', 'penalty_goal'}.contains(goal['type'])) {
      continue;
    }
    if ((goal['player']?.toString() ?? '').trim().isEmpty) continue;
    final sourceId = goal['id']?.toString().trim() ?? '';
    final id = sourceId.isNotEmpty
        ? sourceId
        : '${goal['team_id']}|${goal['side']}|${goal['player']}|${goal['minute']}|${goal['type']}';
    unique[id] = goal;
  }
  return unique.values.toList();
}

bool _forTeam(Map<String, dynamic> event, String teamId, String side) {
  final eventTeam = event['team_id']?.toString().trim() ?? '';
  if (eventTeam.isNotEmpty) {
    return (teamId.isNotEmpty && eventTeam == teamId) || eventTeam == side;
  }
  return event['side'] == side;
}

class _Scorers extends StatelessWidget {
  const _Scorers({
    required this.team,
    required this.goals,
    required this.score,
  });
  final String team;
  final List<Map<String, dynamic>> goals;
  final int? score;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(team, style: const TextStyle(fontSize: 11, color: ClubColors.muted)),
      const SizedBox(height: 5),
      if (goals.isEmpty)
        Text(
          score == 0 ? 'لا أهداف' : 'الأسماء غير معلنة',
          style: const TextStyle(fontSize: 11, color: ClubColors.muted),
        ),
      for (final goal in goals)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            [
              goal['player'].toString(),
              if ((goal['minute']?.toString() ?? '').isNotEmpty)
                '\u2066${goal['minute']}\u2069',
              if (goal['type'] == 'penalty_goal') '(جزاء)',
              if (goal['type'] == 'own_goal') '(هدف عكسي)',
            ].join(' '),
            style: const TextStyle(fontSize: 11, height: 1.5),
          ),
        ),
      if (goals.isNotEmpty && score != null && goals.length < score!)
        const Text(
          'بقية المسجلين غير معلنين',
          style: TextStyle(fontSize: 10, color: ClubColors.muted),
        ),
    ],
  );
}
