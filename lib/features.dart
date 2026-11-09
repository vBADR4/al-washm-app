import 'dart:convert';

import 'package:add_2_calendar/add_2_calendar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import 'data.dart';

bool canAddMatchToCalendar(ContentItem item, {DateTime? now}) =>
    item.kind == 'match' &&
    item.value('status') == 'scheduled' &&
    item.kickoff != null &&
    item.kickoff!.isAfter(now ?? DateTime.now()) &&
    item.verifiedAt != null &&
    item.sourceUrl?.startsWith('https://') == true;

String buildShareText(ContentItem item) {
  final lines = <String>[item.title];
  if (item.kind == 'match') {
    if (item.value('status') == 'finished' &&
        item.details['home_score'] is int &&
        item.details['away_score'] is int) {
      lines.add(
        '${item.value('home')}: ${item.value('home_score')} | ${item.value('away')}: ${item.value('away_score')}',
      );
    }
    if (item.kickoff != null) {
      lines.add(dateLabel(item.kickoff, withTime: true));
    }
    if (item.value('competition').isNotEmpty) {
      lines.add(item.value('competition'));
    }
    if (item.value('venue').isNotEmpty) lines.add(item.value('venue'));
  } else if (item.body.isNotEmpty) {
    lines.add(
      item.body.length > 800 ? '${item.body.substring(0, 800)}…' : item.body,
    );
  }
  if (item.sourceUrl?.isNotEmpty ?? false) lines.add(item.sourceUrl!);
  return lines.join('\n');
}

Rect? _shareOrigin(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
}

Future<void> shareContent(BuildContext context, ContentItem item) async {
  final text = buildShareText(item);
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        title: item.title,
        subject: item.title,
        sharePositionOrigin: _shareOrigin(context),
      ),
    );
  } catch (_) {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذرت نافذة المشاركة؛ نُسخ النص لتشاركه.'),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذرت المشاركة. حاول مرة أخرى.')),
        );
      }
    }
  }
}

String _calendarEscape(String text) => text
    .replaceAll('\\', '\\\\')
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll('\n', r'\n')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,');
String _icalDate(DateTime date) =>
    '${date.toUtc().toIso8601String().substring(0, 19).replaceAll('-', '').replaceAll(':', '')}Z';
String _foldIcal(String line) {
  final parts = <String>[];
  var current = '';
  var bytes = 0;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final size = utf8.encode(char).length;
    if (bytes + size > 75) {
      parts.add(current);
      current = ' ';
      bytes = 1;
    }
    current += char;
    bytes += size;
  }
  parts.add(current);
  return parts.join('\r\n');
}

/// The two-hour calendar slot is editable; it is not a claimed final whistle.
String buildMatchIcs(ContentItem item, {DateTime? now}) {
  if (!canAddMatchToCalendar(item, now: now)) {
    throw StateError('الإضافة للتقويم متاحة لموعد قادم مؤكّد فقط.');
  }
  final start = item.kickoff!.toUtc();
  final description =
      '${buildShareText(item)}\nمدة السجل ساعتان قابلة للتعديل في التقويم.';
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Alwashm Fans//Matches//AR',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'BEGIN:VEVENT',
    'UID:${base64Url.encode(utf8.encode(item.id)).replaceAll('=', '')}@alwashm.fans',
    'DTSTAMP:${_icalDate(now ?? DateTime.now())}',
    'DTSTART:${_icalDate(start)}',
    'DTEND:${_icalDate(start.add(const Duration(hours: 2)))}',
    'SUMMARY:${_calendarEscape(item.title)}',
    'DESCRIPTION:${_calendarEscape(description)}',
    'LOCATION:${_calendarEscape(item.value('venue'))}',
    if (item.sourceUrl != null) 'URL:${item.sourceUrl}',
    'BEGIN:VALARM',
    'TRIGGER:-PT1H',
    'ACTION:DISPLAY',
    'DESCRIPTION:${_calendarEscape('تذكير: ${item.title}')}',
    'END:VALARM',
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  return '${lines.map(_foldIcal).join('\r\n')}\r\n';
}

Future<void> _shareCalendar(BuildContext context, ContentItem item) async {
  final data = buildMatchIcs(item);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(utf8.encode(data), mimeType: 'text/calendar')],
      fileNameOverrides: ['alwashm-match.ics'],
      title: 'إضافة ${item.title} للتقويم',
      sharePositionOrigin: _shareOrigin(context),
    ),
  );
}

Future<void> addMatchToCalendar(BuildContext context, ContentItem item) async {
  if (!canAddMatchToCalendar(item)) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('الإضافة للتقويم متاحة لموعد قادم مؤكّد فقط.'),
      ),
    );
    return;
  }
  try {
    if (kIsWeb ||
        ![
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform)) {
      await _shareCalendar(context, item);
      return;
    }
    final opened = await Add2Calendar.addEvent2Cal(
      Event(
        title: item.title,
        description:
            '${buildShareText(item)}\nراجع التذكير واحفظ الموعد من تطبيق التقويم.',
        location: item.value('venue'),
        startDate: item.kickoff!,
        endDate: item.kickoff!.add(const Duration(hours: 2)),
        iosParams: IOSParams(
          reminder: const Duration(hours: 1),
          url: item.sourceUrl,
        ),
      ),
    );
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('لم يتم تأكيد الإضافة إلى التقويم.'),
          action: SnackBarAction(
            label: 'ملف التقويم',
            onPressed: () async {
              try {
                await _shareCalendar(context, item);
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تعذر إنشاء ملف التقويم.')),
                  );
                }
              }
            },
          ),
        ),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('تعذر فتح التقويم على هذا الجهاز.'),
          action: SnackBarAction(
            label: 'ملف التقويم',
            onPressed: () async {
              try {
                await _shareCalendar(context, item);
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تعذر إنشاء ملف التقويم.')),
                  );
                }
              }
            },
          ),
        ),
      );
    }
  }
}
