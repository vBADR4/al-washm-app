-- Apply after schema.sql. Hosted live-source access stays service-role-only.
begin;
alter table public.content_items drop constraint if exists content_match_status;
alter table public.content_items add constraint content_match_status check (
  kind <> 'match' or coalesce(details->>'status','') in
    ('scheduled','live','finished','postponed','cancelled','unconfirmed')
);
alter table public.content_items drop constraint if exists content_match_scores;
alter table public.content_items add constraint content_match_scores check (
  kind <> 'match' or (
    (details->>'status' in ('live','finished')
      and coalesce(jsonb_typeof(details->'home_score'),'')='number'
      and coalesce(jsonb_typeof(details->'away_score'),'')='number'
      and coalesce(details->>'home_score','') ~ '^[0-9]+$'
      and coalesce(details->>'away_score','') ~ '^[0-9]+$')
    or (details->>'status' not in ('live','finished')
      and coalesce(details->'home_score','null'::jsonb)='null'::jsonb
      and coalesce(details->'away_score','null'::jsonb)='null'::jsonb)
  )
);
alter table public.content_items drop constraint if exists content_live_kickoff;
alter table public.content_items add constraint content_live_kickoff check (
  kind <> 'match' or details->>'status'<>'live' or details->>'kickoff' is not null
);

create table if not exists private.saff_live_state (
  id integer primary key check(id=1),
  next_allowed_at timestamptz not null default '-infinity',
  last_attempt_at timestamptz,
  last_success_at timestamptz,
  last_match_id text
);
alter table private.saff_live_state enable row level security;
alter table private.saff_live_state force row level security;
revoke all on private.saff_live_state from public,anon,authenticated;
grant select,update on private.saff_live_state to service_role;
insert into private.saff_live_state(id) values(1) on conflict do nothing;

create or replace function public.claim_saff_live()
returns boolean language sql volatile security invoker set search_path=''
as $function$
  with claimed as (
    update private.saff_live_state
    set last_attempt_at=pg_catalog.clock_timestamp(),
        next_allowed_at=pg_catalog.clock_timestamp() + case when exists (
          select 1 from public.content_items c where c.kind='match' and c.published
            and c.details->>'status' not in ('finished','cancelled','postponed')
            and (c.details->>'kickoff')::timestamptz between pg_catalog.now()-interval '4 hours' and pg_catalog.now()+interval '30 minutes'
        ) then interval '20 seconds' else interval '5 minutes' end
    where id=1 and next_allowed_at<=pg_catalog.clock_timestamp()
    returning id
  ) select exists(select 1 from claimed);
$function$;

create or replace function public.saff_live_candidates()
returns jsonb language sql stable security invoker set search_path=''
as $function$
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(c) order by c.details->>'kickoff' desc),'[]'::jsonb)
  from public.content_items c
  where c.kind='match' and c.published and c.details->>'import_source'='saff'
    and (c.details->>'home_id'='24' or c.details->>'away_id'='24')
    and (
      (c.details->>'status' not in ('finished','cancelled','postponed') and (c.details->>'kickoff')::timestamptz between pg_catalog.now()-interval '24 hours' and pg_catalog.now()+interval '30 minutes')
      or (c.details->>'status'='finished' and not(c.details ? 'live_verified_at') and (c.details->>'kickoff')::timestamptz between pg_catalog.now()-interval '24 hours' and pg_catalog.now())
      or (c.details->>'status'='live' and (c.details->>'kickoff')::timestamptz>pg_catalog.now()-interval '24 hours')
    );
$function$;

create or replace function public.apply_saff_live(payload jsonb)
returns jsonb language plpgsql security invoker set search_path=''
as $function$
declare
  original public.content_items%rowtype;
  stamp timestamptz;
  state text;
  event jsonb;
  events jsonb;
begin
  if pg_catalog.jsonb_typeof(payload) is distinct from 'object'
    or coalesce(payload->>'match_id','') !~ '^[0-9]+$'
    or coalesce(payload->>'source_url','') !~ '^https://(www[.])?(saff[.]com[.]sa|saffplus[.]sa)/'
  then raise exception 'Invalid live-source envelope'; end if;
  stamp := (payload->>'verified_at')::timestamptz;
  state := payload->>'status';
  events := coalesce(payload->'live_events','[]'::jsonb);
  if stamp is null or stamp<pg_catalog.now()-interval '3 minutes' or stamp>pg_catalog.now()+interval '30 seconds'
    or state is null or state not in ('live','finished','scheduled','unconfirmed','postponed','cancelled')
    or pg_catalog.jsonb_typeof(events) is distinct from 'array'
    or pg_catalog.jsonb_array_length(events)>100
    or length(coalesce(payload->>'live_minute',''))>40
    or length(coalesce(payload->>'live_phase',''))>100
  then raise exception 'Invalid live-source state'; end if;
  if state in ('live','finished') and (
      coalesce(payload->>'home_score','') !~ '^[0-9]{1,2}$'
      or coalesce(payload->>'away_score','') !~ '^[0-9]{1,2}$'
      or coalesce(payload#>>'{source_evidence,status}','')=''
    ) then raise exception 'Score and explicit official status evidence required'; end if;

  select * into original from public.content_items where id='saff-'||(payload->>'match_id') for update;
  if not found or original.kind<>'match' or original.details->>'import_source'<>'saff'
    or not (original.details->>'home_id'='24' or original.details->>'away_id'='24')
  then raise exception 'Unknown official Alwashm fixture'; end if;
  if coalesce(original.details->>'editor_modified','false')='true' then
    return pg_catalog.jsonb_build_object('status','protected');
  end if;
  if (original.details->>'live_verified_at')::timestamptz>stamp
    or (original.details->>'status'='finished' and original.details ? 'live_verified_at' and state<>'finished')
  then return pg_catalog.jsonb_build_object('status','newer_snapshot'); end if;
  for event in select value from pg_catalog.jsonb_array_elements(events) loop
    if pg_catalog.jsonb_typeof(event) is distinct from 'object'
      or coalesce(event->>'type','') not in ('goal','own_goal','penalty_goal')
      or coalesce(event->>'team_id','') not in (original.details->>'home_id',original.details->>'away_id')
      or coalesce(event->>'player','')='' or length(event->>'player')>200
      or length(coalesce(event->>'minute',''))>30
    then raise exception 'Invalid official goal event'; end if;
  end loop;

  update public.content_items set verified_at=stamp,
    details=original.details || pg_catalog.jsonb_build_object(
      'status',state,
      'home_score',case when state in ('live','finished') then (payload->>'home_score')::integer else null end,
      'away_score',case when state in ('live','finished') then (payload->>'away_score')::integer else null end,
      'live_verified_at',stamp,'live_source_url',payload->>'source_url',
      'live_phase',payload->>'live_phase','live_minute',payload->>'live_minute',
      'live_events',events,'live_stale',false,'live_evidence',payload->'source_evidence'
    ) where id=original.id;
  update private.saff_live_state set last_success_at=pg_catalog.clock_timestamp(),last_match_id=original.id where id=1;
  return pg_catalog.jsonb_build_object('status','updated','match_id',original.id,'verified_at',stamp);
end;
$function$;

revoke all on function public.claim_saff_live(),public.saff_live_candidates(),public.apply_saff_live(jsonb) from public,anon,authenticated;
grant execute on function public.claim_saff_live(),public.saff_live_candidates(),public.apply_saff_live(jsonb) to service_role;
notify pgrst,'reload schema';
commit;
