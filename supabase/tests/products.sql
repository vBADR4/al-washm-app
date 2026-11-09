-- Run as postgres after products.sql. Every fixture and change rolls back.
-- SQL role impersonation checks RLS; it does not represent Auth HTTP sign-in.
begin;

insert into auth.users
  (id,email,role,aud,raw_app_meta_data,raw_user_meta_data,created_at,updated_at)
values
  ('733d5ff4-cc61-4000-8000-000000000001','product-rls-user@example.invalid',
   'authenticated','authenticated','{}','{"role":"admin","is_admin":true}',now(),now()),
  ('733d5ff4-cc61-4000-8000-000000000002','product-rls-admin@example.invalid',
   'authenticated','authenticated','{}','{}',now(),now());
insert into private.admins(user_id) values ('733d5ff4-cc61-4000-8000-000000000002');

insert into public.content_items(id,kind,title,body,image_url,published,details)
values
  ('__product_rls_public','product','SQL TEST ONLY PRODUCT','SQL fixture description',
   'https://example.invalid/product.png',true,
   '{"price_halalas":14950,"available":true,"purchase_url":"https://example.invalid/blue/product"}'),
  ('__product_rls_hidden','product','SQL TEST ONLY HIDDEN','Hidden SQL fixture',null,false,
   '{"price_halalas":0,"available":false,"purchase_url":""}');

set local role anon;
select set_config('request.jwt.claim.sub','',true);
select set_config('request.jwt.claims','{"role":"anon"}',true);
do $assert$
begin
  if public.is_admin() then raise exception 'Anonymous product admin'; end if;
  if not exists(select 1 from public.content_items where id='__product_rls_public')
    or exists(select 1 from public.content_items where id='__product_rls_hidden')
  then raise exception 'Anonymous published/hidden visibility incorrect'; end if;
  begin
    insert into public.content_items(id,kind,title,details)
    values('__product_rls_anon_write','product','SQL TEST ONLY','{"price_halalas":100,"available":true}');
    raise exception 'Anonymous product insert succeeded';
  exception when insufficient_privilege then null; end;
  begin
    update public.content_items set title='BAD' where id='__product_rls_public';
    raise exception 'Anonymous product update privilege exists';
  exception when insufficient_privilege then null; end;
end;
$assert$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','733d5ff4-cc61-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"733d5ff4-cc61-4000-8000-000000000001","role":"authenticated","user_metadata":{"role":"admin","is_admin":true}}',true);
do $assert$
declare changed integer;
begin
  if public.is_admin() then raise exception 'User metadata granted product admin'; end if;
  if exists(select 1 from public.content_items where id='__product_rls_hidden')
  then raise exception 'Ordinary user can read hidden products'; end if;
  begin
    insert into public.content_items(id,kind,title,details)
    values('__product_rls_user_write','product','SQL TEST ONLY','{"price_halalas":100,"available":true}');
    raise exception 'Ordinary user inserted a product';
  exception when insufficient_privilege then null; end;
  update public.content_items set title='BAD' where id='__product_rls_public';
  get diagnostics changed=row_count;
  if changed<>0 then raise exception 'Ordinary user updated a product'; end if;
  delete from public.content_items where id='__product_rls_public';
  get diagnostics changed=row_count;
  if changed<>0 then raise exception 'Ordinary user deleted a product'; end if;
end;
$assert$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','733d5ff4-cc61-4000-8000-000000000002',true);
select set_config('request.jwt.claims','{"sub":"733d5ff4-cc61-4000-8000-000000000002","role":"authenticated"}',true);
do $assert$
begin
  if not public.is_admin() then raise exception 'Approved product admin denied'; end if;
  if not exists(select 1 from public.content_items where id='__product_rls_hidden')
  then raise exception 'Approved admin cannot read hidden product'; end if;
  insert into public.content_items(id,kind,title,body,image_url,published,details)
  values('__product_rls_created','product','SQL TEST ONLY CREATED','Description without editorial source',
    'https://example.invalid/new-product.png',true,
    '{"price_halalas":14950,"available":true,"purchase_url":"https://example.invalid/blue/created"}');
  if not exists(select 1 from public.content_items where id='__product_rls_created' and source_url is null and verified_at is null)
  then raise exception 'Product unexpectedly requires editorial provenance'; end if;
end;
$assert$;

reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
select set_config('request.jwt.claims','{"role":"anon"}',true);
do $assert$
begin
  if not exists(select 1 from public.content_items where id='__product_rls_created' and published)
  then raise exception 'Newly published admin product invisible to fans'; end if;
end;
$assert$;

reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','733d5ff4-cc61-4000-8000-000000000002',true);
select set_config('request.jwt.claims','{"sub":"733d5ff4-cc61-4000-8000-000000000002","role":"authenticated"}',true);
do $assert$
declare changed integer;
begin
  update public.content_items set image_url='https://example.invalid/updated-product.png',
    details=details||'{"price_halalas":12950,"available":false}'::jsonb
  where id='__product_rls_created';
  get diagnostics changed=row_count;
  if changed<>1 or not exists(select 1 from public.content_items where id='__product_rls_created'
    and image_url='https://example.invalid/updated-product.png'
    and details->>'price_halalas'='12950' and details->>'available'='false'
    and details->>'editor_modified'='true')
  then raise exception 'Admin product edit/availability/image failed'; end if;
  begin
    update public.content_items set details=details||'{"purchase_url":"http://example.invalid/not-secure"}'::jsonb where id='__product_rls_created';
    raise exception 'Invalid purchase URL accepted';
  exception when check_violation then null; end;
  begin
    update public.content_items set details=details||'{"price_halalas":-1}'::jsonb where id='__product_rls_created';
    raise exception 'Negative price accepted';
  exception when check_violation then null; end;
  begin
    update public.content_items set details=details||'{"price_halalas":129.50}'::jsonb where id='__product_rls_created';
    raise exception 'Fractional halalas accepted';
  exception when check_violation then null; end;
  begin
    update public.content_items set details=details-'available' where id='__product_rls_created';
    raise exception 'Missing availability accepted';
  exception when check_violation then null; end;
  begin
    update public.content_items set details=details-'price_halalas' where id='__product_rls_created';
    raise exception 'Missing price accepted';
  exception when check_violation then null; end;
  begin
    update public.content_items set image_url=null where id='__product_rls_created';
    raise exception 'Published product without photo accepted';
  exception when check_violation then null; end;
  update public.content_items set published=false where id='__product_rls_created';
  if not exists(select 1 from public.content_items where id='__product_rls_created' and not published)
  then raise exception 'Admin cannot hide/read hidden product'; end if;
end;
$assert$;

reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
select set_config('request.jwt.claims','{"role":"anon"}',true);
do $assert$
begin
  if exists(select 1 from public.content_items where id in ('__product_rls_hidden','__product_rls_created'))
    or not exists(select 1 from public.content_items where id='__product_rls_public')
  then raise exception 'Hidden product leaked to public feed'; end if;
end;
$assert$;

rollback;
