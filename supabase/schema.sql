-- Alwashm fan app: run in the SQL Editor as postgres on a NEW project.
-- Applied to project mrlprldyteldwzsnrwcx on 2026-11-08.
-- No auth users, passwords, admin membership, or service keys are created here.
begin;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to anon, authenticated;

create table if not exists private.admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table private.admins enable row level security;
alter table private.admins force row level security;
revoke all on table private.admins from public, anon, authenticated, service_role;
-- No client policies: only the project owner can approve/revoke an admin.

create or replace function private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select (select auth.uid()) is not null
    and exists (
      select 1 from private.admins
      where user_id = (select auth.uid())
    );
$function$;
alter function private.is_admin() owner to postgres;
revoke all on function private.is_admin() from public, anon, authenticated, service_role;
grant execute on function private.is_admin() to anon, authenticated;

-- Invoker wrapper exposes only the caller's membership boolean, never the table.
create or replace function public.is_admin()
returns boolean
language sql
stable
security invoker
set search_path = ''
as $function$
  select private.is_admin();
$function$;
revoke all on function public.is_admin() from public, anon, authenticated, service_role;
grant execute on function public.is_admin() to anon, authenticated;

-- Pure validation; no table reads and no privileged execution.
create or replace function private.valid_standings(payload jsonb)
returns boolean language plpgsql immutable security invoker set search_path = ''
as $validation$
declare
  row_data jsonb;
  field_name text;
  positions integer[] := array[]::integer[];
begin
  if jsonb_typeof(payload->'rows') is distinct from 'array'
    or jsonb_array_length(payload->'rows') < 1
    or coalesce(btrim(payload->>'season'), '') = ''
    or coalesce(btrim(payload->>'competition'), '') = ''
    or coalesce(btrim(payload->>'group'), '') = '' then return false; end if;
  for row_data in select value from jsonb_array_elements(payload->'rows') loop
    if jsonb_typeof(row_data->'team') is distinct from 'string'
      or coalesce(btrim(row_data->>'team'), '') = '' then return false; end if;
    foreach field_name in array array['position','played','won','drawn','lost','goals_for','goals_against','goal_difference','points'] loop
      if jsonb_typeof(row_data->field_name) is distinct from 'number'
        or coalesce(row_data->>field_name, '') !~ '^-?[0-9]+$' then return false; end if;
      if field_name not in ('points','goal_difference') and (row_data->>field_name)::numeric < 0 then return false; end if;
    end loop;
    if (row_data->>'position')::integer < 1 or (row_data->>'position')::integer = any(positions) then return false; end if;
    positions := array_append(positions, (row_data->>'position')::integer);
  end loop;
  return true;
end;
$validation$;
revoke all on function private.valid_standings(jsonb) from public;
grant execute on function private.valid_standings(jsonb) to anon, authenticated, service_role;
create table if not exists public.content_items (
  id text primary key,
  kind text not null,
  title text not null,
  body text not null default '',
  image_url text,
  source_url text,
  source_date timestamptz,
  verified_at timestamptz,
  published boolean not null default false,
  details jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  constraint content_id_nonempty check (length(btrim(id)) between 1 and 200),
  constraint content_title_nonempty check (length(btrim(title)) between 1 and 500),
  constraint content_kind_valid check (
    kind in ('club', 'news', 'match', 'player', 'achievement', 'album', 'video', 'standings', 'product')
  ),
  constraint content_details_object check (jsonb_typeof(details) = 'object'),
  constraint content_standings_valid check (kind <> 'standings' or not published or private.valid_standings(details)),
  constraint content_player_roster_evidence check (kind <> 'player' or not published or (
    coalesce(btrim(details->>'season'),'') <> '' and
    coalesce(nullif(details->>'roster_evidence_url',''),source_url,'') ~ '^https://[^[:space:]]+$')),
  constraint content_match_round_valid check (kind <> 'match' or details->>'round' is null or details->>'round' ~ '^[1-9][0-9]*$'),
  constraint content_source_https check (
    source_url is null or source_url ~ '^https://[^[:space:]]+$'
  ),
  constraint content_published_provenance check (
    not published or kind='product' or (source_url is not null and verified_at is not null)
  ),
  constraint content_match_status check (
    kind <> 'match' or coalesce(details->>'status', '') in
      ('scheduled', 'live', 'finished', 'postponed', 'cancelled', 'unconfirmed')
  ),
  constraint content_match_identity check (
    kind <> 'match' or (
      length(btrim(coalesce(details->>'home', ''))) > 0
      and length(btrim(coalesce(details->>'away', ''))) > 0
      and length(btrim(coalesce(details->>'competition', ''))) > 0
      and length(btrim(coalesce(details->>'season', ''))) > 0
      and length(btrim(coalesce(details->>'venue', ''))) > 0
    )
  ),
  -- ISO 8601 with an explicit UTC offset; app displays Asia/Riyadh (+03:00).
  constraint content_match_kickoff check (
    kind <> 'match' or (
      (details->>'status' not in ('scheduled', 'live', 'finished') or details->>'kickoff' is not null)
      and (details->>'kickoff' is null or (
        details->>'kickoff' ~
          '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]+)?)?(Z|[+-][0-9]{2}:[0-9]{2})$'
        and (details->>'kickoff')::timestamptz is not null
      ))
    )
  ),
  constraint content_match_scores check (
    kind <> 'match' or (
      (details->>'status' in ('live', 'finished')
        and coalesce(jsonb_typeof(details->'home_score'), '') = 'number'
        and coalesce(jsonb_typeof(details->'away_score'), '') = 'number'
        and coalesce(details->>'home_score', '') ~ '^[0-9]+$'
        and coalesce(details->>'away_score', '') ~ '^[0-9]+$')
      or (details->>'status' not in ('live', 'finished')
        and coalesce(details->'home_score', 'null'::jsonb) = 'null'::jsonb
        and coalesce(details->'away_score', 'null'::jsonb) = 'null'::jsonb)
    )
  )
);

