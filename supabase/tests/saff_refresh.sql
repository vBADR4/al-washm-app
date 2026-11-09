-- Run as postgres after saff_refresh.sql and seed.sql; every change rolls back.
-- Verifies frontend denial, shared lease, atomic import and administrator edits.
begin;
set local role service_role;
do $test$
declare
  payload jsonb;
  stamp text := to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  protected_id text;
  result jsonb;
begin
  if has_function_privilege('anon','public.claim_saff_refresh()','execute')
    or has_function_privilege('authenticated','public.claim_saff_refresh()','execute')
    or has_function_privilege('anon','public.apply_saff_refresh(jsonb)','execute')
    or has_function_privilege('authenticated','public.apply_saff_refresh(jsonb)','execute')
  then raise exception 'Public refresh RPC privilege leak'; end if;
  update private.saff_refresh_state set next_allowed_at='-infinity' where id=1;
  if not public.claim_saff_refresh() or public.claim_saff_refresh()
  then raise exception 'Shared source refresh lease failed'; end if;

  select jsonb_build_object(
    'competition_id','417','season','2026–2027','verified_at',stamp,
    'records',jsonb_agg((to_jsonb(c)-'updated_at') || jsonb_build_object(
      'verified_at',stamp,'details',c.details || jsonb_build_object('editor_modified',false,'updated_at',stamp)))
  ) into payload from public.content_items c
  where c.kind in ('match','standings') and c.details->>'competition_id'='417';

  select id into protected_id from public.content_items
    where kind='match' and details->>'competition_id'='417' order by id limit 1;
  update public.content_items set body='__protected_sync_test',
    details=details||'{"editor_modified":true}'::jsonb where id=protected_id;
  result := public.apply_saff_refresh(payload);
  if result->>'written'<>'30' or result->>'protected'<>'1'
    or (select body from public.content_items where id=protected_id)<>'__protected_sync_test'
  then raise exception 'Import overwrote a protected administrator edit: %',result; end if;

  begin
    perform public.apply_saff_refresh(jsonb_set(payload,'{records}',(payload->'records')-0));
    raise exception 'Incomplete import was accepted';
  exception when raise_exception then
    if sqlerrm='Incomplete import was accepted' then raise; end if;
  end;
end;
$test$;
rollback;
