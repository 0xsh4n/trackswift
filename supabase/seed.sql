-- LOCAL DEVELOPMENT ONLY. Never run with db push --include-seed on a hosted project.
-- Test login: owner@trackswift.test / TrackSwiftTest123!
create extension if not exists pgcrypto with schema extensions;

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change,
  email_change_token_current, reauthentication_token
) values (
  '00000000-0000-0000-0000-000000000000',
  '70000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated',
  'owner@trackswift.test',
  extensions.crypt('TrackSwiftTest123!', extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}'::jsonb,
  '{"username":"test_owner"}'::jsonb, now(), now(),
  '', '', '', '', '', ''
) on conflict do nothing;

insert into auth.identities (
  id, user_id, provider_id, identity_data, provider, created_at, updated_at
) values (
  '70000000-0000-4000-8000-000000000002',
  '70000000-0000-4000-8000-000000000001',
  '70000000-0000-4000-8000-000000000001',
  '{"sub":"70000000-0000-4000-8000-000000000001","email":"owner@trackswift.test","email_verified":true}'::jsonb,
  'email', now(), now()
) on conflict do nothing;

insert into public.company (id, name, slug, currency, timezone, day_start)
values ('70000000-0000-4000-8000-000000000003', 'TrackSwift Test Company', 'trackswift_test', 'USD', 'UTC', 0)
on conflict do nothing;

insert into public.members (user_id, tenant_id, email, role, username)
values ('70000000-0000-4000-8000-000000000001', '70000000-0000-4000-8000-000000000003',
  'owner@trackswift.test', 'owner', 'test_owner')
on conflict do nothing;

insert into public.catalog (id, tenant_id, name, category, price, pinned)
values
  ('70000000-0000-4000-8000-000000000004', '70000000-0000-4000-8000-000000000003', 'Standard item', 'General', 1250, true),
  ('70000000-0000-4000-8000-000000000005', '70000000-0000-4000-8000-000000000003', 'Service', 'General', 2500, true)
on conflict do nothing;
