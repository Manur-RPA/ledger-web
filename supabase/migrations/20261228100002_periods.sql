-- Monthly accounting periods. A period gets a row when something first happens in it; until then it is open.
-- Locking is a line in time: locking a period locks everything before it, so earlier entries can't change locked balances.
create type public.period_status as enum ('open', 'review', 'locked');

create table public.accounting_periods (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  start_date date not null,
  end_date date not null,
  status public.period_status not null default 'open',
  created_at timestamptz not null default now(),
  unique (company_id, id), unique (company_id, start_date),
  check (end_date = (start_date + interval '1 month' - interval '1 day')::date)
);
create trigger audit after update or delete on public.accounting_periods for each row execute function private.audit_row();

create function private.financial_year_start(p_company uuid, p_date date) returns date
language sql stable security definer set search_path = '' as $$
  select case when d <= p_date then d else (d - interval '1 year')::date end
    from (select make_date(extract(year from p_date)::int, c.year_start_month, c.year_start_day) d from public.companies c where c.id = p_company) x;
$$;
create function private.period_start(p_company uuid, p_date date) returns date
language sql stable security definer set search_path = '' as $$
  select case when d <= p_date then d else (d - interval '1 month')::date end
    from (select make_date(extract(year from p_date)::int, extract(month from p_date)::int, c.year_start_day) d from public.companies c where c.id = p_company) x;
$$;
create function private.ensure_period(p_company uuid, p_date date) returns public.accounting_periods
language plpgsql security definer set search_path = '' as $$
declare s date := private.period_start(p_company, p_date); r public.accounting_periods;
begin
  insert into public.accounting_periods (company_id, start_date, end_date) values (p_company, s, (s + interval '1 month' - interval '1 day')::date) on conflict (company_id, start_date) do nothing;
  select * into r from public.accounting_periods where company_id = p_company and start_date = s; return r;
end $$;
create function private.locked_to(p_company uuid) returns date
language sql stable security definer set search_path = '' as $$ select max(end_date) from public.accounting_periods where company_id = p_company and status = 'locked' $$;
create function private.uk_date(p date) returns text language sql immutable set search_path = '' as $$ select to_char(p, 'DD/MM/YYYY') $$;
