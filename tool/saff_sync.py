#!/usr/bin/env python3
"""Publish verified SAFF snapshots to Supabase from a trusted server/CI only.

Standard library only. Dry-run is the default; --apply enables database writes.
Never place SUPABASE_SECRET_KEY in Flutter, dart-defines, or committed files.
"""
from __future__ import annotations

import argparse
import base64
from copy import deepcopy
from datetime import datetime, timezone, timedelta
import json
import os
from pathlib import Path
import re
import sys
from urllib.error import HTTPError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, build_opener, HTTPRedirectHandler
import unittest

ROOT = Path(__file__).resolve().parents[1]
COLUMNS = ('id', 'kind', 'title', 'body', 'image_url', 'source_url',
           'source_date', 'verified_at', 'published', 'details')
HOSTS = {'www.saff.com.sa', 'saff.com.sa'}


def timestamp(value):
    parsed = datetime.fromisoformat(value.replace('Z', '+00:00'))
    if parsed.tzinfo is None:
        raise ValueError('A verification timestamp must include its time zone')
    return parsed


def prepare(records, include_archive=False, max_age_hours=12, now=None):
    if not isinstance(records, list) or not records:
        raise ValueError('Expected a nonempty SAFF snapshot array')
    latest = max(str(row.get('details', {}).get('season', '')) for row in records)
    now = now or datetime.now(timezone.utc)
    rows = []
    seen = set()
    for original in records:
        row = {key: deepcopy(original.get(key)) for key in COLUMNS}
        details = row['details']
        if not isinstance(details, dict) or not details.get('season'):
            raise ValueError('Missing season/details')
        if not include_archive and details['season'] != latest:
            continue
        if row['kind'] not in {'match', 'standings'}:
            raise ValueError('SAFF sync accepts matches and standings only')
        if not isinstance(row['id'], str) or not re.fullmatch(r'saff-[a-zA-Z0-9_-]{1,190}', row['id']):
            raise ValueError('Unexpected SAFF record ID')
        if row['id'] in seen:
            raise ValueError('Duplicate SAFF record ID')
        seen.add(row['id'])
        source = urlsplit(row['source_url'] or '')
        if source.scheme != 'https' or source.hostname not in HOSTS or source.username or source.password:
            raise ValueError('Only official HTTPS SAFF sources can be published')
        if row['published'] is not True or not row['title']:
            raise ValueError('Expected reviewed published content')
        verified = timestamp(row['verified_at'])
        age = now - verified
        # Archives retain the real time they were originally checked.
        if details['season'] == latest and (age > timedelta(hours=max_age_hours) or age < -timedelta(minutes=5)):
            raise ValueError('Current-season verification is stale or in the future; refresh SAFF before publishing')
        if row['kind'] == 'match':
            if str(details.get('source_match_id')) != row['id'].removeprefix('saff-'):
                raise ValueError('Source match ID does not match record ID')
            if details.get('status') not in {'finished', 'scheduled', 'postponed', 'cancelled', 'unconfirmed'}:
                raise ValueError('Invalid match status')
            for field in ('home', 'away', 'competition', 'venue'):
                if not str(details.get(field, '')).strip():
                    raise ValueError('Missing match identity')
            scores = [details.get('home_score'), details.get('away_score')]
            if details['status'] == 'finished':
                if any(type(score) is not int or score < 0 for score in scores):
                    raise ValueError('Finished match requires explicit integer scores')
            elif any(score is not None for score in scores):
                raise ValueError('Unconfirmed/postponed matches cannot have scores')
        else:
            standings = details.get('rows')
            if not isinstance(standings, list) or not standings:
                raise ValueError('Standings table is empty')
            positions = set()
            for entry in standings:
                if not entry.get('team'):
                    raise ValueError('Missing standings team')
                for field in ('position', 'played', 'won', 'drawn', 'lost', 'goals_for', 'goals_against', 'goal_difference', 'points'):
                    if type(entry.get(field)) is not int:
                        raise ValueError('Invalid standings number')
                    if field not in {'goal_difference', 'points'} and entry[field] < 0:
                        raise ValueError('Negative standings number')
                if entry['position'] < 1 or entry['position'] in positions:
                    raise ValueError('Invalid/duplicate standings position')
                positions.add(entry['position'])
        details['import_source'] = 'saff'
        details['editor_modified'] = False
        row['body'] = row['body'] or ''
        rows.append(row)
    if not any(row['kind'] == 'match' for row in rows) or not any(row['kind'] == 'standings' for row in rows):
        raise ValueError('Both current matches and standings are required')
    return rows


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, response, code, message, headers, new_url):
        # Never forward server credentials to another destination.
        return None


