-- Public handle discovery exposes availability only, never organization records.
-- Display names may repeat. The unique company ID is the public handle.
drop index if exists public.company_normalized_name_key;
create function public.organization_handle_available(handle text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(handle ~ '^[a-z][a-z0-9_]{2,39}$', false)
    and not exists(select 1 from public.company where slug=handle)
$$;

create function public.suggest_organization_handle(company_name text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare base text; candidate text; i integer;
begin
  base := trim(both '_' from regexp_replace(lower(coalesce(company_name,'')), '[^a-z0-9]+', '_', 'g'));
  if base = '' then base := 'company'; end if;
  if base !~ '^[a-z]' then base := 'company_' || base; end if;
  base := left(base, 34);
  if length(base)<3 then base := rpad(base,3,'_'); end if;
  for i in 1..1000 loop
    candidate := case when i=1 then base else base || '_' || i::text end;
    if public.organization_handle_available(candidate) then return candidate; end if;
  end loop;
  return null;
end $$;

revoke all on function public.organization_handle_available(text),
  public.suggest_organization_handle(text) from public;
grant execute on function public.organization_handle_available(text),
  public.suggest_organization_handle(text) to anon, authenticated;
