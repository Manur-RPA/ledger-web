-- Bank statements, what each line was matched to, and finished reconciliations.
alter table public.accounts add column bank_last4 text check (bank_last4 is null or (bank_last4 ~ '^\d{4}$' and is_bank));
comment on column public.accounts.bank_last4 is 'Only the last four digits. Full account numbers, sort codes and card numbers are never stored.';

create table public.bank_imports (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  account_id uuid not null,
  file_name text not null check (length(file_name) between 1 and 200),
  file_hash text not null check (file_hash ~ '^[0-9a-f]{64}$'),
  line_count int not null check (line_count > 0),
  skipped int not null default 0,
  first_date date not null,
  last_date date not null,
  opening_balance bigint,
  closing_balance bigint,
  balances_follow boolean,
  removed_at timestamptz,
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (company_id, id),
  foreign key (company_id, account_id) references public.accounts (company_id, id)
);
comment on column public.bank_imports.balances_follow is 'Whether the running balance in the file adds up from line to line. Null if the file had none. The file itself is never stored.';
create unique index one_import_per_file on public.bank_imports (company_id, account_id, file_hash) where removed_at is null;
create trigger audit after insert or update or delete on public.bank_imports for each row execute function private.audit_row();

create type public.bank_line_status as enum ('review', 'matched', 'excluded', 'removed');
create table public.bank_lines (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  account_id uuid not null,
  import_id uuid not null,
  row_no int not null,
  line_date date not null,
  description text not null check (length(description) between 1 and 300),
  amount bigint not null check (amount <> 0 and abs(amount) <= 99999999999),
  balance bigint,
  possible_duplicate boolean not null default false,
  status public.bank_line_status not null default 'review',
  exclude_reason text check (length(exclude_reason) <= 200),
  unique (company_id, id), unique (company_id, account_id, id), unique (import_id, row_no),
  foreign key (company_id, account_id) references public.accounts (company_id, id),
  foreign key (company_id, import_id) references public.bank_imports (company_id, id),
  check ((status = 'excluded') = (exclude_reason is not null))
);
comment on column public.bank_lines.amount is 'In pence. Positive is money in.';
create index bank_lines_list on public.bank_lines (company_id, account_id, line_date desc, import_id, row_no);
create index bank_lines_review on public.bank_lines (company_id, account_id) where status = 'review';
-- Adding lines is recorded once, on the import. Every later change to a line is recorded.
create trigger audit after update or delete on public.bank_lines for each row execute function private.audit_row();
create function private.guard_bank_line() returns trigger language plpgsql set search_path = '' as $$
declare may text[] := array['status', 'exclude_reason'];
begin
  if tg_op = 'UPDATE' and old.status <> 'removed' and to_jsonb(new) - may = to_jsonb(old) - may then return new; end if;
  raise exception using errcode = 'P0001', message = 'A bank line cannot be changed or deleted.', detail = 'bank_line_immutable';
end $$;
create trigger immutable before update or delete on public.bank_lines for each row execute function private.guard_bank_line();

-- Payments that were in the old system's bank balance but had not reached the bank yet, such as uncashed cheques.
create table public.bank_opening_items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  account_id uuid not null,
  item_date date not null,
  description text not null check (length(description) between 1 and 200),
  amount bigint not null check (amount <> 0 and abs(amount) <= 99999999999),
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (company_id, account_id, id),
  foreign key (company_id, account_id) references public.accounts (company_id, id)
);
create trigger audit after insert or update or delete on public.bank_opening_items for each row execute function private.audit_row();

-- One match joins statement lines to ledger entries of the same total: one to one, one to many, or many to one.
create type public.bank_match_kind as enum ('matched', 'payment', 'coded', 'transfer');
create table public.bank_matches (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  account_id uuid not null,
  kind public.bank_match_kind not null,
  amount bigint not null,
  created_payment_id uuid,
  created_journal_id uuid,
  undone_at timestamptz,
  undone_by uuid references public.profiles (id),
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (company_id, account_id, id),
  foreign key (company_id, account_id) references public.accounts (company_id, id),
  foreign key (company_id, created_payment_id) references public.payments (company_id, id),
  foreign key (company_id, created_journal_id) references public.journals (company_id, id),
  check ((kind = 'payment') = (created_payment_id is not null)), check ((kind in ('coded', 'transfer')) = (created_journal_id is not null)), check ((undone_at is null) = (undone_by is null))
);
create index bank_matches_list on public.bank_matches (company_id, account_id) where undone_at is null;
create trigger audit after insert or update or delete on public.bank_matches for each row execute function private.audit_row();
create function private.guard_bank_match() returns trigger language plpgsql set search_path = '' as $$
declare may text[] := array['undone_at', 'undone_by'];
begin
  if tg_op = 'UPDATE' and old.undone_at is null and new.undone_at is not null and to_jsonb(new) - may = to_jsonb(old) - may then return new; end if;
  raise exception using errcode = 'P0001', message = 'A bank match cannot be changed or deleted. Undo it instead.', detail = 'bank_match_immutable';
