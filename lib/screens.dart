import 'dart:async';

import 'package:flutter/material.dart';

import 'club_identity.dart';
import 'data.dart';
import 'features.dart';
import 'live_match.dart';
import 'widgets.dart';

export 'standings.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.repository});
  final ContentRepository repository;
  @override
  Widget build(BuildContext context) {
    final news = repository.ofKind('news');
    final featured =
        news.where((item) => item.details['featured'] == true).firstOrNull ??
        news.where((item) => item.imageUrl?.isNotEmpty ?? false).firstOrNull ??
        news.firstOrNull;
    final matches = _uniqueMatches(repository.ofKind('match'));
    final upcoming = upcomingMatches(matches);
    final results = matches.where(_hasResult).toList()
      ..sort(
        (a, b) => (b.kickoff ?? DateTime(1900)).compareTo(
          a.kickoff ?? DateTime(1900),
        ),
      );
    final players = repository.ofKind('player');
    return _PageBody(
      repository: repository,
      children: [
        const _HomeClubIdentity(),
        const SizedBox(height: 16),
        if (featured != null)
          _FeaturedNews(item: featured, repository: repository)
        else
          const _ClubIntro(),
        const SectionHeading(title: 'المباراة الحالية'),
        CurrentMatchSection(
          repository: repository,
          onOpen: (item) => _openItem(context, item, repository),
        ),
        SectionHeading(
          title: 'المباراة القادمة',
          action: 'المباريات',
          onTap: () => _push(
            context,
            Scaffold(
              appBar: AppBar(title: const Text('المباريات')),
              body: MatchesScreen(repository: repository),
            ),
          ),
        ),
        if (upcoming.isNotEmpty)
          MatchCard(
            item: upcoming.first,
            repository: repository,
            showCountdown: true,
          )
        else
          const EmptyContent(
            title: 'بانتظار الموعد القادم',
            message: 'لا توجد مباراة قادمة مؤكدة في المحتوى المتاح حاليًا.',
            icon: Icons.event_outlined,
          ),
        const SectionHeading(title: 'آخر نتيجة مؤكدة'),
        if (results.isNotEmpty)
          MatchCard(item: results.first, repository: repository)
        else
          const EmptyContent(
            title: 'لا توجد نتيجة مؤكدة بعد',
            message: 'تظهر النتيجة بعد توثيقها من مصدر المباراة.',
            icon: Icons.scoreboard_outlined,
          ),
        SectionHeading(
          title: 'أحدث الأخبار',
          action: 'كل الأخبار',
          onTap: () => _collection(context, repository, 'news', 'أخبار الوشم'),
        ),
        if (news.isEmpty)
          const EmptyContent(
            title: 'نبض الوشم',
            message: 'بانتظار إضافة أخبار موثقة للنادي.',
            icon: Icons.newspaper_outlined,
          ),
        for (final item
            in news.where((item) => item.id != featured?.id).take(3))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: NewsCard(item: item, repository: repository, compact: true),
          ),
        if (news.length == 1)
          NewsCard(item: news.first, repository: repository, compact: true),
        SectionHeading(
          title: 'تعرّف على الفريق',
          action: players.isEmpty ? null : 'الفريق',
          onTap: () => _push(
            context,
            Scaffold(
              appBar: AppBar(title: const Text('الفريق')),
              body: TeamScreen(repository: repository),
            ),
          ),
        ),
        if (players.isEmpty)
          const EmptyContent(
            title: 'قائمة الفريق قيد التحقق',
            message:
                'ستظهر ملفات اللاعبين وصورهم بعد توثيق قائمة الموسم الحالي.',
            icon: Icons.groups_outlined,
          )
        else
          _PlayerStrip(items: players, repository: repository),
        const SizedBox(height: 28),
        _ClubFooter(repository: repository),
      ],
    );
  }
}

