-- Optional owner-only migration for databases seeded with version 1.
-- Run upgrade_content_v2.sql first, this file second, then seed.sql.
-- A fresh database does not need this file. Not executed against a database here.
-- Preserves complete originals in private; no guessed identity or automatic conflict resolution.
begin;
set local lock_timeout = '10s';
set local search_path = '';
lock table public.content_items in share row exclusive mode;

create table if not exists private.legacy_content_v1_backup (
  backup_id bigint generated always as identity primary key,
  legacy_id text not null,
  migrated_id text not null,
  original_row jsonb not null,
  original_was_modified boolean not null,
  backed_up_at timestamptz not null default pg_catalog.clock_timestamp()
);
alter table private.legacy_content_v1_backup owner to postgres;
alter table private.legacy_content_v1_backup enable row level security;
alter table private.legacy_content_v1_backup force row level security;
revoke all on table private.legacy_content_v1_backup from public, anon, authenticated, service_role;
revoke all on sequence private.legacy_content_v1_backup_backup_id_seq from public, anon, authenticated, service_role;
-- No policies: only the owner can inspect or restore these originals.

do $migration$
declare
  mappings jsonb := $known_legacy_matches$[
  {
    "old_id": "match-20261103-alwashm-alhuda",
    "new_id": "saff-36646",
    "source_match_id": "36646",
    "baseline": {
      "id": "match-20261103-alwashm-alhuda",
      "kind": "match",
      "title": "الوشم × الهدى",
      "body": "موعد معلن في صفحة الوشم لدى الاتحاد السعودي لكرة القدم. يرجى مراجعة المصدر قبل الحضور لاحتمال تغيير الموعد أو الملعب.",
      "image_url": null,
      "source_url": "https://www.saff.com.sa/team.php?id=24",
      "source_date": null,
      "verified_at": "2026-11-02T09:00:00Z",
      "published": true,
      "details": {
        "home": "الوشم",
        "away": "الهدى",
        "competition": "دوري الدرجة الثانية",
        "season": "2026–2027",
        "kickoff": "2026-11-03T15:15:00+03:00",
        "venue": "ملعب نادي الوشم (شقراء)",
        "status": "scheduled",
        "home_score": null,
        "away_score": null
      }
    }
  },
  {
    "old_id": "match-20261029-alshoulla-alwashm",
    "new_id": "saff-36629",
    "source_match_id": "36629",
    "baseline": {
      "id": "match-20261029-alshoulla-alwashm",
      "kind": "match",
      "title": "الشعلة × الوشم",
      "body": "فاز الوشم على الشعلة بنتيجة 4–3 في المباراة التي أقيمت يوم 29 أكتوبر 2026، بحسب تقويم الاتحاد السعودي لكرة القدم. هذه نتيجة مؤرشفة مؤكدة وليست متابعة مباشرة.",
      "image_url": null,
      "source_url": "https://www.saff.com.sa/calendar.php?calendar_date=2026-10-29",
      "source_date": null,
      "verified_at": "2026-11-02T09:00:00Z",
      "published": true,
      "details": {
        "home": "الشعلة",
        "away": "الوشم",
        "competition": "دوري الدرجة الثانية",
        "season": "2026–2027",
        "kickoff": "2026-10-29T15:10:00+03:00",
        "venue": "ملعب نادي الشعلة (الخرج)",
        "status": "finished",
        "home_score": 3,
        "away_score": 4,
        "season_source_url": "https://www.saff.com.sa/news.php?id=4215"
      }
    }
  },
  {
    "old_id": "match-20261108-alwashm-alliwa",
    "new_id": "saff-36661",
    "source_match_id": "36661",
    "baseline": {
      "id": "match-20261108-alwashm-alliwa",
      "kind": "match",
      "title": "الوشم × اللواء",
      "body": "موعد منشور لدى الاتحاد السعودي لكرة القدم. راجع المصدر للتحقق من أي تعديل.",
      "image_url": null,
      "source_url": "https://www.saff.com.sa/team.php?id=24",
      "source_date": null,
      "verified_at": "2026-11-02T09:00:00Z",
      "published": true,
      "details": {
        "home": "الوشم",
        "away": "اللواء",
        "competition": "دوري الدرجة الثانية",
        "season": "2026–2027",
        "kickoff": "2026-11-08T15:15:00+03:00",
        "venue": "ملعب نادي الوشم (شقراء)",
        "status": "scheduled",
        "home_score": null,
        "away_score": null
      }
    }
  },
  {
    "old_id": "match-20261114-alintisar-alwashm",
    "new_id": "saff-36681",
    "source_match_id": "36681",
    "baseline": {
      "id": "match-20261114-alintisar-alwashm",
      "kind": "match",
      "title": "الانتصار × الوشم",
      "body": "موعد منشور لدى الاتحاد السعودي لكرة القدم. راجع المصدر للتحقق من أي تعديل.",
      "image_url": null,
      "source_url": "https://www.saff.com.sa/team.php?id=24",
      "source_date": null,
      "verified_at": "2026-11-02T09:00:00Z",
      "published": true,
      "details": {
        "home": "الانتصار",
        "away": "الوشم",
        "competition": "دوري الدرجة الثانية",
        "season": "2026–2027",
        "kickoff": "2026-11-14T15:40:00+03:00",
        "venue": "ملعب نادي الإنتصار (رابغ)",
        "status": "scheduled",
        "home_score": null,
        "away_score": null
      }
    }
  }
]$known_legacy_matches$::jsonb;
  mapping jsonb;
  original public.content_items%rowtype;
  baseline public.content_items%rowtype;
  was_modified boolean;
