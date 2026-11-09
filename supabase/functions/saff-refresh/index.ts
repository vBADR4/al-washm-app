import { decodeSource, discoverSeason, parseCurrent } from './parser.mjs';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'apikey, authorization, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const OFFICIAL = 'https://www.saff.com.sa/';
const MAX_SOURCE_BYTES = 6 * 1024 * 1024;

function trace(stage: string, info: Record<string, number> = {}) {
  // Diagnostic stages contain only fixed labels and numeric resource usage.
  // No request headers, credentials, source text or database records are logged.
  try {
    const memory = Deno.memoryUsage();
    console.log('saff-stage', JSON.stringify({ stage, ...info, heap: memory.heapUsed, external: memory.external, rss: memory.rss }));
  } catch { console.log('saff-stage', stage); }
}

function json(value: unknown, status = 200) {
  return Response.json(value, { status, headers: { ...CORS, 'Cache-Control': 'no-store' } });
}

function namedKey(name: string): string | null {
  const raw = Deno.env.get(name);
  if (!raw) return null;
  try {
    const values = JSON.parse(raw);
    return typeof values.default === 'string' ? values.default : null;
  } catch { return null; }
}

function databaseConfig() {
  const url = Deno.env.get('SUPABASE_URL');
  const secret = namedKey('SUPABASE_SECRET_KEYS') ?? Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !secret) throw new Error('Missing server database configuration');
  const headers: Record<string, string> = { apikey: secret, 'Content-Type': 'application/json' };
  // New secret keys belong only in apikey; legacy JWT service-role keys also
  // establish the PostgREST role in Authorization. Neither is returned to clients.
  if (secret.startsWith('eyJ')) headers.Authorization = `Bearer ${secret}`;
  return { url, headers };
}

async function authorized(key: string | null, url: string) {
  if (!key || key.length > 2048) return false;
  if (key === Deno.env.get('SUPABASE_ANON_KEY') || key === namedKey('SUPABASE_PUBLISHABLE_KEYS')) return true;
  if (!key.startsWith('sb_publishable_')) return false;
  // Publishable keys are not JWTs. The project gateway validates the key using
  // an empty public query; no secret key or user session is sent with this call.
  const response = await fetch(`${url}/rest/v1/content_items?select=id&limit=0`, {
    headers: { apikey: key }, signal: AbortSignal.timeout(8000), redirect: 'error',
  });
  await response.body?.cancel();
  return response.ok;
}

async function rpc(name: string, payload: unknown, config: ReturnType<typeof databaseConfig>) {
  const response = await fetch(`${config.url}/rest/v1/rpc/${name}`, {
    method: 'POST', headers: config.headers, body: JSON.stringify(payload),
    signal: AbortSignal.timeout(12000), redirect: 'error',
  });
  if (!response.ok) {
    await response.body?.cancel();
    throw new Error(`Database operation ${name} failed (${response.status})`);
  }
  return await response.json();
}

async function officialPage(path: string, stage: string) {
  trace(`${stage}-fetch-start`);
  const requested = new URL(path, OFFICIAL);
  if (requested.protocol !== 'https:' || requested.hostname !== 'www.saff.com.sa') throw new Error('Invalid official source');
  const response = await fetch(requested, {
    // Avoid the Edge runtime's large decompression buffers. The deadline covers
    // downloading the complete uncompressed body as well as the response headers.
    headers: { 'User-Agent': 'AlwashmFans/1.0 (+official-source-refresh)', Accept: 'text/html', 'Accept-Encoding': 'identity' },
    signal: AbortSignal.timeout(stage === 'schedule' ? 90000 : 15000), redirect: 'error',
  });
  if (!response.ok || !response.body || !response.headers.get('Content-Type')?.toLowerCase().includes('text/html')) {
    await response.body?.cancel();
    throw new Error(`Official source unavailable (${response.status})`);
  }
  const finalUrl = new URL(response.url);
  if (finalUrl.protocol !== 'https:' || finalUrl.hostname !== 'www.saff.com.sa') throw new Error('Unexpected source redirect');
  trace(`${stage}-fetch-response`);
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { value, done } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > MAX_SOURCE_BYTES) { await reader.cancel(); throw new Error('Official source too large'); }
    chunks.push(value);
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  trace(`${stage}-decode-start`, { bytes: total });
  const decoded = decodeSource(bytes, response.headers.get('Content-Type'));
  trace(`${stage}-decode-complete`, { characters: decoded.length });
  return decoded;
}

export async function handler(request: Request): Promise<Response> {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
  if (request.method !== 'POST') return json({ error: 'Use POST' }, 405);
  try {
    trace('request-start');
    const config = databaseConfig();
    if (!(await authorized(request.headers.get('apikey'), config.url))) return json({ error: 'Invalid project API key' }, 401);
    trace('authorized');
    // The SQL RPC is service-role-only and serializes ALL callers. Public clients
    // can request official imports but cannot send records or choose source URLs.
    const claimed = await rpc('claim_saff_refresh', {}, config);
    if (claimed !== true) return json({ status: 'cached', message: 'تم التحقق مؤخرًا؛ نعرض آخر بيانات محفوظة.' });
    trace('claimed');
    const landing = await officialPage('championship.php?id=417', 'landing');
    const season = discoverSeason(landing);
    trace('season-parsed');
    const html = await officialPage(`championship.php?id=${season.competitionId}&type=all`, 'schedule');
    const verifiedAt = new Date().toISOString();
    const payload = parseCurrent(html, { ...season, verifiedAt });
    trace('source-parsed', { records: payload.records.length });
    const counts = await rpc('apply_saff_refresh', { payload }, config);
    trace('applied');
    return json({ status: 'updated', season: payload.season, verified_at: verifiedAt, counts });
  } catch (error) {
    // Log only a short diagnostic. Request headers, keys and source HTML stay out
    // of logs and responses. The existing dataset remains intact on any failure.
    console.error('SAFF refresh failed:', error instanceof Error ? error.message : 'Unknown error');
    trace('failed');
    return json({ error: 'تعذر تحديث المصدر الرسمي الآن؛ البيانات المحفوظة متاحة.' }, 502);
  }
}

Deno.serve(handler);
