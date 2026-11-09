-- Only a verified SAFF+ team response can confirm absence of an active game.
begin;
alter table private.saff_live_state add column if not exists checked_status text
  check (checked_status in ('live','none','error','unsupported'));
alter table private.saff_live_state add column if not exists checked_at timestamptz;
alter table private.saff_live_state add column if not exists error_code text;

create or replace function public.claim_saff_live()
returns boolean language sql volatile security invoker set search_path=''
as $function$
  with claimed as (
    update private.saff_live_state
    set last_attempt_at=pg_catalog.clock_timestamp(),
        next_allowed_at=pg_catalog.clock_timestamp() + case when checked_status='live' or exists (
          select 1 from public.content_items c where c.kind='match' and c.published
            and c.details->>'status' not in ('finished','cancelled','postponed')
            and (c.details->>'kickoff')::timestamptz between pg_catalog.now()-interval '4 hours' and pg_catalog.now()+interval '30 minutes'
        ) then interval '20 seconds' else interval '60 seconds' end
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
    and (c.details->>'kickoff')::timestamptz between pg_catalog.now()-interval '7 days' and pg_catalog.now()+interval '7 days';
$function$;

create or replace function public.saff_live_health()
returns jsonb language sql stable security invoker set search_path=''
as $function$
  select pg_catalog.jsonb_build_object('last_known_status',checked_status,'last_checked_at',checked_at,'error_code',error_code)
  from private.saff_live_state where id=1;
$function$;

create or replace function public.complete_saff_live_check(payload jsonb)
returns jsonb language plpgsql security invoker set search_path=''
as $function$
declare stamp timestamptz; state text;
begin
  state:=payload->>'status'; stamp:=(payload->>'checked_at')::timestamptz;
  if pg_catalog.jsonb_typeof(payload) is distinct from 'object'
    or state is null or state not in ('live','none','error','unsupported')
    or stamp is null or stamp<pg_catalog.now()-interval '3 minutes' or stamp>pg_catalog.now()+interval '30 seconds'
    or length(coalesce(payload->>'error_code',''))>200
    or (payload ? 'retry_after_seconds' and (
      coalesce(payload->>'retry_after_seconds','') !~ '^[0-9]{1,5}$'
      or (payload->>'retry_after_seconds')::integer not between 20 and 86400))
  then raise exception 'Invalid official source health report'; end if;
  update private.saff_live_state set checked_status=state,checked_at=stamp,
    error_code=payload->>'error_code',
    next_allowed_at=case when payload ? 'retry_after_seconds'
      then greatest(next_allowed_at,stamp+pg_catalog.make_interval(secs=>(payload->>'retry_after_seconds')::integer))
      when state='live' then stamp+interval '20 seconds'
      else stamp+interval '60 seconds' end,
    last_success_at=case when state in ('live','none') then pg_catalog.clock_timestamp() else last_success_at end
  where id=1 and (checked_at is null or checked_at<=stamp);
  return public.saff_live_health();
end;
$function$;
revoke all on function public.claim_saff_live(),public.saff_live_candidates(),public.saff_live_health(),public.complete_saff_live_check(jsonb) from public,anon,authenticated;
grant execute on function public.claim_saff_live(),public.saff_live_candidates(),public.saff_live_health(),public.complete_saff_live_check(jsonb) to service_role;
notify pgrst,'reload schema';
commit;