-- The public feed filters published and orders by updated_at.
create index if not exists content_published_feed_idx
  on public.content_items (updated_at desc) where published;
create index if not exists content_kind_feed_idx
  on public.content_items (kind, updated_at desc);

create or replace function private.touch_content_updated_at()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $function$
begin
  new.updated_at := pg_catalog.clock_timestamp();
  if (select auth.uid()) is not null then
    new.details := pg_catalog.jsonb_set(new.details, '{editor_modified}', 'true'::jsonb, true);
  end if;
  return new;
end;
$function$;
revoke all on function private.touch_content_updated_at() from public, anon, authenticated, service_role;
drop trigger if exists content_updated_at on public.content_items;
create trigger content_updated_at
  before insert or update on public.content_items
  for each row execute function private.touch_content_updated_at();

alter table public.content_items enable row level security;
alter table public.content_items force row level security;
revoke all on table public.content_items from public, anon, authenticated;
grant usage on schema public to anon, authenticated;
grant select on table public.content_items to anon;
grant select, insert, update, delete on table public.content_items to authenticated;
grant select, insert, update, delete on table public.content_items to service_role;

drop policy if exists content_public_read on public.content_items;
create policy content_public_read on public.content_items
  for select to anon, authenticated
  using (published);
drop policy if exists content_admin_read on public.content_items;
create policy content_admin_read on public.content_items
  for select to authenticated
  using ((select private.is_admin()));
drop policy if exists content_admin_insert on public.content_items;
create policy content_admin_insert on public.content_items
  for insert to authenticated
  with check ((select private.is_admin()));
drop policy if exists content_admin_update on public.content_items;
create policy content_admin_update on public.content_items
  for update to authenticated
  using ((select private.is_admin()))
  with check ((select private.is_admin()));
drop policy if exists content_admin_delete on public.content_items;
create policy content_admin_delete on public.content_items
  for delete to authenticated
  using ((select private.is_admin()));

-- Public assets only: even an unpublished article's uploaded image is public.
-- Never upload private files, identity documents, or secrets into this bucket.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'club-media', 'club-media', true, 8388608,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Supabase manages storage.objects and its grants/RLS. Change policies only.
-- No fan SELECT/list policy is needed for public URLs.
drop policy if exists club_media_admin_read on storage.objects;
create policy club_media_admin_read on storage.objects
  for select to authenticated
  using (bucket_id = 'club-media' and (select private.is_admin()));
drop policy if exists club_media_admin_insert on storage.objects;
create policy club_media_admin_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'club-media'
    and (select private.is_admin())
    and name ~* '\.(jpe?g|png|webp)$'
  );
drop policy if exists club_media_admin_update on storage.objects;
create policy club_media_admin_update on storage.objects
  for update to authenticated
  using (bucket_id = 'club-media' and (select private.is_admin()))
  with check (
    bucket_id = 'club-media'
    and (select private.is_admin())
    and name ~* '\.(jpe?g|png|webp)$'
  );
drop policy if exists club_media_admin_delete on storage.objects;
create policy club_media_admin_delete on storage.objects
  for delete to authenticated
  using (bucket_id = 'club-media' and (select private.is_admin()));

notify pgrst, 'reload schema';
commit;