List<ContentItem> upcomingMatches(List<ContentItem> matches) {
  final now = DateTime.now();
  return _uniqueMatches(matches)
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
  String _filter = 'all';
  String? _season;
  @override
  Widget build(BuildContext context) {
    final all = _uniqueMatches(widget.repository.ofKind('match'));
    final seasons =
        all
            .map((item) => item.value('season'))
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    final selected = _season != null && seasons.contains(_season)
        ? _season
        : (seasons.isEmpty ? null : seasons.first);
    final inSeason = all
        .where((item) => selected == null || item.value('season') == selected)
        .toList();
    var visible = switch (_filter) {
      'upcoming' => upcomingMatches(inSeason),
      'finished' =>
        inSeason.where((item) => item.value('status') == 'finished').toList(),
      _ => inSeason,
    };
    visible = [...visible]
      ..sort(
        (a, b) => _filter == 'finished'
            ? (b.kickoff ?? DateTime(1900)).compareTo(
                a.kickoff ?? DateTime(1900),
              )
            : (a.kickoff ?? DateTime(2200)).compareTo(
                b.kickoff ?? DateTime(2200),
              ),
      );
    final updated = _lastVerified(inSeason);
    return _PageBody(
      repository: widget.repository,
      children: [
        const _PageHeading(
          title: 'مباريات الوشم',
          subtitle: 'كل موعد. كل نتيجة. من مصدرها.',
        ),
        const SizedBox(height: 18),
        if (seasons.isNotEmpty)
          DropdownButtonFormField<String>(
            key: ValueKey('matches-$selected'),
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
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in const {
              'all': 'الكل',
              'upcoming': 'القادمة',
              'finished': 'المنتهية',
            }.entries)
              ChoiceChip(
                label: Text(entry.value),
                selected: _filter == entry.key,
                onSelected: (_) => setState(() => _filter = entry.key),
              ),
          ],
        ),
        const SizedBox(height: 15),
        Text(
          '${visible.length} مباراة',
          style: const TextStyle(color: ClubColors.muted, fontSize: 12),
        ),
        if (updated != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 15),
            child: Text(
              'آخر تحقق من البيانات: ${dateLabel(updated)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (visible.isEmpty)
          const EmptyContent(
            title: 'لا توجد مباريات في هذا القسم',
            message: 'اختر موسمًا أو تبويبًا آخر. المواعيد والنتائج المفقودة لا تُستبدل بنتيجة افتراضية.',
            icon: Icons.sports_soccer_outlined,
          ),
        for (final item in visible)
          Padding(
            padding: const EdgeInsets.only(bottom: 13),
            child: MatchCard(item: item, repository: widget.repository),
          ),
        const SizedBox(height: 8),
        const _InformationNote(
          text: 'جميع المواعيد بتوقيت السعودية. الموعد المؤجل أو النتيجة غير المعلنة يبقيان كما في المصدر.',
        ),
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
          subtitle: 'الأسماء التي تحمل شعار الوشم.',
        ),
        const SizedBox(height: 18),
        if (players.isEmpty)
          const EmptyContent(
            title: 'قائمة الفريق قيد التحقق',
            message: 'لم تتوفر قائمة حديثة موثقة للاعبين. ستظهر الصور والأرقام والمراكز بعد اعتماد بيانات الموسم.',
            icon: Icons.groups_outlined,
          )
        else ...[
          Text(
            '${players.length} لاعبًا موثقًا',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          if (players.any(
            (player) => player.value('roster_scope') == 'match_participant',
          ))
            const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: _InformationNote(
                text: 'هذه قائمة جزئية لمشاركين أمكن توثيقهم من مباريات الموسم؛ ليست قائمة التسجيل الكاملة.',
              ),
            ),
          _PlayerStrip(items: players, repository: repository),
        ],
        const SizedBox(height: 20),
        const _InformationNote(
          text: 'تاريخ المنشور وموسمه محفوظان في ملف كل لاعب. البيانات غير المعلنة تبقى غير متاحة.',
        ),
      ],
    );
  }
}

