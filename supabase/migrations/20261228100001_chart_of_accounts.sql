-- PHASE 2. Chart of accounts.
create type public.account_subtype as enum ('fixed_asset', 'current_asset', 'current_liability', 'long_term_liability', 'equity', 'income', 'other_income', 'cost_of_sales', 'operating_expense', 'other_expense');
create type public.account_type as enum ('asset', 'liability', 'equity', 'income', 'expense');
create type public.tax_behaviour as enum ('none', 'sales', 'purchases');

create function private.account_type_of(p public.account_subtype) returns public.account_type
language sql immutable set search_path = '' as $$
  select (case p when 'fixed_asset' then 'asset' when 'current_asset' then 'asset' when 'current_liability' then 'liability' when 'long_term_liability' then 'liability'
    when 'equity' then 'equity' when 'income' then 'income' when 'other_income' then 'income' else 'expense' end)::public.account_type;
$$;

create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  code text not null check (code ~ '^\d{3,8}$'),
  name text not null check (length(name) between 1 and 80),
  subtype public.account_subtype not null,
  type public.account_type not null generated always as (private.account_type_of(subtype)) stored,
  parent_id uuid,
  system_key text check (system_key in ('trade_debtors', 'trade_creditors', 'vat_control', 'retained_earnings', 'opening_balances', 'customer_advances', 'supplier_prepayments', 'suspense')),
  is_bank boolean not null default false check (not is_bank or subtype in ('current_asset', 'current_liability')),
  is_active boolean not null default true,
  tax_behaviour public.tax_behaviour not null default 'none',
  created_at timestamptz not null default now(),
  unique (company_id, id), unique (company_id, code), unique (company_id, system_key),
  foreign key (company_id, parent_id) references public.accounts (company_id, id),
  check (system_key is null or is_active), check (parent_id <> id)
);
comment on column public.accounts.system_key is 'Accounts the system posts to. They can be renamed, but never deleted or switched off.';
comment on column public.accounts.tax_behaviour is 'Which side of the VAT return this account can report to. Used from Phase 3.';
create index accounts_parent on public.accounts (company_id, parent_id) where parent_id is not null;

-- A starter UK chart. One activity record is written for the whole set instead of one for each account.
create function private.seed_accounts(p_company uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare n int; previous text := current_setting('app.action', true);
begin
  perform set_config('app.seeding', 'on', true);
  insert into public.accounts (company_id, code, name, subtype, system_key, is_bank, tax_behaviour)
  select p_company, v.code, v.name, v.sub::public.account_subtype, v.key, v.bank,
    (case when v.sub in ('income', 'other_income') then 'sales' when v.sub in ('fixed_asset', 'cost_of_sales', 'operating_expense', 'other_expense') then 'purchases' else 'none' end)::public.tax_behaviour
  from (values
    ('0030', 'Office equipment', 'fixed_asset', null, false), ('0031', 'Office equipment depreciation', 'fixed_asset', null, false), ('0050', 'Motor vehicles', 'fixed_asset', null, false), ('0051', 'Motor vehicles depreciation', 'fixed_asset', null, false),
    ('1100', 'Trade debtors', 'current_asset', 'trade_debtors', false), ('1103', 'Prepayments', 'current_asset', null, false), ('1110', 'Supplier prepayments', 'current_asset', 'supplier_prepayments', false), ('1200', 'Current account', 'current_asset', null, true), ('1230', 'Petty cash', 'current_asset', null, true), ('1999', 'Suspense', 'current_asset', 'suspense', false),
    ('2100', 'Trade creditors', 'current_liability', 'trade_creditors', false), ('2109', 'Accruals', 'current_liability', null, false), ('2110', 'Customer advances', 'current_liability', 'customer_advances', false), ('2200', 'VAT control', 'current_liability', 'vat_control', false), ('2210', 'PAYE and National Insurance', 'current_liability', null, false), ('2250', 'Director''s loan', 'current_liability', null, false), ('2320', 'Corporation tax', 'current_liability', null, false), ('2300', 'Bank loans', 'long_term_liability', null, false),
    ('3000', 'Share capital', 'equity', null, false), ('3100', 'Retained earnings', 'equity', 'retained_earnings', false), ('3200', 'Dividends and drawings', 'equity', null, false), ('3900', 'Opening balances', 'equity', 'opening_balances', false),
    ('4000', 'Sales', 'income', null, false), ('4010', 'Services', 'income', null, false), ('4900', 'Other income', 'other_income', null, false), ('4910', 'Bank interest received', 'other_income', null, false),
    ('5000', 'Purchases', 'cost_of_sales', null, false), ('5100', 'Subcontractors', 'cost_of_sales', null, false),
    ('7000', 'Wages and salaries', 'operating_expense', null, false), ('7100', 'Rent and rates', 'operating_expense', null, false), ('7200', 'Light, heat and water', 'operating_expense', null, false), ('7300', 'Motor expenses', 'operating_expense', null, false), ('7400', 'Travel', 'operating_expense', null, false), ('7500', 'Office costs', 'operating_expense', null, false), ('7550', 'Phone and internet', 'operating_expense', null, false), ('7600', 'Legal and professional', 'operating_expense', null, false), ('7610', 'Accountancy', 'operating_expense', null, false), ('7700', 'Software', 'operating_expense', null, false), ('7800', 'Repairs', 'operating_expense', null, false), ('7850', 'Insurance', 'operating_expense', null, false), ('7900', 'Bank charges', 'operating_expense', null, false), ('8000', 'Depreciation', 'operating_expense', null, false), ('8100', 'Advertising', 'operating_expense', null, false), ('8200', 'Entertaining', 'operating_expense', null, false), ('8300', 'Bad debts', 'operating_expense', null, false), ('8999', 'Sundry', 'operating_expense', null, false),
    ('9000', 'Interest payable', 'other_expense', null, false), ('9100', 'Corporation tax charge', 'other_expense', null, false)) v(code, name, sub, key, bank);
  get diagnostics n = row_count;
  perform set_config('app.seeding', '', true);
  insert into public.audit_log (actor_id, organisation_id, company_id, action, entity, entity_id, new_values, request_id)
  select auth.uid(), c.organisation_id, c.id, 'add_starter_accounts', 'companies', c.id::text, jsonb_build_object('accounts', n), nullif(current_setting('app.request_id', true), '')::uuid from public.companies c where c.id = p_company;
  perform set_config('app.action', coalesce(previous, ''), true);
end $$;
create function private.set_up_company() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform private.seed_accounts(new.id); return null; end $$;
create trigger set_up_company after insert on public.companies for each row execute function private.set_up_company();
create trigger audit after insert or update or delete on public.accounts for each row when (coalesce(current_setting('app.seeding', true), '') <> 'on') execute function private.audit_row();
select private.seed_accounts(id) from public.companies; -- companies made in Phase 1
