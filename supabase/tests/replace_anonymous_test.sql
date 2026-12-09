-- F0.2: the account-switch clean-up deletes only anonymous accounts.
--
--   ./scripts/test.sh db

begin;

do $$
declare
  anon_user uuid := gen_random_uuid();
  apple_user uuid := gen_random_uuid();
  failures text[] := '{}';
begin
  insert into auth.users (id, aud, role, is_anonymous) values (anon_user, 'authenticated', 'authenticated', true),
                                                            (apple_user, 'authenticated', 'authenticated', false);
  insert into auth.identities (id, user_id, provider_id, provider, identity_data, created_at, updated_at)
  values (gen_random_uuid(), apple_user, 'apple-sub-' || apple_user, 'apple', '{}'::jsonb, now(), now());

  -- A signed-in (Apple) account is refused.
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', apple_user, 'role', 'authenticated')::text, true);
  begin
    perform app.delete_replaced_anonymous_account();
    failures := array_append(failures, 'an Apple account was deleted'::text);
  exception when insufficient_privilege then null;
  end;

  -- An anonymous account is deleted.
  perform set_config('request.jwt.claims', json_build_object('sub', anon_user, 'role', 'authenticated')::text, true);
  perform app.delete_replaced_anonymous_account();

  perform set_config('role', 'postgres', true);
  if not exists (select 1 from auth.users where id = apple_user) then failures := array_append(failures, 'Apple user missing'::text); end if;
  if exists (select 1 from auth.users where id = anon_user) then failures := array_append(failures, 'anonymous user not deleted'::text); end if;

  perform set_config('fridge.test_result',
    case when cardinality(failures) = 0 then 'PASS' else 'FAIL: ' || array_to_string(failures, '; ') end, true);
end $$;

select current_setting('fridge.test_result') as result;

rollback;