class ClubScreen extends StatelessWidget {
  const ClubScreen({super.key, required this.repository});
  final ContentRepository repository;
  @override
  Widget build(BuildContext context) {
    final club = _mainClub(repository);
    final socialItems = repository
        .ofKind('club')
        .where((item) => item.details['social_links'] is List);
    final socials = <Map<String, dynamic>>[];
    for (final socialItem in socialItems) {
      for (final link in socialItem.details['social_links'] as List) {
        if (link is Map && link['verified'] == true) {
          socials.add(Map<String, dynamic>.from(link));
        }
      }
    }
    return _PageBody(
      repository: repository,
      children: [
        const _ClubIntro(compact: true),
        const SectionHeading(title: 'عن النادي'),
        if (club == null)
          const EmptyContent(
            title: 'حكاية الوشم',
            message: 'ستظهر نبذة النادي بعد إضافة معلومات موثقة.',
            icon: Icons.history_edu_outlined,
          )
        else
          Card(
            child: InkWell(
              onTap: () => _openItem(context, club, repository),
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding: const EdgeInsets.all(19),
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
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 13),
                    const Row(
                      children: [
                        Expanded(
                          child: Text(
                            'التاريخ والمعلومات',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Icon(Icons.arrow_back_rounded, size: 18),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SectionHeading(title: 'ذاكرة النادي'),
        for (final entry in const [
          ('achievement', 'البطولات والإنجازات', Icons.emoji_events_outlined),
          ('album', 'معرض الصور', Icons.photo_library_outlined),
          ('video', 'الفيديو', Icons.play_circle_outline),
        ]) ...[
          _ExploreTile(
            title: entry.$2,
            subtitle: repository.ofKind(entry.$1).isEmpty
                ? 'بانتظار محتوى موثق'
                : '${repository.ofKind(entry.$1).length} من المواد المنشورة',
            icon: entry.$3,
            onTap: () => _collection(context, repository, entry.$1, entry.$2),
          ),
          const SizedBox(height: 10),
        ],
        if (socials.isNotEmpty) ...[
          const SectionHeading(title: 'حسابات النادي'),
          for (final link in socials)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 17,
                    vertical: 8,
                  ),
                  leading: const Icon(Icons.alternate_email_rounded),
                  title: Text((link['label'] ?? 'حساب النادي').toString()),
                  subtitle: Text(
                    link['verified'] == true
                        ? 'ارتباطه بالنادي موثق'
                        : 'لم يتأكد ارتباطه بالنادي',
                  ),
                  trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                  onTap: () =>
                      openContentUrl(context, (link['url'] ?? '').toString()),
                ),
              ),
            ),
        ],
        if (club != null && _hasContacts(club)) ...[
          const SectionHeading(title: 'تواصل مع النادي'),
          _ClubContactCard(item: club),
        ],
        const SectionHeading(title: 'المصادر والتوثيق'),
        _ExploreTile(
          title: 'مصادر المحتوى',
          subtitle: 'الروابط وتواريخ المراجعة',
          icon: Icons.fact_check_outlined,
          onTap: () => _push(context, SourcesScreen(repository: repository)),
        ),
        const SizedBox(height: 22),
        const _IndependentLabel(),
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
  final String kind, title;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final items = [...repository.ofKind(kind)];
        if (kind == 'achievement') {
          items.sort(
            (a, b) => (int.tryParse(b.value('year')) ?? 0).compareTo(
              int.tryParse(a.value('year')) ?? 0,
            ),
          );
        }
        return _PageBody(
          repository: repository,
          children: [
            if (kind == 'achievement')
              const _PageHeading(
                title: 'لحظات تبقى',
                subtitle: 'إنجازات النادي كما وثقتها مصادرها.',
              ),
            if (kind == 'achievement') const SizedBox(height: 18),
            if (items.isEmpty)
              EmptyContent(
                title: 'لا يوجد محتوى منشور بعد',
                message: switch (kind) {
                  'achievement' => 'تُضاف الإنجازات مع السنة ومصدر التوثيق.',
                  'album' => 'بانتظار صور موثقة يمكن عرضها من مصادر النادي.',
                  'video' => 'ستظهر روابط الفيديو الموثقة بعد إضافتها.',
                  _ => 'تابع هذه الصفحة عند توفر محتوى موثق.',
                },
                icon: switch (kind) {
                  'achievement' => Icons.emoji_events_outlined,
                  'album' => Icons.photo_library_outlined,
                  'video' => Icons.play_circle_outline,
                  _ => Icons.newspaper_outlined,
                },
              ),
            for (final (index, item) in items.indexed) ...[
              if (kind == 'achievement' &&
                  (index == 0 ||
                      items[index - 1].value('year') != item.value('year')))
                Builder(
                  builder: (context) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 12),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: ClubColors.orange,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            item.value('year').isEmpty
                                ? 'إنجاز موثق'
                                : item.value('year'),
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(child: Divider()),
                        ],
                      ),
                    );
                  },
                ),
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
      final found = repository
          .ofKind(item.kind)
          .where((entry) => entry.id == item.id);
      final current = found.isEmpty ? item : found.first;
      final images = _albumImages(current);
      return Scaffold(
        appBar: AppBar(
          title: Text(_kindTitle(current.kind)),
          actions: [
            if (current.kind == 'news' || current.kind == 'match')
              IconButton(
                tooltip: 'مشاركة',
                icon: const Icon(Icons.ios_share_outlined),
                onPressed: () => shareContent(context, current),
              ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (current.kind == 'player')
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: AspectRatio(
                        aspectRatio: 4 / 3,
                        child: ClubImage(
                          url: current.imageUrl,
                          fit: BoxFit.contain,
                          semanticLabel: current.title,
                          fallbackIcon: Icons.person_rounded,
                        ),
                      ),
                    )
                  else if (current.imageUrl?.isNotEmpty ?? false)
                    GestureDetector(
                      onTap: () => _push(
                        context,
                        _PhotoScreen(
                          url: current.imageUrl!,
                          title: current.title,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: AspectRatio(
                          aspectRatio: 16 / 10,
                          child: ClubImage(
                            url: current.imageUrl,
                            semanticLabel: current.title,
                            fit: current.kind == 'club'
                                ? BoxFit.contain
                                : BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  if (current.imageUrl?.isNotEmpty ?? false)
                    const SizedBox(height: 20),
                  if (current.kind == 'news' && isArchived(current)) ...[
                    const ContentTag(label: 'من الأرشيف'),
                    const SizedBox(height: 10),
                  ],
                  if (current.kind != 'match')
                    SelectableText(
                      current.title,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  const SizedBox(height: 14),
                  if (current.kind == 'match') ...[
                    MatchCard(
                      item: current,
                      repository: repository,
                      interactive: false,
                      showCountdown: true,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        if (canAddMatchToCalendar(current))
                          FilledButton.icon(
                            onPressed: () =>
                                addMatchToCalendar(context, current),
                            icon: const Icon(
                              Icons.event_available_outlined,
                              size: 20,
                            ),
                            label: const Text('إضافة إلى التقويم'),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => shareContent(context, current),
                          icon: const Icon(Icons.ios_share_outlined, size: 18),
                          label: const Text('مشاركة المباراة'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _DetailFields(
                      item: current,
                      fields: const {
                        'competition': 'البطولة',
                        'season': 'الموسم',
                        'round': 'الدور / الجولة',
                        'home': 'صاحب الأرض',
                        'away': 'الفريق الضيف',
                      },
                    ),
                  ],
                  if (current.kind == 'player') ...[
                    const SizedBox(height: 14),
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
                  ],
                  if (current.kind == 'achievement') ...[
                    const SizedBox(height: 14),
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
                  ],
                  if (current.body.trim().isNotEmpty) ...[
                    const SizedBox(height: 18),
                    SelectableText(
                      current.body,
                      style: Theme.of(context).textTheme.bodyLarge
                          ?.copyWith(height: 1.9),
                    ),
                  ],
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
                      GestureDetector(
                        onTap: () => _push(
                          context,
                          _PhotoScreen(url: image, title: current.title),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: AspectRatio(
                            aspectRatio: 4 / 3,
                            child: ClubImage(url: image),
                          ),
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
      builder: (context, _) => _PageBody(
        repository: repository,
        children: [
          const _InformationNote(
            text: 'يظهر تاريخ النشر وتاريخ المراجعة لكل محتوى. تاريخ التحقق لا يحول خبرًا أو قائمة قديمة إلى محتوى حالي.',
          ),
          for (final item in repository.items.where((entry) => entry.published))
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SourceCard(item: item),
                  ],
                ),
              ),
            ),
          if (repository.items.where((entry) => entry.published).isEmpty)
            const EmptyContent(
              title: 'لا توجد مصادر منشورة بعد',
              message: 'ستظهر روابط التوثيق مع المحتوى عند إضافته.',
            ),
        ],
      ),
    ),
  );
}

class NewsCard extends StatelessWidget {
  const NewsCard({
    super.key,
    required this.item,
    required this.repository,
    this.compact = false,
  });
  final ContentItem item;
  final ContentRepository repository;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.kind == 'news' && isArchived(item)) ...[
          const ContentTag(label: 'من الأرشيف'),
          const SizedBox(height: 7),
        ],
        Text(
          item.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 7),
        Text(
          item.kind == 'achievement'
              ? 'إنجاز ${item.value('year')}'
              : (item.sourceDate == null
                    ? 'تاريخ النشر غير متاح'
                    : arabicDate(saudiTime(item.sourceDate!))),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (!compact) ...[
          const SizedBox(height: 11),
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'اقرأ التفاصيل',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              SizedBox(width: 6),
              Icon(Icons.arrow_back_rounded, size: 16),
            ],
          ),
        ],
      ],
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openItem(context, item, repository),
        child: compact
            ? Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: ClubImage(
                        url: item.imageUrl,
                        height: 88,
                        width: 88,
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(child: info),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.imageUrl?.isNotEmpty ?? false)
                    ClubImage(
                      url: item.imageUrl,
                      height: 178,
                      semanticLabel: item.title,
                    ),
                  Padding(padding: const EdgeInsets.all(17), child: info),
                ],
              ),
      ),
    );
  }
}

class _FeaturedNews extends StatelessWidget {
  const _FeaturedNews({required this.item, required this.repository});
  final ContentItem item;
  final ContentRepository repository;
  @override
  Widget build(BuildContext context) => Material(
    color: ClubColors.surface,
    borderRadius: BorderRadius.circular(21),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => _openItem(context, item, repository),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              if (item.imageUrl?.isNotEmpty ?? false)
                ClubImage(
                  url: item.imageUrl,
                  fit: BoxFit.contain,
                  height: 190,
                  semanticLabel: item.title,
                )
              else
                Container(
                  height: 118,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF142D50), ClubColors.navy],
                    ),
                  ),
                  child: Row(
                    children: [
                      Image.asset(
                        'assets/images/club_logo.png',
                        height: 68,
                        width: 68,
                      ),
                      const SizedBox(width: 18),
                      const Expanded(
                        child: Text(
                          'نبض الوشم',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 23,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              PositionedDirectional(
                top: 13,
                start: 13,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: ClubColors.navy.withValues(alpha: .87),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    isArchived(item) ? 'من أرشيف النادي' : 'في الواجهة',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(17, 14, 17, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    height: 1.45,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 9),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      item.sourceDate == null
                          ? 'من مصادر النادي'
                          : arabicDate(saudiTime(item.sourceDate!)),
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFC6CFDC),
                      ),
                    ),
                    const Icon(
                      Icons.arrow_back_rounded,
                      color: ClubColors.orange,
                      size: 17,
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
    this.showCountdown = false,
  });
  final ContentItem item;
  final ContentRepository repository;
  final bool interactive, showCountdown;
  @override
  Widget build(BuildContext context) {
    if (item.value('status') == 'live' ||
        (item.value('status') == 'finished' &&
            item.details['live_events'] is List &&
            (item.details['live_events'] as List).isNotEmpty)) {
      return LiveMatchCard(
        item: item,
        onTap: interactive ? () => _openItem(context, item, repository) : null,
      );
    }
    final result = _hasResult(item);
    final home = item.value('home').isEmpty ? 'المستضيف' : item.value('home');
    final away = item.value('away').isEmpty ? 'الضيف' : item.value('away');
    final countdown = showCountdown && canAddMatchToCalendar(item);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: interactive ? () => _openItem(context, item, repository) : null,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.value('competition').isEmpty
                                  ? 'المباراة'
                                  : item.value('competition'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: ClubColors.muted,
                              ),
                            ),
                            if (item.value('season').isNotEmpty ||
                                _roundLabel(item).isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Text(
                                  [
                                    if (item.value('season').isNotEmpty)
                                      '\u2066${item.value('season')}\u2069',
                                    if (_roundLabel(item).isNotEmpty)
                                      _roundLabel(item),
                                  ].join(' • '),
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: ClubColors.muted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ContentTag(label: _matchStatus(item)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: _MatchTeam(
                          name: home,
                          logo: item.value('home_logo'),
                          role: 'صاحب الأرض',
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Column(
                          children: [
                            if (result)
                              Semantics(
                                container: true,
                                label:
                                    'النتيجة: $home ${item.value('home_score')}، $away ${item.value('away_score')}',
                                child: ExcludeSemantics(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Directionality(
                                      textDirection: TextDirection.ltr,
                                      child: Text(
                                        '${item.value('away_score')} : ${item.value('home_score')}',
                                        style: const TextStyle(
                                          fontSize: 29,
                                          fontWeight: FontWeight.w700,
                                          color: ClubColors.text,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              const Text(
                                'ضد',
                                style: TextStyle(
                                  fontSize: 16,
                                  color: ClubColors.muted,
                                ),
                              ),
                            if (item.value('status') == 'finished' && !result)
                              const Text(
                                'النتيجة غير متاحة',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: ClubColors.muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: _MatchTeam(
                          name: away,
                          logo: item.value('away_logo'),
                          role: 'الفريق الضيف',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 15),
                  const Divider(),
                  const SizedBox(height: 11),
                  _IconText(
                    icon: Icons.schedule_outlined,
                    text: item.kickoff == null
                        ? 'الموعد غير معلن'
                        : '${saudiMatchDate(item.kickoff!)} • السعودية',
                  ),
                  const SizedBox(height: 6),
                  _IconText(
                    icon: Icons.stadium_outlined,
                    text: item.value('venue').isEmpty
                        ? 'الملعب غير معلن'
                        : item.value('venue'),
                  ),
                ],
              ),
            ),
            if (countdown)
              MatchCountdown(
                kickoff: item.kickoff!,
                onExpired: () => unawaited(repository.refreshLiveMatch()),
              ),
          ],
        ),
      ),
    );
  }
}

class MatchCountdown extends StatefulWidget {
  const MatchCountdown({super.key, required this.kickoff, this.onExpired});
  final DateTime kickoff;
  final VoidCallback? onExpired;
  @override
  State<MatchCountdown> createState() => _MatchCountdownState();
}

class _MatchCountdownState extends State<MatchCountdown> {
  Timer? _timer;
  bool _expiryNotified = false;

  void _notifyExpired() {
    if (_expiryNotified) return;
    _expiryNotified = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onExpired?.call();
    });
  }

  void _startTimer() {
    _timer?.cancel();
    if (!widget.kickoff.isAfter(DateTime.now())) {
      _notifyExpired();
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {});
      }
      if (!widget.kickoff.isAfter(DateTime.now())) {
        timer.cancel();
        _notifyExpired();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(MatchCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kickoff != widget.kickoff) {
      _expiryNotified = false;
      _startTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.kickoff.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        color: ClubColors.orange,
        child: const Text(
          'حان موعد المباراة • جارٍ التحقق من المصدر',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: ClubColors.ink,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    final values = [
      (remaining.inDays, 'يوم'),
      (remaining.inHours % 24, 'ساعة'),
      (remaining.inMinutes % 60, 'دقيقة'),
      (remaining.inSeconds % 60, 'ثانية'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      color: ClubColors.orange,
      child: Row(
        children: [
          for (final entry in values)
            Expanded(
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      entry.$1.toString().padLeft(2, '0'),
                      style: const TextStyle(
                        color: ClubColors.ink,
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    entry.$2,
                    style: const TextStyle(color: ClubColors.ink, fontSize: 9),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MatchTeam extends StatelessWidget {
  const _MatchTeam({
    required this.name,
    required this.logo,
    required this.role,
  });
  final String name, logo, role;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      TeamEmblem(name: name, url: logo, size: 42),
      const SizedBox(height: 7),
      Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: 3),
      Text(
        role,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: const TextStyle(color: ClubColors.muted, fontSize: 9),
      ),
    ],
  );
}

class _PlayerStrip extends StatefulWidget {
  const _PlayerStrip({required this.items, required this.repository});
  final List<ContentItem> items;
  final ContentRepository repository;

  @override
  State<_PlayerStrip> createState() => _PlayerStripState();
}

class _PlayerStripState extends State<_PlayerStrip> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _move(int direction) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    _controller.animateTo(
      (_controller.offset + direction * position.viewportDimension * .8)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble(),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final cardWidth = scaler.scale(1) > 1.4 ? 190.0 : 152.0;
    final height = 112 + scaler.scale(44);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'اسحب لاستعراض اللاعبين',
                style: TextStyle(fontSize: 11, color: ClubColors.muted),
              ),
            ),
            IconButton.outlined(
              key: const ValueKey('players-previous'),
              tooltip: 'اللاعبون السابقون',
              onPressed: () => _move(-1),
              icon: const Icon(
                Icons.chevron_right_rounded,
                size: 22,
                textDirection: TextDirection.ltr,
              ),
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                side: const BorderSide(color: ClubColors.line),
              ),
            ),
            const SizedBox(width: 7),
            IconButton.filled(
              key: const ValueKey('players-next'),
              tooltip: 'المزيد من اللاعبين',
              onPressed: () => _move(1),
              icon: const Icon(
                Icons.chevron_left_rounded,
                size: 22,
                textDirection: TextDirection.ltr,
              ),
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                backgroundColor: ClubColors.orange,
                foregroundColor: ClubColors.ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          key: const ValueKey('players-strip'),
          height: height,
          child: ListView.separated(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            itemCount: widget.items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final item = widget.items[index];
              return SizedBox(
                width: cardWidth,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openItem(context, item, widget.repository),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipOval(
                                child: ClubImage(
                                  url: item.imageUrl,
                                  semanticLabel: item.title,
                                  height: 54,
                                  width: 54,
                                  fallbackIcon: Icons.person_rounded,
                                ),
                              ),
                              const Spacer(),
                              if (item.value('number').isNotEmpty)
                                Text(
                                  item.value('number'),
                                  style: const TextStyle(
                                    color: ClubColors.orange,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.value('position').isEmpty
                                ? 'المركز غير معلن'
                                : item.value('position'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: ClubColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HomeClubIdentity extends StatelessWidget {
  const _HomeClubIdentity();

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: ClubColors.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: ClubColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 17, 18, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'من شقراء… للوشم',
                      style: TextStyle(
                        fontSize: 21,
                        color: ClubColors.text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'نبض النادي، وموعدنا في الملعب.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Image.asset('assets/images/club_logo.png', width: 58, height: 58),
            ],
          ),
        ),
        const ClubCastleBand(height: 29),
        const SizedBox(
          height: 3,
          width: double.infinity,
          child: ColoredBox(color: ClubColors.orange),
        ),
      ],
    ),
  );
}

class _ClubFooter extends StatelessWidget {
  const _ClubFooter({required this.repository});
  final ContentRepository repository;

  @override
  Widget build(BuildContext context) {
    final club = _mainClub(repository);
    return Column(
      children: [
        const ClubCastleBand(),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          decoration: const BoxDecoration(
            color: ClubColors.surface,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
          ),
          child: Column(
            children: [
              Image.asset('assets/images/club_logo.png', width: 78, height: 78),
              const SizedBox(height: 14),
              const Text(
                'الوشم… انتماء يجمعنا',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'شقراء · منذ 1967',
                style: TextStyle(color: Color(0xFFDDE9F7), fontSize: 12),
              ),
              if (club != null && club.value('address').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    club.value('address'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 13),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: ClubColors.orange,
                    ),
                    onPressed: () => _push(
                      context,
                      Scaffold(
                        appBar: AppBar(title: const Text('عن النادي')),
                        body: ClubScreen(repository: repository),
                      ),
                    ),
                    child: const Text('عن النادي'),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: ClubColors.orange,
                    ),
                    onPressed: () =>
                        _push(context, SourcesScreen(repository: repository)),
                    child: const Text('مصادر المحتوى'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(color: ClubColors.line),
              const SizedBox(height: 14),
              const Text(
                'تطبيق مستقل للمشجعين • غير معتمد رسميًا من النادي',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFDDE9F7), fontSize: 10),
              ),
            ],
          ),
        ),
      ],
    );
  }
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
            CircularProgressIndicator(color: ClubColors.orange),
            SizedBox(height: 16),
            Text('جاري تحميل محتوى الوشم…'),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: repository.refresh,
      color: ClubColors.orange,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
        children: [
          if (repository.offline)
            const Padding(
              padding: EdgeInsets.only(bottom: 13),
              child: _InformationNote(
                text:
                    'تعذر الاتصال. نعرض آخر نسخة محفوظة؛ اسحب لتجربة التحديث.',
              ),
            ),
          ...children,
        ],
      ),
    );
  }
}

class _PageHeading extends StatelessWidget {
  const _PageHeading({required this.title, required this.subtitle});
  final String title, subtitle;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 6),
      Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _ClubIntro extends StatelessWidget {
  const _ClubIntro({this.compact = false});
  final bool compact;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: ClubColors.navy,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'نادي الوشم',
                style: TextStyle(
                  fontSize: 23,
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                compact
                    ? 'من شقراء… حكاية تُروى.'
                    : 'الأخبار والمواعيد وذاكرة النادي.',
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFFC6CFDC),
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 12),
              Container(width: 28, height: 3, color: ClubColors.orange),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Image.asset('assets/images/club_logo.png', width: 62, height: 62),
      ],
    ),
  );
}