def headers_for(key):
    headers = {'apikey': key, 'Content-Type': 'application/json',
               'Accept': 'application/json', 'User-Agent': 'AlwashmSaffSync/1.0'}
    if key.startswith('sb_secret_'):
        return headers
    try:
        payload = key.split('.')[1]
        claims = json.loads(base64.urlsafe_b64decode(payload + '=' * (-len(payload) % 4)))
    except (IndexError, ValueError, UnicodeError):
        raise ValueError('Use a Supabase secret API key or legacy service_role key') from None
    if claims.get('role') != 'service_role':
        raise ValueError('A server service_role key is required; client keys are not permitted')
    headers['Authorization'] = 'Bearer ' + key
    return headers


class Rest:
    def __init__(self, project_url, key, timeout=25):
        parsed = urlsplit(project_url)
        if parsed.scheme != 'https' or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment or parsed.path not in {'', '/'}:
            raise ValueError('SUPABASE_URL must be the HTTPS project origin')
        self.endpoint = project_url.rstrip('/') + '/rest/v1/content_items'
        self.headers = headers_for(key)
        self.timeout = timeout
        self.opener = build_opener(NoRedirect)

    def request(self, method, params, payload=None, prefer=None):
        headers = dict(self.headers)
        if prefer:
            headers['Prefer'] = prefer
        data = json.dumps(payload, ensure_ascii=False).encode('utf-8') if payload is not None else None
        request = Request(self.endpoint + '?' + urlencode(params), data=data, headers=headers, method=method)
        try:
            with self.opener.open(request, timeout=self.timeout) as response:
                body = response.read(6 * 1024 * 1024 + 1)
        except HTTPError as error:
            # Avoid echoing response bodies, request headers, or the server key.
            raise RuntimeError('Supabase REST request failed with HTTP ' + str(error.code)) from None
        if len(body) > 6 * 1024 * 1024:
            raise ValueError('Supabase response exceeded size limit')
        return json.loads(body) if body else []


def sync(rows, rest):
    """Conditional writes protect edits made even after our initial SELECT."""
    existing = {}
    for start in range(0, len(rows), 80):
        chunk = rows[start:start + 80]
        values = rest.request('GET', {'select': 'id,details,verified_at',
            'id': 'in.(' + ','.join(row['id'] for row in chunk) + ')', 'limit': '80'})
        existing.update({row['id']: row for row in values})
    result = {'inserted': 0, 'updated': 0, 'preserved': 0}
    for row in rows:
        old = existing.get(row['id'])
        if old is None:
            # A concurrent administrator insert wins; it is never overwritten.
            written = rest.request('POST', {'on_conflict': 'id'}, [row],
                prefer='resolution=ignore-duplicates,return=representation')
            result['inserted' if written else 'preserved'] += 1
            continue
        old_details = old.get('details') or {}
        if old_details.get('import_source') != 'saff' or old_details.get('editor_modified') not in (None, False):
            result['preserved'] += 1
            continue
        # Reject rollback and compare the observed verification timestamp too.
        if old.get('verified_at') and timestamp(old['verified_at']) > timestamp(row['verified_at']):
            result['preserved'] += 1
            continue
        params = {'id': 'eq.' + row['id'], 'details->>import_source': 'eq.saff',
            'or': '(details->>editor_modified.is.null,details->>editor_modified.eq.false)',
            'verified_at': 'eq.' + old['verified_at'] if old.get('verified_at') else 'is.null'}
        written = rest.request('PATCH', params, row, prefer='return=representation')
        result['updated' if written else 'preserved'] += 1
    return result


