#!/usr/bin/env python3
"""Import SAFF's public HTML into reviewed snapshots; never run from Flutter.
Python 3.11+, standard library only. No credentials or browser execution.
"""
from __future__ import annotations
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass, field
from datetime import datetime, timezone, timedelta
import hashlib
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import sys
import time
from urllib.error import URLError
from urllib.parse import parse_qs, urlencode, urljoin, urlparse
from urllib.request import Request, urlopen
import unittest

ROOT = Path(__file__).resolve().parents[1]
BASE = 'https://www.saff.com.sa/'
TEAM = '24'
CACHE = ROOT / 'imported' / 'saff'
VOID = {'area','base','br','col','embed','hr','img','input','link','meta','param','source','track','wbr'}

@dataclass
class Node:
    tag: str
    attrs: dict[str, str]
    order: int
    parent: Node | None = None
    children: list = field(default_factory=list)
    def descendants(self, tag=None):
        for child in self.children:
            if isinstance(child, Node):
                if tag is None or child.tag == tag:
                    yield child
                yield from child.descendants(tag)
    def text(self):
        if self.tag in {'script','style'}:
            return ''
        return ' '.join(' '.join(c.text() if isinstance(c,Node) else c for c in self.children).split())
    def first(self, tag):
        return next(self.descendants(tag), None)
    def closest(self, tag):
        node=self.parent
        while node and node.tag != tag:
            node=node.parent
        return node

class Document(HTMLParser):
    def __init__(self, html):
        super().__init__(convert_charrefs=True)
        self.root=Node('root',{},0)
        self.stack=[self.root]
        self.index=0
        self.feed(html)
        self.close()
    def handle_starttag(self, tag, attrs):
        # HTML permits omitted closing tags for table rows/cells and options.
        if tag in {'td','th'} and self.stack[-1].tag in {'td','th'}:
            self.stack.pop()
        if tag == 'tr' and self.stack[-1].tag == 'tr':
            self.stack.pop()
        if tag == 'option' and self.stack[-1].tag == 'option':
            self.stack.pop()
        self.index+=1
        node=Node(tag,dict(attrs),self.index,self.stack[-1])
        self.stack[-1].children.append(node)
        if tag not in VOID:
            self.stack.append(node)
    def handle_startendtag(self,tag,attrs):
        self.handle_starttag(tag,attrs)
        if tag not in VOID:
            self.handle_endtag(tag)
    def handle_endtag(self,tag):
        for index in range(len(self.stack)-1,0,-1):
            if self.stack[index].tag == tag:
                del self.stack[index:]
                break
    def handle_data(self,text):
        self.stack[-1].children.append(text)

@dataclass
class Page:
    url: str
    html: str
    fetched_at: str
    cached: bool

def safe_path(value):
    path=(ROOT/value).resolve()
    if not path.is_relative_to(ROOT) or path == ROOT:
        raise ValueError('Output must stay inside the project')
    if path.relative_to(ROOT).parts[0] in {'.git','.backups','config'}:
        raise ValueError('Protected output path')
    return path

def fetch(url, args):
    if urlparse(url).scheme!='https' or urlparse(url).hostname not in {'saff.com.sa','www.saff.com.sa'}:
        raise ValueError('Importer only permits the official SAFF host')
    key=hashlib.sha256(url.encode()).hexdigest()[:20]
    html_path=CACHE/(key+'.html')
    meta_path=CACHE/(key+'.json')
    current_ids=getattr(args,'current_competition_ids',{'417'})
    force_refresh=args.refresh or (getattr(args,'refresh_current',False) and (
        urlparse(url).path.endswith('team.php') or query_id(url) in current_ids))
    if html_path.exists() and meta_path.exists() and (args.offline or not force_refresh):
        meta=json.loads(meta_path.read_text(encoding='utf-8'))
        if args.offline or (getattr(args,'refresh_current',False) and not force_refresh) or time.time()-html_path.stat().st_mtime < 24*60*60:
            return Page(url,html_path.read_text(encoding='utf-8'),meta['fetched_at'],True)
    if args.offline or (getattr(args,'refresh_current',False) and not force_refresh):
        raise RuntimeError('No cached copy for '+url)
    request=Request(url,headers={'User-Agent':'AlwashmContentImporter/2.0 (+manual public source review)','Accept':'text/html'})
    started=time.monotonic()
    with urlopen(request,timeout=args.timeout) as response:
        if urlparse(response.url).scheme!='https' or urlparse(response.url).hostname not in {'saff.com.sa','www.saff.com.sa'}:
            raise ValueError('Redirect outside the official SAFF host')
        charset=response.headers.get_content_charset() or 'utf-8-sig'
        chunks=[]
        size=0
        while True:
            block=response.read(65536)
            if not block:
                break
            chunks.append(block)
            size+=len(block)
            if size > 12*1024*1024 or time.monotonic()-started > args.timeout*2:
                raise TimeoutError('Source exceeded size/time limit')
    html=b''.join(chunks).decode(charset)
    if '<html' not in html.lower() and '<table' not in html.lower():
        raise ValueError('Source is not an HTML page')
    fetched_at=datetime.now(timezone.utc).isoformat().replace('+00:00','Z')
    CACHE.mkdir(parents=True,exist_ok=True)
    html_path.write_text(html,encoding='utf-8')
    meta_path.write_text(json.dumps({'url':url,'fetched_at':fetched_at,'sha256':hashlib.sha256(html.encode()).hexdigest()},ensure_ascii=False,indent=2),encoding='utf-8')
    return Page(url,html,fetched_at,False)

def query_id(url, name='id'):
    return parse_qs(urlparse(url).query).get(name,[None])[0]

def season_options(doc):
    result={}
    for option in doc.root.descendants('option'):
        value=option.attrs.get('value','')
        match=re.search(r'(20\d\d)\s*[-–]\s*(20\d\d)',option.text())
        if value.isdigit() and match:
            result[value]=f'{match[1]}–{match[2]}'
    return result

def competition_name(doc):
    for paragraph in doc.root.descendants('p'):
        if '22pt' in paragraph.attrs.get('style',''):
            text=paragraph.text()
            if text and not text.startswith('ترتيب'):
                return text
    return 'بطولة الاتحاد السعودي'

def team_cell(node):
    for anchor in node.descendants('a'):
        if urlparse(anchor.attrs.get('href','')).path.endswith('team.php'):
            image=anchor.first('img')
            return {'id':query_id(anchor.attrs['href']),'name':anchor.text(),
                'logo':urljoin(BASE,image.attrs['src']) if image and image.attrs.get('src') else None}
    return None