class _ExploreTile extends StatelessWidget {
  const _ExploreTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });
  final String title, subtitle;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: ClubColors.surfaceRaised,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: ClubColors.orange, size: 23),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.chevron_left_rounded,
              size: 20,
              color: ClubColors.muted,
            ),
          ],
        ),
      ),
    ),
  );
}

class _InformationNote extends StatelessWidget {
  const _InformationNote({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: ClubColors.surfaceRaised,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.info_outline_rounded,
          size: 17,
          color: ClubColors.muted,
        ),
        const SizedBox(width: 8),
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
      Icon(icon, size: 15, color: ClubColors.muted),
      const SizedBox(width: 7),
      Expanded(
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 11,
            color: ClubColors.muted,
            height: 1.5,
          ),
        ),
      ),
    ],
  );
}

class _DetailFields extends StatelessWidget {
  const _DetailFields({required this.item, required this.fields});
  final ContentItem item;
  final Map<String, String> fields;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: ClubColors.surface,
      border: Border.all(color: ClubColors.line),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final field in fields.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              '${field.value}: ${_detailValue(item, field.key).isEmpty ? 'غير معلن' : _detailValue(item, field.key)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
      ],
    ),
  );
}

class _ClubContactCard extends StatelessWidget {
  const _ClubContactCard({required this.item});
  final ContentItem item;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.value('phone').isNotEmpty)
            _ContactLink(
              icon: Icons.call_outlined,
              label: item.value('phone'),
              url: 'tel:${item.value('phone')}',
              latin: true,
            ),
          if (item.value('email').isNotEmpty)
            _ContactLink(
              icon: Icons.mail_outline,
              label: item.value('email'),
              url: 'mailto:${item.value('email')}',
              latin: true,
            ),
          if (item.value('website').isNotEmpty)
            _ContactLink(
              icon: Icons.language,
              label: 'زيارة موقع النادي',
              url: item.value('website'),
            ),
          if (item.value('address').isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                item.value('address'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    ),
  );
}

