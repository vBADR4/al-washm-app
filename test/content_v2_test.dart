import 'dart:convert';

import 'package:alwashm_app/data.dart';
import 'package:alwashm_app/features.dart';
import 'package:alwashm_app/standings_editor.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ContentItem fixture({String status = 'scheduled', int? home, int? away}) =>
    ContentItem(
      id: 'calendar-test',
      kind: 'match',
      title: 'الوشم × الهدى',
      published: true,
      sourceUrl: 'https://www.saff.com.sa/team.php?id=24',
      verifiedAt: DateTime.utc(2026, 11, 2),
      details: {
        'home': 'الوشم',
        'away': 'الهدى',
        'status': status,
        'home_score': home,
        'away_score': away,
        'kickoff': '2026-11-03T15:15:00+03:00',
        'venue': 'ملعب الوشم، شقراء',
        'competition': 'دوري الدرجة الثانية',
      },
    );
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 11, 2, 8);
  test(
    'unreadable local edits show a local error and retain a recovery copy',
    () async {
      const broken = '{"overrides":bad-json}';
      SharedPreferences.setMockInitialValues({'alwashm_local_v2': broken});
      final preferences = await SharedPreferences.getInstance();
      final repo = ContentRepository(preferences: preferences);
      await repo.initialize();
      expect(repo.items, isNotEmpty);
      expect(repo.offline, isFalse);
      expect(repo.notice, contains('التعديلات المحلية'));
      expect(
        preferences.getString('alwashm_local_v2_unreadable_backup'),
        broken,
      );
      repo.dispose();
    },
  );
  test('calendar accepts only sourced future scheduled fixtures', () {
    expect(canAddMatchToCalendar(fixture(), now: now), isTrue);
    for (final status in [
      'postponed',
      'unconfirmed',
      'cancelled',
      'finished',
    ]) {
      expect(canAddMatchToCalendar(fixture(status: status), now: now), isFalse);
      expect(
        () => buildMatchIcs(fixture(status: status), now: now),
        throwsStateError,
      );
    }
    expect(
      canAddMatchToCalendar(fixture(), now: DateTime.utc(2026, 11, 4)),
      isFalse,
    );
    expect(
      canAddMatchToCalendar(
        const ContentItem(id: 'no-proof', kind: 'match', title: 'اختبار'),
        now: now,
      ),
      isFalse,
    );
  });
  test('calendar exports correct absolute Saudi time and reminder without claiming a result', () {
    final ics = buildMatchIcs(fixture(), now: now);
    expect(ics, contains('DTSTART:20261103T121500Z'));
    expect(ics, contains('DTEND:20261103T141500Z'));
    expect(ics, contains('TRIGGER:-PT1H'));
    expect(ics, contains(r'ملعب الوشم\، شقراء'.replaceAll(r'\،', '،')));
    for (final line in ics.split('\r\n')) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
    }
    expect(ics, endsWith('END:VCALENDAR\r\n'));
  });
  test('sharing does not invent zero scores for a missing result', () {
    final pending = buildShareText(fixture());
    expect(pending, contains('15:15'));
    expect(pending, contains('بتوقيت السعودية'));
    expect(pending, isNot(contains('الوشم: 0')));
    final finished = buildShareText(
      fixture(status: 'finished', home: 0, away: 0),
    );
    expect(finished, contains('الوشم: 0 | الهدى: 0'));
  });
  test('standings validation covers collapsed rows and permits documented points deductions', () {
    final row = <String, dynamic>{
      'team': 'فريق اختبار',
      'position': 1,
      'played': 1,
      'won': 0,
      'drawn': 0,
      'lost': 1,
      'goals_for': 0,
      'goals_against': 2,
      'goal_difference': -2,
      'points': -3,
    };
    expect(validateStandingRows([row], published: true), isNull);
    expect(
      validateStandingRows([
        {...row, 'played': null},
      ], published: true),
      isNotNull,
    );
    expect(validateStandingRows([row, row], published: true), isNotNull);
    expect(validateStandingRows([], published: true), isNotNull);
    expect(validateStandingRows([], published: false), isNull);
  });
  test('legacy local snapshots gain new imports while preserving edits and deletions', () async {
    final legacy = (jsonDecode(
      await rootBundle.loadString('assets/data/legacy_v1.json'),
    ) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final oldMatch = legacy.firstWhere(
      (e) => e['id'] == 'match-20261103-alwashm-alhuda',
    );
    oldMatch['title'] = 'تعديل مسؤول محلي محفوظ';
    legacy.removeWhere((e) => e['id'] == 'achievement-youth-football-2022');
    legacy.add(
      const ContentItem(
        id: 'private-local-draft',
        kind: 'news',
        title: 'مسودة اختبار محلية',
      ).toJson(),
    );
    SharedPreferences.setMockInitialValues({
      'alwashm_local_v1': jsonEncode(legacy),
    });
    final repo = ContentRepository(
      preferences: await SharedPreferences.getInstance(),
    );
    await repo.initialize();
    expect(
      repo
          .ofKind('match')
          .where((e) => e.value('season') == '2026–2027')
          .length,
      30,
    );
    expect(
      repo.items.where((e) => e.title == 'تعديل مسؤول محلي محفوظ').length,
      1,
    );
    expect(
      repo.items.firstWhere((e) => e.title == 'تعديل مسؤول محلي محفوظ').id,
      startsWith('saff-'),
    );
    expect(
      repo.items.any((e) => e.id == 'achievement-youth-football-2022'),
      isFalse,
    );
    expect(
      repo.ofKind('news').any((e) => e.id == 'private-local-draft'),
      isFalse,
    );
    repo.enableLocalEditor();
    expect(
      repo
          .ofKind('news', includeDrafts: true)
          .any((e) => e.id == 'private-local-draft'),
      isTrue,
    );
    await repo.resetLocal();
    expect(
      repo.items.any((e) => e.id == 'achievement-youth-football-2022'),
      isTrue,
    );
    expect(repo.items.any((e) => e.id == 'private-local-draft'), isFalse);
    repo.dispose();
  });
}