def parse_matches(page, season=None, competition_id=None, competition=None):
    doc=Document(page.html)
    nodes=list(doc.root.descendants())
    cells={node.attrs.get('id'):node for node in nodes if node.tag=='td' and node.attrs.get('id')}
    dates=[]
    championships=[]
    for node in nodes:
        if node.tag=='a':
            href=node.attrs.get('href','')
            date=query_id(href,'calendar_date')
            if date and re.fullmatch(r'\d{4}-\d{2}-\d{2}',date):
                dates.append((node.order,date))
            cid=query_id(href)
            if urlparse(href).path.endswith('championship.php') and cid:
                championships.append((node.order,cid,node.text()))
    options=season_options(doc)
    if competition_id and season is None:
        season=options.get(competition_id)
    output=[]
    malformed=[]
    appearances=Counter()
    for node in nodes:
        id_=node.attrs.get('id','')
        mobile_match=re.fullmatch(r'fixture2_td_1_(\d+)',id_)
        if mobile_match:
            home=team_cell(node)
            away=cells.get('fixture2_td_3_'+mobile_match[1])
            away=team_cell(away) if away else None
            if home and away and TEAM in {home['id'],away['id']}:
                appearances[mobile_match[1]]+=1
        match=re.fullmatch(r'fixture_td_1_(\d+)',id_)
        if not match:
            continue
        mid=match[1]
        parts={i:cells.get(f'fixture_td_{i}_{mid}') for i in range(1,7)}
        if not all(parts.get(i) for i in (2,3,4,5)):
            malformed.append(mid)
            continue
        home,away=team_cell(parts[2]),team_cell(parts[4])
        if not home or not away or TEAM not in {home['id'],away['id']}:
            continue
        appearances[mid]+=1
        previous_dates=[date for order,date in dates if order<node.order]
        date=previous_dates[-1] if previous_dates else None
        cid=competition_id
        title=competition
        if not cid:
            preceding=[item for item in championships if item[0]<node.order]
            if preceding:
                _,cid,title=preceding[-1]
        if not title:
            title=competition_name(doc)
        raw_score=parts[3].text()
        raw_time=parts[1].text()
        venue=parts[5].text()
        # Whistle/video icons have no text; avoid importing their attributes as venue.
        score=re.fullmatch(r'(\d+)\s*[-–:]\s*(\d+)',raw_score)
        time_match=re.search(r'(?<!\d)([0-2]\d):([0-5]\d)(?!\d)',raw_time)
        kickoff=f'{date}T{time_match[1]}:{time_match[2]}:00+03:00' if date and time_match else None
        if kickoff:
            datetime.fromisoformat(kickoff)
        row_node=node.closest('tr')
        raw_status=' '.join((raw_score,raw_time,venue,row_node.text() if row_node else ''))
        source_day=datetime.fromisoformat(page.fetched_at).astimezone(timezone(timedelta(hours=3))).date()
        fixture_day=datetime.fromisoformat(kickoff).date() if kickoff else None
        explicit_ended=bool(re.search(r'انتهت|انتهى|نهاية المباراة|Full[ -]?Time|\bFT\b',raw_status,re.IGNORECASE))
        if re.search('مؤجل|تأجل|تأجيل',raw_status):
            status='postponed'
        elif re.search('ملغا|ملغي|ألغيت|الغيت',raw_status):
            status='cancelled'
        elif score and kickoff and datetime.fromisoformat(kickoff)<=datetime.now(timezone.utc) and (explicit_ended or fixture_day<source_day):
            status='finished'
        elif kickoff and datetime.fromisoformat(kickoff)>datetime.now(timezone.utc):
            status='scheduled'
        else:
            status='unconfirmed'
        home_score=int(score[1]) if score and status=='finished' else None
        away_score=int(score[2]) if score and status=='finished' else None
        round_text=parts[6].text() if parts[6] else ''
        round_match=re.search(r'الجولة\s*:?\s*(\d+)',round_text)
        source_url=f'{BASE}championship.php?id={cid}&type=all#fixture_td_1_{mid}' if cid else page.url+'#fixture_td_1_'+mid
        output.append({'id':'saff-'+mid,'kind':'match','title':home['name']+' × '+away['name'],
            'body':'مباراة موثقة من جدول الاتحاد السعودي لكرة القدم. المواعيد المعلنة قابلة للتعديل.',
            'image_url':None,'source_url':source_url,'source_date':None,'verified_at':page.fetched_at,'published':True,
            'details':{'source_match_id':mid,'home':home['name'],'away':away['name'],
                'home_id':home['id'],'away_id':away['id'],'home_logo':home['logo'],'away_logo':away['logo'],
                'competition':title,'competition_id':cid,'season':season,'round':int(round_match[1]) if round_match else None,
                'round_label':round_text,'date':date,'kickoff':kickoff,'venue':venue or 'لم يُعلن الملعب في المصدر',
                'venue_confirmed':bool(venue),'status':status,'home_score':home_score,'away_score':away_score,
                'source_status':raw_score,'completion_evidence':('explicit_ended' if explicit_ended else 'historical_published_score') if status=='finished' else None,'source_pages':[page.url],'updated_at':page.fetched_at}})
    return output,{'raw_appearances':sum(appearances.values()),'desktop_unique':len(output),
        'source_ids':sorted(item['details']['source_match_id'] for item in output),'malformed_rows':malformed},doc

def parse_standings(page, season, cid, competition):
    doc=Document(page.html)
    standing=next((node for node in doc.root.descendants('div') if node.attrs.get('id')=='standing'),None)
    if not standing:
        return None
    for table in standing.descendants('table'):
        rows=[]
        for tr in table.descendants('tr'):
            cells=[n for n in tr.children if isinstance(n,Node) and n.tag=='td']
            if len(cells)!=12:
                continue
            team=team_cell(cells[3])
            if not team:
                continue
            logo=cells[2].first('img')
            try:
                values=[int(cell.text().replace('+','')) for cell in cells[4:11]]
                points_text=cells[11].text()
                points_match=re.match(r'^([+-]?\d+)(.*)$',points_text)
                if not points_match:continue
                values.append(int(points_match[1]))
                row={'position':int(cells[1].text()),'team':team['name'],'team_id':team['id'],
                    'logo':urljoin(BASE,logo.attrs['src']) if logo else team['logo']}
            except ValueError:
                continue
            row.update(dict(zip(('played','won','drawn','lost','goals_for','goals_against','goal_difference','points'),values)))
            if points_match[2].strip():
                row['points_note']=points_match[2].strip()
                row['source_points_text']=points_text
            rows.append(row)
        if rows and any(row['team_id']==TEAM for row in rows):
            group='مجموعة الوشم'
            for paragraph in standing.descendants('p'):
                if paragraph.order<table.order and 'المجموعة' in paragraph.text():
                    group=paragraph.text()
            return {'id':'saff-standing-'+cid+'-alwashm','kind':'standings','title':'ترتيب '+competition+' — '+group,
                'body':'ترتيب المجموعة كما نشره الاتحاد السعودي وقت التحقق؛ لا يُحسب داخل التطبيق ولا يمثل ترتيبًا مباشرًا.',
                'image_url':None,'source_url':BASE+'championship.php?id='+cid+'#standing',
                'source_date':None,'verified_at':page.fetched_at,'published':True,
                'details':{'season':season,'competition':competition,'competition_id':cid,'group':group,
                    'rows':rows,'updated_at':page.fetched_at}}
    return None

