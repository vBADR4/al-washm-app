-- Run after live_matches.sql and seed.sql. All fixture changes roll back.
begin;
set local role service_role;
do $test$
declare
  payload jsonb;
  result jsonb;
  stamp timestamptz := clock_timestamp();
begin
  if has_function_privilege('anon','public.apply_saff_live(jsonb)','execute')
    or has_function_privilege('authenticated','public.apply_saff_live(jsonb)','execute')
    or has_function_privilege('anon','public.claim_saff_live()','execute')
    or has_function_privilege('authenticated','public.saff_live_candidates()','execute')
  then raise exception 'Frontend access to live writer RPC'; end if;

  update public.content_items set details=(details-'live_verified_at') ||
    '{"status":"scheduled","home_score":null,"away_score":null,"editor_modified":false}'::jsonb
  where id='saff-36661';
  payload := jsonb_build_object('match_id','36661','verified_at',stamp,
    'source_url','https://www.saff.com.sa/calendar.php?calendar_date=2026-11-08',
    'status','live','home_score',1,'away_score',0,'live_minute','37','live_phase','SQL TEST ONLY',
    'live_events',jsonb_build_array(jsonb_build_object('type','goal','team_id','24','player','SQL TEST ONLY','minute','21')),
    'source_evidence',jsonb_build_object('status','EVENT_STATUS_LIVE'));
  result := public.apply_saff_live(payload);
  if result->>'status'<>'updated'
    or (select details->>'live_minute' from public.content_items where id='saff-36661')<>'37'
  then raise exception 'Published clock was not retained exactly'; end if;

  update public.content_items set details=details||'{"editor_modified":true}'::jsonb where id='saff-36661';
  result := public.apply_saff_live(payload);
  if result->>'status'<>'protected' then raise exception 'Administrator edit overwritten'; end if;
  update public.content_items set details=details||'{"editor_modified":false}'::jsonb where id='saff-36661';

  payload := payload || jsonb_build_object('status','finished','verified_at',clock_timestamp(),'live_minute',null);
  result := public.apply_saff_live(payload);
  if result->>'status'<>'updated' then raise exception 'Finished state rejected'; end if;
  result := public.apply_saff_live(payload||jsonb_build_object('status','live','verified_at',clock_timestamp()));
  if result->>'status'<>'newer_snapshot' then raise exception 'Finished state regressed to live'; end if;
  begin
    perform public.apply_saff_live(payload||jsonb_build_object('verified_at',clock_timestamp()-interval '4 minutes'));
    raise exception 'STALE SNAPSHOT ACCEPTED';
  exception when raise_exception then
    if sqlerrm='STALE SNAPSHOT ACCEPTED' then raise; end if;
  end;
end;
$test$;
rollback;
