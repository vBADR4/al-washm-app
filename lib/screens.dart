import 'package:flutter/material.dart';

import 'data.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.repository});

  final ContentRepository repository;

  @override
  Widget build(BuildContext context) {
    final news = repository.ofKind('news');
    final matches = repository.ofKind('match');
    final upcoming = upcomingMatches(matches);
    final completed =
        matches
            .where(
              (item) =>
                  item.value('status') == 'finished' &&
                  item.value('home_score').isNotEmpty &&
                  item.value('away_score').isNotEmpty,
            )
            .toList()
          ..sort(
            (a, b) => (b.kickoff ?? DateTime(1900)).compareTo(
              a.kickoff ?? DateTime(1900),
            ),
          );
    return _PageBody(
      repository: repository,
      children: [
        const _ClubBanner(),
        const SectionHeading(title: 'المباراة القادمة'),
        if (upcoming.isNotEmpty)
          MatchCard(item: upcoming.first, repository: repository)
        else
          const EmptyContent(
            title: 'بانتظار الموعد القادم',
            message: 'لا توجد مباراة قادمة مؤكدة في المحتوى المتاح حاليًا.',
            icon: Icons.event_outlined,
          ),
        const SectionHeading(title: 'آخر نتيجة مؤكدة'),
        if (completed.isNotEmpty)
          MatchCard(item: completed.first, repository: repository)
        else
          const EmptyContent(
            title: 'لا توجد نتيجة مؤكدة بعد',
            message: 'ستظهر النتيجة بعد توثيقها وإضافتها إلى التطبيق.',
            icon: Icons.scoreboard_outlined,
          ),
        SectionHeading(
          title: 'أخبار الوشم',
          action: 'كل الأخبار',
          onTap: () => _push(
            context,
            CollectionScreen(
              repository: repository,
              kind: 'news',
              title: 'أخبار الوشم',
            ),
          ),
        ),
        if (news.isNotEmpty && news.every(isArchived))
          const _InformationNote(
            text: 'الأخبار المتاحة من الأرشيف. يظهر تاريخ كل خبر ومصدره بوضوح.',
          ),
        if (news.isEmpty)
          const EmptyContent(
            title: 'أخبار النادي في مكان واحد',
            message: 'لا توجد أخبار موثّقة منشورة حاليًا.',
            icon: Icons.newspaper_outlined,
          ),
        for (final item in news.take(3)) ...[
          NewsCard(item: item, repository: repository),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

/// Only a dated, scheduled fixture may be presented as the next match.
List<ContentItem> upcomingMatches(List<ContentItem> matches) {
  final now = DateTime.now();
  return matches
      .where(
        (item) =>
            item.value('status') == 'scheduled' &&
            item.kickoff != null &&
            item.kickoff!.isAfter(now),
      )
      .toList()
    ..sort((a, b) => a.kickoff!.compareTo(b.kickoff!));
}

class MatchesScreen extends StatefulWidget {
  const MatchesScreen({super.key, required this.repository});

  final ContentRepository repository;

  @override
  State<MatchesScreen> createState() => _MatchesScreenState();
}

class _MatchesScreenState extends State<MatchesScreen> {
  String _filter = 'upcoming';

  @override
  Widget build(BuildContext context) {
    final all = widget.repository.ofKind('match');
    final upcoming = upcomingMatches(all);
    final past =
        all
            .where(
              (item) =>
                  item.value('status') == 'finished' ||
                  (item.kickoff != null &&
                      item.kickoff!.isBefore(DateTime.now())),
            )
            .toList()
          ..sort(
            (a, b) => (b.kickoff ?? DateTime(1900)).compareTo(
              a.kickoff ?? DateTime(1900),
            ),
          );
    final visible = switch (_filter) {
      'upcoming' => upcoming,
      'past' => past,
      _ => all,
    };
    return _PageBody(
      repository: widget.repository,
      children: [
        const _PageHeading(
          title: 'مباريات الوشم',
          subtitle: 'المواعيد بتوقيت السعودية، والنتائج وفق المصدر المرفق.',
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in const {
              'upcoming': 'القادمة',
              'past': 'السابقة',
              'all': 'الكل',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _filter == entry.key,
                onSelected: (_) => setState(() => _filter = entry.key),
              ),
          ],
        ),
        const SizedBox(height: 18),
        if (all.isNotEmpty && upcoming.isEmpty)
          const _InformationNote(
            text: 'لا توجد مباراة قادمة موثّقة. راجع موسم كل مباراة؛ المباريات السابقة ليست جدول الموسم الحالي.',
          ),
        if (visible.isEmpty)
          EmptyContent(
            title: _filter == 'upcoming'
                ? 'لم يُضف موعد قادم مؤكّد'
                : 'لا توجد مباريات في هذا القسم',
            message: 'لن نعرض موعدًا أو نتيجة دون مصدر يمكن الرجوع إليه.',
            icon: Icons.sports_soccer_outlined,
          ),
        for (final item in visible) ...[
          MatchCard(item: item, repository: widget.repository),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

class TeamScreen extends StatelessWidget {
  const TeamScreen({super.key, required this.repository});

  final ContentRepository repository;

  @override
  Widget build(BuildContext context) {
    final players = repository.ofKind('player');
    return _PageBody(
      repository: repository,
      children: [
        const _PageHeading(
          title: 'الفريق',
          subtitle: 'تعرّف على لاعبي الوشم ومراكزهم ومعلوماتهم الموثّقة.',
        ),
        const SizedBox(height: 20),
        if (players.isEmpty)
          const EmptyContent(
            title: 'قائمة الفريق قيد التحقق',
            message: 'لم تتوفر قائمة حديثة موثّقة للاعبين. ستظهر الصور والأرقام والمراكز بعد اعتماد بيانات الموسم.',
            icon: Icons.groups_outlined,
          )
        else ...[
          const _InformationNote(
            text: 'موسم اللاعب موضح عند توفره. افتح البطاقة للاطلاع على تاريخ المعلومات ومصدرها.',
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final columns = constraints.maxWidth >= 340 && scale < 1.7
                  ? 2
                  : 1;
              final width =
                  (constraints.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final player in players)
                    SizedBox(
                      width: width,
                      child: _PlayerCard(item: player, repository: repository),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }
}

class ClubScreen extends StatelessWidget {
  const ClubScreen({super.key, required this.repository});

  final ContentRepository repository;

  @override
  Widget build(BuildContext context) {
    final clubs = repository.ofKind('club');
    final club = clubs.isEmpty ? null : clubs.first;
    return _PageBody(
      repository: repository,
      children: [
        const _ClubBanner(compact: true),
        const SectionHeading(title: 'عن النادي'),
        if (club == null)
          const EmptyContent(
            title: 'حكاية الوشم',
            message: 'ستظهر نبذة النادي بعد إضافة معلومات موثّقة.',
            icon: Icons.shield_outlined,
          )
        else
          Card(
            margin: EdgeInsets.zero,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _openItem(context, club, repository),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      club.title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      club.body,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Expanded(child: Text('التاريخ والمعلومات')),
                        SizedBox(width: 6),
                        Icon(Icons.arrow_back, size: 17),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SectionHeading(title: 'اكتشف النادي'),
        for (final entry in const [
          ('achievement', 'البطولات والإنجازات', Icons.emoji_events_outlined),
          ('album', 'ألبومات الصور', Icons.photo_library_outlined),
          ('video', 'الفيديو', Icons.play_circle_outline),
          ('news', 'أخبار النادي', Icons.newspaper_outlined),
        ]) ...[
          _ClubMenuTile(
            title: entry.$2,
            icon: entry.$3,
            count: repository.ofKind(entry.$1).length,
            onTap: () => _push(
              context,
              CollectionScreen(
                repository: repository,
                kind: entry.$1,
                title: entry.$2,
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        if (club != null && _hasContacts(club)) ...[
          const SectionHeading(title: 'تواصل مع النادي'),
          _ClubContactCard(item: club),
        ],
        const SectionHeading(title: 'المصادر والتوثيق'),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            contentPadding: const EdgeInsets.all(14),
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('مصادر المحتوى'),
            subtitle: const Text('روابط المصادر وتواريخ النشر والتحقق'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => _push(context, SourcesScreen(repository: repository)),
          ),
        ),
      ],
    );
  }
}

class CollectionScreen extends StatelessWidget {
  const CollectionScreen({
    super.key,
    required this.repository,
    required this.kind,
    required this.title,
  });

  final ContentRepository repository;
  final String kind;
  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final items = repository.ofKind(kind);
        return _PageBody(
          repository: repository,
          children: [
            if (items.isEmpty)
              EmptyContent(
                title: 'لا يوجد محتوى منشور بعد',
                message: switch (kind) {
                  'achievement' =>
                    'تُضاف الإنجازات مع السنة والتفاصيل ومصدر التوثيق.',
                  'album' => 'ستظهر ألبومات النادي بعد إضافة الصور ومصادرها.',
                  'video' => 'ستظهر روابط الفيديو الموثّقة بعد إضافتها.',
                  _ => 'تابع هذه الصفحة للاطلاع على المحتوى الموثّق عند توفره.',
                },
                icon: switch (kind) {
                  'achievement' => Icons.emoji_events_outlined,
                  'album' => Icons.photo_library_outlined,
                  'video' => Icons.play_circle_outline,
                  _ => Icons.newspaper_outlined,
                },
              ),
            for (final item in items) ...[
              NewsCard(item: item, repository: repository),
              const SizedBox(height: 14),
            ],
          ],
        );
      },
    ),
  );
}

class ContentDetailScreen extends StatelessWidget {
  const ContentDetailScreen({
    super.key,
    required this.item,
    required this.repository,
  });

  final ContentItem item;
  final ContentRepository repository;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repository,
    builder: (context, _) {
      final matches = repository
          .ofKind(item.kind)
          .where((it) => it.id == item.id);
      final current = matches.isEmpty ? item : matches.first;
      final images = _albumImages(current);
      return Scaffold(
        appBar: AppBar(title: Text(_kindTitle(current.kind))),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 700),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (current.imageUrl?.isNotEmpty ?? false) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: AspectRatio(
                        aspectRatio: current.kind == 'player' ? 1 : 16 / 10,
                        child: ClubImage(
                          url: current.imageUrl,
                          semanticLabel: current.title,
                          fit: current.kind == 'club'
                              ? BoxFit.contain
                              : BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (current.kind == 'news' && isArchived(current)) ...[
                    const ContentTag(label: 'من الأرشيف'),
                    const SizedBox(height: 10),
                  ],
                  SelectableText(
                    current.title,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  if (current.kind == 'match') ...[
                    MatchCard(
                      item: current,
                      repository: repository,
                      interactive: false,
                    ),
                    const SizedBox(height: 18),
                  ],
                  if (current.kind == 'player') ...[
                    _DetailFields(
                      item: current,
                      fields: const {
                        'number': 'رقم القميص',
                        'position': 'المركز',
                        'nationality': 'الجنسية',
                        'birth_date': 'تاريخ الميلاد',
                        'season': 'الموسم',
                      },
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (current.kind == 'achievement') ...[
                    _DetailFields(
                      item: current,
                      fields: const {
                        'year': 'السنة',
                        'category': 'الفئة',
                        'event_date': 'تاريخ الإنجاز',
                        'date_note': 'ملاحظة التوثيق',
                        'season': 'الموسم',
                        'competition': 'البطولة',
                      },
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (current.body.trim().isNotEmpty)
                    SelectableText(
                      current.body,
                      style: Theme.of(context).textTheme.bodyLarge
                          ?.copyWith(height: 1.9),
                    ),
                  if (current.kind == 'club') ...[
                    const SizedBox(height: 20),
                    _DetailFields(
                      item: current,
                      fields: const {
                        'founded': 'التأسيس',
                        'stadium': 'الملعب',
                        'address': 'العنوان',
                      },
                    ),
                    if (_hasContacts(current)) ...[
                      const SizedBox(height: 18),
                      _ClubContactCard(item: current),
                    ],
                  ],
                  if (current.kind == 'album') ...[
                    const SizedBox(height: 20),
                    if (images.isEmpty && (current.imageUrl?.isEmpty ?? true))
                      const EmptyContent(
                        title: 'صور الألبوم غير متاحة',
                        message: 'لم تُرفق صور إضافية بهذا الألبوم بعد.',
                        icon: Icons.photo_library_outlined,
                      ),
                    for (final image in images) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: AspectRatio(
                          aspectRatio: 4 / 3,
                          child: ClubImage(url: image),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                  if (current.kind == 'video') ...[
                    const SizedBox(height: 20),
                    if (_videoUrl(current).isNotEmpty)
                      FilledButton.icon(
                        onPressed: () =>
                            openContentUrl(context, _videoUrl(current)),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('مشاهدة الفيديو من المصدر'),
                      )
                    else
                      const EmptyContent(
                        title: 'رابط الفيديو غير متاح',
                        message: 'لم يُضف رابط مشاهدة لهذا الفيديو.',
                        icon: Icons.videocam_off_outlined,
                      ),
                  ],
                  SourceCard(item: current),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key, required this.repository});

  final ContentRepository repository;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('مصادر المحتوى')),
    body: ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final items = [
          for (final kind in const [
            'club',
            'news',
            'match',
            'achievement',
            'player',
            'album',
            'video',
          ])
            ...repository.ofKind(kind),
        ];
        return _PageBody(
          repository: repository,
          children: [
            const _InformationNote(
              text: 'يرتبط كل محتوى بمصدره وتاريخ مراجعته. تاريخ التحقق لا يعني أن الخبر أو قائمة اللاعبين حديثة.',
            ),
            if (items.isEmpty)
              const EmptyContent(
                title: 'لا توجد مصادر منشورة بعد',
                message: 'ستظهر روابط التوثيق مع المحتوى عند إضافته.',
              ),
            for (final item in items) ...[
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        item.sourceDate == null
                            ? 'تاريخ النشر غير متاح'
                            : 'تاريخ المحتوى: ${arabicDate(saudiTime(item.sourceDate!))}',
                      ),
                      if (item.verifiedAt != null)
                        Text(
                          'آخر تحقق: ${arabicDate(saudiTime(item.verifiedAt!))}',
                        ),
                      if (item.sourceUrl?.isNotEmpty ?? false)
                        TextButton.icon(
                          onPressed: () =>
                              openContentUrl(context, item.sourceUrl!),
                          icon: const Icon(Icons.open_in_new, size: 16),
                          label: Text(sourceName(item.sourceUrl!)),
                        )
                      else
                        const Text('رابط المصدر غير مرفق'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        );
      },
    ),
  );
}

class NewsCard extends StatelessWidget {
  const NewsCard({super.key, required this.item, required this.repository});

  final ContentItem item;
  final ContentRepository repository;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => _openItem(context, item, repository),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.imageUrl?.isNotEmpty ?? false)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClubImage(url: item.imageUrl, semanticLabel: item.title),
                  if (item.kind == 'video')
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow,
                          color: Colors.white,
                          size: 34,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (item.kind == 'news' && isArchived(item))
                      const ContentTag(label: 'من الأرشيف'),
                    if (item.kind == 'achievement' &&
                        item.value('year').isNotEmpty)
                      ContentTag(label: item.value('year')),
                    Text(
                      item.sourceDate == null
                          ? 'تاريخ النشر غير متاح'
                          : arabicDate(saudiTime(item.sourceDate!)),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  item.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (item.body.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(item.body, maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
                const SizedBox(height: 12),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.kind == 'album' ? 'عرض الألبوم' : 'عرض التفاصيل',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.arrow_back,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class MatchCard extends StatelessWidget {
  const MatchCard({
    super.key,
    required this.item,
    required this.repository,
    this.interactive = true,
  });

  final ContentItem item;
  final ContentRepository repository;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    final finished = item.value('status') == 'finished';
    final home = item.value('home');
    final away = item.value('away');
    final homeScore = item.value('home_score');
    final awayScore = item.value('away_score');
    final hasResult = finished && homeScore.isNotEmpty && awayScore.isNotEmpty;
    final competition = item.value('competition');
    final season = item.value('season');
    final venue = item.value('venue');
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: interactive ? () => _openItem(context, item, repository) : null,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ContentTag(
                    label: _matchStatus(item),
                    color: finished
                        ? Theme.of(context).colorScheme.primary
                        : null,
                  ),
                  if (competition.isNotEmpty)
                    Text(
                      competition,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  if (season.isNotEmpty)
                    Text(
                      'موسم $season',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 3,
                    child: _MatchTeam(
                      name: home.isEmpty ? 'الفريق غير محدد' : home,
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        children: [
                          if (hasResult)
                            Semantics(
                              container: true,
                              label:
                                  'النتيجة: $home $homeScore، $away $awayScore',
                              child: ExcludeSemantics(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Text(
                                      '$awayScore : $homeScore',
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineMedium
                                          ?.copyWith(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            )
                          else
                            Text(
                              'ضد',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          if (finished && !hasResult)
                            const Text(
                              'النتيجة غير متاحة',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 10),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: _MatchTeam(
                      name: away.isEmpty ? 'الفريق غير محدد' : away,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Divider(height: 1),
              const SizedBox(height: 12),
              _IconText(
                icon: Icons.schedule_outlined,
                text: item.kickoff == null
                    ? 'الموعد غير معلن'
                    : saudiMatchDate(item.kickoff!),
              ),
              const SizedBox(height: 5),
              Text(
                'بتوقيت السعودية (UTC+3)',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              _IconText(
                icon: Icons.stadium_outlined,
                text: venue.isEmpty ? 'الملعب غير معلن' : venue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MatchTeam extends StatelessWidget {
  const _MatchTeam({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final isWashm = name.contains('الوشم');
    return Column(
      children: [
        SizedBox(
          width: 48,
          height: 52,
          child: isWashm
              ? const ClubImage(
                  url: 'assets/images/club_logo.png',
                  fit: BoxFit.contain,
                )
              : Icon(
                  Icons.shield_outlined,
                  size: 36,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
        ),
        const SizedBox(height: 8),
        Text(
          name,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ],
    );
  }
}

class _PlayerCard extends StatelessWidget {
  const _PlayerCard({required this.item, required this.repository});

  final ContentItem item;
  final ContentRepository repository;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => _openItem(context, item, repository),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClubImage(url: item.imageUrl, semanticLabel: item.title),
                if (item.value('number').isNotEmpty)
                  PositionedDirectional(
                    bottom: 10,
                    start: 10,
                    child: ContentTag(label: '#${item.value('number')}'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  item.value('position').isEmpty
                      ? 'المركز غير محدد'
                      : item.value('position'),
                ),
                if (item.value('season').isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(
                    'موسم ${item.value('season')}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _PageBody extends StatelessWidget {
  const _PageBody({required this.repository, required this.children});

  final ContentRepository repository;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (repository.loading && repository.items.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('جاري تحميل محتوى الوشم…'),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: repository.refresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontal = constraints.maxWidth > 740
              ? (constraints.maxWidth - 700) / 2
              : 18.0;
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(horizontal, 14, horizontal, 30),
            children: children,
          );
        },
      ),
    );
  }
}

class _PageHeading extends StatelessWidget {
  const _PageHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 7),
      Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
    ],
  );
}

class _ClubBanner extends StatelessWidget {
  const _ClubBanner({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(compact ? 20 : 22),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: AlignmentDirectional.topStart,
        end: AlignmentDirectional.bottomEnd,
        colors: [const Color(0xFF104A8F), const Color(0xFF092B60)],
      ),
      borderRadius: BorderRadius.circular(24),
    ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.5;
        final emblem = Container(
          width: 78,
          height: 90,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const ClubImage(
            url: 'assets/images/club_logo.png',
            fit: BoxFit.contain,
            semanticLabel: 'شعار نادي الوشم',
          ),
        );
        final text = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'نادي الوشم',
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              compact
                  ? 'حكاية النادي، وإنجازاته، وذاكرته.'
                  : 'الأخبار والمباريات وكل ما يهم مشجع الوشم.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Colors.white.withValues(alpha: 0.88),
                height: 1.7,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              height: 4,
              width: 38,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondary,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ],
        );
        if (largeText || constraints.maxWidth < 245) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [emblem, const SizedBox(height: 18), text],
          );
        }
        return Row(
          children: [
            Expanded(child: text),
            const SizedBox(width: 14),
            emblem,
          ],
        );
      },
    ),
  );
}

class _InformationNote extends StatelessWidget {
  const _InformationNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline,
          size: 19,
          color: Theme.of(context).colorScheme.primary,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    ),
  );
}

class _IconText extends StatelessWidget {
  const _IconText({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        icon,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: 7),
      Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
    ],
  );
}

class _ClubMenuTile extends StatelessWidget {
  const _ClubMenuTile({
    required this.title,
    required this.icon,
    required this.count,
    required this.onTap,
  });

  final String title;
  final IconData icon;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: Theme.of(context).colorScheme.primary),
      ),
      title: Text(title),
      subtitle: Text(
        count == 0 ? 'لا يوجد محتوى موثّق بعد' : '$count من المواد المنشورة',
      ),
      trailing: const Icon(Icons.chevron_left),
      onTap: onTap,
    ),
  );
}

class _DetailFields extends StatelessWidget {
  const _DetailFields({required this.item, required this.fields});

  final ContentItem item;
  final Map<String, String> fields;

  @override
  Widget build(BuildContext context) {
    final available = fields.entries.where(
      (field) => item.value(field.key).isNotEmpty,
    );
    if (available.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final field in available)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text('${field.value}: ${item.value(field.key)}'),
            ),
        ],
      ),
    );
  }
}

class _ClubContactCard extends StatelessWidget {
  const _ClubContactCard({required this.item});

  final ContentItem item;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.value('phone').isNotEmpty)
            TextButton.icon(
              onPressed: () =>
                  openContentUrl(context, 'tel:${item.value('phone')}'),
              icon: const Icon(Icons.call_outlined),
              label: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(item.value('phone')),
              ),
            ),
          if (item.value('email').isNotEmpty)
            TextButton.icon(
              onPressed: () =>
                  openContentUrl(context, 'mailto:${item.value('email')}'),
              icon: const Icon(Icons.mail_outline),
              label: Text(item.value('email')),
            ),
          if (item.value('website').isNotEmpty)
            TextButton.icon(
              onPressed: () => openContentUrl(context, item.value('website')),
              icon: const Icon(Icons.language),
              label: const Text('زيارة موقع النادي'),
            ),
        ],
      ),
    ),
  );
}

bool _hasContacts(ContentItem item) =>
    ['phone', 'email', 'website'].any((field) => item.value(field).isNotEmpty);

String _videoUrl(ContentItem item) => item.value('video_url').isNotEmpty
    ? item.value('video_url')
    : item.value('url');

List<String> _albumImages(ContentItem item) {
  final value = item.details['images'];
  if (value is! List) return const [];
  return value
      .map((image) {
        if (image is String) return image;
        if (image is Map) return (image['url'] ?? '').toString();
        return '';
      })
      .where((image) => image.isNotEmpty && image != item.imageUrl)
      .toList();
}

String _kindTitle(String kind) => switch (kind) {
  'news' => 'تفاصيل الخبر',
  'match' => 'تفاصيل المباراة',
  'player' => 'ملف اللاعب',
  'achievement' => 'البطولات والإنجازات',
  'album' => 'ألبوم الصور',
  'video' => 'الفيديو',
  'club' => 'عن نادي الوشم',
  _ => 'التفاصيل',
};

String _matchStatus(ContentItem item) => switch (item.value('status')) {
  'finished' => 'انتهت',
  'scheduled' =>
    item.kickoff != null && item.kickoff!.isBefore(DateTime.now())
        ? 'النتيجة قيد التحقق'
        : 'مجدولة',
  'postponed' => 'مؤجلة',
  'cancelled' => 'ملغاة',
  _ => 'قيد التحقق',
};

void _openItem(
  BuildContext context,
  ContentItem item,
  ContentRepository repository,
) => _push(context, ContentDetailScreen(item: item, repository: repository));

void _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
