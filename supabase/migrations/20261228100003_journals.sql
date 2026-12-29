-- The general ledger. Every report is worked out from journal_lines.
create type public.journal_source as enum ('manual', 'opening');

create table public.journals (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  number bigint not null,
  journal_date date not null,
  period_id uuid not null,
  source_type public.journal_source not null,
  source_id uuid not null,
  description text not null check (length(description) between 1 and 300),
  total bigint not null check (total > 0),
  reverses_id uuid,
  created_by uuid not null references public.profiles (id),
  posted_by uuid not null references public.profiles (id),
  posted_at timestamptz not null default now(),
  request_key uuid not null,
  posted_in xid8 not null default pg_current_xact_id(),
  unique (company_id, id), unique (company_id, number), unique (company_id, id, journal_date),
  foreign key (company_id, period_id) references public.accounting_periods (company_id, id),
  foreign key (company_id, reverses_id) references public.journals (company_id, id),
  check (reverses_id <> id)
);
create unique index one_posting_per_source on public.journals (company_id, source_type, source_id) where reverses_id is null;
create unique index one_reversal on public.journals (company_id, reverses_id) where reverses_id is not null;
create index journals_date on public.journals (company_id, journal_date, number);
create index journals_period on public.journals (company_id, period_id);

create table public.journal_lines (
  company_id uuid not null,
  journal_id uuid not null,
  line_no int not null check (line_no > 0),
  journal_date date not null,
  account_id uuid not null,
  debit bigint not null default 0,
  credit bigint not null default 0,
  description text check (length(description) <= 300),
  contact_id uuid,
  tax_point date,
  vat_code text,
  vat_side public.tax_behaviour check (vat_side <> 'none'),
  vat_net bigint,
  vat_amount bigint,
  primary key (company_id, journal_id, line_no),
  foreign key (company_id, journal_id, journal_date) references public.journals (company_id, id, journal_date),
  foreign key (company_id, account_id) references public.accounts (company_id, id),
  constraint one_side_only check (debit >= 0 and credit >= 0 and (debit = 0) <> (credit = 0)),
  constraint vat_all_or_nothing check (num_nonnulls(tax_point, vat_code, vat_side, vat_net, vat_amount) in (0, 5))
);
comment on column public.journal_lines.contact_id is 'Linked to contacts in Phase 3.';
comment on column public.journal_lines.vat_code is 'Linked to dated VAT codes in Phase 3. Nothing can fill the VAT columns before then.';
create index journal_lines_account on public.journal_lines (company_id, account_id, journal_date) include (debit, credit);

-- Posted entries never change.
create function private.refuse_ledger_change() returns trigger language plpgsql set search_path = '' as $$
begin raise exception using errcode = 'P0001', message = 'Posted entries cannot be changed or deleted. Post a reversal instead.', detail = 'journal_immutable'; end $$;
create trigger immutable before update or delete or truncate on public.journals for each statement execute function private.refuse_ledger_change();
create trigger immutable before update or delete or truncate on public.journal_lines for each statement execute function private.refuse_ledger_change();

-- Lines can only be added in the same transaction as their journal, so nobody can add to an old one.
create function private.line_belongs_to_new_journal() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.journals j where j.company_id = new.company_id and j.id = new.journal_id and j.posted_in = pg_current_xact_id()) then
    raise exception using errcode = 'P0001', message = 'Lines cannot be added to a posted journal.', detail = 'journal_immutable'; end if;
  return new;
end $$;
create trigger same_transaction before insert on public.journal_lines for each row execute function private.line_belongs_to_new_journal();

-- Checked when the transaction ends, whatever wrote the rows: at least two lines, and debits equal credits.
create function private.journal_must_balance() returns trigger language plpgsql security definer set search_path = '' as $$
declare n int; d numeric; c numeric;
begin
  select count(*), coalesce(sum(debit), 0), coalesce(sum(credit), 0) into n, d, c from public.journal_lines where company_id = new.company_id and journal_id = new.id;
  if n < 2 or d <> c or d <> new.total then raise exception using errcode = 'P0001', message = 'The journal does not balance, so nothing was posted.', detail = 'journal_unbalanced'; end if;
  return null;
end $$;
create constraint trigger must_balance after insert on public.journals deferrable initially deferred for each row execute function private.journal_must_balance();
create trigger audit after insert on public.journals for each row execute function private.audit_row();

create table private.number_sequences (
  company_id uuid not null references public.companies (id),
  kind text not null,
  last bigint not null,
  primary key (company_id, kind)
);

-- What the old system said customers and suppliers owed. Phase 3 enters those invoices and bills one by one and compares.
create table public.opening_balances (
  id uuid not null default gen_random_uuid() unique,
  company_id uuid not null,
  journal_id uuid not null,
  opening_date date not null,
  trade_debtors bigint not null,
  trade_creditors bigint not null,
  customer_advances bigint not null,
  supplier_prepayments bigint not null,
  primary key (company_id, journal_id),
  foreign key (company_id, journal_id) references public.journals (company_id, id)
);
create trigger audit after insert or update or delete on public.opening_balances for each row execute function private.audit_row();

-- Changing the year start would move every period, so it is only possible before the first entry.
create function private.guard_year_start() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if (new.year_start_month, new.year_start_day) is distinct from (old.year_start_month, old.year_start_day) then
    if exists (select 1 from public.journals where company_id = new.id) or exists (select 1 from public.accounting_periods where company_id = new.id and status <> 'open') then
      perform private.fail('has_entries', 'The financial year start cannot change after entries are posted or a period is reviewed or locked.'); end if;
    delete from public.accounting_periods where company_id = new.id;
  end if;
  return new;
end $$;
create trigger guard_year_start before update of year_start_month, year_start_day on public.companies for each row execute function private.guard_year_start();
