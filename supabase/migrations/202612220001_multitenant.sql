
-- Upgrade the original single-company schema to shared-database tenant isolation.
alter table public.company drop constraint company_id_check;
alter table public.company drop constraint company_pkey;
alter table public.company alter column id drop default;
alter table public.company alter column id type uuid using gen_random_uuid();
alter table public.company alter column id set default gen_random_uuid();
alter table public.company add primary key(id);
alter table public.company add column slug text;
update public.company set slug='legacy_' || replace(id::text,'-','');
alter table public.company alter column slug set not null;
alter table public.company add constraint company_slug_format check (slug ~ '^[a-z][a-z0-9_]{2,39}$');
alter table public.company add unique(slug);
create unique index company_normalized_name_key on public.company(lower(trim(name)));
alter table public.members add column tenant_id uuid references public.company(id);
update public.members set tenant_id=(select id from public.company);
alter table public.members alter column tenant_id set not null;
create index on public.members(tenant_id);
alter table public.invites add column tenant_id uuid references public.company(id);
update public.invites set tenant_id=(select id from public.company);
alter table public.invites alter column tenant_id set not null;
create index on public.invites(tenant_id);
alter table public.catalog add column tenant_id uuid references public.company(id);
update public.catalog set tenant_id=(select id from public.company);
alter table public.catalog alter column tenant_id set not null;
create index on public.catalog(tenant_id);
alter table public.sales add column tenant_id uuid references public.company(id);
update public.sales set tenant_id=(select id from public.company);
alter table public.sales alter column tenant_id set not null;
create index on public.sales(tenant_id);
alter table public.expenses add column tenant_id uuid references public.company(id);
update public.expenses set tenant_id=(select id from public.company);
alter table public.expenses alter column tenant_id set not null;
create index on public.expenses(tenant_id);
alter table public.day_closes add column tenant_id uuid references public.company(id);
update public.day_closes set tenant_id=(select id from public.company);
alter table public.day_closes alter column tenant_id set not null;
create index on public.day_closes(tenant_id);
alter table public.audit add column tenant_id uuid references public.company(id);
update public.audit set tenant_id=(select id from public.company);
alter table public.audit alter column tenant_id set not null;
create index on public.audit(tenant_id);

alter table public.members add column username text check (username ~ '^[a-z0-9_]{3,32}$');
create unique index on public.members(tenant_id,username) where username is not null;
alter table public.invites drop constraint invites_email_key;
alter table public.invites add unique(tenant_id,email);
alter table public.day_closes drop constraint day_closes_pkey;
alter table public.day_closes add primary key(tenant_id,business_date);
create function public.current_tenant() returns uuid language sql stable security definer
set search_path = '' as $$
  select tenant_id from public.members where user_id=auth.uid() and active
$$;
revoke all on function public.current_tenant() from public, anon;
grant execute on function public.current_tenant() to authenticated;
drop policy company_read on public.company;
drop policy member_read on public.members;
drop policy invite_read on public.invites;
drop policy catalog_read on public.catalog;
drop policy sales_read on public.sales;
drop policy expenses_read on public.expenses;
drop policy closes_read on public.day_closes;
drop policy audit_read on public.audit;

create policy company_read on public.company for select to authenticated using(id=public.current_tenant());
create policy member_read on public.members for select to authenticated
 using(user_id=auth.uid() or (tenant_id=public.current_tenant() and public.can('manage_members')));
create policy invite_read on public.invites for select to authenticated using(tenant_id=public.current_tenant() and public.can('manage_members'));
create policy catalog_read on public.catalog for select to authenticated using(tenant_id=public.current_tenant() and (public.can('sell') or public.can('manage_catalog')));
create policy sales_read on public.sales for select to authenticated using(tenant_id=public.current_tenant() and (public.can('sell') or public.can('reports')));
create policy expenses_read on public.expenses for select to authenticated using(tenant_id=public.current_tenant() and (public.can('expenses') or public.can('reports')));
create policy closes_read on public.day_closes for select to authenticated using(tenant_id=public.current_tenant() and (public.can('close') or public.can('reports')));
create policy audit_read on public.audit for select to authenticated using(tenant_id=public.current_tenant() and public.can('audit'));
create or replace function public.can(p text) returns boolean language sql stable security definer
set search_path = '' as $$
  select exists(select 1 from public.members m where m.user_id = auth.uid() and m.tenant_id = public.current_tenant()
    and m.active and (m.role = 'owner' or p = any(m.permissions)))
