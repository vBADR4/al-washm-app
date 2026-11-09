// Read official HTML as inert data. No source scripts are executed.
const BASE = 'https://www.saff.com.sa/';
export const PLUS_TEAM_ID = 'n1p30_fBgWKFceNGSH3zY';
export const PLUS_TEAM_URL = `https://saffplus.sa/ar/entity/team/${PLUS_TEAM_ID}`;

export class SourceLayoutError extends Error {}
const CP1256 = new Uint16Array([
  8364,1662,8218,402,8222,8230,8224,8225,710,8240,1657,8249,338,1670,1688,1672,
  1711,8216,8217,8220,8221,8226,8211,8212,1705,8482,1681,8250,339,8204,8205,1722,
  160,1548,162,163,164,165,166,167,168,169,1726,171,172,173,174,175,
  176,177,178,179,180,181,182,183,184,185,1563,187,188,189,190,1567,
  1729,1569,1570,1571,1572,1573,1574,1575,1576,1577,1578,1579,1580,1581,1582,1583,
  1584,1585,1586,1587,1588,1589,1590,215,1591,1592,1593,1594,1600,1601,1602,1603,
  224,1604,226,1605,1606,1607,1608,231,232,233,234,235,1609,1610,238,239,
  1611,1612,1613,1614,244,1615,1616,247,1617,249,1618,251,252,8206,8207,1746,
]);

export function decodeSource(bytes, contentType = '') {
  if (!/windows-1256|cp1256/i.test(contentType)) return new TextDecoder().decode(bytes);
  const pieces = [];
  for (let offset = 0; offset < bytes.length; offset += 8192) {
    const values = [];
    for (const byte of bytes.subarray(offset, offset + 8192)) values.push(byte < 128 ? byte : CP1256[byte - 128]);
    pieces.push(String.fromCharCode(...values));
  }
  return pieces.join('');
}

function entities(value) {
  const known = { amp: '&', nbsp: ' ', quot: '"', apos: "'", lt: '<', gt: '>', ndash: '–', mdash: '—' };
  return value.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (whole, code) => {
    if (!code.startsWith('#')) return known[code.toLowerCase()] ?? whole;
    const number = code[1].toLowerCase() === 'x' ? parseInt(code.slice(2), 16) : Number(code.slice(1));
    return number > 0 && number <= 0x10ffff ? String.fromCodePoint(number) : '';
  });
}
function text(html) {
  return entities(html.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1\s*>/gi, '').replace(/<[^>]*>/g, ' ')).replace(/\s+/g, ' ').trim();
}
function attr(html, name) {
  const expression = new RegExp(`\\b${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`, 'i');
  const found = expression.exec(html);
  return found ? entities(found[1] ?? found[2]) : null;
}
function idOf(candidate) {
  const id = String(candidate.match_id ?? candidate.details?.source_match_id ?? candidate.id ?? '').replace(/^saff-/, '');
  if (!/^\d{1,12}$/.test(id)) throw new Error('Invalid existing source match ID');
  return id;
}

