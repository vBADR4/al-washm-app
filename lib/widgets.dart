import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data.dart';
import 'team_logos.dart';

abstract final class ClubColors {
  static const navy = Color(0xFF112440);
  static const ink = navy;
  static const orange = Color(0xFFFF9B43);
  static const blue = Color(0xFF244D7B);
  static const background = navy;
  static const surface = Color(0xFF1A3253);
  static const surfaceRaised = Color(0xFF213D61);
  static const text = Color(0xFFEDF3FF);
  static const muted = Color(0xFFAABBD0);
  static const line = Color(0xFF2E4868);
}

class ClubImage extends StatelessWidget {
  const ClubImage({
    super.key,
    required this.url,
    this.height,
    this.width,
    this.fit = BoxFit.cover,
    this.semanticLabel,
    this.fallbackIcon = Icons.photo_outlined,
  });
  final String? url, semanticLabel;
  final double? height, width;
  final BoxFit fit;
  final IconData fallbackIcon;
  @override
  Widget build(BuildContext context) {
    final requestedSource = url?.trim() ?? '';
    final source = teamLogoAssets[requestedSource] ?? requestedSource;
    Widget fallback() => Container(
      height: height,
      width: width ?? double.infinity,
      color: ClubColors.surfaceRaised,
      alignment: Alignment.center,
      child: Icon(
        fallbackIcon,
        size: fallbackIcon == Icons.person_rounded
            ? ((height ?? 140) * .6).clamp(24, 84).toDouble()
            : 32,
        color: ClubColors.muted,
        semanticLabel: fallbackIcon == Icons.person_rounded
            ? 'صورة ظلية محايدة؛ صورة اللاعب غير متاحة'
            : 'الصورة غير متاحة',
      ),
    );
    Widget error(BuildContext context, Object error, StackTrace? stack) =>
        fallback();
    if (source.isEmpty) {
      return fallback();
    }
    if (source.startsWith('assets/')) {
      return Image.asset(
        source,
        height: height,
        width: width ?? double.infinity,
        fit: fit,
        semanticLabel: semanticLabel,
        errorBuilder: error,
      );
    }
    if (source.startsWith('data:image/')) {
      try {
        return Image.memory(
          base64Decode(source.substring(source.indexOf(',') + 1)),
          height: height,
          width: width ?? double.infinity,
          fit: fit,
          semanticLabel: semanticLabel,
          errorBuilder: error,
        );
      } on FormatException {
        return fallback();
      }
    }
    if (Uri.tryParse(source)?.scheme != 'https') {
      return fallback();
    }
    return Image.network(
      source,
      height: height,
      width: width ?? double.infinity,
      fit: fit,
      semanticLabel: semanticLabel,
      errorBuilder: error,
      loadingBuilder: (context, child, progress) => progress == null
          ? child
          : Container(
              height: height,
              width: width ?? double.infinity,
              color: ClubColors.surfaceRaised,
              alignment: Alignment.center,
              child: const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: ClubColors.orange,
                ),
              ),
            ),
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading({
    super.key,
    required this.title,
    this.action,
    this.onTap,
    this.eyebrow,
  });
  final String title;
  final String? action, eyebrow;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 25, bottom: 13),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow != null) ...[
          Text(
            eyebrow!,
            style: const TextStyle(fontSize: 11, color: ClubColors.muted),
          ),
          const SizedBox(height: 3),
        ],
        Row(
          children: [
            Container(
              width: 3,
              height: 18,
              decoration: BoxDecoration(
                color: ClubColors.orange,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            if (action != null && onTap != null)
              TextButton(
                onPressed: onTap,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  minimumSize: const Size(0, 36),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(action!, style: const TextStyle(fontSize: 12)),
                    const SizedBox(width: 3),
                    const Icon(Icons.arrow_back_rounded, size: 15),
                  ],
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class EmptyContent extends StatelessWidget {
  const EmptyContent({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.inbox_outlined,
    this.action,
    this.onAction,
  });
  final String title, message;
  final String? action;
  final IconData icon;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: ClubColors.surface,
      border: Border.all(color: ClubColors.line),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(13),
          decoration: const BoxDecoration(
            color: ClubColors.surfaceRaised,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: ClubColors.orange, size: 26),
        ),
        const SizedBox(height: 13),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 7),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
        ),
        if (action != null && onAction != null) ...[
          const SizedBox(height: 10),
          OutlinedButton(onPressed: onAction, child: Text(action!)),
        ],
      ],
    ),
  );
}

