-- Additive content upgrade after schema.sql; run as project owner.
-- Not executed against a hosted database in this workspace.
begin;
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
alter table public.content_items drop constraint if exists content_kind_valid;
alter table public.content_items add constraint content_kind_valid
 check (kind in ('club','news','match','player','achievement','album','video','standings'));
alter table public.content_items drop constraint if exists content_standings_valid;
alter table public.content_items add constraint content_standings_valid
 check (kind <> 'standings' or not published or private.valid_standings(details));
alter table public.content_items drop constraint if exists content_player_roster_evidence;
alter table public.content_items add constraint content_player_roster_evidence check (
 kind <> 'player' or not published or (
  coalesce(btrim(details->>'season'),'') <> '' and
  coalesce(nullif(details->>'roster_evidence_url',''),source_url,'') ~ '^https://[^[:space:]]+$'
 ));
alter table public.content_items drop constraint if exists content_match_round_valid;
alter table public.content_items add constraint content_match_round_valid check (
 kind <> 'match' or details->>'round' is null or details->>'round' ~ '^[1-9][0-9]*$');
-- All existing RLS policies, grants, admin membership and Storage stay in force.
create or replace function private.touch_content_updated_at()
returns trigger language plpgsql security invoker set search_path = ''
as $editor$
begin
  new.updated_at := pg_catalog.clock_timestamp();
  if (select auth.uid()) is not null then
    new.details := pg_catalog.jsonb_set(new.details, '{editor_modified}', 'true'::jsonb, true);
  end if;
  return new;
end;
$editor$;
revoke all on function private.touch_content_updated_at() from public, anon, authenticated, service_role;
drop trigger if exists content_updated_at on public.content_items;
create trigger content_updated_at before insert or update on public.content_items
for each row execute function private.touch_content_updated_at();
notify pgrst, 'reload schema';
commit;