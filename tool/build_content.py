#!/usr/bin/env python3
"""Merge reviewed snapshots. No network or database writes; never invent rows."""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
from urllib.parse import urlsplit, urlunsplit, unquote

ROOT=Path(__file__).resolve().parents[1]

def read(path):
    data=json.loads((ROOT/path).read_text(encoding='utf-8-sig'))
    if not isinstance(data,list) or any(not isinstance(row,dict) or not row.get('id') for row in data):
        raise ValueError(f'{path}: expected an array of content records')
    return data

def canonical_url(value):
    if not value:return ''
    parts=urlsplit(value)
    return unquote(urlunsplit((parts.scheme,parts.netloc.lower(),parts.path.rstrip('/'),parts.query,'')))

def verify_football(rows):
    snapshot=ROOT/'assets/data/football.json'
    digest=hashlib.sha256(snapshot.read_text(encoding='utf-8-sig').encode('utf-8')).hexdigest()
    candidates=[ROOT/'imported/saff/coverage.json',ROOT/'docs/FOOTBALL_COUNTS.json']
    coverage=None
    for candidate in candidates:
        if candidate.exists():
            value=json.loads(candidate.read_text(encoding='utf-8-sig'))
            if value.get('snapshot_sha256')==digest:
                coverage=value
                break
    if coverage is None:
        raise ValueError('Football coverage/hash missing or mismatched; finish the source import before merging')
    matches=[row for row in rows if row['kind']=='match']
    actual=dict(Counter(row['details']['season'] for row in matches))
    if actual!=coverage['final_counts']:
        raise ValueError(f'Football count mismatch: {actual} != {coverage["final_counts"]}')
    if len({row['id'] for row in matches})!=len(matches):
        raise ValueError('Duplicate football record IDs')
    return coverage
def combine():
    legacy=read('assets/data/legacy_v1.json')
    football=read('assets/data/football.json')
    verify_football(football)
    club_path=Path('assets/data/club_content.json')
    club=read(club_path) if (ROOT/club_path).exists() else []
    records={row['id']:row for row in legacy if row['kind']!='match'}
    for row in football+club:
        if row['kind'] in {'match','standings'} and urlsplit(row.get('source_url','')).hostname in {'saff.com.sa','www.saff.com.sa'}:
            row={**row,'details':{**row['details'],'import_source':'saff','editor_modified':False}}
        records[row['id']]=row
    # A newer import of the same news page replaces the old snapshot ID.
    news={}
    for key,row in list(records.items()):
        if row['kind']!='news':continue
        source=canonical_url(row.get('source_url'))
        if not source:continue
        old=news.get(source)
        if old and old!=key:records.pop(old,None)
        news[source]=key
    result=sorted(records.values(),key=lambda row:(row['kind'],row['id']))
    fixture_ids=set()
    for row in result:
        if row['kind']=='match':
            identity=row['details'].get('source_match_id',row['id'])
            if identity in fixture_ids:raise ValueError(f'Duplicate source match: {identity}')
            fixture_ids.add(identity)
    return result

def report(rows):
    seasons=defaultdict(Counter)
    for row in rows:
        if row['kind']=='match':
            d=row['details'];seasons[d['season']][d['status']]+=1
    return {'records':len(rows),'counts':dict(Counter(row['kind'] for row in rows)),
        'seasons':{season:dict(counts) for season,counts in sorted(seasons.items(),reverse=True)},
        'latest_source_check':max((row.get('verified_at') or '' for row in rows),default=None)}


def team_logo_assets(records):
    """Resolve verified official crest URLs to already downloaded app assets."""
    result={}
    folder=(ROOT/'assets/images/teams').resolve()
    def add(source,asset):
        if not isinstance(source,str) or not isinstance(asset,str):return
        parsed=urlsplit(source)
        if parsed.scheme!='https' or parsed.hostname not in {'saff.com.sa','www.saff.com.sa'}:return
        if not asset.startswith('assets/images/teams/'):return
        path=(ROOT/asset).resolve()
        if not path.is_relative_to(folder) or not path.is_file():return
        if source in result and result[source]!=asset:
            raise ValueError('Conflicting bundled logo paths for '+source)
        result[source]=asset
    for record in records:
        details=record.get('details',{})
        if record['kind']=='match':
            for side in ('home','away'):
                add(details.get(side+'_logo_source'),details.get(side+'_logo'))
        elif record['kind']=='standings':
            for row in details.get('rows',[]):
                add(row.get('logo_source'),row.get('logo'))
    return dict(sorted(result.items()))


def team_logos_dart(records):
    def literal(value):
        escaped=value.replace('\\','\\\\').replace("'","\\'").replace('$','\\$')
        return "'"+escaped+"'"
    mapping=team_logo_assets(records)
    lines=['// Generated by tool/build_content.py from verified SAFF logo provenance.',
        '// Keep remote results compatible with bundled crests on web and offline.',
        'const Map<String, String> teamLogoAssets = {']
    for source,asset in mapping.items():
        lines.extend(['  '+literal(source)+':','      '+literal(asset)+','])
    return '\n'.join(lines+['};',''])

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check',action='store_true',help='Check committed snapshot matches source files')
    args=parser.parse_args()
    rows=combine()
    target=ROOT/'assets/data/content.json'
    logos_target=ROOT/'lib/team_logos.dart'
    logos_source=team_logos_dart(read('assets/data/football.json'))
    if args.check:
        if read('assets/data/content.json')!=rows:raise ValueError('content.json is stale; run py tool/build_content.py')
        if not logos_target.exists() or logos_target.read_text(encoding='utf-8-sig')!=logos_source:
            raise ValueError('team_logos.dart is stale; run py tool/build_content.py')
    else:
        target.write_text(json.dumps(rows,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
        logos_target.write_text(logos_source,encoding='utf-8')
        coverage=verify_football(read('assets/data/football.json'))
        summary={key:coverage[key] for key in ['checked_at','mode','current_season','current_competition_id','snapshot_sha256','snapshot_hash_normalization','snapshot_match_count','team_id','final_counts','standing_rows','errors','conflicts','api','additional_competitions','team_tabs','round_checks'] if key in coverage}
        summary['snapshot_sha256']=hashlib.sha256((ROOT/'assets/data/football.json').read_text(encoding='utf-8-sig').encode('utf-8')).hexdigest()
        (ROOT/'docs/FOOTBALL_COUNTS.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
        (ROOT/'docs/CONTENT_COUNTS.json').write_text(json.dumps(report(rows),ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(report(rows),ensure_ascii=True))

if __name__=='__main__':main()