export function findFixture(html, candidate, sourceUrl) {
  const id = idOf(candidate);
  for (const match of html.matchAll(/<tr\b[^>]*>[\s\S]*?<\/tr\s*>/gi)) {
    if (!new RegExp(`\\bid\\s*=\\s*["']fixture_td_2_${id}["']`).test(match[0])) continue;
    const cells = {};
    for (const cell of match[0].matchAll(/<td\b[^>]*>[\s\S]*?<\/td\s*>/gi)) {
      const cellId = attr(cell[0].slice(0, cell[0].indexOf('>') + 1), 'id');
      const part = cellId?.match(new RegExp(`^fixture_td_(\\d)_${id}$`));
      if (part) cells[part[1]] = cell[0];
    }
    if (!cells[2] || !cells[3] || !cells[4]) continue;
    function team(cell) {
      for (const anchor of cell.matchAll(/<a\b[^>]*>[\s\S]*?<\/a\s*>/gi)) {
        const href = attr(anchor[0], 'href');
        const url = href ? new URL(href, BASE) : null;
        if (url?.pathname === '/team.php' && url.searchParams.get('id')) return { id: url.searchParams.get('id'), name: text(anchor[0]) };
      }
      return null;
    }
    const home = team(cells[2]), away = team(cells[4]);
    if (!home || !away || ![home.id, away.id].includes('24')) throw new Error('Fixture is not the existing Alwashm match');
    const expected = candidate.details ?? candidate;
    if ((expected.home_id && String(expected.home_id) !== home.id) || (expected.away_id && String(expected.away_id) !== away.id)) throw new Error('Official fixture identity differs from the existing record');
    const scoreText = text(cells[3]);
    const score = scoreText.match(/^(\d{1,2})\s*[-–:]\s*(\d{1,2})$/);
    let streamUrl = null, detailUrl = null;
    for (const anchor of match[0].matchAll(/<a\b[^>]*>/gi)) {
      const href = attr(anchor[0], 'href');
      if (href?.startsWith('https://saffplus.sa/') && /^\/(ar|en)\/event\/match\/[\w-]+$/.test(new URL(href).pathname)) streamUrl = href;
    }
    const mcode = match[0].match(/matchestodayreferee\.php\?mid=(\d+)&(?:amp;)?mcode=([^"'\s<>]+)/i);
    const getdetm = match[0].match(/getdetm\(\s*['"](\d+)['"]\s*,\s*['"]([^'"]+)['"]\s*,\s*(\d+)\s*\)/i);
    const token = mcode?.[1] === id ? entities(mcode[2]) : getdetm?.[1] === id ? getdetm[2] : null;
    if (token && /^[A-Za-z0-9@+/_=-]{1,180}$/.test(token)) detailUrl = `${BASE}matchestodayresult.php?mid=${id}&mcode=${encodeURIComponent(token)}&fg=2`;
    return { matchId: id, home, away, score: score ? [Number(score[1]), Number(score[2])] : null,
      scoreText, rowText: text(match[0]), streamUrl, detailUrl, sourceUrl, kickoff: expected.kickoff ?? null };
  }
  return null;
}

function objectAt(value, offset) {
  let depth = 0, quoted = false, escaped = false;
  for (let index = offset; index < value.length; index++) {
    const character = value[index];
    if (quoted) {
      if (escaped) escaped = false;
      else if (character === '\\') escaped = true;
      else if (character === '"') quoted = false;
    } else if (character === '"') quoted = true;
    else if (character === '{') depth++;
    else if (character === '}' && --depth === 0) return JSON.parse(value.slice(offset, index + 1));
  }
  throw new Error('Truncated official event object');
}

function flightStreams(html) {
  const streams = [];
  for (const script of html.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script\s*>/gi)) {
    const body = script[1].trim();
    if (!body.startsWith('self.__next_f.push(')) continue;
    try {
      const payload = JSON.parse(body.slice(body.indexOf('(') + 1, body.lastIndexOf(')')));
      if (Array.isArray(payload)) streams.push(...payload.filter((item) => typeof item === 'string'));
    } catch { /* Source JavaScript is inert; only its literal JSON argument is read. */ }
  }
  return streams;
}

function keyedObjects(html, key) {
  const values = [];
  for (const stream of flightStreams(html)) {
    for (const start of stream.matchAll(new RegExp(`"${key}"\\s*:\\s*\\{`, 'g'))) {
      try { values.push(objectAt(stream, start.index + start[0].lastIndexOf('{'))); } catch { /* Incomplete source objects are never inferred. */ }
    }
  }
  return values;
}

const PLUS_PHASES = {
  EVENT_STATUS_FINISHED: 'finished', EVENT_STATUS_LIVE: 'live',
  EVENT_STATUS_IN_PROGRESS: 'live', EVENT_STATUS_STARTED: 'live',
  EVENT_STATUS_SCHEDULED: 'scheduled', EVENT_STATUS_PRESCHEDULED: 'scheduled',
  EVENT_STATUS_POSTPONED: 'postponed', EVENT_STATUS_CANCELLED: 'cancelled',
};
const CARD_PHASES = {
  RAIL_CARD_STATUS_FINISHED: 'finished', RAIL_CARD_STATUS_LIVE: 'live',
  RAIL_CARD_STATUS_IN_PROGRESS: 'live', RAIL_CARD_STATUS_STARTED: 'live',
  RAIL_CARD_STATUS_SCHEDULED: 'scheduled', RAIL_CARD_STATUS_PRESCHEDULED: 'scheduled',
  RAIL_CARD_STATUS_POSTPONED: 'postponed', RAIL_CARD_STATUS_CANCELLED: 'cancelled',
};

/** A valid, materialized SAFF+ live rail is the evidence for an empty state. */
export function parsePlusTeam(html) {
  const page = keyedObjects(html, 'serializedPage').find(value => value.entity?.id === PLUS_TEAM_ID && value.entity?.typeId === 'team');
  if (!page || !Array.isArray(page.components)) throw new SourceLayoutError('SAFF+ team identity or page model is unavailable');
  const rails = page.components.filter(component => component.type === 'rail').map(component => component.rail?.source)
    .filter(source => source?.type === 'event' && source.request?.filter?.includes(PLUS_TEAM_ID));
  const liveRail = rails.find(source => /EVENT_STATUS_(STARTED|LIVE|IN_PROGRESS)/.test(source.request.filter));
  if (!liveRail || liveRail.materialized !== true || !Array.isArray(liveRail.materializedResponse?.items)) {
    throw new SourceLayoutError('SAFF+ live rail was not materialized');
  }
  function cards(source) {
    return source.materializedResponse.items.map(card => {
      const status = CARD_PHASES[card.status];
      const url = new URL(card.url ?? '', 'https://saffplus.sa');
      if (card.typeId !== 'match' || !/^[\w-]{1,100}$/.test(card.id ?? '') || !status ||
          url.origin !== 'https://saffplus.sa' || !new RegExp(`^/(ar|en)/event/match/${card.id}$`).test(url.pathname) ||
          !Number.isFinite(new Date(card.time).getTime())) throw new SourceLayoutError('Unknown SAFF+ match card');
      return { id: card.id, status, sourceStatus: card.status, url: url.href, kickoff: card.time,
        home: card.teamVsTeam?.homeName ?? null, away: card.teamVsTeam?.awayName ?? null };
    });
  }
  const liveAndUpcoming = cards(liveRail);
  const recentRail = rails.find(source => /EVENT_STATUS_FINISHED/.test(source.request.filter) && !/EVENT_STATUS_(STARTED|LIVE|IN_PROGRESS)/.test(source.request.filter));
  let recent = [];
  if (recentRail?.materialized === true && Array.isArray(recentRail.materializedResponse?.items)) recent = cards(recentRail);
  return { confirmed: true, teamId: PLUS_TEAM_ID, sourceUrl: PLUS_TEAM_URL,
    live: liveAndUpcoming.filter(card => card.status === 'live'), upcoming: liveAndUpcoming.filter(card => card.status === 'scheduled'), recent };
}

function publishedScore(value) {
  if ((typeof value !== 'number' && typeof value !== 'string') || !/^\d{1,2}$/.test(String(value))) return null;
  return Number(value);
}

/** Reads the event's own identity, state and numeric score, not a video label. */
export function readPlusEvent(html, eventId, expectedKickoff = null) {
  if (!/^[\w-]{1,100}$/.test(eventId)) throw new SourceLayoutError('Invalid SAFF+ event ID');
  const event = keyedObjects(html, 'event').find(value => value.id === eventId && value.typeId === 'match');
  if (!event) throw new SourceLayoutError('SAFF+ event model unavailable');
  const fields = event.fields ?? {};
  const homeTeam = fields.home_team, awayTeam = fields.away_team;
  if (!homeTeam?.id || !awayTeam?.id || ![homeTeam.id, awayTeam.id].includes(PLUS_TEAM_ID)) {
    throw new SourceLayoutError('SAFF+ event does not identify Alwashm first team');
  }
  if (!Number.isFinite(new Date(event.startTime).getTime()) || (expectedKickoff &&
      new Date(event.startTime).getTime() !== new Date(expectedKickoff).getTime())) throw new SourceLayoutError('SAFF+ event date differs from team card');
  const status = PLUS_PHASES[event.status];
  if (!status) throw new SourceLayoutError('Unknown SAFF+ event phase');
  const homeScore = publishedScore(fields.home_score), awayScore = publishedScore(fields.away_score);
  const minuteValue = fields.match_minute ?? fields.current_minute ?? event.matchMinute ?? event.clock?.minute;
  const minuteText = minuteValue == null ? null : String(minuteValue).trim().replace(/[′']/g, '');
  const minute = status === 'live' && minuteText && /^\d{1,3}(?:\+\d{1,2})?(?::[0-5]\d)?$/.test(minuteText) ? minuteText : null;
  const explicitPhase = fields.match_phase ?? fields.match_period;
  const phase = typeof explicitPhase === 'string' && explicitPhase.trim().length < 100 ? explicitPhase.trim()
    : status === 'finished' ? 'انتهت المباراة' : status === 'live' ? 'مباشر من SAFF+' : status === 'scheduled' ? 'لم تبدأ' : null;
  return { id: eventId, status, sourceStatus: event.status, kickoff: event.startTime, minute, phase,
    score: homeScore != null && awayScore != null ? [homeScore, awayScore] : null,
    sourceUrl: `https://saffplus.sa/ar/event/match/${eventId}`,
    home: { id: homeTeam.id, name: fields.home_club?.item?.name ?? homeTeam.item?.name ?? null },
    away: { id: awayTeam.id, name: fields.away_club?.item?.name ?? awayTeam.item?.name ?? null },
    publishedFields: Object.keys(fields) };
}

export function candidateForPlusEvent(candidates, event) {
  const matching = candidates.filter(candidate => {
    const details = candidate.details ?? candidate;
    return new Date(details.kickoff).getTime() === new Date(event.kickoff).getTime() &&
      (details.home_id === '24') === (event.home.id === PLUS_TEAM_ID) &&
      (details.away_id === '24') === (event.away.id === PLUS_TEAM_ID);
  });
  if (matching.length !== 1) throw new SourceLayoutError('SAFF+ live event has no unique official schedule identity');
  return matching[0];
}

export function parsePlusEvent(html, eventId, expectedKickoff = null) {
  if (!/^[\w-]{1,100}$/.test(eventId)) throw new Error('Invalid official stream ID');
  const streams = [];
  for (const script of html.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script\s*>/gi)) {
    const body = script[1].trim();
    if (!body.startsWith('self.__next_f.push(')) continue;
    try {
      const payload = JSON.parse(body.slice(body.indexOf('(') + 1, body.lastIndexOf(')')));
      if (Array.isArray(payload)) streams.push(...payload.filter((item) => typeof item === 'string'));
    } catch { /* An unrelated script is never executed or treated as event data. */ }
  }
  for (const stream of streams) {
    for (const start of stream.matchAll(/"event"\s*:\s*\{/g)) {
      let event;
      try { event = objectAt(stream, start.index + start[0].lastIndexOf('{')); } catch { continue; }
      if (event?.id !== eventId || event.typeId !== 'match') continue;
      if (expectedKickoff && new Date(event.startTime).getTime() !== new Date(expectedKickoff).getTime()) throw new Error('Stream and official fixture dates disagree');
      const statuses = { EVENT_STATUS_FINISHED: 'finished', EVENT_STATUS_LIVE: 'live', EVENT_STATUS_IN_PROGRESS: 'live', EVENT_STATUS_STARTED: 'live', EVENT_STATUS_SCHEDULED: 'scheduled' };
      const status = statuses[event.status] ?? 'unconfirmed';
      const fields = event.fields ?? {};
      const minuteValue = fields.match_minute ?? fields.current_minute ?? event.matchMinute ?? event.clock?.minute;
      const minuteText = minuteValue == null ? null : String(minuteValue).trim().replace(/[′']/g, '');
      const minute = status === 'live' && minuteText && /^\d{1,3}(?:\+\d{1,2})?(?::[0-5]\d)?$/.test(minuteText) ? minuteText : null;
      return { status, sourceStatus: event.status, minute, phase: status === 'finished' ? 'انتهت المباراة' : status === 'live' ? 'مباشر من المصدر' : status === 'scheduled' ? 'لم تبدأ' : null };
    }
  }
  return null;
}

export function parseDetails(html, fixture) {
  const rows = [...html.matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr\s*>/gi)].map((match) => match[1]);
  if (rows.length < 2) return { score: null, events: [] };
  const header = [...rows[0].matchAll(/<td\b[^>]*>([\s\S]*?)<\/td\s*>/gi)].map((match) => text(match[1]));
  const score = header.length === 2 && header.every((value) => /^\(\d{1,2}\)$/.test(value)) ? header.map((value) => Number(value.slice(1, -1))) : null;
  const events = [];
  const teams = [fixture.home, fixture.away];
  const columns = [...rows[1].matchAll(/<td\b[^>]*>([\s\S]*?)<\/td\s*>/gi)];
  for (let side = 0; side < Math.min(columns.length, 2); side++) {
    for (const line of columns[side][1].split(/<br\s*\/?\s*>/i)) {
      const icon = /<img\b[^>]*\bsrc\s*=\s*['"](?:images\/)?goal\.gif['"]/i.test(line);
      if (!icon) continue;
      const event = text(line).match(/^\((\d{1,3}(?:\+\d{1,2})?)\)\s*(.+)$/);
      if (!event) continue;
      events.push({ type: 'goal', side: side === 0 ? 'home' : 'away', team_id: teams[side].id,
        player: event[2], minute: event[1], source_url: fixture.detailUrl });
    }
  }
  events.sort((a, b) => {
    const value = (minute) => minute.split('+').reduce((sum, number) => sum + Number(number), 0);
    return value(a.minute) - value(b.minute);
  });
  return { score, events };
}

export function buildPayload(fixture, details, phase, verifiedAt) {
  if (!Number.isFinite(new Date(verifiedAt).getTime())) throw new Error('Invalid verification time');
  if (fixture.score && details.score && fixture.score.some((value, index) => value !== details.score[index])) throw new Error('Official score and goal detail disagree; preserve cached content');
  if (phase?.score && fixture.score && phase.score.some((value, index) => value !== fixture.score[index])) throw new Error('SAFF+ score and official schedule disagree; preserve cached content');
  if (phase?.score && details.score && phase.score.some((value, index) => value !== details.score[index])) throw new Error('SAFF+ score and goal detail disagree; preserve cached content');
  const score = phase?.score ?? fixture.score ?? details.score;
  const status = phase?.status ?? 'unconfirmed';
  if (['live', 'finished'].includes(status) && !score) throw new Error('Official live/final state is missing its actual score');
  const allowedScore = ['live', 'finished'].includes(status);
  return { match_id: fixture.matchId, verified_at: verifiedAt, source_url: phase?.sourceUrl ?? `${fixture.sourceUrl}#fixture_td_1_${fixture.matchId}`,
    status, home_score: allowedScore ? score[0] : null, away_score: allowedScore ? score[1] : null,
    reported_home_score: score?.[0] ?? null, reported_away_score: score?.[1] ?? null,
    live_minute: phase?.minute ?? null, live_phase: phase?.phase ?? null, live_events: details.events,
    source_evidence: { status: phase?.sourceStatus ?? null, fixture_score: fixture.scoreText, phase_enum: phase?.sourceStatus ?? null,
      phase_source_url: phase?.sourceUrl ?? fixture.streamUrl, detail_source_url: fixture.detailUrl,
      score_source_url: phase?.score ? phase.sourceUrl : fixture.sourceUrl,
      events_source: 'SAFF official match details', team_source_url: phase?.sourceUrl ? PLUS_TEAM_URL : null,
      clock_published: phase?.minute != null, no_clock_inferred: true } };
}
