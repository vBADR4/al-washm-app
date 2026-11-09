import { buildPayload, candidateForPlusEvent, decodeSource, findFixture, parseDetails, parsePlusTeam,
  readPlusEvent, PLUS_TEAM_URL, SourceLayoutError } from './parser.mjs';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'apikey, authorization, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const official = 'https://www.saff.com.sa/';
function reply(value: Record<string, unknown>, status = 200) {
  return Response.json({ follow_url: PLUS_TEAM_URL, ...value }, { status, headers: { ...cors, 'Cache-Control': 'no-store' } });
}
class SourceFetchError extends Error {
  errorCode: string;
  retryAfterSeconds?: number;
  constructor(message: string, errorCode = 'source_unavailable', retryAfterSeconds?: number) {
    super(message); this.errorCode = errorCode; this.retryAfterSeconds = retryAfterSeconds;
  }
}
function namedKey(name: string) {
  try { return JSON.parse(Deno.env.get(name) ?? '{}').default ?? null; } catch { return null; }
}
function config() {
  const url = Deno.env.get('SUPABASE_URL');
  const secret = namedKey('SUPABASE_SECRET_KEYS') ?? Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !secret) throw new Error('Server configuration unavailable');
  const headers: Record<string, string> = { apikey: secret, 'Content-Type': 'application/json' };
  if (secret.startsWith('eyJ')) headers.Authorization = `Bearer ${secret}`;
  return { url, headers };
}
async function authorized(key: string | null, url: string) {
  if (!key || key.length > 2048) return false;
  if (key === Deno.env.get('SUPABASE_ANON_KEY') || key === namedKey('SUPABASE_PUBLISHABLE_KEYS')) return true;
  if (!key.startsWith('sb_publishable_')) return false;
  const response = await fetch(`${url}/rest/v1/content_items?select=id&limit=0`, {
    headers: { apikey: key }, signal: AbortSignal.timeout(6000), redirect: 'error',
  });
  await response.body?.cancel();
  return response.ok;
}
async function rpc(name: string, body: unknown, server: ReturnType<typeof config>) {
  const response = await fetch(`${server.url}/rest/v1/rpc/${name}`, {
    method: 'POST', headers: server.headers, body: JSON.stringify(body),
    signal: AbortSignal.timeout(10000), redirect: 'error',
  });
  if (!response.ok) { await response.body?.cancel(); throw new Error(`Database ${name}: ${response.status}`); }
  return await response.json();
}
async function page(address: string) {
  const url = new URL(address);
  const saff = url.hostname === 'www.saff.com.sa';
  const plus = url.hostname === 'saffplus.sa';
  if (url.protocol !== 'https:' || !((saff && /^\/(calendar|matchestodayresult)[.]php$/.test(url.pathname)) ||
      (plus && (/^\/(ar|en)\/event\/match\/[\w-]+$/.test(url.pathname) || url.href === PLUS_TEAM_URL)))) throw new SourceLayoutError('Unexpected official source URL');
  const response = await fetch(url, {
    headers: { 'User-Agent': 'AlwashmFans/1.0 (+official-match-update)', 'Accept-Encoding': 'identity', Accept: 'text/html', 'Cache-Control': 'no-cache' },
    signal: AbortSignal.timeout(16000), redirect: 'error',
  });
  if (!response.ok || !response.body || !response.headers.get('Content-Type')?.toLowerCase().includes('text/html')) {
    let retryAfter;
    if (response.status === 429) {
      const raw = response.headers.get('Retry-After');
      const seconds = raw && /^\d+$/.test(raw) ? Number(raw) : raw ? Math.ceil((Date.parse(raw) - Date.now()) / 1000) : 60;
      retryAfter = Math.max(20, Math.min(86400, Number.isFinite(seconds) ? seconds : 60));
    }
    await response.body?.cancel(); throw new SourceFetchError(`Official source: ${response.status}`, response.status === 429 ? 'source_rate_limited' : 'source_unavailable', retryAfter);
  }
  const chunks: Uint8Array[] = []; let total = 0;
  const reader = response.body.getReader();
  while (true) {
    const { value, done } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > 1024 * 1024) { await reader.cancel(); throw new Error('Official page exceeds size limit'); }
    // Copy slices to avoid retaining oversized network backing buffers.
    chunks.push(value.slice());
  }
  const bytes = new Uint8Array(total); let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
  return decodeSource(bytes, response.headers.get('Content-Type') ?? '');
}