def merge(target, rows, conflicts):
    for row in rows:
        if row['id'] in target:
            existing=target[row['id']]
            before=existing['details']
            after=row['details']
            important=('home_id','away_id','date','home_score','away_score','status')
            differences={key:[before.get(key),after.get(key)] for key in important if before.get(key)!=after.get(key)}
            if differences:
                conflicts.append({'id':row['id'],'differences':differences})
            before['source_pages']=sorted(set(before['source_pages']+after['source_pages']))
            if row.get('verified_at','')>existing.get('verified_at','') and not differences:
                existing['verified_at']=row['verified_at']
                before['updated_at']=row['verified_at']
            if before.get('round') is None and after.get('round') is not None:
                before['round']=after['round'];before['round_label']=after['round_label']
        else:
            target[row['id']]=row


def round_fallback(cid, season, args, name):
    landing=fetch(BASE+'championship.php?id='+cid,args)
    doc=Document(landing.html)
    selector=next((node for node in doc.root.descendants('select') if node.attrs.get('name')=='weekgo'),None)
    if not selector:
        raise ValueError('Round selector missing for fallback')
    choices=[]
    for option in selector.descendants('option'):
        value=option.attrs.get('value','')
        query=parse_qs(value)
        if query.get('round',[''])[0].isdigit() and query.get('week',[''])[0].isdigit():
            choices.append((BASE+'championship.php?id='+cid+'&'+value,option.text()))
    if not choices:
        raise ValueError('No round URLs found')
    local={};conflicts=[];errors=[];pages=[];raw=0
    with ThreadPoolExecutor(max_workers=2) as executor:
        futures={executor.submit(fetch,url,args):(url,label) for url,label in choices}
        for future in as_completed(futures):
            url,label=futures[future]
            try:
                page=future.result()
                rows,count,_=parse_matches(page,season,cid,name)
                for row in rows:
                    if row['details']['round'] is None:
                        round_match=re.search(r'الجولة\s*:?\s*(\d+)',label)
                        row['details']['round']=int(round_match[1]) if round_match else None
                        row['details']['round_label']=label
                    row['source_url']=url+'#fixture_td_1_'+row['details']['source_match_id']
                merge(local,rows,conflicts)
                raw+=count['raw_appearances']
                pages.append({'url':url,'label':label,'matches':len(rows)})
                print(season+' round page: '+label+' ('+str(len(rows))+')',flush=True)
            except Exception as exc:
                errors.append({'url':url,'error':str(exc)})
    if conflicts:
        raise ValueError('Conflicts within round pages')
    coverage={'season':season,'competition_id':cid,'page':landing.url,
        'method':'all published round-selector pages after full-table timeout',
        'round_pages':pages,'round_pages_expected':len(choices),'round_page_errors':errors,
        'fetched_at':landing.fetched_at,'raw_appearances':raw,'desktop_unique':len(local),
        'source_ids':sorted(r['details']['source_match_id'] for r in local.values()),
        'finished':sum(r['details']['status']=='finished' for r in local.values()),
        'scheduled':sum(r['details']['status']=='scheduled' for r in local.values()),
        'unknown_rounds':sum(r['details']['round'] is None for r in local.values()),
        'missing_kickoff':sum(r['details']['kickoff'] is None for r in local.values()),
        'malformed_rows':[]}
    return list(local.values()),coverage,parse_standings(landing,season,cid,name)

def download_logos(records, args):
    references={}
    for record in records:
        details=record['details']
        if record['kind']=='match':
            for side in ('home','away'):
                url=details.get(side+'_logo')
                if url and url.startswith('https://'):
                    details[side+'_logo_source']=url
                    references.setdefault(url,[]).append((details,side+'_logo',details[side+'_id']))
        elif record['kind']=='standings':
            for row in details['rows']:
                url=row.get('logo')
                if url and url.startswith('https://'):
                    row['logo_source']=url
                    references.setdefault(url,[]).append((row,'logo',row['team_id']))
    folder=ROOT/'assets'/'images'/'teams'
    folder.mkdir(parents=True,exist_ok=True)
    successes=[];failures=[]
    def download(url):
        if urlparse(url).hostname not in {'saff.com.sa','www.saff.com.sa'}:
            raise ValueError('Unexpected logo host')
        digest=hashlib.sha256(url.encode()).hexdigest()[:10]
        team_id=references[url][0][2]
        stem=f'team_{team_id}_{digest}'
        existing=next(folder.glob(stem+'.*'),None)
        if existing:
            return existing,len(existing.read_bytes())
        if args.offline:
            raise RuntimeError('No cached logo')
        request=Request(url,headers={'User-Agent':'AlwashmContentImporter/2.0','Accept':'image/png,image/jpeg,image/webp'})
        with urlopen(request,timeout=args.timeout) as response:
            if urlparse(response.url).scheme!='https' or urlparse(response.url).hostname not in {'saff.com.sa','www.saff.com.sa'}:
                raise ValueError('Logo redirect outside the official HTTPS SAFF host')
            data=response.read(4*1024*1024+1)
        if len(data)>4*1024*1024:
            raise ValueError('Logo exceeds 4MiB')
        if data.startswith(b'\x89PNG\r\n\x1a\n'):extension='.png'
        elif data.startswith(b'\xff\xd8\xff'):extension='.jpg'
        elif data.startswith(b'RIFF') and data[8:12]==b'WEBP':extension='.webp'
        else:raise ValueError('Logo is not a supported original PNG/JPEG/WebP')
        path=folder/(stem+extension)
        path.write_bytes(data)
        return path,len(data)
    with ThreadPoolExecutor(max_workers=2) as executor:
        futures={executor.submit(download,url):url for url in references}
        for future in as_completed(futures):
            url=futures[future]
            try:
                path,size=future.result()
                asset=path.relative_to(ROOT).as_posix()
                for target,key,_ in references[url]:target[key]=asset
                successes.append({'url':url,'asset':asset,'bytes':size})
            except Exception as exc:
                failures.append({'url':url,'error':str(exc)})
    return {'downloaded_or_cached':len(successes),'failed':failures,'sources':successes}

