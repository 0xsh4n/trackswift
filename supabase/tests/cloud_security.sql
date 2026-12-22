begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(11);
select is((select count(*)::int from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relname in ('company','members','invites','catalog','sales','expenses','day_closes','audit')
  and c.relrowsecurity),8,'RLS enabled on every business table');
select ok(not has_function_privilege('authenticated','public.log_event(text,text,text)','EXECUTE'),'audit helper private');
select ok(not has_table_privilege('authenticated','public.sales','INSERT'),'direct sale writes blocked');
select ok(not has_table_privilege('anon','public.catalog','SELECT'),'anonymous catalog reads blocked');
insert into auth.users(id,email,email_confirmed_at) values
 ('10000000-0000-4000-8000-000000000001','owner@example.com',now()),
 ('10000000-0000-4000-8000-000000000002','staff@example.com',now()),
 ('10000000-0000-4000-8000-000000000003','other@example.com',now());
insert into public.company(name) values ('Test company');
insert into public.members(user_id,email,role,permissions) values
 ('10000000-0000-4000-8000-000000000001','owner@example.com','owner','{}'),
 ('10000000-0000-4000-8000-000000000002','staff@example.com','staff',array['sell','expenses']);
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',true);
select is(public.can('sell'),false,'uninvited user denied');
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
select is(public.can('sell'),true,'staff can sell');
select is(public.can('manage_catalog'),false,'staff cannot edit catalog');
select throws_ok($$select public.prepare_invite('x@example.com','owner',array[]::text[])$$,
  '42501',null,'staff cannot invite owners');
select throws_ok($$select public.save_catalog(null,'Item','General',100,'[]',true,true)$$,
  '42501',null,'staff cannot write catalog');
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select lives_ok($$select public.save_catalog(null,'Item','General',1250,'[]',true,true)$$,'owner can create item');
select lives_ok($$select public.record_sale('20000000-0000-4000-8000-000000000001',
 (select jsonb_build_array(jsonb_build_object('id',id,'qty',2,'price',price)) from public.catalog limit 1),'Cash')$$,'sale uses catalog price');
reset role;
select * from finish();
rollback;
