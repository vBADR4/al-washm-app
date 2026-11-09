-- Passed on the newly created application project on 2026-11-08; all fixtures roll back.
-- Run the whole file as postgres in SQL Editor on a DISPOSABLE TEST project.
-- This impersonates JWT identities in SQL; it does not test Auth HTTP login,
-- actual Storage file bytes, MIME sniffing, or file-size enforcement.
-- All fixtures (including Auth and Storage metadata) are rolled back.
begin;
-- Permit only this rolled-back test transaction to delete fixture metadata.
set local storage.allow_delete_query = 'true';

insert into auth.users (
  id, email, role, aud, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
) values
  ('711d5ff4-cc61-4000-8000-000000000001', 'rls-user@alwashm-test.invalid',
   'authenticated', 'authenticated', '{}'::jsonb,
   '{"role":"admin","is_admin":true}'::jsonb, now(), now()),
  ('711d5ff4-cc61-4000-8000-000000000002', 'rls-admin@alwashm-test.invalid',
   'authenticated', 'authenticated', '{}'::jsonb, '{}'::jsonb, now(), now());
insert into private.admins (user_id)
values ('711d5ff4-cc61-4000-8000-000000000002');

insert into public.content_items
  (id, kind, title, source_url, verified_at, published)
values
  ('__rls_public', 'news', 'RLS TEST ONLY', 'https://example.invalid/test', now(), true),
  ('__rls_draft', 'news', 'RLS TEST ONLY DRAFT', null, null, false);

-- Metadata fixture only; SQL does not upload an actual image.
insert into storage.objects (id, bucket_id, name, metadata)
values (
  '711d5ff4-cc61-4000-8000-000000000003', 'club-media', '__rls_test/seed.png',
  '{"mimetype":"image/png","size":2}'::jsonb
);
insert into storage.buckets (id, name, public)
values ('__rls_other_bucket', '__rls_other_bucket', false);

do $assert$
begin
  if not exists (
    select 1 from storage.buckets
    where id = 'club-media' and public = true and file_size_limit = 8388608
      and allowed_mime_types @> array['image/jpeg','image/png','image/webp']
      and cardinality(allowed_mime_types) = 3
  ) then
    raise exception 'FAIL: club-media bucket restrictions differ from schema.';
  end if;
  if exists (
    select 1 from pg_class c join pg_namespace n on c.relnamespace = n.oid
    where (n.nspname, c.relname) in
      (('public','content_items'), ('private','admins'))
      and not c.relrowsecurity
  ) then
    raise exception 'FAIL: RLS is disabled.';
  end if;
end;
$assert$;

-- Anonymous visitor: only published content, no admin status or write access.
set local role anon;
select set_config('request.jwt.claim.sub', '', true);
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $assert$
begin
  if public.is_admin() then raise exception 'FAIL: anonymous admin.'; end if;
  if (select count(*) from public.content_items where id = '__rls_public') <> 1
    or exists (select 1 from public.content_items where id = '__rls_draft')
  then raise exception 'FAIL: anonymous read visibility.'; end if;
  begin
    insert into public.content_items (id, kind, title)
    values ('__rls_anon_write', 'news', 'RLS TEST');
    raise exception 'FAIL: anonymous insert succeeded.';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.content_items set title = 'BAD' where id = '__rls_public';
    raise exception 'FAIL: anonymous update privilege exists.';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.content_items where id = '__rls_public';
    raise exception 'FAIL: anonymous delete privilege exists.';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into private.admins (user_id)
    values ('711d5ff4-cc61-4000-8000-000000000001');
    raise exception 'FAIL: anonymous self promotion.';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into storage.objects (bucket_id, name)
    values ('club-media', '__rls_test/anon.png');
    raise exception 'FAIL: anonymous upload metadata accepted.';
  exception when insufficient_privilege then null;
  end;
end;
$assert$;

-- Ordinary signed-in user: user-editable metadata cannot make an admin.
reset role;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub":"711d5ff4-cc61-4000-8000-000000000001","role":"authenticated","user_metadata":{"role":"admin","is_admin":true}}',
  true);
do $assert$
declare
  changed integer;