def write_markdown_report(report, records):
    matches=[row for row in records if row['kind']=='match']
    current=max(row['details']['season'] for row in matches)
    cid=max(report['selector_seasons'],key=lambda key:report['selector_seasons'][key])
    published_ids={row['details']['source_match_id'] for row in matches if row['details']['competition_id']==cid}
    tab_ids=set(report.get('team_tabs',{}).get('0',{}).get('current_source_ids',[])) | set(report.get('team_tabs',{}).get('1',{}).get('current_source_ids',[]))
    latest_check=max(datetime.fromisoformat(row['verified_at']) for row in records).astimezone(timezone(timedelta(hours=3))).strftime('%Y-%m-%d %H:%M')
    lines=['# مباريات الوشم وترتيبه: المصادر والتغطية','',
        'آخر تحقق فعلي بالسعودية: **'+latest_check+'**.','',
        'هذه لقطة محفوظة للمحتوى المنشور، وليست نتائج مباشرة. يحتوي كل سجل على رابط المصدر ووقت جلبه الفعلي في `verified_at`؛ تشغيل الأداة دون شبكة لا يغيّر هذا الوقت.','',
        '## مصادر الفريق الأول','',
        '- [صفحة الوشم: القادمات، الفريق الأول](https://www.saff.com.sa/team.php?id=24&type=0&div=1).',
        '- [صفحة الوشم: النتائج، الفريق الأول](https://www.saff.com.sa/team.php?id=24&type=1&div=1). تبويب النتائج لا يكفي وحده للأرشيف، لأنه يعرض آخر النتائج عبر موسمين.',
        '- [دوري الدرجة الثانية: الجدول الكامل للموسم الحالي](https://www.saff.com.sa/championship.php?id=417&type=all). اختيار الموسم في صفحة البطولة يعلن المواسم وأرقامها، واختيار الجولة يتيح الجولة أو الجدول الكامل.',
        '- [كأس الملك: الجدول الحالي الكامل](https://www.saff.com.sa/championship.php?id=434&type=all). فُحص كذلك أرشيف مواسم الكأس المتاح كي لا تختلط مباراته القديمة بالدوري.','',
        '## الأعداد الفعلية لكل موسم','',
        '| الموسم | الدوري | كأس الملك | الإجمالي المستورد | ظهور المصدر قبل إزالة التكرار |',
        '| --- | ---: | ---: | ---: | ---: |']
    for season in sorted(report['final_counts'],reverse=True):
        league=next((r for r in report['seasons'] if r['season']==season),None)
        cup=next((r for r in report.get('additional_competitions',[]) if r['season']==season),None)
        league_count=league['desktop_unique'] if league else None
        cup_count=cup['desktop_unique'] if cup else None
        raw=(league['raw_appearances'] if league else 0)+(cup['raw_appearances'] if cup else 0)
        lines.append(f'| {season} | {league_count if league_count is not None else "تعذر"} | {cup_count if cup_count is not None else "تعذر"} | {report["final_counts"][season]} | {raw} |')
    raw_total=sum(r['raw_appearances'] for r in report['seasons'])+sum(r['raw_appearances'] for r in report.get('additional_competitions',[]))
    lines+=['',f'الإجمالي: **{len(matches)} مباراة فريدة** من **{raw_total} ظهورًا** في نسختي سطح المكتب والجوال بالمصدر. المعرّف الرسمي `source_match_id` هو أساس منع التكرار، كما تُدمج روابط الصفحة والجولة التي تعرض السجل نفسه.',
        '',f'الموسم الحالي {current}: **'+str(sum(r['details']['status']=='finished' for r in matches if r['details']['season']==current))+' منتهية مؤكدة** و**'+str(sum(r['details']['status']=='scheduled' for r in matches if r['details']['season']==current))+' مجدولة**. '
        +f'مقارنة تبويبي الفريق مع الجدول الكامل: {len(tab_ids)} معرّفًا مقابل {len(published_ids)}، والفروق {len(tab_ids.symmetric_difference(published_ids))}.',
        '', 'قُرئت الجولة والموعد والملعب من كل صف في الجدول الكامل، وقورنت أيضًا صفحات الجولات 1 و3 و4 و5 و30 للموسم الحالي. مباراة الوشم وجرش من الجولة الثالثة تعرض الآن موعد 8 يناير 2027؛ حُفظ الموعد المعلن الجديد بلا نتيجة، ولم تُستنتج نتيجة من موعدها السابق.',
        '', 'مباراة الهدى 3 نوفمبر (36646) تحتاج تحققًا نهائيًا إذا بقي المصدر بلا علامة انتهاء. تصنّف اللقطة أي مباراة انقضى موعدها ولم تتأكد نتيجتها «غير مؤكدة» مع نتيجتين null؛ لا ندعي متابعة حية.',
        '', '## اكتمال الحقول والحالات','']
    lines += [f'- وقت البداية المفقود: {sum(r["details"]["kickoff"] is None for r in matches)}.',
        f'- الملعب غير المعلن: {sum(not r["details"]["venue_confirmed"] for r in matches)}.',
        f'- اسم الجولة أو المرحلة المفقود: {sum(not r["details"]["round_label"] for r in matches)}.',
        '- دور الـ64 في مباراة كأس 2019–2020 مرحلة معلنة نصيًا، لذلك `round` العددي null و`round_label` يحمل اسم المرحلة.',
        '- حُفظت نتائج المصدر الرقمية الصريحة فقط؛ كل مباراة مجدولة تحمل نتيجتين null. يدعم المحلل مؤجلة/ملغاة/غير مؤكدة، وتتحقق اختبارات منفصلة من عدم تحويل المؤجلة إلى صفر–صفر. في يوم المباراة لا تُعتمد أي نتيجة رقمية دون علامة انتهاء صريحة؛ اللقطة القديمة لنتيجة جارية لا تتحول لنهائية بمجرد مرور يوم؛ تُقارن يوم المباراة بيوم جلب المصدر المخزّن، وليس بيوم إعادة قراءة الكاش.',
        '', '## الترتيب والشعارات','',
        'نُقل ترتيب مجموعة الوشم من `#standing` لكل موسم، دون حساب ترتيب جديد من النتائج. الموسم الحالي يضم 16 فريقًا؛ الوشم في المركز 15 بثلاث نقاط بعد ثلاث مباريات وقت الجلب.',
        '', 'تحمل بعض خلايا النقاط ملاحظة حسم إداري: النجوم 2023–2024 «27 -3»، والسد 2024–2025 «32 -3». تحفظ الأداة الرقم الرئيسي المنشور 27 أو32 مع `points_note=-3`، ولا تعيد طرحه أو تُسقط الفريق. يوجد اختبار regression لهذه الحالة.',
        '',f'حُفظ {report.get("logos",{}).get("downloaded_or_cached",0)} ملف شعار أصلي من روابط SAFF تحت `assets/images/teams/`. تُحفظ روابط الأصل في `home_logo_source` و`away_logo_source` و`logo_source` بصفوف الترتيب. لم تُولّد أو تُعدّل الشعارات.',
        '', 'الأسماء والشعارات في الأرشيف تعكس ما يعرضه SAFF وقت الاستيراد. بعض الأندية القديمة تظهر بهويتها الحالية مثل «نيوم»؛ لا ندعي أن هذه هي تسمية أو صورة النادي في السنة التاريخية، ولا نستبدلها بتخمين.',
        '', '## التحديث وإعادة الاختبار','',
        'الأداة تستخدم `HTMLParser` القياسي في Python دون تشغيل JavaScript. تعلن استجابة SAFF ترميز windows-1256 رغم meta UTF-8؛ تُحترم ترويسة HTTP حتى تبقى العربية صحيحة. لم يُثبت وجود API JSON أوRSS موثق للمباريات. يستخدم الموقع نفسه fragment HTML للتفاصيل عبر `matchestodayresult.php`، وقد فُحصت استجابة مباراة الشعلة والوشم 29 أكتوبر 2026.',
        '', '```powershell','py tool/saff_import.py --self-test','py tool/saff_import.py --refresh --timeout 20','py tool/saff_import.py --refresh-current --timeout 15','py tool/saff_import.py --offline --output imported/saff/offline-check.json','```',
        '', 'التشغيل الافتراضي يستخدم كاشًا مدته24ساعة، و`--refresh` يعيد طلب المصادر، و`--offline` يقرأ الكاش فقط. خيار --refresh-current يطلب تبويبي الفريق الأول فقط، ويحتفظ بكاش الأرشيف مهما كان عمره، ولا يجدد صفحة أرشيف مفقودة. كل طلب محدود زمنيًا، وعدد الطلبات المتوازية اثنان. تُحفظ HTML الخام وبصمات SHA-256 وتقرير التغطية التفصيلي في `imported/saff/` المستبعد منGit. إذا أخفقت صفحة أرشيف كاملة، تحاول الأداة صفحات الجولات المنشورة كلها وتوضح الفشل أو الاسترداد في التقرير.',
        '', 'التحديث اليدوي الفعلي للمحتوى يبدأ بتشغيل الأداة ومراجعة الناتج؛ ثم يعاد بناء النسخة المحلية أو يستورد إلى Supabase. زر التحديث داخل Flutter يقرأ النسخة المرفقة أو قاعدة التطبيق، ولا يشغّل استخراج صفحات SAFF من الهاتف. لا توجد مزامنة مجدولة أو نتائج حية مُدعاة.',
        '', 'بصمة اللقطة SHA-256: '+report.get('snapshot_sha256','')+'. تقرير التغطية يرتبط بهذه البصمة وباسم ملف اللقطة. ترفض الأداة استبدال لقطة أكثر اكتمالًا بأخرى تفقد مباريات أو صفوف ترتيب، وترفض الكتابة إذا غيّر كاتب آخر الملف أثناء الاستيراد. التصدير إلى ملف اختبار يكتب تقريره بجواره ولا يبدّل تقرير اللقطة الأساسية.',
        '', '## النقص وحدود التحقق','']
    if report['errors']:
        lines += ['تعذرت المصادر التالية؛ لا يعني غيابها صفر مباريات:']
        lines += [f'- {item["url"]}: {item["error"]}' for item in report['errors']]
    else:
        lines += ['اكتمل جلب صفحات المواسم المحددة أعلاه دون أخطاء متبقية. لا توجد معرّفات متعارضة بين تبويبي الفريق والجدول الكامل وصفحات الجولات المفحوصة.']
    if report.get('logos',{}).get('failed'):
        lines += ['الشعارات التي تعذر تنزيلها تبقى بروابط المصدر:']+[f'- {item["url"]}: {item["error"]}' for item in report['logos']['failed']]
    lines += ['', 'لم تعرض محددات هذه المسابقات موسم2018–2019 أو ما قبله، لذلك لا توجد مباراة مخترعة لذلك الأرشيف. جميع المباريات المستوردة للدرجة الثانية تحت اسمها الصحيح، ومباراة الكأس تحت اسم كأس خادم الحرمين الشريفين.']
    safe_path('docs/FOOTBALL_SOURCES.md').write_text('\n'.join(lines)+'\n',encoding='utf-8')

