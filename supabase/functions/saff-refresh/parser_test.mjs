import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { test } from 'node:test';
import { compactSource, decodeSource, discoverSeason, parseCurrent } from './parser.mjs';

const options = {
  competitionId: '417', season: '2026–2027', competition: 'دوري الدرجة الثانية',
  verifiedAt: '2026-11-08T12:00:00Z', expectedMatches: 2, expectedTeams: 2,
};
function fixture(id, date, score, state = '', away = '13') {
  return `<a href="calendar.php?calendar_date=${date}">الموعد</a><table><tr>
    <td id="fixture_td_1_${id}">15:00</td>
    <td id="fixture_td_2_${id}"><a href="team.php?id=24">الوشم</a></td>
    <td id="fixture_td_3_${id}">${score}</td>
    <td id="fixture_td_4_${id}"><a href="team.php?id=${away}">الشرق</a></td>
    <td id="fixture_td_5_${id}">ملعب الوشم ${state}</td>
    <td id="fixture_td_6_${id}">الجولة: 4</td></tr></table>`;
}
function standings(points = '4') {
  return `<div id="standing"><p>المجموعة (2)</p><table>
    <tr><td></td><td>1</td><td><img src="uploadcenter/logo.png"></td><td><a href="team.php?id=24">الوشم</a></td>
    <td>4</td><td>1</td><td>1</td><td>2</td><td>4</td><td>5</td><td>-1</td><td>${points}</td></tr>
    <tr><td></td><td>2</td><td><img src="uploadcenter/other.png"></td><td><a href="team.php?id=13">الشرق</a></td>
    <td>4</td><td>0</td><td>2</td><td>2</td><td>2</td><td>3</td><td>-1</td><td>2</td></tr>
    </table></div>`;
}
const html = () => fixture('1', '2026-11-07', '2 - 1') + fixture('2', '2026-11-09', '-') + standings();
const match = (payload, id = 'saff-1') => payload.records.find((row) => row.id === id);

test('recognizes latest official season without trusting option order', () => {
  assert.deepEqual(discoverSeason('<p style="font-size:22pt">دوري الدرجة الثانية</p><select><option value="417">2026-2027</option><option value="335">2025-2026</option></select>'), {
    competitionId: '417', season: '2026–2027', competition: 'دوري الدرجة الثانية',
  });
});
test('imports only desktop fixtures, honest future scores and published standings', () => {
  const payload = parseCurrent(html() + '<td id="fixture2_td_1_1">mobile duplicate</td>', options);
  assert.equal(payload.records.length, 3);
  assert.equal(match(payload).details.home_score, 2);
  assert.equal(match(payload).details.status, 'finished');
  assert.equal(match(payload, 'saff-2').details.home_score, null);
  assert.equal(match(payload, 'saff-2').details.status, 'scheduled');
  assert.equal(match(payload).details.kickoff, '2026-11-07T15:00:00+03:00');
  assert.equal(match(payload).details.editor_modified, false);
});
test('same-day numerical score requires explicit completion evidence', () => {
  const source = fixture('1', '2026-11-08', '1 - 1') + fixture('2', '2026-11-09', '-') + standings();
  const partial = match(parseCurrent(source, options));
  assert.equal(partial.details.status, 'unconfirmed');
  assert.equal(partial.details.home_score, null);
  const complete = match(parseCurrent(source.replace('ملعب الوشم ', 'ملعب الوشم انتهت'), options));
  assert.equal(complete.details.status, 'finished');
  assert.equal(complete.details.completion_evidence, 'explicit_ended');
});
test('postponed or cancelled fixtures never gain numerical results', () => {
  for (const [arabic, expected] of [['مؤجلة', 'postponed'], ['ملغاة', 'cancelled']]) {
    const source = fixture('1', '2026-11-07', '0 - 0', arabic) + fixture('2', '2026-11-09', '-') + standings();
    const result = match(parseCurrent(source, options));
    assert.equal(result.details.status, expected);
    assert.equal(result.details.home_score, null);
    assert.equal(result.details.away_score, null);
  }
});
test('points note remains separate; published points are not subtracted twice', () => {
  const source = fixture('1', '2026-11-07', '2 - 1') + fixture('2', '2026-11-09', '-') + standings('27 -3');
  const row = parseCurrent(source, options).records.at(-1).details.rows[0];
  assert.equal(row.points, 27);
  assert.equal(row.points_note, '-3');
});
test('partial or duplicate source fails before database writes', () => {
  assert.throws(() => parseCurrent(fixture('1', '2026-11-07', '2 - 1') + standings(), options), /Incomplete official schedule/);
  assert.throws(() => parseCurrent(html() + fixture('1', '2026-11-07', '2 - 1'), options), /Duplicate fixture cell/);
  assert.throws(() => parseCurrent(html().replace('id="standing"', 'id="unavailable"'), options), /Missing official standings/);
  assert.throws(() => parseCurrent(html().replaceAll('team.php?id=13', 'team.php?id=24'), options), /Incomplete or inconsistent/);
});
test('Windows-1256 HTTP declaration overrides misleading UTF-8 meta', () => {
  assert.equal(decodeSource(new Uint8Array([199, 225, 230, 212, 227]), 'text/html; charset=windows-1256'), 'الوشم');
  assert.equal(decodeSource(new TextEncoder().encode('الوشم'), 'text/html; charset=UTF-8'), 'الوشم');
  assert.throws(() => decodeSource(new Uint8Array([199, 225]), 'text/html; charset=UTF-8'));
  assert.throws(() => decodeSource(new Uint8Array(), 'text/html; charset=unknown'), /Unsupported/);
  const everyByte = Uint8Array.from({ length: 256 }, (_, index) => index);
  assert.equal(decodeSource(everyByte, 'text/html; charset=windows-1256'), new TextDecoder('windows-1256').decode(everyByte));
});
test('does not execute or import scripts and decodes numeric/HTML entities', () => {
  const source = html().replace('>الوشم</a>', '>&#1575;لوشم&nbsp;</a>') + '<script>if (a < b) { malicious("x"); }</script>';
  assert.equal(match(parseCurrent(source, options)).details.home, 'الوشم');
});