end $$;
create trigger immutable before update or delete on public.bank_matches for each row execute function private.guard_bank_match();

-- The two sides of a match. active is cleared when it is undone. The indexes mean a line or an entry can only be used once at a time.
create table public.bank_match_lines (
  company_id uuid not null, account_id uuid not null, match_id uuid not null, line_id uuid not null, active boolean not null default true,
  primary key (match_id, line_id),
  foreign key (company_id, account_id, match_id) references public.bank_matches (company_id, account_id, id),
  foreign key (company_id, account_id, line_id) references public.bank_lines (company_id, account_id, id)
);
create unique index line_matched_once on public.bank_match_lines (line_id) where active;
create table public.bank_match_entries (
  company_id uuid not null, account_id uuid not null, match_id uuid not null, journal_id uuid, item_id uuid, active boolean not null default true,
  foreign key (company_id, account_id, match_id) references public.bank_matches (company_id, account_id, id),
  foreign key (company_id, journal_id) references public.journals (company_id, id),
  foreign key (company_id, account_id, item_id) references public.bank_opening_items (company_id, account_id, id),
  check (num_nonnulls(journal_id, item_id) = 1)
);
create unique index entry_matched_once on public.bank_match_entries (account_id, journal_id) where active and journal_id is not null;
create unique index item_matched_once on public.bank_match_entries (item_id) where active and item_id is not null;
create index bank_match_entries_match on public.bank_match_entries (match_id);
create function private.guard_match_part() returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and old.active and not new.active and to_jsonb(new) - 'active' = to_jsonb(old) - 'active' then return new; end if;
  raise exception using errcode = 'P0001', message = 'A bank match cannot be changed or deleted. Undo it instead.', detail = 'bank_match_immutable';
end $$;
create trigger immutable before update or delete on public.bank_match_lines for each row execute function private.guard_match_part();
create trigger immutable before update or delete on public.bank_match_entries for each row execute function private.guard_match_part();

-- A finished reconciliation keeps the figures and the list of outstanding items exactly as they were.
create table public.bank_reconciliations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  account_id uuid not null,
  number int not null,
  statement_date date not null,
  statement_balance bigint not null,
  ledger_balance bigint not null,
  outstanding bigint not null,
  items jsonb not null,
  completed_by uuid not null references public.profiles (id),
  completed_at timestamptz not null default now(),
  undone_at timestamptz,
  undone_by uuid references public.profiles (id),
  undo_reason text check (length(undo_reason) <= 200),
  unique (company_id, id), unique (company_id, account_id, number),
  foreign key (company_id, account_id) references public.accounts (company_id, id),
  check (statement_balance = ledger_balance - outstanding), check (num_nonnulls(undone_at, undone_by, undo_reason) in (0, 3))
);
create unique index one_reconciliation_per_date on public.bank_reconciliations (company_id, account_id, statement_date) where undone_at is null;
create trigger audit after insert or update or delete on public.bank_reconciliations for each row execute function private.audit_row();
create function private.guard_reconciliation() returns trigger language plpgsql set search_path = '' as $$
declare may text[] := array['undone_at', 'undone_by', 'undo_reason'];
begin
  if tg_op = 'UPDATE' and old.undone_at is null and new.undone_at is not null and to_jsonb(new) - may = to_jsonb(old) - may then return new; end if;
  raise exception using errcode = 'P0001', message = 'A finished reconciliation cannot be changed or deleted. Undo it instead.', detail = 'reconciliation_immutable';
end $$;
create trigger immutable before update or delete on public.bank_reconciliations for each row execute function private.guard_reconciliation();