class _ContactLink extends StatelessWidget {
  const _ContactLink({
    required this.icon,
    required this.label,
    required this.url,
    this.latin = false,
  });
  final IconData icon;
  final String label, url;
  final bool latin;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => openContentUrl(context, url),
    borderRadius: BorderRadius.circular(10),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              textDirection: latin ? TextDirection.ltr : null,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}

class _IndependentLabel extends StatelessWidget {
  const _IndependentLabel();
  @override
  Widget build(BuildContext context) => const Text(
    'تطبيق مستقل للمشجعين • غير معتمد رسميًا من النادي',
    textAlign: TextAlign.center,
    style: TextStyle(fontSize: 10, color: ClubColors.muted),
  );
}

class _PhotoScreen extends StatelessWidget {
  const _PhotoScreen({required this.url, required this.title});
  final String url, title;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ClubColors.navy,
    appBar: AppBar(title: Text(title)),
    body: Center(
      child: InteractiveViewer(
        minScale: .8,
        maxScale: 4,
        child: ClubImage(url: url, fit: BoxFit.contain),
      ),
    ),
  );
}

ContentItem? _mainClub(ContentRepository repository) {
  final records = repository.ofKind('club');
  return records.where((item) => item.id == 'club-alwashm').firstOrNull ??
      records.where((item) => item.details['social_links'] == null).firstOrNull;
}

