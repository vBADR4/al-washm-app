-- Hosted SAFF refresh: service-only lease and atomic import.
-- Apply after schema.sql. Frontend roles cannot call either RPC.
begin;

create table if not exists private.saff_refresh_state (
  id integer primary key check (id = 1),
  next_allowed_at timestamptz not null default '-infinity',
  last_attempt_at timestamptz,
  last_success_at timestamptz,
  last_written integer
);
alter table private.saff_refresh_state enable row level security;
alter table private.saff_refresh_state force row level security;
revoke all on private.saff_refresh_state from public, anon, authenticated;
grant usage on schema private to service_role;
grant select, update on private.saff_refresh_state to service_role;
insert into private.saff_refresh_state (id) values (1) on conflict do nothing;

create or replace function public.claim_saff_refresh()
returns boolean language sql volatile security invoker set search_path = ''
as $function$
  with claimed as (
    update private.saff_refresh_state
    set last_attempt_at = pg_catalog.clock_timestamp(),
        next_allowed_at = pg_catalog.clock_timestamp() + interval '15 minutes'
    where id = 1 and next_allowed_at <= pg_catalog.clock_timestamp()
    returning id
  ) select exists(select 1 from claimed);
$function$;
revoke all on function public.claim_saff_refresh() from public, anon, authenticated;
grant execute on function public.claim_saff_refresh() to service_role;

create or replace function public.apply_saff_refresh(payload jsonb)
returns jsonb language plpgsql security invoker set search_path = ''
as $function$
declare
  incoming jsonb;
  imported_season text;
  imported_at timestamptz;
  match_count integer;
  standing_count integer;
  changed integer;
begin
  if pg_catalog.jsonb_typeof(payload) is distinct from 'object'
    or pg_catalog.jsonb_typeof(payload->'records') is distinct from 'array'
    or coalesce(payload->>'competition_id','') !~ '^[1-9][0-9]*$'
    or coalesce(payload->>'season','') !~ '^[0-9]{4}–[0-9]{4}$'
  then raise exception 'Invalid SAFF import envelope'; end if;
  incoming := payload->'records';
  imported_season := payload->>'season';
  imported_at := (payload->>'verified_at')::timestamptz;
  if imported_at is null
    or imported_at < pg_catalog.now() - interval '1 hour'
    or imported_at > pg_catalog.now() + interval '5 minutes'
  then raise exception 'SAFF snapshot is not fresh'; end if;

  select count(*) filter (where r->>'kind'='match'),
         count(*) filter (where r->>'kind'='standings')
  into match_count, standing_count
  from pg_catalog.jsonb_array_elements(incoming) as r;
  if match_count <> 30 or standing_count <> 1
    or pg_catalog.jsonb_array_length(incoming) <> 31
    or (select count(distinct r->>'id') from pg_catalog.jsonb_array_elements(incoming) as r) <> 31
  then raise exception 'Incomplete or duplicate SAFF snapshot'; end if;

  if exists (
    select 1 from pg_catalog.jsonb_array_elements(incoming) as r
    where (r->>'published') is distinct from 'true'
      or (r#>>'{details,import_source}') is distinct from 'saff'
      or (r#>>'{details,editor_modified}') is distinct from 'false'
      or (r#>>'{details,season}') is distinct from imported_season
      or (r#>>'{details,competition_id}') is distinct from (payload->>'competition_id')
      or (r->>'verified_at')::timestamptz is distinct from imported_at
      or coalesce(r->>'source_url','') !~ '^https://www[.]saff[.]com[.]sa/championship[.]php[?]id=[0-9]+'
      or (r->>'kind'='match' and (
        (r->>'id') is distinct from ('saff-' || (r#>>'{details,source_match_id}'))
        or not (coalesce(r#>>'{details,home_id}','')='24' or coalesce(r#>>'{details,away_id}','')='24')
      ))
      or (r->>'kind'='standings' and (
        (r->>'id') is distinct from ('saff-standing-' || (payload->>'competition_id') || '-alwashm')
        or not private.valid_standings(r->'details')
        or pg_catalog.jsonb_array_length(r#>'{details,rows}') <> 16
      ))
  ) then raise exception 'Invalid SAFF source records'; end if;

  insert into public.content_items
    (id,kind,title,body,image_url,source_url,source_date,verified_at,published,details)
  select id,kind,title,coalesce(body,''),image_url,source_url,source_date,verified_at,published,details
  from pg_catalog.jsonb_to_recordset(incoming) as r(
    id text, kind text, title text, body text, image_url text, source_url text,
    source_date timestamptz, verified_at timestamptz, published boolean, details jsonb
  )
  on conflict (id) do update set
    title=excluded.title,body=excluded.body,image_url=excluded.image_url,
    source_url=excluded.source_url,source_date=excluded.source_date,
    verified_at=excluded.verified_at,published=excluded.published,
    details=excluded.details || (
      select coalesce(pg_catalog.jsonb_object_agg(key,value),'{}'::jsonb)
      from pg_catalog.jsonb_each(public.content_items.details)
      where key like 'live\_%' escape '\'
    )
  where public.content_items.kind=excluded.kind
    and public.content_items.details->>'import_source'='saff'
    and coalesce(public.content_items.details->>'editor_modified','false')='false'
    -- A schedule page without live evidence must not erase a live snapshot.
    and not (
      public.content_items.details ? 'live_verified_at'
      and public.content_items.details->>'status' in ('live','finished')
      and excluded.details->>'status' <> 'finished'
    )
    and (public.content_items.verified_at is null or public.content_items.verified_at <= excluded.verified_at);
  get diagnostics changed = row_count;
  update private.saff_refresh_state
    set last_success_at=pg_catalog.clock_timestamp(),last_written=changed where id=1;
  return pg_catalog.jsonb_build_object('written',changed,'protected',31-changed,'verified_at',imported_at);
end;
$function$;
revoke all on function public.apply_saff_refresh(jsonb) from public, anon, authenticated;
grant execute on function public.apply_saff_refresh(jsonb) to service_role;

notify pgrst, 'reload schema';
commit;
