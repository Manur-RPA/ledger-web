-- VAT returns and adjustments. A return's figures are fixed when it is prepared, and nothing can change them after approval.
create type public.vat_return_status as enum ('open', 'prepared', 'approved');
create table public.vat_returns (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  start_date date not null,
  end_date date not null,
  status public.vat_return_status not null default 'open',
  box1 bigint, box2 bigint, box3 bigint, box4 bigint, box5 bigint, box6 bigint, box7 bigint, box8 bigint, box9 bigint,
  entry_count int,
  fingerprint text,
  prepared_by uuid references public.profiles (id),
  prepared_at timestamptz,
  approved_by uuid references public.profiles (id),
  approved_at timestamptz,
  filed_on date,
  filing_reference text check (length(filing_reference) <= 60),
  version int not null default 1,
  created_at timestamptz not null default now(),
  unique (company_id, id), unique (company_id, start_date), unique (company_id, end_date),
  check (end_date >= start_date and end_date <= start_date + 366),
  check ((status = 'open') = (num_nonnulls(box1, box2, box3, box4, box5, box6, box7, box8, box9, entry_count, fingerprint, prepared_by, prepared_at) = 0)),
  check (status = 'open' or num_nulls(box1, box2, box3, box4, box5, box6, box7, box8, box9, entry_count, fingerprint, prepared_by, prepared_at) = 0),
  check ((status = 'approved') = (approved_by is not null and approved_at is not null)),
  check (box3 = box1 + box2 and box5 = abs(box3 - box4)), check (box6 % 100 = 0 and box7 % 100 = 0 and box8 % 100 = 0 and box9 % 100 = 0),
  check (num_nonnulls(filed_on, filing_reference) in (0, 2) and (filed_on is null or status = 'approved'))
);
comment on table public.vat_returns is 'Boxes are in pence. Boxes 6 to 9 are whole pounds. Box 5 is never negative: box 3 above box 4 means VAT to pay.';
create trigger audit after insert or update or delete on public.vat_returns for each row execute function private.audit_row();
create function private.guard_vat_return() returns trigger language plpgsql set search_path = '' as $$
declare may text[] := array['filed_on', 'filing_reference', 'version'];
begin
  if old.status <> 'approved' then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' and old.filed_on is null and new.filed_on is not null and to_jsonb(new) - may = to_jsonb(old) - may then return new; end if;
  raise exception using errcode = 'P0001', message = 'An approved VAT return cannot be changed or deleted. Correct it in a later return.', detail = 'vat_return_immutable';
end $$;
create trigger immutable before update or delete on public.vat_returns for each row execute function private.guard_vat_return();

-- error: VAT missed or overclaimed on an earlier return. reported: takes out VAT that was told to HMRC separately. value: changes box 6 or 7 only.
create type public.vat_adjustment_kind as enum ('error', 'bad_debt_relief', 'unpaid_bill', 'other', 'reported', 'value');
create table public.vat_adjustments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  kind public.vat_adjustment_kind not null,
  box int not null check (box in (1, 4, 6, 7)),
  amount bigint not null check (amount <> 0 and abs(amount) <= 99999999999),
  tax_date date not null,
  account_id uuid,
  document_id uuid,
  error_period text check (length(error_period) <= 60),
  discovered_on date,
  reason text not null check (length(reason) between 1 and 500),
  journal_id uuid,
  undone_at timestamptz,
  undone_by uuid references public.profiles (id),
  undo_journal_id uuid,
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (company_id, id),
  foreign key (company_id, account_id) references public.accounts (company_id, id),
  foreign key (company_id, document_id) references public.documents (company_id, id),
  foreign key (company_id, journal_id) references public.journals (company_id, id),
  foreign key (company_id, undo_journal_id) references public.journals (company_id, id),
  check ((kind = 'value') = (box in (6, 7))), check ((kind in ('reported', 'value')) = (account_id is null)), check ((account_id is null) = (journal_id is null)),
  check ((kind in ('bad_debt_relief', 'unpaid_bill')) = (document_id is not null)), check (kind not in ('bad_debt_relief', 'unpaid_bill') or box = 4),
  check ((kind in ('error', 'reported')) = (error_period is not null and discovered_on is not null)), check ((undone_at is null) = (undone_by is null))
);
comment on column public.vat_adjustments.amount is 'In pence, added to the box. HMRC asks for a record of when an error was found, which period it was in and why.';
create index vat_adjustments_date on public.vat_adjustments (company_id, tax_date) where undone_at is null;
create index vat_adjustments_document on public.vat_adjustments (company_id, document_id) where document_id is not null;
create trigger audit after insert or update or delete on public.vat_adjustments for each row execute function private.audit_row();
create function private.guard_vat_adjustment() returns trigger language plpgsql set search_path = '' as $$
declare may text[] := array['undone_at', 'undone_by', 'undo_journal_id'];
begin
  if tg_op = 'UPDATE' and old.undone_at is null and new.undone_at is not null and to_jsonb(new) - may = to_jsonb(old) - may then return new; end if;
  raise exception using errcode = 'P0001', message = 'A VAT adjustment cannot be changed or deleted. Undo it instead.', detail = 'vat_adjustment_immutable';
end $$;
create trigger immutable before update or delete on public.vat_adjustments for each row execute function private.guard_vat_adjustment();

-- The end of the last approved return. No VAT can be given a tax point on or before it.
create function private.vat_closed_to(p_company uuid) returns date language sql stable security definer set search_path = '' as $$ select max(end_date) from public.vat_returns where company_id = p_company and status = 'approved' $$;