class SyncTests(unittest.TestCase):
    def test_rejects_public_client_key(self):
        with self.assertRaises(ValueError):
            headers_for('sb_publishable_test')

    def test_secret_key_is_not_sent_as_bearer(self):
        self.assertNotIn('Authorization', headers_for('sb_secret_test'))

    def test_admin_edit_is_preserved_and_concurrent_change_is_guarded(self):
        class Fake:
            def __init__(self):self.calls = []
            def request(self, method, params, payload=None, prefer=None):
                self.calls.append((method, params, payload, prefer))
                if method == 'GET':
                    return [{'id': 'saff-1', 'verified_at': '2026-11-01T00:00:00Z',
                             'details': {'import_source': 'saff', 'editor_modified': True}},
                            {'id': 'saff-2', 'verified_at': '2026-11-01T00:00:00Z',
                             'details': {'import_source': 'saff', 'editor_modified': False}}]
                return []  # An admin changed row 2 after the GET.
        fake = Fake()
        rows = [{'id': 'saff-' + str(number), 'verified_at': '2026-11-08T00:00:00Z'} for number in (1, 2)]
        self.assertEqual(sync(rows, fake), {'inserted': 0, 'updated': 0, 'preserved': 2})
        self.assertEqual([call[0] for call in fake.calls], ['GET', 'PATCH'])
        self.assertIn('editor_modified.eq.false', fake.calls[1][1]['or'])
        self.assertEqual(fake.calls[1][1]['verified_at'], 'eq.2026-11-01T00:00:00Z')

    def test_concurrent_insert_does_not_overwrite(self):
        class Fake:
            def request(self, method, params, payload=None, prefer=None):
                if method == 'POST':
                    self.preference = prefer
                return []
        fake = Fake()
        self.assertEqual(sync([{'id': 'saff-1'}], fake)['preserved'], 1)
        self.assertIn('ignore-duplicates', fake.preference)

    def test_older_import_cannot_roll_back_newer_data(self):
        class Fake:
            def __init__(self):self.methods = []
            def request(self, method, params, payload=None, prefer=None):
                self.methods.append(method)
                return [{'id': 'saff-1', 'verified_at': '2026-11-08T00:00:00Z',
                         'details': {'import_source': 'saff', 'editor_modified': False}}]
        fake = Fake()
        self.assertEqual(sync([{'id': 'saff-1', 'verified_at': '2026-11-01T00:00:00Z'}], fake)['preserved'], 1)
        self.assertEqual(fake.methods, ['GET'])

    def test_stale_snapshot_rejected_without_writing(self):
        rows = json.loads((ROOT / 'assets/data/football.json').read_text(encoding='utf-8-sig'))
        future = max(timestamp(row['verified_at']) for row in rows) + timedelta(days=2)
        with self.assertRaisesRegex(ValueError, 'stale'):
            prepare(rows, now=future)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--input', default='assets/data/football.json')
    parser.add_argument('--apply', action='store_true', help='Write to Supabase; default only validates the snapshot')
    parser.add_argument('--include-archive', action='store_true', help='Also seed preserved archive records; their real old verification times are retained')
    parser.add_argument('--max-age-hours', type=float, default=12)
    parser.add_argument('--self-test', action='store_true')
    args = parser.parse_args()
    if args.self_test:
        outcome = unittest.main(argv=[sys.argv[0]], exit=False).result
        return 0 if outcome.wasSuccessful() else 1
    path = (ROOT / args.input).resolve()
    if not path.is_relative_to(ROOT) or path.stat().st_size > 6 * 1024 * 1024:
        raise ValueError('Input must be a snapshot inside this project, at most 6MiB')
    rows = prepare(json.loads(path.read_text(encoding='utf-8-sig')), args.include_archive, args.max_age_hours)
    summary = {'mode': 'apply' if args.apply else 'dry-run', 'records': len(rows)}
    if args.apply:
        project_url = os.environ.get('SUPABASE_URL', '')
        key = os.environ.get('SUPABASE_SECRET_KEY') or os.environ.get('SUPABASE_SERVICE_ROLE_KEY', '')
        if not project_url or not key:
            raise ValueError('Set server-only SUPABASE_URL and SUPABASE_SECRET_KEY environment variables')
        summary.update(sync(rows, Rest(project_url, key)))
    print(json.dumps(summary))
    return 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (ValueError, RuntimeError, OSError, KeyError) as error:
        print('SAFF sync failed: ' + str(error), file=sys.stderr)
        sys.exit(1)