const cacheUrl = new URL('../../../imported/saff/4190e16831de76cad951.html', import.meta.url);
// Fixtures are optional here: raw third-party pages are deliberately gitignored.
// On the source workstation, compare all current rows against Python's snapshot.
test('cached official page matches every current Python snapshot record', { skip: !existsSync(cacheUrl) }, () => {
  const source = readFileSync(cacheUrl, 'utf8');
  assert.ok(compactSource(source).length < source.length / 10, 'Edge DOM retains less than 10% of championship HTML');
  const metadata = JSON.parse(readFileSync(new URL('../../../imported/saff/4190e16831de76cad951.json', import.meta.url), 'utf8'));
  const parsed = parseCurrent(source, { ...discoverSeason(source), verifiedAt: metadata.fetched_at });
  const snapshot = JSON.parse(readFileSync(new URL('../../../assets/data/football.json', import.meta.url), 'utf8'));
  assert.equal(parsed.records.length, 31);
  for (const fresh of parsed.records) {
    const previous = snapshot.find((row) => row.id === fresh.id);
    assert.ok(previous, fresh.id);
    assert.equal(fresh.title, previous.title);
    if (fresh.kind === 'match') {
      for (const key of ['source_match_id', 'home', 'away', 'home_id', 'away_id', 'competition', 'competition_id', 'season', 'round', 'round_label', 'date', 'kickoff', 'venue', 'venue_confirmed', 'status', 'home_score', 'away_score', 'source_status', 'completion_evidence']) {
        assert.deepEqual(fresh.details[key], previous.details[key], `${fresh.id} ${key}`);
      }
      for (const key of ['home', 'away']) assert.equal(fresh.details[`${key}_logo`], previous.details[`${key}_logo_source`]);
    } else {
      assert.equal(fresh.details.rows.length, previous.details.rows.length);
      fresh.details.rows.forEach((row, index) => {
        for (const key of ['position', 'team', 'team_id', 'played', 'won', 'drawn', 'lost', 'goals_for', 'goals_against', 'goal_difference', 'points', 'points_note']) {
          assert.deepEqual(row[key], previous.details.rows[index][key], `${row.team} ${key}`);
        }
        assert.equal(row.logo, previous.details.rows[index].logo_source);
      });
    }
  }
});