class ContentTag extends StatelessWidget {
  const ContentTag({
    super.key,
    required this.label,
    this.color,
    this.dark = false,
  });
  final String label;
  final Color? color;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final tone = color ?? ClubColors.orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: dark
            ? ClubColors.orange.withValues(alpha: .18)
            : tone.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: dark ? ClubColors.text : tone,
        ),
      ),
    );
  }
}

class SourceCard extends StatelessWidget {
  const SourceCard({super.key, required this.item});
  final ContentItem item;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 24),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: ClubColors.surfaceRaised,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.verified_outlined, size: 19, color: ClubColors.orange),
            SizedBox(width: 7),
            Expanded(
              child: Text(
                'مصدر المعلومات',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          item.sourceDate == null
              ? 'تاريخ النشر غير متاح'
              : 'تاريخ المحتوى: ${arabicDate(saudiTime(item.sourceDate!))}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (item.verifiedAt != null)
          Text(
            'آخر تحقق: ${arabicDate(saudiTime(item.verifiedAt!))}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (item.sourceUrl?.isNotEmpty ?? false)
          _SourceLink(label: sourceName(item.sourceUrl!), url: item.sourceUrl!)
        else
          const Text('لم يُرفق رابط مصدر لهذا المحتوى.'),
        for (final entry in item.details.entries)
          if (entry.key.endsWith('_source_url') &&
              entry.value is String &&
              (entry.value as String).isNotEmpty &&
              entry.value != item.sourceUrl)
            _SourceLink(
              url: entry.value as String,
              label: switch (entry.key) {
                'history_source_url' => 'مصدر التاريخ والنشأة',
                'stadium_source_url' => 'مصدر معلومات الملعب',
                'season_source_url' => 'مصدر توثيق الموسم',
                'image_source_url' => 'مصدر الصورة',
                _ => 'مصدر إضافي: ${sourceName(entry.value as String)}',
              },
            ),
      ],
    ),
  );
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({required this.label, required this.url});
  final String label, url;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => openContentUrl(context, url),
    borderRadius: BorderRadius.circular(9),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.open_in_new, size: 15),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    ),
  );
}

class TeamEmblem extends StatelessWidget {
  const TeamEmblem({super.key, required this.name, this.url, this.size = 42});
  final String name;
  final String? url;
  final double size;
  @override
  Widget build(BuildContext context) {
    final image = name.contains('الوشم') ? 'assets/images/club_logo.png' : url;
    return SizedBox(
      width: size,
      height: size,
      child: image?.isNotEmpty ?? false
          ? ClubImage(
              url: image,
              fit: BoxFit.contain,
              semanticLabel: 'شعار $name',
              fallbackIcon: Icons.shield_outlined,
            )
          : Icon(
              Icons.shield_outlined,
              size: size * .78,
              color: ClubColors.muted,
              semanticLabel: 'شعار $name غير متاح',
            ),
    );
  }
}

String sourceName(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  if (host == 'alwashmclub.sa' || host.endsWith('.alwashmclub.sa')) {
    return 'موقع نادي الوشم';
  }
  if (host == 'saff.com.sa' || host.endsWith('.saff.com.sa')) {
    return 'الاتحاد السعودي لكرة القدم';
  }
  if (host == 'x.com' || host == 'twitter.com') {
    return 'منشور على X';
  }
  if (host.endsWith('instagram.com')) {
    return 'منشور Instagram';
  }
  return host.isEmpty ? 'فتح المصدر' : host;
}

Future<void> openContentUrl(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !{'https', 'http', 'mailto', 'tel'}.contains(uri.scheme)) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('هذا الرابط غير متاح للفتح.')),
      );
    }
    return;
  }
  try {
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح الرابط على هذا الجهاز.')),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح الرابط. حاول مرة أخرى.')),
      );
    }
  }
}

const _months = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];
String arabicDate(DateTime date) =>
    '${date.day} ${_months[date.month - 1]} ${date.year}';
String saudiMatchDate(DateTime kickoff) {
  final saudi = saudiTime(kickoff);
  final hour = saudi.hour % 12 == 0 ? 12 : saudi.hour % 12;
  final minute = saudi.minute.toString().padLeft(2, '0');
  return '${arabicDate(saudi)} · $hour:$minute ${saudi.hour < 12 ? 'ص' : 'م'}';
}

bool isArchived(ContentItem item) =>
    item.sourceDate != null &&
    DateTime.now().difference(item.sourceDate!).inDays > 180;
DateTime? latestContentUpdate(ContentRepository repository) {
  final times = repository.items
      .where((item) => item.published && item.verifiedAt != null)
      .map((item) => item.verifiedAt!)
      .toList();
  times.sort((a, b) => b.compareTo(a));
  return times.isEmpty ? null : times.first;
}
