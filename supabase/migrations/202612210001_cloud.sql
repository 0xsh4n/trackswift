-- Apply once to each client project. One company per Supabase project.
create table public.company (
  id boolean primary key default true check (id),
  name text not null check (char_length(name) between 1 and 100),
  currency text not null default 'USD' check (currency ~ '^[A-Z]{3}$'),
  timezone text not null default 'UTC',
  day_start integer not null default 240 check (day_start between 0 and 1439)
);
create table public.members (
  user_id uuid primary key references auth.users(id),
  email text not null,
  role text not null check (role in ('owner','manager','staff')),
  permissions text[] not null default '{}',
  active boolean not null default true
);
create table public.invites (
  id uuid primary key default gen_random_uuid(),
  email text not null unique,
  role text not null check (role in ('owner','manager','staff')),
  permissions text[] not null default '{}',
  invited_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  accepted_at timestamptz
);
create table public.catalog (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 100),
  category text not null default 'General',
  price bigint not null check (price between 1 and 99999999999),
  components jsonb not null default '[]' check (jsonb_typeof(components) = 'array'),
  pinned boolean not null default true,
  active boolean not null default true
);
create table public.sales (
  id uuid primary key,
  business_date date not null,
  created_at timestamptz not null default now(),
  created_by uuid not null references auth.users(id),
  payment text not null check (payment in ('Cash','Card','Other')),
  total bigint not null check (total > 0),
  lines jsonb not null,
  void_reason text,
  void_at timestamptz
);
create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  business_date date not null,
  created_at timestamptz not null default now(),
  created_by uuid not null references auth.users(id),
  amount bigint not null check (amount > 0),
  category text not null check (char_length(category) between 1 and 100),
  payment text not null check (payment in ('Cash','Card','Other')),
  note text not null default '',
  void_reason text,
  void_at timestamptz
);
create table public.day_closes (
  business_date date primary key,
  opening bigint not null check (opening >= 0),
  counted bigint not null check (counted >= 0),
  expected bigint not null,
  closed_by uuid not null references auth.users(id),
  closed_at timestamptz not null default now(),
  reopened boolean not null default false
);
create table public.audit (
  id bigint generated always as identity primary key,
  actor uuid not null references auth.users(id),
  action text not null,
  entity text not null,
  entity_id text not null,
  at timestamptz not null default now()
);
create index on public.sales(business_date);
create index on public.expenses(business_date);

create function public.can(p text) returns boolean language sql stable security definer
set search_path = '' as $$
  select exists(select 1 from public.members m where m.user_id = auth.uid()
    and m.active and (m.role = 'owner' or p = any(m.permissions)))
$$;
create function public.log_event(a text, e text, i text) returns void language sql
security definer set search_path = '' as $$
  insert into public.audit(actor,action,entity,entity_id) values(auth.uid(),a,e,i)
$$;
create function public.business_today() returns date language sql stable security definer
set search_path = '' as $$
  select ((now() at time zone c.timezone) - make_interval(mins => c.day_start))::date
  from public.company c
$$;
create function public.require_permission(p text) returns void language plpgsql
security definer set search_path = '' as $$
begin
  if not public.can(p) then raise exception 'Permission denied' using errcode = '42501'; end if;
end $$;
create function public.require_open(d date) returns void language plpgsql
security definer set search_path = '' as $$
begin
  -- Serialize closing and writes for a business date.
  perform pg_advisory_xact_lock(721, d - date '2000-01-01');
  if exists(select 1 from public.day_closes where business_date=d and not reopened)
    then raise exception 'Day is closed'; end if;
end $$;

alter table public.company enable row level security;
alter table public.members enable row level security;
alter table public.invites enable row level security;
alter table public.catalog enable row level security;
alter table public.sales enable row level security;
alter table public.expenses enable row level security;
alter table public.day_closes enable row level security;
alter table public.audit enable row level security;
create policy company_read on public.company for select to authenticated
  using (exists(select 1 from public.members where user_id=auth.uid() and active));