$$;
create or replace function public.log_event(a text, e text, i text) returns void language sql
security definer set search_path = '' as $$
  insert into public.audit(tenant_id,actor,action,entity,entity_id) values(public.current_tenant(),auth.uid(),a,e,i)
$$;
create or replace function public.business_today() returns date language sql stable security definer
set search_path = '' as $$
  select ((now() at time zone c.timezone) - make_interval(mins => c.day_start))::date
  from public.company c where c.id=public.current_tenant()
$$;
create or replace function public.require_open(d date) returns void language plpgsql
security definer set search_path = '' as $$
begin
  -- Serialize closing and writes for a business date.
  perform pg_advisory_xact_lock(hashtext(public.current_tenant()::text), d - date '2000-01-01');
  if exists(select 1 from public.day_closes where tenant_id=public.current_tenant() and business_date=d and not reopened)
    then raise exception 'Day is closed'; end if;
end $$;
create or replace function public.save_catalog(i uuid, n text, c text, p bigint, parts jsonb, pin boolean, enabled boolean)
returns uuid language plpgsql security definer set search_path = '' as $$
declare result uuid; part jsonb;
begin
  perform public.require_permission('manage_catalog');
  if parts is null or jsonb_typeof(parts) <> 'array' then raise exception 'Invalid bundle'; end if;
  if jsonb_array_length(parts) > 50 then raise exception 'Too many components'; end if;
  for part in select * from jsonb_array_elements(parts) loop
    if coalesce((part->>'qty')::int,0) not between 1 and 999
      or not exists(select 1 from public.catalog where tenant_id=public.current_tenant() and id=(part->>'id')::uuid and active and components='[]'::jsonb and id is distinct from i)
      then raise exception 'Invalid component'; end if;
  end loop;
  if i is null then
    insert into public.catalog(tenant_id,name,category,price,components,pinned,active)
    values(public.current_tenant(),trim(n),trim(c),p,parts,pin,enabled) returning id into result;
  else
    update public.catalog set name=trim(n),category=trim(c),price=p,components=parts,pinned=pin,active=enabled
      where tenant_id=public.current_tenant() and id=i returning id into result;
    if result is null then raise exception 'Item not found'; end if;
  end if;
  perform public.log_event(case when i is null then 'create' else 'edit' end,'catalog',result::text);
  return result;