begin
  if public.is_admin() then raise exception 'FAIL: editable metadata grants admin.'; end if;
  if (select count(*) from public.content_items where id = '__rls_public') <> 1
    or exists (select 1 from public.content_items where id = '__rls_draft')
  then raise exception 'FAIL: ordinary-user read visibility.'; end if;
  begin
    select count(*) from private.admins into changed;
    raise exception 'FAIL: ordinary user can inspect admin membership.';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.content_items (id, kind, title)
    values ('__rls_user_write', 'news', 'RLS TEST');
    raise exception 'FAIL: ordinary user can insert content.';
  exception when insufficient_privilege then null;
  end;
  update public.content_items set title = 'BAD' where id = '__rls_public';
  get diagnostics changed = row_count;
  if changed <> 0 then raise exception 'FAIL: ordinary user can update content.'; end if;
  delete from public.content_items where id = '__rls_public';
  get diagnostics changed = row_count;
  if changed <> 0 then raise exception 'FAIL: ordinary user can delete content.'; end if;
  begin
    insert into private.admins (user_id)
    values ('711d5ff4-cc61-4000-8000-000000000001');
    raise exception 'FAIL: ordinary user self promotion.';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into storage.objects (bucket_id, name)
    values ('club-media', '__rls_test/user.png');
    raise exception 'FAIL: ordinary-user upload metadata accepted.';
  exception when insufficient_privilege then null;
  end;
  update storage.objects set name = '__rls_test/stolen.png'
    where id = '711d5ff4-cc61-4000-8000-000000000003';
  get diagnostics changed = row_count;
  if changed <> 0 then raise exception 'FAIL: ordinary-user Storage update.'; end if;
  delete from storage.objects where id = '711d5ff4-cc61-4000-8000-000000000003';
  get diagnostics changed = row_count;
  if changed <> 0 then raise exception 'FAIL: ordinary-user Storage delete.'; end if;
end;
$assert$;

-- All content kinds use the same RLS authorization, including standings.
do $assert$
begin
  begin
    insert into public.content_items(id,kind,title,details)
    values('__rls_user_standings','standings','TEST STANDINGS','{}'::jsonb);
    raise exception 'FAIL: ordinary user wrote standings.';
  exception when insufficient_privilege then null;
  end;
end;
$assert$;
-- Approved admin: draft visibility, CRUD, no ability to approve more admins.
select set_config('request.jwt.claims',
  '{"sub":"711d5ff4-cc61-4000-8000-000000000002","role":"authenticated"}', true);
do $assert$
declare
  changed integer;
  match_details jsonb := '{
    "home":"RLS TEST HOME","away":"RLS TEST AWAY","competition":"RLS TEST",
    "season":"TEST","venue":"RLS TEST","kickoff":"2026-11-02T18:00:00+03:00",
    "status":"finished","home_score":1,"away_score":0
  }'::jsonb;
