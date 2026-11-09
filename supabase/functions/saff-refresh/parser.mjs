// Deliberately dependency-free: this parser runs identically in Deno and Node.
// It reads only SAFF's published desktop fixture cells and the official table;
// the duplicated mobile markup is ignored. Source HTML is never executed.
const BASE = 'https://www.saff.com.sa/';
const TEAM = '24';
const VOID = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr']);
// CP1256 maps every byte to a BMP codepoint. A tiny lookup avoids initializing
// the Edge runtime's large non-UTF8 encoding WASM module for a 1.6 MB page.
const CP1256 = new Uint16Array([
  8364, 1662, 8218, 402, 8222, 8230, 8224, 8225, 710, 8240, 1657, 8249, 338, 1670, 1688, 1672,
  1711, 8216, 8217, 8220, 8221, 8226, 8211, 8212, 1705, 8482, 1681, 8250, 339, 8204, 8205, 1722,
  160, 1548, 162, 163, 164, 165, 166, 167, 168, 169, 1726, 171, 172, 173, 174, 175,
  176, 177, 178, 179, 180, 181, 182, 183, 184, 185, 1563, 187, 188, 189, 190, 1567,
  1729, 1569, 1570, 1571, 1572, 1573, 1574, 1575, 1576, 1577, 1578, 1579, 1580, 1581, 1582, 1583,
  1584, 1585, 1586, 1587, 1588, 1589, 1590, 215, 1591, 1592, 1593, 1594, 1600, 1601, 1602, 1603,
  224, 1604, 226, 1605, 1606, 1607, 1608, 231, 232, 233, 234, 235, 1609, 1610, 238, 239,
  1611, 1612, 1613, 1614, 244, 1615, 1616, 247, 1617, 249, 1618, 251, 252, 8206, 8207, 1746,
]);

function entities(value) {
  const named = { amp: '&', nbsp: ' ', quot: '"', apos: "'", lt: '<', gt: '>', ndash: '–', mdash: '—' };
  return value.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (raw, code) => {
    if (!code.startsWith('#')) return named[code.toLowerCase()] ?? raw;
    const point = code[1].toLowerCase() === 'x' ? parseInt(code.slice(2), 16) : Number(code.slice(1));
    return point > 0 && point <= 0x10ffff ? String.fromCodePoint(point) : '\uFFFD';
  });
}

class HtmlNode {
  constructor(tag, attrs, order, parent = null) {
    this.tag = tag;
    this.attrs = attrs;
    this.order = order;
    this.parent = parent;
    this.children = [];
  }
  *descendants(tag = null) {
    for (const child of this.children) {
      if (!(child instanceof HtmlNode)) continue;
      if (tag === null || child.tag === tag) yield child;
      yield* child.descendants(tag);
    }
  }
  text() {
    if (this.tag === 'script' || this.tag === 'style') return '';
    return this.children.map((child) => child instanceof HtmlNode ? child.text() : child).join(' ').replace(/\s+/g, ' ').trim();
  }
  first(tag) { return this.descendants(tag).next().value ?? null; }
  closest(tag) {
    let current = this.parent;
    while (current && current.tag !== tag) current = current.parent;
    return current;
  }
}