end $$;
create or replace function public.record_sale(request_id uuid, cart jsonb, pay text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare d date; line jsonb; item public.catalog; qty integer; total_price bigint := 0;
  snapshot jsonb := '[]'; existing public.sales;
begin
  perform public.require_permission('sell');
  perform pg_advisory_xact_lock(hashtextextended(request_id::text,0));
  select * into existing from public.sales where tenant_id=public.current_tenant() and id=request_id;
  if found then
    if existing.created_by <> auth.uid() then raise exception 'Duplicate request'; end if;
    return existing.id;
  end if;
  d := public.business_today();
  if d is null then raise exception 'Company is not configured'; end if;
  perform public.require_open(d);
  if cart is null or jsonb_typeof(cart) <> 'array' or jsonb_array_length(cart) not between 1 and 100
    then raise exception 'Invalid cart'; end if;
  for line in select * from jsonb_array_elements(cart) loop
    qty := (line->>'qty')::integer;
    if qty is null or qty not between 1 and 999 then raise exception 'Invalid quantity'; end if;
    select * into item from public.catalog where tenant_id=public.current_tenant() and id=(line->>'id')::uuid and active for share;
    if not found then raise exception 'Item unavailable'; end if;
    if (line->>'price')::bigint is distinct from item.price then
      raise exception 'Price changed. Review the catalog before saving.';
    end if;
    total_price := total_price + item.price * qty;
    snapshot := snapshot || jsonb_build_array(jsonb_build_object('id',item.id,'name',item.name,
      'category',item.category,'price',item.price,'qty',qty));
  end loop;
  insert into public.sales(tenant_id,id,business_date,created_by,payment,total,lines)
    values(public.current_tenant(),request_id,d,auth.uid(),pay,total_price,snapshot);
  perform public.log_event('create','sale',request_id::text);
  return request_id;
end $$;
create or replace function public.record_expense(amount_value bigint, cat text, pay text, memo text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare d date; result uuid;
begin
  perform public.require_permission('expenses');
  d := public.business_today(); perform public.require_open(d);
  if length(memo)>300 then raise exception 'Note too long'; end if;
  insert into public.expenses(tenant_id,business_date,created_by,amount,category,payment,note)
    values(public.current_tenant(),d,auth.uid(),amount_value,trim(cat),pay,coalesce(memo,'')) returning id into result;
  perform public.log_event('create','expense',result::text);
  return result;
end $$;
create or replace function public.void_record(kind text, i uuid, reason text) returns void language plpgsql
security definer set search_path = '' as $$
declare d date; actor uuid; created timestamptz; already timestamptz;
begin
  if reason is null or length(trim(reason)) not between 1 and 300 then raise exception 'Reason required'; end if;
  if kind='sale' then
    perform public.require_permission('sell');
    select business_date,created_by,created_at,void_at into d,actor,created,already from public.sales where tenant_id=public.current_tenant() and id=i for update;
  elsif kind='expense' then
    perform public.require_permission('expenses');
    select business_date,created_by,created_at,void_at into d,actor,created,already from public.expenses where tenant_id=public.current_tenant() and id=i for update;
  else raise exception 'Invalid record'; end if;
  if d is null or already is not null then raise exception 'Record unavailable'; end if;
  if not public.can('void_all') and (actor <> auth.uid() or created < now()-interval '10 minutes')
    then raise exception 'Permission denied'; end if;
  perform public.require_open(d);
  if kind='sale' then update public.sales set void_at=now(),void_reason=trim(reason) where tenant_id=public.current_tenant() and id=i;
  else update public.expenses set void_at=now(),void_reason=trim(reason) where tenant_id=public.current_tenant() and id=i; end if;
  perform public.log_event('void',kind,i::text);
end $$;
create or replace function public.close_day(d date, opening_cash bigint, counted_cash bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare expected_cash bigint;
begin
  perform public.require_permission('close'); perform public.require_open(d);
  expected_cash := opening_cash
    + coalesce((select sum(total) from public.sales where tenant_id=public.current_tenant() and business_date=d and payment='Cash' and void_at is null),0)
    - coalesce((select sum(amount) from public.expenses where tenant_id=public.current_tenant() and business_date=d and payment='Cash' and void_at is null),0);
  insert into public.day_closes(tenant_id,business_date,opening,counted,expected,closed_by)
    values(public.current_tenant(),d,opening_cash,counted_cash,expected_cash,auth.uid())
  on conflict(tenant_id,business_date) do update set opening=excluded.opening,counted=excluded.counted,
    expected=excluded.expected,closed_by=excluded.closed_by,closed_at=now(),reopened=false;
  perform public.log_event('close','day',d::text);
end $$;
create or replace function public.reopen_day(d date) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_permission('close');
  perform pg_advisory_xact_lock(hashtext(public.current_tenant()::text),d-date '2000-01-01');
  update public.day_closes set reopened=true where tenant_id=public.current_tenant() and business_date=d;
  perform public.log_event('reopen','day',d::text);
end $$;
create or replace function public.prepare_invite(address text, r text, perms text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare result uuid; allowed text[] := array['sell','expenses','manage_catalog','reports','close','void_all','manage_members','audit','settings'];
begin
  perform public.require_permission('manage_members');
  if lower(trim(address)) !~ '^[^ @]+@[^ @]+\.[^ @]+$' or length(address)>254
    or r not in ('owner','manager','staff') or perms is null or not (perms <@ allowed)
    then raise exception 'Invalid invitation'; end if;
  if not exists(select 1 from public.members where tenant_id=public.current_tenant() and user_id=auth.uid() and role='owner' and active)
    then raise exception 'Only owners can invite members'; end if;
  insert into public.invites(tenant_id,email,role,permissions,invited_by)
  values(public.current_tenant(),lower(trim(address)),r,perms,auth.uid())
  on conflict(tenant_id,email) do update set role=excluded.role,permissions=excluded.permissions,
    invited_by=excluded.invited_by,created_at=now()
    where public.invites.accepted_at is null
  returning id into result;
  if result is null then raise exception 'Invitation already accepted'; end if;
  perform public.log_event('prepare','invite',result::text);
  return result;
end $$;
create or replace function public.update_member(id uuid, r text, perms text[], enabled boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select 1 from public.members where tenant_id=public.current_tenant() and user_id=auth.uid() and role='owner' and active)
    then raise exception 'Owner access required'; end if;
  if id=auth.uid() then raise exception 'Cannot change your own access'; end if;
  if r not in ('owner','manager','staff') or perms is null or not perms <@
    array['sell','expenses','manage_catalog','reports','close','void_all','manage_members','audit','settings']
    then raise exception 'Invalid permissions'; end if;
  update public.members set role=r,permissions=perms,active=enabled where tenant_id=public.current_tenant() and user_id=id;
  if not found then raise exception 'Member not found'; end if;
  perform public.log_event('edit','member',id::text);
end $$;
create or replace function public.save_company(n text, cur text, tz text, start_min integer) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_permission('settings');
  if not exists(select 1 from pg_timezone_names where name=tz) then raise exception 'Invalid timezone'; end if;
  update public.company set name=trim(n),currency=cur,timezone=tz,day_start=start_min where id=public.current_tenant();
  perform public.log_event('edit','company',public.current_tenant()::text);
end $$;
create or replace function public.report_range(first_day date, last_day date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  perform public.require_permission('reports');
  if first_day is null or last_day is null or last_day < first_day or last_day-first_day>366
    then raise exception 'Invalid date range'; end if;
  select jsonb_build_object(
    'sales',coalesce((select sum(total) from public.sales where tenant_id=public.current_tenant() and business_date between first_day and last_day and void_at is null),0),
    'expenses',coalesce((select sum(amount) from public.expenses where tenant_id=public.current_tenant() and business_date between first_day and last_day and void_at is null),0),
    'daily',coalesce((select jsonb_agg(to_jsonb(x) order by x.day) from
      (select business_date as day,sum(total) total from public.sales where tenant_id=public.current_tenant() and business_date between first_day and last_day and void_at is null group by business_date) x),'[]'::jsonb),
    'payments',coalesce((select jsonb_agg(to_jsonb(x)) from
      (select payment,sum(total) total from public.sales where tenant_id=public.current_tenant() and business_date between first_day and last_day and void_at is null group by payment) x),'[]'::jsonb),
    'top',coalesce((select jsonb_agg(to_jsonb(x)) from
      (select l->>'name' name,sum((l->>'qty')::int) qty,sum((l->>'price')::bigint*(l->>'qty')::int) total
       from public.sales s cross join lateral jsonb_array_elements(s.lines) l
       where s.tenant_id=public.current_tenant() and s.business_date between first_day and last_day and s.void_at is null
       group by l->>'name' order by total desc limit 10) x),'[]'::jsonb)
  ) into result;
  return result;
end $$;
create or replace function public.accept_invite() returns boolean language plpgsql security definer
set search_path = '' as $$
declare inv public.invites; address text; invite_id text;
begin
  select lower(email), raw_user_meta_data->>'trackswift_invite_id' into address,invite_id from auth.users
    where id=auth.uid() and email_confirmed_at is not null;
  if address is null then return false; end if;
  if exists(select 1 from public.members where user_id=auth.uid()) then
    return exists(select 1 from public.members where user_id=auth.uid() and active);
  end if;
  select * into inv from public.invites where email=address and id::text=invite_id and accepted_at is null for update;
  if not found then return false; end if;
  insert into public.members(user_id,tenant_id,email,role,permissions)
    values(auth.uid(),inv.tenant_id,address,inv.role,inv.permissions);
  update public.invites set accepted_at=now() where id=inv.id;
  perform public.log_event('accept','invite',inv.id::text);
  return true;
end $$;

-- Only a verified email may create a workspace. The unique index arbitrates concurrent claims.
create function public.create_workspace(org_name text, org_slug text, uname text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid(); address text; tenant uuid;
begin
  select lower(email) into address from auth.users where id=uid and email_confirmed_at is not null;
  if address is null then raise exception 'Confirm your email first' using errcode='42501'; end if;
  if exists(select 1 from public.members where user_id=uid) then raise exception 'Account already belongs to a workspace'; end if;
  org_slug := lower(trim(org_slug)); uname := lower(trim(uname));
  if org_slug is null or org_slug !~ '^[a-z][a-z0-9_]{2,39}$' or uname is null or uname !~ '^[a-z0-9_]{3,32}$'
    then raise exception 'Invalid organization handle or username'; end if;
  insert into public.company(name,slug) values(trim(org_name),org_slug) returning id into tenant;
  insert into public.members(user_id,tenant_id,email,role,username) values(uid,tenant,address,'owner',uname);
  perform public.log_event('create','company',tenant::text);
  return tenant;
end $$;
revoke all on function public.create_workspace(text,text,text) from public, anon;
grant execute on function public.create_workspace(text,text,text) to authenticated;

create function public.set_username(uname text) returns void language plpgsql
security definer set search_path = '' as $$
begin
  uname := lower(trim(uname));
  if uname is null or uname !~ '^[a-z0-9_]{3,32}$' then
    raise exception 'Invalid username' using errcode='22023';
  end if;
  update public.members set username=uname where user_id=auth.uid() and active;
  if not found then raise exception 'Workspace access required' using errcode='42501'; end if;
end $$;
revoke all on function public.set_username(text) from public, anon;
grant execute on function public.set_username(text) to authenticated;