begin
  if not public.is_admin() then raise exception 'FAIL: approved admin denied.'; end if;
  if (select count(*) from public.content_items where id = '__rls_draft') <> 1
  then raise exception 'FAIL: admin cannot read drafts.'; end if;
  insert into public.content_items (id, kind, title)
  values ('__rls_admin_crud', 'news', 'RLS TEST');
  update public.content_items set title = 'RLS TEST EDIT' where id = '__rls_admin_crud';
  get diagnostics changed = row_count;
  if changed <> 1 then raise exception 'FAIL: admin update.'; end if;
  delete from public.content_items where id = '__rls_admin_crud';
  get diagnostics changed = row_count;
  if changed <> 1 then raise exception 'FAIL: admin delete.'; end if;
  begin
    insert into private.admins (user_id)
    values ('711d5ff4-cc61-4000-8000-000000000001');
    raise exception 'FAIL: app admin can approve another admin.';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.content_items (id, kind, title, published)
    values ('__rls_bad_source', 'news', 'RLS TEST', true);
    raise exception 'FAIL: publication without provenance accepted.';
  exception when check_violation then null;
  end;
  begin
    insert into public.content_items (id, kind, title, details)
    values ('__rls_bad_score', 'match', 'RLS TEST', match_details - 'home_score');
    raise exception 'FAIL: finished match without scores accepted.';
  exception when check_violation then null;
  end;
  begin
    insert into public.content_items (id, kind, title, details)
    values ('__rls_future_score', 'match', 'RLS TEST',
      jsonb_set(match_details, '{status}', '"scheduled"'::jsonb));
    raise exception 'FAIL: scheduled match with scores accepted.';
  exception when check_violation then null;
  end;
  begin
    insert into public.content_items (id, kind, title, details)
    values ('__rls_negative_score', 'match', 'RLS TEST',
      jsonb_set(match_details, '{home_score}', '-1'::jsonb));
    raise exception 'FAIL: negative score accepted.';
  exception when check_violation then null;
  end;
  begin
    insert into public.content_items (id, kind, title, details)
    values ('__rls_decimal_score', 'match', 'RLS TEST',
      jsonb_set(match_details, '{away_score}', '1.5'::jsonb));
    raise exception 'FAIL: fractional score accepted.';
  exception when check_violation then null;
  end;
  insert into public.content_items (id, kind, title, details)
  values ('__rls_valid_match', 'match', 'RLS TEST', match_details);

  insert into storage.objects (bucket_id, name)
  values ('club-media', '__rls_test/admin.png');
  update storage.objects set name = '__rls_test/admin-edited.webp'
  where bucket_id = 'club-media' and name = '__rls_test/admin.png';
  get diagnostics changed = row_count;
  if changed <> 1 then raise exception 'FAIL: admin Storage update.'; end if;
  begin
    update storage.objects set name = '__rls_test/bad.svg'
    where bucket_id = 'club-media' and name = '__rls_test/admin-edited.webp';
    raise exception 'FAIL: unsupported extension accepted.';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into storage.objects (bucket_id, name)
    values ('__rls_other_bucket', '__rls_test/admin.png');
    raise exception 'FAIL: admin policy allowed unrelated bucket.';
  exception when insufficient_privilege then null;
  end;
  delete from storage.objects
    where bucket_id = 'club-media' and name = '__rls_test/admin-edited.webp';
  get diagnostics changed = row_count;
  if changed <> 1 then raise exception 'FAIL: admin Storage delete.'; end if;
end;
$assert$;

-- Rank validation and server-enforced protection from source re-imports.
do $assert$
declare
  table_data jsonb := '{"competition":"TEST","season":"TEST","group":"TEST","rows":[{"position":1,"team":"TEST TEAM","played":1,"won":0,"drawn":0,"lost":1,"goals_for":0,"goals_against":2,"goal_difference":-2,"points":-3}]}'::jsonb;
begin
  insert into public.content_items(id,kind,title,details,source_url,verified_at,published)
    values('__rls_standings','standings','TEST STANDINGS',table_data,'https://example.invalid/standing',now(),true);
  if not (select (details->>'editor_modified')::boolean from public.content_items where id='__rls_standings')
    then raise exception 'FAIL: admin insert was not protected from re-import.'; end if;
  update public.content_items set details=jsonb_set(details,'{editor_modified}','false'::jsonb) where id='__rls_standings';
  if not (select (details->>'editor_modified')::boolean from public.content_items where id='__rls_standings')
    then raise exception 'FAIL: client disabled edit protection.'; end if;
  begin
    insert into public.content_items(id,kind,title,details,source_url,verified_at,published)
      values('__rls_bad_standings','standings','TEST STANDINGS',jsonb_set(table_data,'{rows,0,played}','null'::jsonb),'https://example.invalid/standing',now(),true);
    raise exception 'FAIL: incomplete published standings accepted.';
  exception when check_violation then null;
  end;
end;
$assert$;
-- Revocation must apply to the same still-unexpired identity.
reset role;
delete from private.admins
where user_id = '711d5ff4-cc61-4000-8000-000000000002';
set local role authenticated;
do $assert$
declare changed integer;
begin
  if public.is_admin() then raise exception 'FAIL: revoked admin still authorized.'; end if;
  update public.content_items set title = 'BAD' where id = '__rls_public';
  get diagnostics changed = row_count;
  if changed <> 0 then raise exception 'FAIL: revoked admin update.'; end if;
  delete from storage.objects where id = '711d5ff4-cc61-4000-8000-000000000003';
  get diagnostics changed = row_count;
  if changed <> 0 then raise exception 'FAIL: revoked admin Storage delete.'; end if;
end;
$assert$;
reset role;
rollback;
-- Reaching this line with no SQL error means these SQL/RLS assertions passed.
-- Still run the HTTP/device checklist in docs/SUPABASE.md.
