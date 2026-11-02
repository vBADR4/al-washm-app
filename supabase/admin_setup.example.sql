-- Run only in the SQL Editor as the project owner, never from the app.
-- 1. Create the approved account in Dashboard > Authentication > Users.
-- 2. Copy its exact user UUID.
-- 3. Replace the placeholder in the block below, then run it.
-- No registration, profile field, or editable JWT metadata grants admin access.
begin;
do $setup$
declare
  approved_user_id uuid := null; -- Replace null with 'APPROVED-USER-UUID'::uuid.
begin
  if approved_user_id is null then
    raise exception 'Replace approved_user_id with the approved Auth user UUID first.';
  end if;
  if not exists (select 1 from auth.users where id = approved_user_id) then
    raise exception 'The approved account must already exist in Supabase Auth.';
  end if;
  insert into private.admins (user_id)
  values (approved_user_id)
  on conflict (user_id) do nothing;
end;
$setup$;
commit;

-- Revoke access from the trusted SQL Editor (replace the UUID first):
-- delete from private.admins where user_id = 'APPROVED-USER-UUID'::uuid;
--
-- Membership is checked from the database on every authorized request.
-- Removing membership denies later writes even when the Auth token is unexpired.
-- Also sign out/revoke sessions in Auth when disabling an account.
