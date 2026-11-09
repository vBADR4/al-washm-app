import assert from 'node:assert/strict';
import { after, test } from 'node:test';
import { PLUS_TEAM_ID, PLUS_TEAM_URL } from './parser.mjs';

const originalFetch = globalThis.fetch, originalDeno = globalThis.Deno;
const environment = { SUPABASE_URL: 'https://test-project.supabase.co', SUPABASE_SERVICE_ROLE_KEY: 'test-server-key',
  SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: 'test-publishable-key' }) };
globalThis.Deno = { env: { get: key => environment[key] }, serve: () => {} };
const { handler } = await import('./index.ts');
after(() => { globalThis.fetch = originalFetch; globalThis.Deno = originalDeno; });
const page = items => `<script>self.__next_f.push(${JSON.stringify([1, JSON.stringify({ serializedPage: {
  entity: { id: PLUS_TEAM_ID, typeId: 'team' }, components: [{ type: 'rail', rail: { source: {
    type: 'event', materialized: true, request: { filter: `status:EVENT_STATUS_STARTED and fields.home_team.id:${PLUS_TEAM_ID}` },
    materializedResponse: { items },
  } } }],
} })])})</script>`;
function setup({ source = page([]), status = 200, claimed = true, health = {}, candidates = [], routes = {} } = {}) {
  const completed = []; completed.applied = [];
  globalThis.fetch = async (address, options = {}) => {
    const url = new URL(address);
    if (routes[url.href]) return new Response(routes[url.href], { headers: { 'Content-Type': 'text/html; charset=utf-8' } });
    if (url.href === PLUS_TEAM_URL) return new Response(source, { status, headers: { 'Content-Type': 'text/html', ...(status === 429 ? { 'Retry-After': '120' } : {}) } });
    const rpc = url.pathname.split('/').at(-1);
    if (rpc === 'claim_saff_live') return Response.json(claimed);
    if (rpc === 'saff_live_health') return Response.json(health);
    if (rpc === 'saff_live_candidates') return Response.json(candidates);
    if (rpc === 'apply_saff_live') { completed.applied.push(JSON.parse(options.body).payload); return Response.json({ status: 'updated', match_id: 'saff-36661' }); }
    if (rpc === 'complete_saff_live_check') { completed.push(JSON.parse(options.body).payload); return Response.json({ status: 'saved' }); }
    throw new Error(`Unexpected test address ${url.pathname}`);
  };
  return completed;
}
const request = () => new Request('https://test-project.supabase.co/functions/v1/saff-live', {
  method: 'POST', headers: { apikey: 'test-publishable-key' }, body: '{}',
});
test('confirmed empty SAFF+ rail produces none with a real source check time', async () => {
  const completed = setup();
  const response = await handler(request()); const data = await response.json();
  assert.equal(response.status, 200); assert.equal(data.status, 'none'); assert.ok(data.checked_at);
  assert.equal(completed[0].status, 'none'); assert.equal(data.follow_url, PLUS_TEAM_URL);
});
test('a source fetch failure is error, never a confirmed absence', async () => {
  const completed = setup({ source: 'temporarily unavailable', status: 503 });
  const response = await handler(request()); const data = await response.json();
  assert.equal(response.status, 502); assert.equal(data.status, 'error');
  assert.equal(completed[0].status, 'error');
});
test('unknown layout exposes the SAFF+ fallback without claiming no match', async () => {
  const completed = setup({ source: '<html>new layout</html>' });
  const response = await handler(request()); const data = await response.json();
  assert.equal(data.status, 'unsupported'); assert.equal(completed[0].status, 'unsupported'); assert.ok(data.follow_url);
});
test('cached failed health remains failed and keeps its previous timestamp', async () => {
  setup({ claimed: false, health: { last_known_status: 'error', last_checked_at: '2026-11-08T12:00:00Z' } });
  const response = await handler(request()); const data = await response.json();
  assert.equal(data.status, 'cached'); assert.equal(data.last_known_status, 'error'); assert.equal(data.checked_at, '2026-11-08T12:00:00Z');
});
test('source Retry-After is saved so the shared lease can respect throttling', async () => {
  const completed = setup({ status: 429 });
  const response = await handler(request()); const data = await response.json();
  assert.equal(data.status, 'error'); assert.equal(data.retry_after_seconds, 120);
  assert.equal(completed[0].retry_after_seconds, 120);
});
test('a SAFF+ started event cross-checks identity and persists its score, exact clock and goals', async () => {
  const kickoff = '2026-11-08T12:15:00Z';
  const event = { id: 'example', typeId: 'match', status: 'EVENT_STATUS_STARTED', startTime: kickoff,
    fields: { home_team: { id: PLUS_TEAM_ID }, away_team: { id: 'other-team' }, home_score: 1, away_score: 0, match_minute: '37:12' } };
  const calendar = '<tr><td id="fixture_td_2_36661"><a href="team.php?id=24">الوشم</a></td><td id="fixture_td_3_36661">1 - 0</td><td id="fixture_td_4_36661"><a href="team.php?id=48">اللواء</a></td><td><a href="https://saffplus.sa/ar/event/match/example">بث</a><span data-url="matchestodayreferee.php?mid=36661&mcode=test-token"></span></td></tr>';
  const detail = '<tr><td>(1)</td><td>(0)</td></tr><tr><td><img src="images/goal.gif">(21) لاعب اختبار</td><td></td></tr>';
  const completed = setup({
    source: page([{ id: 'example', typeId: 'match', status: 'RAIL_CARD_STATUS_STARTED', time: kickoff, url: '/ar/event/match/example' }]),
    candidates: [{ id: 'saff-36661', details: { source_match_id: '36661', kickoff, home_id: '24', away_id: '48' } }],
    routes: {
      'https://saffplus.sa/ar/event/match/example': `<script>self.__next_f.push(${JSON.stringify([1, JSON.stringify({ event })])})</script>`,
      'https://www.saff.com.sa/calendar.php?calendar_date=2026-11-08': calendar,
      'https://www.saff.com.sa/matchestodayresult.php?mid=36661&mcode=test-token&fg=2': detail,
    },
  });
  const response = await handler(request()); const result = await response.json();
  assert.equal(result.status, 'live'); assert.equal(result.active_count, 1); assert.equal(completed[0].status, 'live');
  assert.equal(completed.applied[0].home_score, 1); assert.equal(completed.applied[0].live_minute, '37:12');
  assert.equal(completed.applied[0].live_events[0].player, 'لاعب اختبار');
  assert.equal(completed.applied[0].source_url, 'https://saffplus.sa/ar/event/match/example');
});
