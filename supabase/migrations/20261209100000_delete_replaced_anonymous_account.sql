-- F0.2: switching to an existing Sign in with Apple account deletes the account the phone was
-- using. That account must be anonymous: app.delete_replaced_anonymous_account() refuses to
-- delete any account that has signed in with Apple (or any other identity), so an app bug can't
-- delete someone's real account this way (2026-12-09: one did). Delete account in Settings still
-- uses app.delete_my_account().

create function app.delete_replaced_anonymous_account()
returns void
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  if not exists (select 1 from auth.users u where u.id = uid and u.is_anonymous)
     or exists (select 1 from auth.identities i where i.user_id = uid and i.provider <> 'anonymous') then
    raise exception 'only an anonymous account can be replaced' using errcode = '42501';
  end if;
  perform app.delete_my_account();
end;
$$;

revoke execute on function app.delete_replaced_anonymous_account() from public, anon;
grant execute on function app.delete_replaced_anonymous_account() to authenticated;
