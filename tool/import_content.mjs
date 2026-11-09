#!/usr/bin/env node
// Offline content import. Never connects to Supabase or embeds credentials.
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname, resolve, relative, isAbsolute, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { spawnSync } from 'node:child_process';

const root = fileURLToPath(new URL('../', import.meta.url));
const maxBytes = 5 * 1024 * 1024;
const kinds = new Set(['club', 'news', 'match', 'player', 'achievement', 'album', 'video', 'standings']);
const statuses = new Set(['scheduled', 'live', 'finished', 'postponed', 'cancelled', 'unconfirmed']);
const help = `Usage (Node 20+):
  node tool/import_content.mjs --help
  node tool/import_content.mjs --validate
  node tool/import_content.mjs --seed-sql --output supabase/seed.sql
  node tool/import_content.mjs --fetch-rss --output imported/news-drafts.json
  node tool/import_content.mjs --input imported/news-drafts.json --validate
  node tool/import_content.mjs --input imported/news-drafts.json --seed-sql --output imported/news-drafts.sql

Default input: assets/data/content.json. No database connection or automatic cron.
RSS fetching delegates to the secure XML parser in tool/import_rss.ps1.
Every news row from --input is forced to an unverified draft.
SQL updates unchanged SAFF imports only; admin edits and existing news are preserved.
Output must remain inside this project. Review SQL before running as project owner.
`;

function fail(message) { throw new Error(message); }
function projectPath(value) {
  const path = resolve(root, value);
  const rel = relative(root, path);
  if (!rel || rel === '..' || rel.startsWith(`..${sep}`) || isAbsolute(rel)) {
    fail('File path must be inside this project.');
  }
  const first = rel.split(sep)[0].toLowerCase();
  if (['.git', '.backups', 'config'].includes(first) || rel.split(sep).some(p => p.startsWith('.env'))) {
    fail('Configuration, backup, and Git paths are protected.');
  }
  return path;
}
function https(value) {
  if (typeof value !== 'string') return false;
  try {
    const url = new URL(value);
    return url.protocol === 'https:' && !!url.hostname && !url.username && !url.password && !/\s/.test(value);
  } catch { return false; }
}
function instant(value) {
  if (typeof value !== 'string') return false;
  const match = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})(?::(\d{2})(?:\.\d{1,9})?)?(Z|[+-]\d{2}:\d{2})$/.exec(value);
  if (!match || !Number.isFinite(Date.parse(value))) return false;
  const [, year, month, day, hour, minute, second = '0', zone] = match;
  const calendar = new Date(Date.UTC(+year, +month - 1, +day));
  return calendar.getUTCFullYear() === +year && calendar.getUTCMonth() === +month - 1 &&
    calendar.getUTCDate() === +day && +hour < 24 && +minute < 60 && +second < 60 &&
    (zone === 'Z' || (+zone.slice(1, 3) <= 14 && +zone.slice(4, 6) < 60));
}
function validate(rows) {
  if (!Array.isArray(rows)) fail('Input must be a JSON array.');
  if (rows.length > 5000) fail('Too many records (maximum 5000).');
  const seen = new Set();
  for (const [index, row] of rows.entries()) {
    const problem = message => fail(`Record ${index + 1}: ${message}`);
    if (!row || typeof row !== 'object' || Array.isArray(row)) problem('expected an object');
    if (typeof row.id !== 'string' || !row.id.trim() || row.id.length > 200) problem('invalid id');
    if (seen.has(row.id)) problem('duplicate id');
    seen.add(row.id);
    if (!kinds.has(row.kind)) problem('invalid content kind');
    if (typeof row.title !== 'string' || !row.title.trim() || row.title.length > 500) problem('invalid title');
    if (row.body != null && typeof row.body !== 'string') problem('body must be text');
    if (typeof row.published !== 'boolean') problem('published must be boolean');
    if (!row.details || typeof row.details !== 'object' || Array.isArray(row.details)) problem('details must be an object');
    if (row.source_url != null && !https(row.source_url)) problem('source_url must be HTTPS');
    for (const name of ['source_date', 'verified_at']) {
      if (row[name] != null && !instant(row[name])) problem(`${name} must be an ISO timestamp with an offset`);
    }
    if (row.published && (!https(row.source_url) || !instant(row.verified_at))) problem('published records require source and verification');
    if (row.image_url != null && !https(row.image_url) && !row.image_url.startsWith('assets/')) problem('image_url must be HTTPS or a bundled asset');
    if (row.kind === 'match') {
      const d = row.details;
      if (!statuses.has(d.status)) problem('invalid match status');
      for (const key of ['home', 'away', 'competition', 'season', 'venue']) {
        if (typeof d[key] !== 'string' || !d[key].trim()) problem(`match ${key} is required`);
      }
      if (['scheduled', 'live', 'finished'].includes(d.status) && !instant(d.kickoff)) problem('match kickoff is required');
      if (d.kickoff != null && !instant(d.kickoff)) problem('invalid kickoff');
      for (const score of ['home_score', 'away_score']) {
        if (['live', 'finished'].includes(d.status)) {
          if (!Number.isSafeInteger(d[score]) || d[score] < 0) problem('live and finished matches require non-negative integer scores');
        } else if (d[score] != null) problem('only live or finished matches may have scores');
      }
    }
    if (row.kind === 'album' && (!Array.isArray(row.details.images) || row.details.images.some(url => !https(url) && !(typeof url === 'string' && url.startsWith('assets/'))))) problem('album images must be HTTPS URLs or bundled assets');
    if (row.kind === 'video' && !https(row.details.url)) problem('video URL must be HTTPS');
    if (row.kind === 'player' && row.published) {
      if (!String(row.details.season ?? '').trim()) problem('published player requires a season');
      if (!https(row.details.roster_evidence_url ?? row.source_url)) problem('published player requires current roster evidence');
      if (row.details.number != null && (!Number.isInteger(row.details.number) || row.details.number < 0)) problem('invalid documented jersey number');
    }
    if (row.kind === 'standings' && row.published) {
      const d=row.details;
      for(const key of ['season','competition','group']) if(!String(d[key]??'').trim()) problem(`standings ${key} is required`);
      if(!Array.isArray(d.rows)||!d.rows.length) problem('published standings require rows');
      const positions=new Set();
      for(const entry of d.rows){
        if(typeof entry.team!=='string'||!entry.team.trim()) problem('standings team is required');
        for(const key of ['position','played','won','drawn','lost','goals_for','goals_against','goal_difference','points']){
          if(!Number.isSafeInteger(entry[key]))problem(`standings ${key} must be an integer`);
          if(!['points','goal_difference'].includes(key)&&entry[key]<0)problem('negative standings value');
        }
        if(entry.position<1||positions.has(entry.position))problem('standings positions must be positive and unique');
        positions.add(entry.position);
      }
    }
    if (row.kind === 'achievement' && row.published && !String(row.details.year ?? '').trim()) problem('published achievement requires year');
  }
  return rows;
}
function literal(value) {
  if (value == null) return 'null';
  if (String(value).includes('\0')) fail('SQL values cannot contain NUL.');
  // E literals escape backslashes and quotes regardless of server string settings.
  return `E'${String(value).replaceAll('\\', '\\\\').replaceAll("'", "''")}'`;
}
function sql(rows) {
  const columns = ['id', 'kind', 'title', 'body', 'image_url', 'source_url', 'source_date', 'verified_at', 'published', 'details'];
  if (!rows.length) return '-- No records to import.\n';
  const values = rows.map(row => `  (${columns.map(key => key === 'published' ? String(row.published) :
    key === 'details' ? `${literal(JSON.stringify(row.details))}::jsonb` : literal(row[key] ?? (key === 'body' ? '' : null))).join(', ')})`);
  return `-- Generated from reviewed JSON; run schema.sql first. No credentials.\n-- Imported SAFF rows may refresh; editor_modified=true and other existing records are preserved.\nbegin;\ninsert into public.content_items (${columns.join(', ')})\nvalues\n${values.join(',\n')}\non conflict (id) do update set\n  kind=excluded.kind,title=excluded.title,body=excluded.body,image_url=excluded.image_url,\n  source_url=excluded.source_url,source_date=excluded.source_date,verified_at=excluded.verified_at,\n  published=excluded.published,details=excluded.details\nwhere public.content_items.details->>'import_source'='saff'\n  and excluded.details->>'import_source'='saff'\n  and coalesce(public.content_items.details->>'editor_modified','false')='false';\ncommit;\n`;
}

