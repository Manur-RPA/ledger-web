create table public.companies (
  id uuid primary key default gen_random_uuid(),
  organisation_id uuid not null references public.organisations (id),
  name text not null check (length(name) between 1 and 120),
  address text check (length(address) <= 500),
  email text check (length(email) <= 254),
  vat_registered boolean not null default false,
  vat_number text check (vat_number ~ '^GB(\d{9}|\d{12})$'),
  vat_features text[] not null default '{}',
  year_start_month smallint not null default 4 check (year_start_month between 1 and 12),
  year_start_day smallint not null default 1 check (year_start_day between 1 and 28),
  separate_approver boolean not null default true,
  version integer not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint vat_number_when_registered check (vat_registered = (vat_number is not null)),
  constraint known_vat_features check (vat_features <@ array['cash_accounting', 'flat_rate', 'other_scheme', 'reverse_charge', 'imports', 'ni_eu_goods', 'exempt_sales'])
);
comment on column public.companies.vat_features is 'VAT treatments the company uses that this version cannot calculate. Any entry blocks VAT returns.';
comment on column public.companies.separate_approver is 'When true, nobody can approve their own work.';
create index companies_organisation on public.companies (organisation_id);

create table public.company_members (
  company_id uuid not null references public.companies (id),
  user_id uuid not null references public.profiles (id),
  role public.company_role not null,
  created_at timestamptz not null default now(),
  primary key (company_id, user_id)
);
create index company_members_user on public.company_members (user_id);