create policy member_read on public.members for select to authenticated
  using (user_id=auth.uid() or public.can('manage_members'));
create policy invite_read on public.invites for select to authenticated using (public.can('manage_members'));
create policy catalog_read on public.catalog for select to authenticated using (public.can('sell') or public.can('manage_catalog'));
create policy sales_read on public.sales for select to authenticated using (public.can('sell') or public.can('reports'));
create policy expenses_read on public.expenses for select to authenticated using (public.can('expenses') or public.can('reports'));
create policy closes_read on public.day_closes for select to authenticated using (public.can('close') or public.can('reports'));
create policy audit_read on public.audit for select to authenticated using (public.can('audit'));
-- All writes go through checked RPCs.
revoke all on public.company, public.members, public.invites, public.catalog, public.sales,
 public.expenses, public.day_closes, public.audit from anon, authenticated;
grant select on public.company, public.members, public.invites, public.catalog, public.sales,
 public.expenses, public.day_closes, public.audit to authenticated;

create function public.save_catalog(i uuid, n text, c text, p bigint, parts jsonb, pin boolean, enabled boolean)
returns uuid language plpgsql security definer set search_path = '' as $$
declare result uuid; part jsonb;
begin
  perform public.require_permission('manage_catalog');
  if parts is null or jsonb_typeof(parts) <> 'array' then raise exception 'Invalid bundle'; end if;
  if jsonb_array_length(parts) > 50 then raise exception 'Too many components'; end if;
  for part in select * from jsonb_array_elements(parts) loop
    if coalesce((part->>'qty')::int,0) not between 1 and 999
      or not exists(select 1 from public.catalog where id=(part->>'id')::uuid and active and components='[]'::jsonb and id is distinct from i)
      then raise exception 'Invalid component'; end if;
  end loop;
  if i is null then
    insert into public.catalog(name,category,price,components,pinned,active)
    values(trim(n),trim(c),p,parts,pin,enabled) returning id into result;
  else
    update public.catalog set name=trim(n),category=trim(c),price=p,components=parts,pinned=pin,active=enabled
      where id=i returning id into result;
    if result is null then raise exception 'Item not found'; end if;
  end if;
  perform public.log_event(case when i is null then 'create' else 'edit' end,'catalog',result::text);
  return result;