try {
  const args = process.argv.slice(2);
  const options = {};
  for (let index = 0; index < args.length; index++) {
    const flag = args[index];
    if (['--input', '--output'].includes(flag)) {
      const value = args[++index];
      if (!value || value.startsWith('--')) fail(`Missing value for ${flag}`);
      options[flag.slice(2)] = value;
    } else if (['--help', '--validate', '--seed-sql', '--fetch-rss'].includes(flag)) {
      options[flag.slice(2)] = true;
    } else fail(`Unknown argument: ${flag}`);
  }
  if (options.help || !args.length) { console.log(help); process.exit(0); }
  if (options['fetch-rss']) {
    if (options.input || options['seed-sql'] || options.validate) fail('--fetch-rss is a separate step.');
    const output = projectPath(options.output ?? 'imported/news-drafts.json');
    const shell = process.platform === 'win32' ? 'powershell.exe' : 'pwsh';
    const result = spawnSync(shell, ['-NoProfile', '-NonInteractive', '-File',
      resolve(root, 'tool/import_rss.ps1'), '-Output', output, '-TimeoutSeconds', '15'],
    { encoding: 'utf8', timeout: 25000, maxBuffer: 1024 * 1024 });
    if (result.error) fail(`RSS process failed: ${result.error.message}`);
    if (result.stdout) process.stdout.write(result.stdout);
    if (result.status !== 0) fail('RSS import failed or timed out. Use a saved XML file or retry later.');
    process.exit(0);
  }
  if (!options.validate && !options['seed-sql']) fail('Choose --validate or --seed-sql.');
  const bytes = readFileSync(projectPath(options.input ?? 'assets/data/content.json'));
  if (bytes.length > maxBytes) fail('Input exceeds 5 MiB.');
  let rows = JSON.parse(bytes.toString('utf8').replace(/^\uFEFF/, ''));
  if (options.input && Array.isArray(rows)) {
    // External news must be reviewed and published by an approved admin later.
    rows = rows.map(row => row?.kind === 'news' ? { ...row, published: false, verified_at: null } : row);
  }
  validate(rows);
  const counts = Object.fromEntries([...kinds].map(kind => [kind, rows.filter(row => row.kind === kind).length]));
  if (options.validate) console.log(`Validated ${rows.length} records: ${JSON.stringify(counts)}`);
  if (options['seed-sql']) {
    const output = projectPath(options.output ?? 'supabase/seed.sql');
    if (!output.toLowerCase().endsWith('.sql')) fail('SQL output must end in .sql.');
    mkdirSync(dirname(output), { recursive: true });
    writeFileSync(output, sql(rows), 'utf8');
    console.log(`Generated SQL for ${rows.length} records: ${relative(root, output)}`);
  }
} catch (error) {
  console.error(`Import failed: ${error.message}`);
  process.exitCode = 1;
}