export async function handler(request: Request): Promise<Response> {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
  if (request.method !== 'POST') return reply({ error: 'Use POST' }, 405);
  let server: ReturnType<typeof config> | undefined;
  try {
    server = config();
    if (!await authorized(request.headers.get('apikey'), server.url)) return reply({ error: 'Invalid project API key' }, 401);
    if (!await rpc('claim_saff_live', {}, server)) {
      const health = await rpc('saff_live_health', {}, server);
      return reply({ status: 'cached', ...health, checked_at: health.last_checked_at ?? null });
    }
    // Discover current matches from the exact first-team page selected by the
    // user. Local fixture times never establish that a match is live or absent.
    const team = parsePlusTeam(await page(PLUS_TEAM_URL));
    const candidates = await rpc('saff_live_candidates', {}, server);
    if (!Array.isArray(candidates)) throw new Error('Invalid existing fixture response');
    const now = Date.now();
    const closeToStart = team.upcoming.filter(card => {
      const kickoff = new Date(card.kickoff).getTime();
      return kickoff >= now - 6 * 3600000 && kickoff <= now + 120000;
    });
    const reconcile = team.recent.filter(card => candidates.some(candidate =>
      new Date(candidate.details?.kickoff).getTime() === new Date(card.kickoff).getTime() &&
      (candidate.details?.status === 'live' || (!candidate.details?.live_verified_at && new Date(card.kickoff).getTime() >= now - 24 * 3600000))));
    const selected = [...new Map([...team.live, ...closeToStart, ...reconcile].map(card => [card.id, card])).values()].slice(0, 2);
    const updated = []; let liveCount = 0;
    for (const card of selected) {
      const event = readPlusEvent(await page(card.url), card.id, card.kickoff);
      if (event.status === 'live') liveCount++;
      if (!['live', 'finished'].includes(event.status)) continue;
      const candidate = candidateForPlusEvent(candidates, event);
      const date = new Date(new Date(event.kickoff).getTime() + 3 * 3600000).toISOString().slice(0, 10);
      const calendarUrl = `${official}calendar.php?calendar_date=${date}`;
      const fixture = findFixture(await page(calendarUrl), candidate, calendarUrl);
      if (!fixture || !fixture.streamUrl || new URL(fixture.streamUrl).pathname.split('/').at(-1) !== event.id) {
        throw new SourceLayoutError('SAFF+ event cannot be cross-checked against its official fixture');
      }
      const details = fixture.detailUrl ? parseDetails(await page(fixture.detailUrl), fixture) : { score: null, events: [] };
      const payload = buildPayload(fixture, details, event, new Date().toISOString());
      updated.push(await rpc('apply_saff_live', { payload }, server));
    }
    const checkedAt = new Date().toISOString();
    const status = liveCount ? 'live' : 'none';
    await rpc('complete_saff_live_check', { payload: { status, checked_at: checkedAt } }, server);
    return reply({ status, checked_at: checkedAt, source_url: PLUS_TEAM_URL,
      matches: updated, active_count: liveCount, discovery: 'SAFF+ materialized first-team live rail' });
  } catch (error) {
    console.error('SAFF live refresh failed:', error instanceof Error ? error.message : 'Unknown error');
    const checkedAt = new Date().toISOString();
    const status = error instanceof SourceLayoutError ? 'unsupported' : 'error';
    const errorCode = error instanceof SourceLayoutError ? 'source_layout_or_identity' : error instanceof SourceFetchError ? error.errorCode : 'source_unavailable';
    const retryAfter = error instanceof SourceFetchError ? error.retryAfterSeconds : undefined;
    if (server) {
      try { await rpc('complete_saff_live_check', { payload: { status, checked_at: checkedAt, error_code: errorCode,
        ...(retryAfter ? { retry_after_seconds: retryAfter } : {}) } }, server); }
      catch { console.error('SAFF source health could not be recorded'); }
    }
    return reply({ status, checked_at: checkedAt, error_code: errorCode,
      ...(retryAfter ? { retry_after_seconds: retryAfter } : {}),
      error: status === 'unsupported' ? 'الربط المباشر غير متاح لهذه البيانات؛ تابع على SAFF+.' : 'تعذّر تحديث حالة المباراة' }, status === 'unsupported' ? 200 : 502);
  }
}

Deno.serve(handler);