bool _hasContacts(ContentItem item) => [
  'phone',
  'email',
  'website',
  'address',
].any((key) => item.value(key).isNotEmpty);
bool _hasResult(ContentItem item) =>
    item.value('status') == 'finished' &&
    (int.tryParse(item.value('home_score')) ?? -1) >= 0 &&
    (int.tryParse(item.value('away_score')) ?? -1) >= 0;
List<ContentItem> _uniqueMatches(List<ContentItem> source) {
  final records = <String, ContentItem>{};
  for (final item in source) {
    final key = [
      item.value('season'),
      item.value('competition'),
      item.value('home'),
      item.value('away'),
      item.kickoff?.toUtc().toIso8601String() ?? item.id,
    ].join('|');
    final old = records[key];
    if (old == null ||
        (item.verifiedAt ?? DateTime(1900)).isAfter(
          old.verifiedAt ?? DateTime(1900),
        )) {
      records[key] = item;
    }
  }
  return records.values.toList();
}

List<String> _albumImages(ContentItem item) {
  final raw = item.details['images'];
  if (raw is! List) {
    return const [];
  }
  return raw
      .map(
        (image) => image is String
            ? image
            : image is Map
            ? (image['url'] ?? '').toString()
            : '',
      )
      .where((url) => url.isNotEmpty && url != item.imageUrl)
      .toList();
}

