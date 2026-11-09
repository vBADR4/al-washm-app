import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { test } from 'node:test';
import { buildPayload, candidateForPlusEvent, decodeSource, findFixture, parseDetails, parsePlusEvent,
  parsePlusTeam, readPlusEvent, PLUS_TEAM_ID, PLUS_TEAM_URL, SourceLayoutError } from './parser.mjs';

const candidate = { id: 'saff-36661', details: { source_match_id: '36661', home_id: '24', away_id: '48', kickoff: '2026-11-08T15:15:00+03:00' } };
const eventId = 'test-event';
const plus = (status, fields = {}) => `<script>self.__next_f.push(${JSON.stringify([1, JSON.stringify({ event: { id: eventId, typeId: 'match', startTime: candidate.details.kickoff, status, fields } })])})</script>`;
const row = `<tr><td id="fixture_td_1_36661">15:15</td><td id="fixture_td_2_36661"><a href="team.php?id=24">الوشم</a></td><td id="fixture_td_3_36661">1 - 0</td><td id="fixture_td_4_36661"><a href="team.php?id=48">اللواء</a></td></tr>`;

test('fixture identity is checked against the existing official match', () => {
  const fixture = findFixture(row, candidate, 'https://www.saff.com.sa/team.php?id=24');
  assert.deepEqual(fixture.score, [1, 0]);
  assert.throws(() => findFixture(row, { ...candidate, details: { home_id: '99' } }, 'https://www.saff.com.sa/'), /identity differs/);
});
test('a score or passed kickoff alone never produces live status', () => {
  const fixture = findFixture(row, candidate, 'https://www.saff.com.sa/team.php?id=24');
  const result = buildPayload(fixture, { score: null, events: [] }, null, new Date().toISOString());
  assert.equal(result.status, 'unconfirmed'); assert.equal(result.home_score, null);
});
test('official event enum controls phase; only published clock fields are used', () => {
  const live = parsePlusEvent(plus('EVENT_STATUS_LIVE', { match_minute: '45+2' }), eventId, candidate.details.kickoff);
  assert.equal(live.status, 'live'); assert.equal(live.minute, '45+2');
  assert.equal(parsePlusEvent(plus('EVENT_STATUS_LIVE', { match_minute: '37:12' }), eventId).minute, '37:12');
  const absent = parsePlusEvent(plus('EVENT_STATUS_LIVE'), eventId);
  assert.equal(absent.minute, null);
  const finished = parsePlusEvent(plus('EVENT_STATUS_FINISHED'), eventId);
  assert.equal(finished.status, 'finished'); assert.equal(finished.minute, null);
  assert.throws(() => parsePlusEvent(plus('EVENT_STATUS_LIVE'), eventId, '2026-11-09T15:15:00+03:00'), /dates disagree/);
});
test('goal icons give team, scorer and published minute without counting cards', () => {
  const fixture = findFixture(row, candidate, 'https://www.saff.com.sa/team.php?id=24');
  const html = '<table><tr><td>(1)</td><td>(0)</td></tr><tr><td><img src="images/goal.gif">(21) اللاعب أ<br><img src="images/yellow.gif">(24) لاعب ب</td><td></td></tr></table>';
  const detail = parseDetails(html, fixture);
  assert.equal(detail.events.length, 1); assert.equal(detail.events[0].team_id, '24');
  assert.equal(detail.events[0].player, 'اللاعب أ'); assert.equal(detail.events[0].minute, '21');
  const payload = buildPayload(fixture, detail, { status: 'live', sourceStatus: 'EVENT_STATUS_LIVE' }, new Date().toISOString());
  assert.equal(payload.source_evidence.status, 'EVENT_STATUS_LIVE');
  assert.throws(() => buildPayload(fixture, { score: [2, 0], events: [] }, null, new Date().toISOString()), /disagree/);
});
test('CP1256 decoding stays bounded and matches every reference byte', () => {
  const bytes = Uint8Array.from({ length: 256 }, (_, i) => i);
  assert.equal(decodeSource(bytes, 'text/html; charset=windows-1256'), new TextDecoder('windows-1256').decode(bytes));
});
const literalPage = (serializedPage) => `<script>self.__next_f.push(${JSON.stringify([1, JSON.stringify({ serializedPage })])})</script>`;
function teamPage(status = 'RAIL_CARD_STATUS_SCHEDULED', items = null) {
  return literalPage({ entity: { id: PLUS_TEAM_ID, typeId: 'team' }, components: [{ type: 'rail', rail: { source: {
    type: 'event', materialized: true,
    request: { filter: `status:(EVENT_STATUS_STARTED or EVENT_STATUS_SCHEDULED) and fields.home_team.id:${PLUS_TEAM_ID}` },
    materializedResponse: { items: items ?? [{ id: 'example', typeId: 'match', status, time: candidate.details.kickoff, url: '/ar/event/match/example' }] },
  } } }] });
}
test('no current match requires verified identity and a complete official live rail', () => {
  assert.equal(parsePlusTeam(teamPage()).live.length, 0);
  assert.equal(parsePlusTeam(teamPage(undefined, [])).live.length, 0);
  assert.equal(parsePlusTeam(teamPage('RAIL_CARD_STATUS_STARTED')).live.length, 1);
  assert.throws(() => parsePlusTeam('<html>maintenance</html>'), SourceLayoutError);
  assert.throws(() => parsePlusTeam(teamPage().replaceAll(PLUS_TEAM_ID, 'wrong-team')), SourceLayoutError);
  assert.throws(() => parsePlusTeam(teamPage('UNKNOWN_STATUS')), SourceLayoutError);
});
test('SAFF+ direct score and binding never borrow another event or invent a clock', () => {
  const event = { id: 'example', typeId: 'match', status: 'EVENT_STATUS_STARTED', startTime: candidate.details.kickoff,
    fields: { home_team: { id: PLUS_TEAM_ID }, away_team: { id: 'opponent' }, home_score: 0, away_score: 0 } };
  const html = `<script>self.__next_f.push(${JSON.stringify([1, JSON.stringify({ event })])})</script>`;
  const actual = readPlusEvent(html, 'example');
  assert.deepEqual(actual.score, [0, 0]); assert.equal(actual.minute, null);
  assert.equal(candidateForPlusEvent([candidate], actual), candidate);
  assert.throws(() => candidateForPlusEvent([], actual), SourceLayoutError);
  assert.throws(() => readPlusEvent(html, 'different-event'), SourceLayoutError);
});
const cache = new URL('../../../imported/saff-live/', import.meta.url);
test('real Alwashm vs Lewaa source gives 5–1 and six official goal events', { skip: !existsSync(new URL('results_fresh.html', cache)) }, () => {
  const html = readFileSync(new URL('calendar.html', cache), 'utf8');
  const fixture = findFixture(html, candidate, 'https://www.saff.com.sa/calendar.php?calendar_date=2026-11-08');
  assert.ok(fixture); assert.ok(fixture.streamUrl); assert.ok(fixture.detailUrl);
  const phase = parsePlusEvent(readFileSync(new URL('plus.html', cache), 'utf8'), fixture.streamUrl.split('/').at(-1), fixture.kickoff);
  const details = parseDetails(readFileSync(new URL('detail36661.html', cache), 'utf8'), fixture);
  const result = buildPayload(fixture, details, phase, new Date().toISOString());
  assert.equal(result.status, 'finished'); assert.equal(result.home_score, 5); assert.equal(result.away_score, 1);
  assert.equal(result.live_events.length, 6);
  assert.equal(result.live_events.filter(x => x.player === 'عبدالرحمن العلوي').length, 3);
});
test('provided SAFF+ first-team page confirms no active match and exposes the final direct score', {
  skip: !existsSync(new URL('team_plus.html', cache)) || !existsSync(new URL('plus_fresh.html', cache)),
}, () => {
  const discovery = parsePlusTeam(readFileSync(new URL('team_plus.html', cache), 'utf8'));
  assert.equal(discovery.sourceUrl, PLUS_TEAM_URL); assert.equal(discovery.live.length, 0);
  assert.ok(discovery.upcoming.some(item => item.id === 'OT3R-hYCXBJadWN6f9C_g'));
  const event = readPlusEvent(readFileSync(new URL('plus_fresh.html', cache), 'utf8'), 'KqxsK4SVUiptVtmfwgyhG');
  assert.equal(event.status, 'finished'); assert.deepEqual(event.score, [5, 1]); assert.equal(event.minute, null);
  assert.equal(event.publishedFields.includes('home_score'), true);
  assert.equal(event.publishedFields.some(key => /minute|clock|events|scorers/.test(key)), false);
});