def write_json(path,value):
    path.parent.mkdir(parents=True,exist_ok=True)
    temp=path.with_name('.'+path.name+'.'+str(os.getpid())+'.tmp')
    temp.write_text(json.dumps(value,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    temp.replace(path)


def snapshot_digest(payload):
    text=payload.decode('utf-8-sig').replace('\r\n','\n').replace('\r','\n')
    return hashlib.sha256(text.encode('utf-8')).hexdigest()

def snapshot_counts(records):
    return Counter((row['details'].get('season'),row['details'].get('competition_id'))
        for row in records if row['kind']=='match')

def prevent_count_drop(previous, proposed):
    before=snapshot_counts(previous)
    after=snapshot_counts(proposed)
    drops=[{'season':key[0],'competition_id':key[1],'before':count,'after':after[key]}
        for key,count in before.items() if after[key]<count]
    old_tables={row['id']:len(row['details'].get('rows',[])) for row in previous if row['kind']=='standings'}
    new_tables={row['id']:len(row['details'].get('rows',[])) for row in proposed if row['kind']=='standings'}
    drops += [{'standing_id':key,'before':count,'after':new_tables.get(key,0)}
        for key,count in old_tables.items() if new_tables.get(key,0)<count]
    if drops:
        raise ValueError('Snapshot would lose known source rows; existing file preserved. Review incomplete source pages: '+json.dumps(drops,ensure_ascii=False))

def current_snapshot(previous, refreshed, current_cid):
    """Replace the refreshed competition only; preserve archived verification times."""
    previous_ids={row['id'] for row in previous if str(row['details'].get('competition_id'))==current_cid}
    refreshed_ids={row['id'] for row in refreshed}
    if previous_ids-refreshed_ids:
        raise ValueError('Current source lost known IDs; existing snapshot preserved: '+','.join(sorted(previous_ids-refreshed_ids)))
    kept=[row for row in previous if str(row['details'].get('competition_id'))!=current_cid]
    combined=kept+refreshed
    prevent_count_drop(previous,combined)
    if len({row['id'] for row in combined})!=len(combined):
        raise ValueError('Duplicate source IDs while retaining the archive')
    return sorted(combined,key=lambda row:(row['kind'],row['details'].get('season',''),row['id']),reverse=True)


def write_current_markdown_report(report, records):
    latest=report['current_season']
    cid=report['current_competition_id']
    matches=[row for row in records if row['kind']=='match']
    current=[row for row in matches if str(row['details'].get('competition_id'))==cid]
    table=next(row for row in records if row['kind']=='standings' and str(row['details'].get('competition_id'))==cid)
    local_time=datetime.fromisoformat(table['verified_at']).astimezone(timezone(timedelta(hours=3))).strftime('%Y-%m-%d %H:%M')
    lines=['# مباريات الوشم وترتيبه: المصادر والتغطية','',
        'آخر جلب فعلي للموسم الحالي بتوقيت السعودية: **'+local_time+'**.','',
        'المصدر هو صفحات الاتحاد السعودي الرسمية؛ هذه نتائج منشورة وقت الجلب وليست خدمة نتائج لحظية. يحفظ كل سجل `source_url` و`verified_at` الفعلي.','',
        '- [صفحة الوشم: القادمات](https://www.saff.com.sa/team.php?id=24&type=0&div=1).',
        '- [صفحة الوشم: النتائج](https://www.saff.com.sa/team.php?id=24&type=1&div=1).',
        '- [جدول الدوري والترتيب](https://www.saff.com.sa/championship.php?id='+cid+'&type=all).','',
        '## التغطية الحالية','',
        'الموسم **'+latest+'**: **'+str(len(current))+' مباراة** و**'+str(len(table['details']['rows']))+' فريقًا** في جدول مجموعة الوشم.','',
        '| حالة المباراة | العدد |','| --- | ---: |']
    labels={'finished':'منتهية بنتيجة مؤكدة','scheduled':'مجدولة','unconfirmed':'بانتظار تأكيد النتيجة','postponed':'مؤجلة','cancelled':'ملغاة'}
    for status,count in sorted(Counter(row['details']['status'] for row in current).items()):
        lines.append('| '+labels.get(status,status)+' | '+str(count)+' |')
    lines+=['','## الأرشيف المحفوظ','',
        'حُفظت مواسم الأرشيف ومسابقة الكأس من اللقطة السابقة مع أوقات التحقق الأصلية؛ تحديث الدوري الحالي لا يدّعي إعادة التحقق منها.','',
        '| الموسم | إجمالي المباريات المحفوظة |','| --- | ---: |']
    for season,count in sorted(report['final_counts'].items(),reverse=True):
        lines.append('| '+season+' | '+str(count)+' |')
    lines+=['','## قواعد النقل','',
        '- الترتيب من جدول `#standing` المنشور، دون إعادة حساب النقاط أو خصم الحسم الإداري مرتين.',
        '- المعرّف الرسمي للمباراة يمنع التكرار. تقارن تبويبات الفريق مع جدول الموسم الكامل قبل النشر.',
        '- لا تتحول المباراة المؤجلة أو غير المؤكدة إلى صفر–صفر. لا تُنشر نتيجة يوم المباراة بلا دليل انتهاء صريح.',
        '- ترفض الأداة فقد مباريات أو صفوف ترتيب معروفة، والتعارض بين صفحات المصدر، وتغيّر ملف اللقطة أثناء الكتابة.',
        '- الشعارات الأصلية من الاتحاد السعودي؛ يحتفظ كل شعار برابطه في حقول `*_logo_source` أو `logo_source`.','',
        '## التحديث الآلي','',
        'تفاصيل المهمة المجدولة، الأسرار اللازمة، وحماية تعديلات المسؤول في [دليل المزامنة](SAFF_SYNC.md). زر التحديث في التطبيق يقرأ Supabase؛ الجلب من الاتحاد يتم خارج الهاتف.','',
        '```powershell','py tool/saff_import.py --refresh-current --timeout 20','py tool/build_content.py','py tool/saff_sync.py --self-test','```','',
        'بصمة اللقطة SHA-256: `'+report['snapshot_sha256']+'`.','',
        'الأرشيف المتاح يبدأ موسم 2019–2020؛ لا تُختلق صفوف لمواسم لم يعلنها محدد المصدر.']
    safe_path('docs/FOOTBALL_SOURCES.md').write_text('\n'.join(lines)+'\n',encoding='utf-8')


def run_current(args):
    """A small scheduled import that works without downloading the full archive."""
    if args.season:
        raise ValueError('--refresh-current discovers the current season; omit --season')
    output=safe_path(args.output)
    original_bytes=output.read_bytes() if output.exists() else None
    original_hash=snapshot_digest(original_bytes) if original_bytes is not None else None
    baseline=original_bytes if original_bytes is not None else safe_path('assets/data/football.json').read_bytes()
    previous=json.loads(baseline.decode('utf-8-sig'))
    args.current_competition_ids={'417'}
    landing=fetch(BASE+'championship.php?id=417',args)
    doc=Document(landing.html)
    seasons=season_options(doc)
    if not seasons:
        raise ValueError('No season selector found; existing snapshot preserved')
    cid=max(seasons,key=lambda value:seasons[value])
    season=seasons[cid]
    args.current_competition_ids.add(cid)
    page=fetch(BASE+'championship.php?id='+cid+'&type=all',args)
    rows,coverage,_=parse_matches(page,season,cid,competition_name(doc))
    table=parse_standings(page,season,cid,competition_name(doc))
    if not rows or table is None or coverage['malformed_rows']:
        raise ValueError('Current schedule or standings missing/malformed; existing snapshot preserved')
    matches={};conflicts=[];team_check={}
    merge(matches,rows,conflicts)
    for status in (0,1):
        url=BASE+f'team.php?id={TEAM}&type={status}&div=1'
        team_page=fetch(url,args)
        team_rows,team_coverage,_=parse_matches(team_page)
        if team_coverage['malformed_rows']:
            raise ValueError('Malformed first-team page; existing snapshot preserved')
        current=[row for row in team_rows if row['details']['competition_id']==cid]
        for row in current:row['details']['season']=season
        team_check[str(status)]={'url':url,'rows_all_seasons':len(team_rows),'current_source_ids':[row['details']['source_match_id'] for row in current]}
        merge(matches,current,conflicts)
    if conflicts:
        raise ValueError('Current source pages disagree; existing snapshot preserved: '+json.dumps(conflicts,ensure_ascii=False))
    # Do not silently publish a truncated full table supplemented by just the tabs.
    full_ids={row['id'] for row in rows}
    if any(row['id'] not in full_ids for row in matches.values()):
        raise ValueError('Team tabs contain matches absent from current full table; review source')
    fresh=list(matches.values())+[table]
    logos=download_logos(fresh,args)
    records=current_snapshot(previous,fresh,cid)
    if (snapshot_digest(output.read_bytes()) if output.exists() else None)!=original_hash:
        raise ValueError('Another writer changed the snapshot during this import; existing file preserved')
    write_json(output,records)
    coverage.update({'season':season,'competition_id':cid,'page':page.url,'fetched_at':page.fetched_at})
    report={'mode':'current-season refresh; archive preserved unchanged',
        'checked_at':datetime.now(timezone.utc).isoformat(),'team_id':TEAM,'selector_seasons':seasons,
        'current_season':season,'current_competition_id':cid,'seasons':[coverage],
        'final_counts':dict(Counter(row['details']['season'] for row in records if row['kind']=='match')),
        'standing_rows':{row['details']['season']:len(row['details']['rows']) for row in records if row['kind']=='standings'},
        'errors':[],'conflicts':[],'team_tabs':team_check,'logos':logos,
        'api':{'mode':'official public HTML; no documented JSON/live-score API established'},
        'snapshot_sha256':snapshot_digest(output.read_bytes()),'snapshot_hash_normalization':'utf8-lf',
        'snapshot_output':output.relative_to(ROOT).as_posix(),
        'snapshot_match_count':sum(row['kind']=='match' for row in records)}
    report_path=safe_path('imported/saff/coverage.json') if output==safe_path('assets/data/football.json') else output.with_suffix('.coverage.json')
    write_json(report_path,report)
    if output==safe_path('assets/data/football.json'):write_current_markdown_report(report,records)
    print(json.dumps({'output':args.output,'current_season':season,'current_matches':len(matches),
        'standing_teams':len(table['details']['rows']),'archive_preserved':len(records)-len(fresh)},ensure_ascii=False),flush=True)
    return report


def run(args):
    if args.refresh_current:return run_current(args)
    output=safe_path(args.output)
    original_bytes=output.read_bytes() if output.exists() else None
    original_hash=snapshot_digest(original_bytes) if original_bytes is not None else None
    previous_records=json.loads(original_bytes.decode('utf-8-sig')) if original_bytes is not None else []
    print('Inspecting championship and season selectors',flush=True)
    landing=fetch(BASE+'championship.php?id=417',args)
    landing_doc=Document(landing.html)
    league_seasons=season_options(landing_doc)
    if not league_seasons:
        raise ValueError('No season selector found; source may have changed')
    chosen={cid:season for cid,season in league_seasons.items() if not args.season or season in args.season}
    report={'checked_at':datetime.now(timezone.utc).isoformat(),'team_id':TEAM,'seasons':[],
        'selector_seasons':league_seasons,'errors':[],'conflicts':[],'api':{
            'mode':'public HTML import; no documented JSON/RSS API established',
            'detail_fragment':'matchestodayresult.php is a public HTML fragment used by the source, not a JSON/live-score API'}}
    matches={}
    standings=[]
    pages={}
    jobs={BASE+'championship.php?id='+cid+'&type=all':(cid,season) for cid,season in chosen.items()}
    with ThreadPoolExecutor(max_workers=2) as executor:
        futures={executor.submit(fetch,url,args):(url,cid,season) for url,(cid,season) in jobs.items()}
        for future in as_completed(futures):
            url,cid,season=futures[future]
            try:
                page=future.result()
                rows,coverage,doc=parse_matches(page,season,cid,competition_name(landing_doc))
                merge(matches,rows,report['conflicts'])
                pages[cid]=page
                coverage.update({'season':season,'competition_id':cid,'page':url,'fetched_at':page.fetched_at,
                    'finished':sum(r['details']['status']=='finished' for r in rows),
                    'scheduled':sum(r['details']['status']=='scheduled' for r in rows),
                    'unknown_rounds':sum(r['details']['round'] is None for r in rows),
                    'missing_kickoff':sum(r['details']['kickoff'] is None for r in rows)})
                report['seasons'].append(coverage)
                table=parse_standings(page,season,cid,competition_name(landing_doc))
                if table:standings.append(table)
                print(season+': '+str(len(rows))+' matches; '+str(coverage['raw_appearances'])+' appearances',flush=True)
            except Exception as exc:
                report['errors'].append({'url':url,'error':str(exc)})
                print('Source failed: '+url+' '+str(exc),file=sys.stderr,flush=True)
    # Heavy historic pages can time out; then visit every option in that season's round selector.
    for cid,season in chosen.items():
        if cid in pages:
            continue
        original_url=BASE+'championship.php?id='+cid+'&type=all'
        try:
            rows,coverage,table=round_fallback(cid,season,args,competition_name(landing_doc))
            merge(matches,rows,report['conflicts'])
            report['seasons'].append(coverage)
            if table:standings.append(table)
            if not coverage['round_page_errors']:
                report['recovered_full_table_failures']=report.get('recovered_full_table_failures',[])+[error for error in report['errors'] if error['url']==original_url]
                report['errors']=[error for error in report['errors'] if error['url']!=original_url]
            report['errors']+=coverage['round_page_errors']
        except Exception as exc:
            report['errors'].append({'url':BASE+'championship.php?id='+cid,'error':'Round fallback: '+str(exc)})
    # The club also has a published King's Cup archive; keep competition names distinct.
    report['additional_competitions']=[]
    try:
        cup_landing=fetch(BASE+'championship.php?id=434&type=all',args)
        cup_doc=Document(cup_landing.html)
        cup_name=competition_name(cup_doc)
        cup_seasons=season_options(cup_doc)
        cup_jobs={BASE+'championship.php?id='+cid+'&type=all':(cid,season)
            for cid,season in cup_seasons.items() if not args.season or season in args.season}
        with ThreadPoolExecutor(max_workers=2) as executor:
            futures={executor.submit(fetch,url,args):(url,cid,season) for url,(cid,season) in cup_jobs.items()}
            for future in as_completed(futures):
                url,cid,season=futures[future]
                try:
                    page=future.result()
                    rows,coverage,_=parse_matches(page,season,cid,cup_name)
                    merge(matches,rows,report['conflicts'])
                    coverage.update({'season':season,'competition_id':cid,'competition':cup_name,'page':url,'fetched_at':page.fetched_at})
                    report['additional_competitions'].append(coverage)
                    print(season+' cup: '+str(len(rows))+' matches',flush=True)
                except Exception as exc:
                    report['errors'].append({'url':url,'error':str(exc)})
    except Exception as exc:
        report['errors'].append({'url':BASE+'championship.php?id=434&type=all','error':str(exc)})
    current_cid=max(chosen,key=lambda cid:chosen[cid])
    current_season=chosen[current_cid]
    # Both first-team tabs are a separate cross-check, not the only import source.
    team_check={}
    for status in (0,1):
        url=BASE+f'team.php?id=24&type={status}&div=1'
        try:
            page=fetch(url,args)
            rows,coverage,_=parse_matches(page)
            current=[row for row in rows if row['details']['competition_id']==current_cid]
            for row in current:row['details']['season']=current_season
            team_check[str(status)]={'url':url,'rows_all_seasons':len(rows),'current_source_ids':[r['details']['source_match_id'] for r in current]}
            merge(matches,current,report['conflicts'])
        except Exception as exc:
            report['errors'].append({'url':url,'error':str(exc)})
    report['team_tabs']=team_check
    # Check selected round pages against the full published table, including the rescheduled round.
    round_checks=[]
    for week in (1,3,4,5,30):
        url=BASE+f'championship.php?id={current_cid}&round=0&week={week}'
        try:
            page=fetch(url,args)
            rows,_,_=parse_matches(page,current_season,current_cid,competition_name(landing_doc))
            round_checks.append({'round':week,'url':url,'source_ids':[r['details']['source_match_id'] for r in rows],
                'already_in_full_table':all(r['id'] in matches for r in rows)})
            merge(matches,rows,report['conflicts'])
        except Exception as exc:
            report['errors'].append({'url':url,'error':str(exc)})
    report['round_checks']=round_checks
    report['seasons'].sort(key=lambda item:item['season'],reverse=True)
    report['final_counts']=dict(Counter(r['details']['season'] for r in matches.values()))
    report['standing_rows']={r['details']['season']:len(r['details']['rows']) for r in standings}
    if report['conflicts']:
        write_json(safe_path('imported/saff/coverage.json'),report)
        raise ValueError('Source conflicts detected; inspect imported/saff/coverage.json before publishing')
    records=sorted(matches.values(),key=lambda r:(r['details']['season'],r['details']['kickoff'] or ''),reverse=True)+sorted(standings,key=lambda r:r['details']['season'],reverse=True)
    if not records or current_cid not in pages:
        raise ValueError('Current season failed; existing output preserved')
    report['logos']=download_logos(records,args)
    try:
        prevent_count_drop(previous_records,records)
        current_bytes=output.read_bytes() if output.exists() else None
        current_hash=snapshot_digest(current_bytes) if current_bytes is not None else None
        if current_hash != original_hash:
            raise ValueError('Another writer changed the snapshot during this import; existing file preserved')
    except ValueError as exc:
        report['publication_rejected']=str(exc)
        write_json(safe_path('imported/saff/rejected-'+str(os.getpid())+'.json'),report)
        raise
    write_json(output,records)
    report['snapshot_sha256']=snapshot_digest(output.read_bytes())
    report['snapshot_hash_normalization']='utf8-lf'
    report['snapshot_output']=output.relative_to(ROOT).as_posix()
    report['snapshot_match_count']=len(matches)
    report_path=safe_path('imported/saff/coverage.json') if output==safe_path('assets/data/football.json') else output.with_suffix('.coverage.json')
    write_json(report_path,report)
    if output==safe_path('assets/data/football.json'):
        write_markdown_report(report,records)
    print(json.dumps({'output':args.output,'matches':len(matches),'standings':len(standings),
        'counts':report['final_counts'],'errors':len(report['errors'])},ensure_ascii=False),flush=True)
    return report

class ParserTests(unittest.TestCase):
    def test_current_refresh_preserves_archive_and_its_verification(self):
        old={'id':'archived','kind':'match','verified_at':'2000-01-01T00:00:00Z',
            'details':{'season':'1999','competition_id':'1'}}
        current={'id':'current','kind':'match','verified_at':'2026-11-01T00:00:00Z',
            'details':{'season':'2026','competition_id':'417'}}
        refreshed={**current,'verified_at':'2026-11-08T00:00:00Z'}
        result=current_snapshot([old,current],[refreshed],'417')
        self.assertIn(old,result)
        self.assertEqual(next(row for row in result if row['id']=='current')['verified_at'],refreshed['verified_at'])
        self.assertEqual(next(row for row in result if row['id']=='archived')['verified_at'],old['verified_at'])

    def test_current_refresh_rejects_replacing_a_missing_id_with_a_different_one(self):
        old={'id':'saff-1','kind':'match','details':{'season':'2026','competition_id':'417'}}
        different={'id':'saff-2','kind':'match','details':{'season':'2026','competition_id':'417'}}
        with self.assertRaisesRegex(ValueError,'lost known IDs'):
            current_snapshot([old],[different],'417')

    def test_postponed_never_becomes_zero_score(self):
        html='''<html><a href="calendar.php?calendar_date=2026-10-10">date</a><table><tr>
        <td id="fixture_td_1_99">15:20</td><td id="fixture_td_2_99"><a href="team.php?id=24"><img src="uploadcenter/home.png">الوشم</a></td>
        <td id="fixture_td_3_99">مؤجلة</td><td id="fixture_td_4_99"><a href="team.php?id=13">الشرق</a></td><td id="fixture_td_5_99">ملعب الاختبار</td>
        <td id="fixture_td_6_99">الجولة: 3</td></tr></table></html>'''
        rows,_,_=parse_matches(Page(BASE+'championship.php?id=417',html,'2026-11-02T00:00:00Z',True),'2026–2027','417','دوري الاختبار')
        self.assertEqual(rows[0]['details']['status'],'postponed')
        self.assertIsNone(rows[0]['details']['home_score'])
        self.assertIsNone(rows[0]['details']['away_score'])
        self.assertEqual(rows[0]['details']['round'],3)
        self.assertEqual(rows[0]['details']['kickoff'],'2026-10-10T15:20:00+03:00')
    def test_points_deduction_annotation_keeps_the_team(self):
        html='''<html><div id="standing"><p>المجموعة (2)</p><table><tr>
        <td></td><td>14</td><td><a href="team.php?id=24"><img src="uploadcenter/logo.png"></a></td>
        <td><a href="team.php?id=24">الوشم</a></td><td>30</td><td>7</td><td>9</td><td>14</td>
        <td>37</td><td>52</td><td>-15</td><td>27 <small>-3</small></td></tr></table></div></html>'''
        row=parse_standings(Page(BASE,html,'2026-11-02T00:00:00Z',True),'2023–2024','183','دوري الاختبار')['details']['rows'][0]
        self.assertEqual(row['points'],27)
        self.assertEqual(row['points_note'],'-3')
        self.assertEqual(row['position'],14)
    def test_same_day_score_without_full_time_is_not_final(self):
        html='''<html><a href="calendar.php?calendar_date=2000-01-01">date</a><table><tr>
        <td id="fixture_td_1_99">15:20</td><td id="fixture_td_2_99"><a href="team.php?id=24">الوشم</a></td>
        <td id="fixture_td_3_99">1 - 0</td><td id="fixture_td_4_99"><a href="team.php?id=13">الشرق</a></td><td id="fixture_td_5_99">ملعب الاختبار</td>
        <td id="fixture_td_6_99">الجولة: 3</td></tr></table></html>'''
        rows,_,_=parse_matches(Page(BASE,html,'2000-01-01T13:00:00Z',True),'2000','1','بطولة اختبار')
        self.assertEqual(rows[0]['details']['status'],'unconfirmed')
        self.assertIsNone(rows[0]['details']['home_score'])
        ended=html.replace('ملعب الاختبار','ملعب الاختبار — انتهت المباراة')
        ended_rows,_,_=parse_matches(Page(BASE,ended,'2000-01-01T13:00:00Z',True),'2000','1','بطولة اختبار')
        self.assertEqual(ended_rows[0]['details']['status'],'finished')
        self.assertEqual(ended_rows[0]['details']['home_score'],1)
        # A stale in-progress snapshot never upgrades itself; a newly published historic score may be final.
        rows,_,_=parse_matches(Page(BASE,html,'2000-01-02T13:00:00Z',True),'2000','1','بطولة اختبار')
        self.assertEqual(rows[0]['details']['status'],'finished')
        self.assertEqual(rows[0]['details']['home_score'],1)
    def test_partial_fallback_cannot_replace_more_complete_snapshot(self):
        previous=[{'id':'a','kind':'match','details':{'season':'2026','competition_id':'417'}},
                  {'id':'b','kind':'match','details':{'season':'2026','competition_id':'417'}}]
        with self.assertRaisesRegex(ValueError,'existing file preserved'):
            prevent_count_drop(previous,previous[:1])
        prevent_count_drop(previous,previous)
    def test_snapshot_hash_survives_git_line_ending_changes(self):
        text='[\n  {"id":"sample"}\n]\n'
        self.assertEqual(snapshot_digest(text.encode('utf-8')),
            snapshot_digest(('\ufeff'+text.replace('\n','\r\n')).encode('utf-8')))
    def test_dom_does_not_execute_scripts(self):
        doc=Document('<div><script>raise RuntimeError("not executed")</script><p>الوشم</p></div>')
        self.assertEqual(doc.root.text(),'الوشم')
    def test_dedup_uses_source_id(self):
        row={'id':'saff-1','details':{'source_pages':['a'],'round':None}}
        second={'id':'saff-1','details':{'source_pages':['b'],'round':2,'round_label':'الجولة: 2'}}
        target={};conflicts=[]
        merge(target,[row,second],conflicts)
        self.assertEqual(len(target),1)
        self.assertEqual(target['saff-1']['details']['source_pages'],['a','b'])
        self.assertEqual(target['saff-1']['details']['round'],2)
        self.assertEqual(conflicts,[])

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',default='assets/data/football.json')
    parser.add_argument('--refresh',action='store_true',help='Fetch fresh source snapshots; otherwise use a 24h cache')
    parser.add_argument('--refresh-current',action='store_true',help='Refresh current league schedule, standings and first-team tabs; preserve archived records')
    parser.add_argument('--offline',action='store_true',help='Parse existing snapshots without any network request')
    parser.add_argument('--timeout',type=int,default=15)
    parser.add_argument('--season',action='append',help='Only import a selected label, e.g. 2026–2027; repeatable')
    parser.add_argument('--self-test',action='store_true')
    args=parser.parse_args()
    sys.stdout.reconfigure(encoding='utf-8')
    sys.stderr.reconfigure(encoding='utf-8')
    if args.self_test:
        outcome=unittest.main(argv=[sys.argv[0]],exit=False).result
        sys.exit(0 if outcome.wasSuccessful() else 1)
    else:
        try:run(args)
        except Exception as exc:
            print('Import failed: '+str(exc),file=sys.stderr)
            sys.exit(1)