begin
  if current_user <> 'postgres' or (select auth.uid()) is not null then
    raise exception 'Run this migration as project owner postgres with no end-user JWT.';
  end if;
  -- Reject collisions for the entire map before moving any row.
  for mapping in select value from pg_catalog.jsonb_array_elements(mappings) loop
    if exists (select 1 from public.content_items where id=mapping->>'old_id')
      and exists (select 1 from public.content_items where id=mapping->>'new_id') then
      raise exception 'Legacy migration conflict: both % and % exist. Transaction rolled back; review both rows as owner before retrying.', mapping->>'old_id', mapping->>'new_id';
    end if;
  end loop;
  for mapping in select value from pg_catalog.jsonb_array_elements(mappings) loop
    select * into original from public.content_items where id=mapping->>'old_id';
    if not found then continue; end if;
    if original.kind <> 'match' or (
      original.details->>'source_match_id' is not null and
      original.details->>'source_match_id' <> mapping->>'source_match_id'
    ) then
      raise exception 'Unexpected identity for legacy row %. Transaction rolled back; owner review required.', mapping->>'old_id';
    end if;
    select * into baseline from pg_catalog.jsonb_populate_record(null::public.content_items, mapping->'baseline');
    -- Typed comparison makes equivalent Z/+00:00 timestamps equal.
    -- updated_at is deliberately ignored: it is also touched by automatic writes.
    was_modified := row(original.id,original.kind,original.title,original.body,
      original.image_url,original.source_url,original.source_date,original.verified_at,
      original.published,original.details) is distinct from
      row(baseline.id,baseline.kind,baseline.title,baseline.body,
      baseline.image_url,baseline.source_url,baseline.source_date,baseline.verified_at,
      baseline.published,baseline.details);
    insert into private.legacy_content_v1_backup
      (legacy_id,migrated_id,original_row,original_was_modified)
    values (original.id,mapping->>'new_id',pg_catalog.to_jsonb(original),was_modified);
    update public.content_items
      set id=mapping->>'new_id',
          details=original.details || pg_catalog.jsonb_build_object(
            'import_source','saff','source_match_id',mapping->>'source_match_id',
            'editor_modified',was_modified,'legacy_v1_id',original.id)
      where id=original.id;
    -- seed.sql refreshes unchanged rows; any manual difference remains protected.
  end loop;
end;
$migration$;
commit;