String _videoUrl(ContentItem item) => item.value('video_url').isEmpty
    ? item.value('url')
    : item.value('video_url');
String _kindTitle(String kind) => switch (kind) {
  'news' => 'تفاصيل الخبر',
  'match' => 'تفاصيل المباراة',
  'player' => 'ملف اللاعب',
  'achievement' => 'البطولات والإنجازات',
  'album' => 'معرض الصور',
  'video' => 'الفيديو',
  'club' => 'عن نادي الوشم',
  _ => 'التفاصيل',
};
String _matchStatus(ContentItem item) => switch (item.value('status')) {
  'live' => liveSnapshotIsFresh(item) ? 'مباشر' : 'آخر متابعة محفوظة',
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
void _collection(
  BuildContext context,
  ContentRepository repository,
  String kind,
  String title,
) => _push(
  context,
  CollectionScreen(repository: repository, kind: kind, title: title),
);
void _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

DateTime? _lastVerified(List<ContentItem> items) {
  final dates =
      items.map((item) => item.verifiedAt).whereType<DateTime>().toList()
        ..sort((a, b) => b.compareTo(a));
  return dates.firstOrNull;
}

String _roundLabel(ContentItem item) => item.value('round_label').isNotEmpty
    ? item.value('round_label')
    : item.value('round').isNotEmpty
    ? 'الجولة ${item.value('round')}'
    : '';
String _detailValue(ContentItem item, String key) {
  final value = item.value(key);
  if (key == 'round') {
    return value.isNotEmpty ? value : item.value('round_label');
  }
  if (key == 'season' && value.isNotEmpty) return '\u2066$value\u2069';
  return value;
}
