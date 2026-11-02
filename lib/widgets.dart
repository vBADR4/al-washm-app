import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data.dart';

/// A single image surface for bundled, uploaded, and remote club media.
class ClubImage extends StatelessWidget {
  const ClubImage({
    super.key,
    required this.url,
    this.height,
    this.width,
    this.fit = BoxFit.cover,
    this.semanticLabel,
  });

  final String? url;
  final double? height;
  final double? width;
  final BoxFit fit;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final source = url?.trim() ?? '';
    Widget fallback() => Container(
      height: height,
      width: width ?? double.infinity,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(
        Icons.photo_outlined,
        size: 34,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        semanticLabel: 'الصورة غير متاحة',
      ),
    );
    if (source.isEmpty) return fallback();
    Widget error(BuildContext context, Object error, StackTrace? stack) =>
        fallback();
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
    final uri = Uri.tryParse(source);
    if (uri?.scheme != 'https') return fallback();
    return Image.network(
      source,
      height: height,
      width: width ?? double.infinity,
      fit: fit,
      semanticLabel: semanticLabel,
      errorBuilder: error,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Container(
          height: height,
          width: width ?? double.infinity,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          alignment: Alignment.center,
          child: const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading({
    super.key,
    required this.title,
    this.action,
    this.onTap,
  });

  final String title;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(top: 24, bottom: 12),
    child: Row(
      children: [
        Container(
          height: 22,
          width: 4,
          margin: const EdgeInsetsDirectional.only(end: 9),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondary,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (action != null && onTap != null)
          TextButton(onPressed: onTap, child: Text(action!)),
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

  final String title;
  final String message;
  final IconData icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      border: Border.all(color: Theme.of(context).dividerColor),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 38, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (action != null && onAction != null) ...[
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onAction, child: Text(action!)),
        ],
      ],
    ),
  );
}

class ContentTag extends StatelessWidget {
  const ContentTag({super.key, required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tone = color ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: tone),
      ),
    );
  }
}

class SourceCard extends StatelessWidget {
  const SourceCard({super.key, required this.item});

  final ContentItem item;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: 24),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'مصدر المعلومات',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            item.sourceDate == null
                ? 'تاريخ النشر غير متاح'
                : 'تاريخ المحتوى: ${arabicDate(saudiTime(item.sourceDate!))}',
          ),
          if (item.verifiedAt != null) ...[
            const SizedBox(height: 4),
            Text('آخر تحقق: ${arabicDate(saudiTime(item.verifiedAt!))}'),
          ],
          if (item.sourceUrl?.isNotEmpty ?? false)
            TextButton.icon(
              onPressed: () => openContentUrl(context, item.sourceUrl!),
              icon: const Icon(Icons.open_in_new, size: 17),
              label: Text(sourceName(item.sourceUrl!)),
            )
          else ...[
            const SizedBox(height: 8),
            const Text('لم يُرفق رابط مصدر لهذا المحتوى.'),
          ],
          for (final entry in item.details.entries)
            if (entry.key.endsWith('_source_url') &&
                entry.value is String &&
                (entry.value as String).isNotEmpty &&
                entry.value != item.sourceUrl)
              TextButton.icon(
                onPressed: () => openContentUrl(context, entry.value as String),
                icon: const Icon(Icons.open_in_new, size: 17),
                label: Text(switch (entry.key) {
                  'history_source_url' => 'مصدر التاريخ والنشأة',
                  'stadium_source_url' => 'مصدر معلومات الملعب',
                  'season_source_url' => 'مصدر توثيق الموسم',
                  _ => 'مصدر إضافي: ${sourceName(entry.value as String)}',
                }),
              ),
        ],
      ),
    ),
  );
}

String sourceName(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  if (host == 'alwashmclub.sa' || host.endsWith('.alwashmclub.sa')) {
    return 'موقع نادي الوشم';
  }
  if (host == 'saff.com.sa' || host.endsWith('.saff.com.sa')) {
    return 'الاتحاد السعودي لكرة القدم';
  }
  return host.isEmpty ? 'فتح المصدر' : host;
}

Future<void> openContentUrl(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  const allowedSchemes = {'https', 'http', 'mailto', 'tel'};
  if (uri == null || !allowedSchemes.contains(uri.scheme)) {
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

/// The Saudi timezone is UTC+03:00 year round; never use the device timezone.
String saudiMatchDate(DateTime kickoff) {
  final saudi = kickoff.toUtc().add(const Duration(hours: 3));
  final hour = saudi.hour % 12 == 0 ? 12 : saudi.hour % 12;
  final minute = saudi.minute.toString().padLeft(2, '0');
  final period = saudi.hour < 12 ? 'ص' : 'م';
  return '${arabicDate(saudi)} · $hour:$minute $period';
}

bool isArchived(ContentItem item) =>
    item.sourceDate != null &&
    DateTime.now().difference(item.sourceDate!).inDays > 180;