export function document(html) {
  const root = new HtmlNode('root', {}, 0);
  const stack = [root];
  let order = 0;
  // Quoted attributes may contain >. Comments and script/style bodies are inert.
  const tokens = /<!--[\s\S]*?-->|<(script|style)\b[^>]*>[\s\S]*?<\/\1\s*>|<![^>]*>|<\/?[a-zA-Z][^>"']*(?:(?:"[^"]*"|'[^']*')[^>"']*)*>|[^<]+|</gi;
  for (const token of html.matchAll(tokens)) {
    const raw = token[0];
    if (raw.startsWith('<!--') || raw.startsWith('<!') || /^<(script|style)\b/i.test(raw)) continue;
    const close = raw.match(/^<\/([\w:-]+)/);
    if (close) {
      const tag = close[1].toLowerCase();
      for (let index = stack.length - 1; index > 0; index--) {
        if (stack[index].tag === tag) { stack.length = index; break; }
      }
      continue;
    }
    const open = raw.match(/^<([\w:-]+)/);
    if (!open) { stack.at(-1).children.push(entities(raw)); continue; }
    const tag = open[1].toLowerCase();
    if ((['td', 'th'].includes(tag) && ['td', 'th'].includes(stack.at(-1).tag)) ||
      (tag === 'tr' && stack.at(-1).tag === 'tr') ||
      (tag === 'option' && stack.at(-1).tag === 'option')) stack.pop();
    const attrs = {};
    const attrSource = raw.slice(open[0].length, raw.length - 1);
    for (const match of attrSource.matchAll(/([\w:-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g)) {
      attrs[match[1].toLowerCase()] = entities(match[2] ?? match[3] ?? match[4] ?? '');
    }
    const node = new HtmlNode(tag, attrs, ++order, stack.at(-1));
    stack.at(-1).children.push(node);
    if (!VOID.has(tag) && !raw.endsWith('/>')) stack.push(node);
  }
  return root;
}

function query(value, key = 'id') {
  try { return new URL(value, BASE).searchParams.get(key); } catch { return null; }
}
function absolute(value) {
  if (!value) return null;
  const url = new URL(value, BASE);
  if (url.protocol !== 'https:' || url.hostname !== 'www.saff.com.sa') throw new Error('Unexpected source asset URL');
  return url.href;
}
function teamCell(node) {
  if (!node) return null;
  for (const anchor of node.descendants('a')) {
    if (new URL(anchor.attrs.href || '', BASE).pathname.endsWith('team.php')) {
      const image = anchor.first('img');
      return { id: query(anchor.attrs.href), name: anchor.text(), logo: absolute(image?.attrs.src) };
    }
  }
  return null;
}
function integer(value, label) {
  if (!/^[+-]?\d+$/.test(value)) throw new Error(`Invalid ${label}`);
  const number = Number(value);
  if (!Number.isSafeInteger(number)) throw new Error(`Invalid ${label}`);
  return number;
}

export function discoverSeason(html) {
  // The complete championship page can exceed 1.5 MB and contains hundreds of
  // other clubs' fixtures. Never create a DOM for it just to read its selector.
  const selectors = [...html.matchAll(/<select\b[^>]*>[\s\S]*?<\/select\s*>/gi)].map((match) => match[0]);
  const headings = [...html.matchAll(/<p\b[^>]*style\s*=\s*["'][^"']*22pt[^"']*["'][^>]*>[\s\S]*?<\/p\s*>/gi)].map((match) => match[0]);
  const root = document(selectors.join('') + headings.join(''));
  const options = [];
  for (const option of root.descendants('option')) {
    const match = option.text().match(/(20\d\d)\s*[-–]\s*(20\d\d)/);
    if (/^\d+$/.test(option.attrs.value ?? '') && match) {
      options.push({ competitionId: option.attrs.value, season: `${match[1]}–${match[2]}` });
    }
  }
  options.sort((a, b) => b.season.localeCompare(a.season));
  if (!options.length) throw new Error('Missing official season selector');
  const competition = [...root.descendants('p')].find((node) =>
    node.attrs.style?.includes('22pt') && node.text() && !node.text().startsWith('ترتيب'))?.text();
  if (!competition) throw new Error('Missing competition name');
  return { ...options[0], competition };
}

export function compactSource(html) {
  // Keep the exact selected rows, not their text, so all normal parser checks
  // still run. This bounded preselection avoids spending an Edge worker's CPU
  // and memory on the other 31 clubs and duplicated mobile/detail tables.
  const teamLink = /team\.php\?id=24(?:&(?:amp;)?|["'\s>])/i;
  const dateAnchors = [...html.matchAll(/<a\b[^>]*href\s*=\s*(["'])[^"']*calendar_date=(\d{4}-\d{2}-\d{2})[^"']*\1[^>]*>[\s\S]*?<\/a\s*>/gi)]
    .map((match) => ({ index: match.index, date: match[2] }));
  let dateIndex = -1;
  const selected = [];
  for (const row of html.matchAll(/<tr\b[^>]*>[\s\S]*?<\/tr\s*>/gi)) {
    if (!/\bid\s*=\s*["']fixture_td_1_\d+["']/i.test(row[0]) || !teamLink.test(row[0])) continue;
    while (dateIndex + 1 < dateAnchors.length && dateAnchors[dateIndex + 1].index < row.index) dateIndex++;
    if (dateIndex >= 0) selected.push(`<a href="calendar.php?calendar_date=${dateAnchors[dateIndex].date}">date</a>`);
    selected.push(`<table>${row[0]}</table>`);
  }
  const opening = /<div\b[^>]*\bid\s*=\s*["']standing["'][^>]*>/i.exec(html);
  if (!opening) return selected.join('');
  let depth = 1, ending = -1;
  const divs = /<\/?div\b[^>]*>/gi;
  divs.lastIndex = opening.index + opening[0].length;
  let token;
  while ((token = divs.exec(html))) {
    depth += /^<\//.test(token[0]) ? -1 : 1;
    if (depth === 0) { ending = token.index; break; }
  }
  if (ending === -1) throw new Error('Incomplete standing section');
  const section = html.slice(opening.index + opening[0].length, ending);
  selected.push('<div id="standing">');
  for (const table of section.matchAll(/<table\b[^>]*>[\s\S]*?<\/table\s*>/gi)) {
    if (!teamLink.test(table[0])) continue;
    const preceding = section.slice(0, table.index);
    const group = [...preceding.matchAll(/<p\b[^>]*>[\s\S]*?<\/p\s*>/gi)]
      .filter((match) => match[0].includes('المجموعة')).at(-1)?.[0] ?? '';
    selected.push(group, table[0]);
  }
  selected.push('</div>');
  return selected.join('');
}

export function parseCurrent(html, { competitionId, season, competition, verifiedAt, expectedMatches = 30, expectedTeams = 16 }) {
  if (!/^\d+$/.test(competitionId) || !/^20\d\d–20\d\d$/.test(season)) throw new Error('Invalid source season');
  const fetchedTime = new Date(verifiedAt);
  if (!Number.isFinite(fetchedTime.getTime())) throw new Error('Invalid verification time');
  const sourceDay = new Date(fetchedTime.getTime() + 3 * 3600000).toISOString().slice(0, 10);
  const sourceUrl = `${BASE}championship.php?id=${competitionId}&type=all`;
  const root = document(compactSource(html));
  const nodes = [...root.descendants()];
  const cells = new Map();
  for (const node of nodes.filter((node) => node.tag === 'td' && node.attrs.id)) {
    if (cells.has(node.attrs.id)) throw new Error('Duplicate fixture cell id');
    cells.set(node.attrs.id, node);
  }
  const dates = nodes.filter((node) => node.tag === 'a').map((node) => ({ order: node.order, date: query(node.attrs.href || '', 'calendar_date') }))
    .filter((entry) => /^\d{4}-\d{2}-\d{2}$/.test(entry.date ?? ''));
  const records = [];
  for (const node of nodes) {
    const match = (node.attrs.id ?? '').match(/^fixture_td_1_(\d+)$/);
    if (!match) continue;
    const mid = match[1];
    const parts = Array.from({ length: 7 }, (_, index) => cells.get(`fixture_td_${index}_${mid}`));
    const home = teamCell(parts[2]), away = teamCell(parts[4]);
    if (!home || !away || ![home.id, away.id].includes(TEAM)) continue;
    if (![1, 2, 3, 4, 5, 6].every((index) => parts[index])) throw new Error(`Incomplete fixture ${mid}`);
    const date = dates.filter((entry) => entry.order < node.order).at(-1)?.date ?? null;
    const rawScore = parts[3].text(), rawTime = parts[1].text(), venue = parts[5].text();
    const score = rawScore.match(/^(\d+)\s*[-–:]\s*(\d+)$/);
    const time = rawTime.match(/(?<!\d)([0-2]\d):([0-5]\d)(?!\d)/);
    const kickoff = date && time ? `${date}T${time[1]}:${time[2]}:00+03:00` : null;
    if (!kickoff || Number(time[1]) > 23 || !Number.isFinite(Date.parse(kickoff))) throw new Error(`Missing fixture date ${mid}`);
    const rawStatus = [rawScore, rawTime, venue, node.closest('tr')?.text() ?? ''].join(' ');
    const ended = /انتهت|انتهى|نهاية المباراة|Full[ -]?Time|\bFT\b/i.test(rawStatus);
    let status = 'unconfirmed';
    if (/مؤجل|تأجل|تأجيل/.test(rawStatus)) status = 'postponed';
    else if (/ملغا|ملغي|ألغيت|الغيت/.test(rawStatus)) status = 'cancelled';
    else if (score && Date.parse(kickoff) <= fetchedTime.getTime() && (ended || date < sourceDay)) status = 'finished';
    else if (Date.parse(kickoff) > fetchedTime.getTime()) status = 'scheduled';
    const roundText = parts[6].text();
    const round = roundText.match(/الجولة\s*:?\s*(\d+)/);
    records.push({
      id: `saff-${mid}`, kind: 'match', title: `${home.name} × ${away.name}`,
      body: 'مباراة موثقة من جدول الاتحاد السعودي لكرة القدم. المواعيد المعلنة قابلة للتعديل.',
      image_url: null, source_url: `${sourceUrl}#fixture_td_1_${mid}`, source_date: null,
      verified_at: verifiedAt, published: true,
      details: {
        source_match_id: mid, home: home.name, away: away.name, home_id: home.id, away_id: away.id,
        home_logo: home.logo, away_logo: away.logo, competition, competition_id: competitionId,
        season, round: round ? Number(round[1]) : null, round_label: roundText,
        date, kickoff, venue: venue || 'لم يُعلن الملعب في المصدر', venue_confirmed: Boolean(venue), status,
        home_score: score && status === 'finished' ? Number(score[1]) : null,
        away_score: score && status === 'finished' ? Number(score[2]) : null,
        source_status: rawScore,
        completion_evidence: status === 'finished' ? (ended ? 'explicit_ended' : 'historical_published_score') : null,
        source_pages: [sourceUrl], updated_at: verifiedAt, import_source: 'saff', editor_modified: false,
      },
    });
  }
  if (records.length !== expectedMatches || new Set(records.map((record) => record.id)).size !== expectedMatches) {
    throw new Error(`Incomplete official schedule: ${records.length}/${expectedMatches}`);
  }
  const standing = nodes.find((node) => node.tag === 'div' && node.attrs.id === 'standing');
  if (!standing) throw new Error('Missing official standings');
  let tableRecord = null;
  for (const table of standing.descendants('table')) {
    const rows = [];
    for (const tr of table.descendants('tr')) {
      const td = tr.children.filter((node) => node instanceof HtmlNode && node.tag === 'td');
      if (td.length !== 12) continue;
      const team = teamCell(td[3]);
      if (!team) continue;
      const pointsText = td[11].text(), points = pointsText.match(/^([+-]?\d+)(.*)$/);
      if (!points) throw new Error('Malformed published points');
      const row = {
        position: integer(td[1].text(), 'position'), team: team.name, team_id: team.id,
        logo: absolute(td[2].first('img')?.attrs.src) ?? team.logo,
      };
      ['played', 'won', 'drawn', 'lost', 'goals_for', 'goals_against', 'goal_difference'].forEach((key, index) => {
        row[key] = integer(td[index + 4].text(), key);
      });
      row.points = integer(points[1], 'points');
      if (points[2].trim()) { row.points_note = points[2].trim(); row.source_points_text = pointsText; }
      rows.push(row);
    }
    if (!rows.some((row) => row.team_id === TEAM)) continue;
    if (tableRecord) throw new Error('Ambiguous group standings');
    if (rows.length !== expectedTeams || new Set(rows.map((row) => row.team_id)).size !== expectedTeams ||
      new Set(rows.map((row) => row.position)).size !== expectedTeams ||
      rows.some((row) => row.position < 1 || row.position > expectedTeams || row.played !== row.won + row.drawn + row.lost)) {
      throw new Error('Incomplete or inconsistent group standings');
    }
    const group = [...standing.descendants('p')].filter((node) => node.order < table.order && node.text().includes('المجموعة')).at(-1)?.text() ?? 'مجموعة الوشم';
    tableRecord = {
      id: `saff-standing-${competitionId}-alwashm`, kind: 'standings', title: `ترتيب ${competition} — ${group}`,
      body: 'ترتيب المجموعة كما نشره الاتحاد السعودي وقت التحقق؛ لا يُحسب داخل التطبيق ولا يمثل ترتيبًا مباشرًا.',
      image_url: null, source_url: `${BASE}championship.php?id=${competitionId}#standing`, source_date: null,
      verified_at: verifiedAt, published: true,
      details: { season, competition, competition_id: competitionId, group, rows, updated_at: verifiedAt, import_source: 'saff', editor_modified: false },
    };
  }
  if (!tableRecord) throw new Error('Alwashm group not found');
  return { competition_id: competitionId, season, verified_at: verifiedAt, records: [...records, tableRecord] };
}

export function decodeSource(bytes, contentType) {
  const declared = (contentType ?? '').match(/charset\s*=\s*["']?([^\s;"']+)/i)?.[1];
  // SAFF's HTTP declaration is authoritative; its HTML meta can incorrectly say UTF-8.
  const encoding = declared || 'utf-8';
  if (!/^(utf-8|utf8|windows-1256|cp1256)$/i.test(encoding)) throw new Error('Unsupported source encoding');
  if (/^(windows-1256|cp1256)$/i.test(encoding)) {
    const chunk = new Uint16Array(8192);
    const pieces = [];
    for (let offset = 0; offset < bytes.length; offset += chunk.length) {
      const count = Math.min(chunk.length, bytes.length - offset);
      for (let index = 0; index < count; index++) {
        const byte = bytes[offset + index];
        chunk[index] = byte < 128 ? byte : CP1256[byte - 128];
      }
      pieces.push(String.fromCharCode(...chunk.subarray(0, count)));
    }
    return pieces.join('');
  }
  return new TextDecoder(encoding, { fatal: true }).decode(bytes);
}