end $$;
create function public.record_sale(request_id uuid, cart jsonb, pay text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare d date; line jsonb; item public.catalog; qty integer; total_price bigint := 0;
  snapshot jsonb := '[]'; existing public.sales;
begin
  perform public.require_permission('sell');
  perform pg_advisory_xact_lock(hashtextextended(request_id::text,0));
  select * into existing from public.sales where id=request_id;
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
    select * into item from public.catalog where id=(line->>'id')::uuid and active for share;
    if not found then raise exception 'Item unavailable'; end if;
    if (line->>'price')::bigint is distinct from item.price then
      raise exception 'Price changed. Review the catalog before saving.';
    end if;
    total_price := total_price + item.price * qty;
    snapshot := snapshot || jsonb_build_array(jsonb_build_object('id',item.id,'name',item.name,
      'category',item.category,'price',item.price,'qty',qty));
  end loop;
  insert into public.sales(id,business_date,created_by,payment,total,lines)
    values(request_id,d,auth.uid(),pay,total_price,snapshot);
  perform public.log_event('create','sale',request_id::text);
  return request_id;
end $$;
create function public.record_expense(amount_value bigint, cat text, pay text, memo text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare d date; result uuid;
begin
  perform public.require_permission('expenses');
  d := public.business_today(); perform public.require_open(d);
  if length(memo)>300 then raise exception 'Note too long'; end if;
  insert into public.expenses(business_date,created_by,amount,category,payment,note)
    values(d,auth.uid(),amount_value,trim(cat),pay,coalesce(memo,'')) returning id into result;
  perform public.log_event('create','expense',result::text);
  return result;
end $$;
create function public.void_record(kind text, i uuid, reason text) returns void language plpgsql
security definer set search_path = '' as $$
declare d date; actor uuid; created timestamptz; already timestamptz;
begin
  if reason is null or length(trim(reason)) not between 1 and 300 then raise exception 'Reason required'; end if;
  if kind='sale' then
    perform public.require_permission('sell');
    select business_date,created_by,created_at,void_at into d,actor,created,already from public.sales where id=i for update;
  elsif kind='expense' then
    perform public.require_permission('expenses');
    select business_date,created_by,created_at,void_at into d,actor,created,already from public.expenses where id=i for update;
  else raise exception 'Invalid record'; end if;
  if d is null or already is not null then raise exception 'Record unavailable'; end if;
  if not public.can('void_all') and (actor <> auth.uid() or created < now()-interval '10 minutes')
    then raise exception 'Permission denied'; end if;
  perform public.require_open(d);
  if kind='sale' then update public.sales set void_at=now(),void_reason=trim(reason) where id=i;
  else update public.expenses set void_at=now(),void_reason=trim(reason) where id=i; end if;
  perform public.log_event('void',kind,i::text);
end $$;
create function public.close_day(d date, opening_cash bigint, counted_cash bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare expected_cash bigint;
begin
  perform public.require_permission('close'); perform public.require_open(d);
  expected_cash := opening_cash
    + coalesce((select sum(total) from public.sales where business_date=d and payment='Cash' and void_at is null),0)
    - coalesce((select sum(amount) from public.expenses where business_date=d and payment='Cash' and void_at is null),0);
  insert into public.day_closes(business_date,opening,counted,expected,closed_by)
    values(d,opening_cash,counted_cash,expected_cash,auth.uid())
  on conflict(business_date) do update set opening=excluded.opening,counted=excluded.counted,
    expected=excluded.expected,closed_by=excluded.closed_by,closed_at=now(),reopened=false;
  perform public.log_event('close','day',d::text);
end $$;
create function public.reopen_day(d date) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_permission('close');
  perform pg_advisory_xact_lock(721,d-date '2000-01-01');
  update public.day_closes set reopened=true where business_date=d;
  perform public.log_event('reopen','day',d::text);
end $$;

create function public.prepare_invite(address text, r text, perms text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare result uuid; allowed text[] := array['sell','expenses','manage_catalog','reports','close','void_all','manage_members','audit','settings'];
begin
  perform public.require_permission('manage_members');
  if lower(trim(address)) !~ '^[^ @]+@[^ @]+\.[^ @]+$' or length(address)>254
    or r not in ('owner','manager','staff') or perms is null or not (perms <@ allowed)
    then raise exception 'Invalid invitation'; end if;
  if not exists(select 1 from public.members where user_id=auth.uid() and role='owner' and active)
    then raise exception 'Only owners can invite members'; end if;
  insert into public.invites(email,role,permissions,invited_by)
  values(lower(trim(address)),r,perms,auth.uid())
  on conflict(email) do update set role=excluded.role,permissions=excluded.permissions,
    invited_by=excluded.invited_by,created_at=now()
    where public.invites.accepted_at is null
  returning id into result;
  if result is null then raise exception 'Invitation already accepted'; end if;
  perform public.log_event('prepare','invite',result::text);
  return result;
end $$;
create function public.accept_invite() returns boolean language plpgsql security definer
set search_path = '' as $$
declare inv public.invites; address text;
begin
  select lower(email) into address from auth.users
    where id=auth.uid() and email_confirmed_at is not null;
  if address is null then return false; end if;
  if exists(select 1 from public.members where user_id=auth.uid()) then
    return exists(select 1 from public.members where user_id=auth.uid() and active);
  end if;
  select * into inv from public.invites where email=address and accepted_at is null for update;
  if not found then return false; end if;
  insert into public.members(user_id,email,role,permissions)
    values(auth.uid(),address,inv.role,inv.permissions);
  update public.invites set accepted_at=now() where id=inv.id;
  perform public.log_event('accept','invite',inv.id::text);
  return true;
end $$;
create function public.update_member(id uuid, r text, perms text[], enabled boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select 1 from public.members where user_id=auth.uid() and role='owner' and active)
    then raise exception 'Owner access required'; end if;
  if id=auth.uid() then raise exception 'Cannot change your own access'; end if;
  if r not in ('owner','manager','staff') or perms is null or not perms <@
    array['sell','expenses','manage_catalog','reports','close','void_all','manage_members','audit','settings']
    then raise exception 'Invalid permissions'; end if;
  update public.members set role=r,permissions=perms,active=enabled where user_id=id;
  if not found then raise exception 'Member not found'; end if;
  perform public.log_event('edit','member',id::text);
end $$;
create function public.save_company(n text, cur text, tz text, start_min integer) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform public.require_permission('settings');
  if not exists(select 1 from pg_timezone_names where name=tz) then raise exception 'Invalid timezone'; end if;
  insert into public.company(id,name,currency,timezone,day_start) values(true,trim(n),cur,tz,start_min)
  on conflict(id) do update set name=excluded.name,currency=excluded.currency,
    timezone=excluded.timezone,day_start=excluded.day_start;
  perform public.log_event('edit','company','1');
end $$;
create function public.report_range(first_day date, last_day date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  perform public.require_permission('reports');
  if first_day is null or last_day is null or last_day < first_day or last_day-first_day>366
    then raise exception 'Invalid date range'; end if;
  select jsonb_build_object(
    'sales',coalesce((select sum(total) from public.sales where business_date between first_day and last_day and void_at is null),0),
    'expenses',coalesce((select sum(amount) from public.expenses where business_date between first_day and last_day and void_at is null),0),
    'daily',coalesce((select jsonb_agg(to_jsonb(x) order by x.day) from
      (select business_date as day,sum(total) total from public.sales where business_date between first_day and last_day and void_at is null group by business_date) x),'[]'::jsonb),
    'payments',coalesce((select jsonb_agg(to_jsonb(x)) from
      (select payment,sum(total) total from public.sales where business_date between first_day and last_day and void_at is null group by payment) x),'[]'::jsonb),
    'top',coalesce((select jsonb_agg(to_jsonb(x)) from
      (select l->>'name' name,sum((l->>'qty')::int) qty,sum((l->>'price')::bigint*(l->>'qty')::int) total
       from public.sales s cross join lateral jsonb_array_elements(s.lines) l
       where s.business_date between first_day and last_day and s.void_at is null
       group by l->>'name' order by total desc limit 10) x),'[]'::jsonb)
  ) into result;
  return result;
end $$;
-- PostgreSQL grants EXECUTE to PUBLIC by default. Internal helpers must remain private.
revoke execute on function public.log_event(text,text,text), public.require_permission(text),
  public.require_open(date) from public, anon, authenticated;
revoke execute on function public.can(text), public.business_today(),
  public.save_catalog(uuid,text,text,bigint,jsonb,boolean,boolean),
  public.record_sale(uuid,jsonb,text), public.record_expense(bigint,text,text,text),
  public.void_record(text,uuid,text), public.close_day(date,bigint,bigint),
  public.reopen_day(date), public.prepare_invite(text,text,text[]), public.accept_invite(),
  public.update_member(uuid,text,text[],boolean), public.save_company(text,text,text,integer),
  public.report_range(date,date)
  from public, anon;
grant execute on function public.can(text), public.business_today(),
  public.save_catalog(uuid,text,text,bigint,jsonb,boolean,boolean),
  public.record_sale(uuid,jsonb,text), public.record_expense(bigint,text,text,text),
  public.void_record(text,uuid,text), public.close_day(date,bigint,bigint),
  public.reopen_day(date), public.prepare_invite(text,text,text[]), public.accept_invite(),
  public.update_member(uuid,text,text[],boolean), public.save_company(text,text,text,integer),
  public.report_range(date,date)
  to authenticated;


