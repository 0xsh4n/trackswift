begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(13);
insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data) values
 ('10000000-0000-4000-8000-000000000001','a@example.com',now(),'{}'),
 ('10000000-0000-4000-8000-000000000002','b@example.com',now(),'{}'),
 ('10000000-0000-4000-8000-000000000003','staff@example.com',now(),'{}'),
 ('10000000-0000-4000-8000-000000000004','other@example.com',now(),'{}');
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
select lives_ok($$select public.create_workspace('Alpha','alpha_team','alice')$$,'owner creates organization');
select is(public.organization_handle_available('alpha_team'),false,'claimed company ID is unavailable');
select is(public.suggest_organization_handle('Alpha Team'),'alpha_team_2','suggests an unused company ID');
select is(public.organization_handle_available('free_team'),true,'unused company ID is available');
select lives_ok($$select public.save_catalog(null,'Widget','General',1250,'[]',true,true)$$,'owner creates item');
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000002',true);
select lives_ok($$select public.create_workspace('Beta','beta_team','bob')$$,'second owner creates organization');
select is((select count(*)::int from public.catalog),0,'other tenant cannot read catalog');
select is(public.can('sell'),true,'owner can sell');
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000004',true);
select throws_ok($$select public.create_workspace('Duplicate','alpha_team','other')$$,'23505',null,'handle is unique');
select is(public.can('sell'),false,'unassigned user cannot sell');
select throws_ok($$select public.save_catalog(null,'Bad','General',100,'[]',true,true)$$,'42501',null,'unassigned user cannot write');
reset role;
insert into public.members(user_id,tenant_id,email,role,permissions,username)
 select '10000000-0000-4000-8000-000000000003',id,'staff@example.com','staff',array['sell'],'staff_user'
 from public.company where slug='alpha_team';
set local role authenticated;
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000003',true);
select is((select count(*)::int from public.catalog),1,'staff sees own catalog');
select throws_ok($$select public.save_catalog(null,'Bad','General',100,'[]',true,true)$$,'42501',null,'staff cannot manage catalog');
reset role;
select * from finish();
rollback;
