-- Customers and suppliers, VAT codes, and the bad debts account.
create table public.contacts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  name text not null check (length(name) between 1 and 120),
  is_customer boolean not null,
  is_supplier boolean not null,
  email text check (length(email) <= 254),
  phone text check (length(phone) <= 40),
  address text check (length(address) <= 500),
  delivery_address text check (length(delivery_address) <= 500),
  vat_number text check (length(vat_number) <= 20),
  terms_days int not null default 30 check (terms_days between 0 and 365),
  credit_limit bigint check (credit_limit between 0 and 99999999999),
  is_active boolean not null default true,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, id),
  check (is_customer or is_supplier)
);
comment on column public.contacts.credit_limit is 'In pence. Null means no limit.';
create index contacts_name on public.contacts (company_id, lower(name));
create trigger audit after insert or update or delete on public.contacts for each row execute function private.audit_row();
alter table public.journal_lines add foreign key (company_id, contact_id) references public.contacts (company_id, id);
create index journal_lines_contact on public.journal_lines (company_id, contact_id) where contact_id is not null;

-- UK VAT rates with the dates they apply. The same for every company and changed only by a migration.
-- 20% and 5% have applied together since 4 January 2011. Earlier tax points are refused rather than guessed.
create table private.vat_codes (
  code text not null check (code in ('standard', 'reduced', 'zero', 'exempt', 'outside')),
  valid_from date not null,
  valid_to date,
  name text not null,
  rate_bp int not null check (rate_bp between 0 and 10000),
  sort int not null,
  primary key (code, valid_from),
  check (valid_to >= valid_from), check (rate_bp = 0 or code in ('standard', 'reduced'))
);
comment on column private.vat_codes.rate_bp is 'Basis points: 2000 is 20%.';
insert into private.vat_codes (code, valid_from, name, rate_bp, sort) values
  ('standard', '2011-01-04', 'Standard 20%', 2000, 1), ('reduced', '2011-01-04', 'Reduced 5%', 500, 2), ('zero', '2011-01-04', 'Zero-rated 0%', 0, 3), ('exempt', '2011-01-04', 'Exempt', 0, 4), ('outside', '2000-01-01', 'No VAT (outside scope)', 0, 5);
alter table public.journal_lines add constraint known_vat_code check (vat_code in ('standard', 'reduced', 'zero', 'exempt', 'outside'));
comment on column public.journal_lines.contact_id is 'The customer or supplier the line is about.';
comment on column public.journal_lines.vat_code is 'From private.vat_codes. Only documents and their reversals fill the VAT columns.';
create index journal_lines_vat on public.journal_lines (company_id, tax_point) where vat_code is not null;

-- Bad debts becomes a system account, so a write-off always has somewhere to go.
alter table public.accounts drop constraint accounts_system_key_check;
alter table public.accounts add constraint accounts_system_key_check check (system_key in ('trade_debtors', 'trade_creditors', 'vat_control', 'retained_earnings', 'opening_balances', 'customer_advances', 'supplier_prepayments', 'suspense', 'bad_debts'));
create function private.add_bad_debts(p_company uuid) returns void language plpgsql security definer set search_path = '' as $$
declare v text;
begin
  select n::text into v from generate_series(8110, 8999) n where not exists (select 1 from public.accounts where company_id = p_company and code = n::text) order by n limit 1;
  perform set_config('app.seeding', 'on', true);
  insert into public.accounts (company_id, code, name, subtype, system_key) values (p_company, v, 'Bad debts', 'operating_expense', 'bad_debts');
  perform set_config('app.seeding', '', true);
end $$;
create or replace function private.set_up_company() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform private.seed_accounts(new.id); perform private.add_bad_debts(new.id); return null; end $$;
do $$ begin perform private.add_bad_debts(id) from public.companies; end $$;

alter table public.companies add column document_approval_limit bigint check (document_approval_limit between 0 and 99999999999);
comment on column public.companies.document_approval_limit is 'Invoices, bills, credit notes and expenses of this amount or more, in pence, need approval. 0 means all. Null means none.';
-- Without this, switching VAT off would leave VAT in the ledger that no return could report.
create function private.guard_vat() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.vat_registered and not new.vat_registered and exists (select 1 from public.journal_lines where company_id = new.id and vat_code is not null) then
    perform private.fail('has_entries', 'VAT has been recorded, so VAT registration cannot be switched off. Deregistering needs a final VAT return first.'); end if;
  return new;
end $$;
create trigger guard_vat before update of vat_registered on public.companies for each row execute function private.guard_vat();
