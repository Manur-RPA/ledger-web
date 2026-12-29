-- Invoices, bills, credit notes and expenses share one table, because they follow the same life: draft, submitted, approved, void.
create type public.document_type as enum ('invoice', 'sales_credit', 'bill', 'supplier_credit', 'expense');
create type public.document_status as enum ('draft', 'submitted', 'rejected', 'approved', 'void');
create type public.trade_side as enum ('sales', 'purchases');

create function private.side_of(p public.document_type) returns public.trade_side language sql immutable set search_path = '' as $$
  select (case when p in ('invoice', 'sales_credit') then 'sales' else 'purchases' end)::public.trade_side;
$$;
create function private.document_name(p public.document_type) returns text language sql immutable set search_path = '' as $$
  select case p when 'invoice' then 'Invoice' when 'sales_credit' then 'Credit note' when 'bill' then 'Bill' when 'supplier_credit' then 'Supplier credit' else 'Expense' end;
$$;

create table public.documents (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  type public.document_type not null,
  side public.trade_side not null generated always as (private.side_of(type)) stored,
  status public.document_status not null default 'draft',
  number text,
  contact_id uuid,
  doc_date date not null,
  tax_point date not null,
  due_date date not null,
  posting_date date not null,
  reference text check (length(reference) <= 60),
  notes text check (length(notes) <= 1000),
  delivery_address text check (length(delivery_address) <= 500),
  bank_account_id uuid,
  original_id uuid,
  includes_vat boolean not null default false,
  discount_bp int not null default 0 check (discount_bp between 0 and 10000),
  vat_adjustment int not null default 0 check (vat_adjustment between -100 and 100),
  lines jsonb not null,
  net bigint not null,
  vat bigint not null,
  total bigint not null check (total > 0 and total <= 99999999999),
  is_opening boolean not null default false,
  over_limit boolean not null default false,
  snapshot jsonb,
  journal_id uuid,
  void_date date,
  void_journal_id uuid,
  created_by uuid not null references public.profiles (id),
  updated_by uuid not null references public.profiles (id),
  submitted_by uuid references public.profiles (id),
  submitted_at timestamptz,
  decided_by uuid references public.profiles (id),
  decided_at timestamptz,
  decision_reason text check (length(decision_reason) <= 500),
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, id), unique (company_id, type, number),
  foreign key (company_id, contact_id) references public.contacts (company_id, id),
  foreign key (company_id, bank_account_id) references public.accounts (company_id, id),
  foreign key (company_id, original_id) references public.documents (company_id, id),
  foreign key (company_id, journal_id) references public.journals (company_id, id),
  foreign key (company_id, void_journal_id) references public.journals (company_id, id),
  check (total = net + vat), check (contact_id is not null or type = 'expense'), check ((bank_account_id is not null) = (type = 'expense')),
  check ((status in ('approved', 'void')) = (number is not null and journal_id is not null and snapshot is not null)),
  check ((status = 'void') = (void_date is not null and void_journal_id is not null)), check (status not in ('rejected', 'void') or decision_reason is not null),
  check (original_id is null or type in ('sales_credit', 'supplier_credit')), check (due_date >= doc_date)
);
comment on column public.documents.lines is 'What was entered plus the net and VAT that the database worked out. The ledger has its own lines.';
comment on column public.documents.snapshot is 'Names, addresses and VAT numbers on the day it was approved, so a later change of address does not alter an old invoice.';
comment on column public.documents.posting_date is 'The document date, or the opening balance date for an unpaid item from the old system.';
create index documents_list on public.documents (company_id, side, doc_date desc, created_at desc);
create index documents_contact on public.documents (company_id, contact_id) where contact_id is not null;
create index documents_waiting on public.documents (company_id, status, posting_date) where status not in ('approved', 'void');
create index documents_original on public.documents (company_id, original_id) where original_id is not null;
create trigger audit after insert or update or delete on public.documents for each row execute function private.audit_row();

-- After approval only voiding is possible. After that, nothing is.
create function private.guard_document() returns trigger language plpgsql set search_path = '' as $$
declare may text[] := array['side', 'status', 'void_date', 'void_journal_id', 'decision_reason', 'decided_by', 'decided_at', 'version', 'updated_at'];
begin
  if old.status in ('draft', 'submitted', 'rejected') then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' and old.status = 'approved' and new.status = 'void' and to_jsonb(new) - may = to_jsonb(old) - may then return new; end if;
  raise exception using errcode = 'P0001', message = 'An approved document cannot be changed or deleted. Void it or raise a credit note.', detail = 'document_immutable';
end $$;
create trigger immutable before update or delete on public.documents for each row execute function private.guard_document();

-- Money received and paid. A refund returns an advance or a credit note. A write-off settles an invoice without money.
create type public.payment_kind as enum ('payment', 'refund', 'write_off');
create table public.payments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  kind public.payment_kind not null,
  side public.trade_side not null,
  number text not null,
  contact_id uuid not null,
  bank_account_id uuid,
  payment_date date not null,
  amount bigint not null check (amount between 1 and 99999999999),
  reference text check (length(reference) <= 200),
  is_opening boolean not null default false,
  journal_id uuid not null,
  reversed_on date,
  reversal_journal_id uuid,
  reversal_reason text check (length(reversal_reason) <= 200),
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (company_id, id), unique (company_id, number),
  foreign key (company_id, contact_id) references public.contacts (company_id, id),
  foreign key (company_id, bank_account_id) references public.accounts (company_id, id),
  foreign key (company_id, journal_id) references public.journals (company_id, id),
  foreign key (company_id, reversal_journal_id) references public.journals (company_id, id),
  check ((bank_account_id is null) = (kind = 'write_off' or is_opening)), check (not is_opening or kind = 'payment'), check (kind <> 'write_off' or side = 'sales'),
  check (num_nonnulls(reversed_on, reversal_journal_id, reversal_reason) in (0, 3))
);
create index payments_contact on public.payments (company_id, contact_id);
create index payments_list on public.payments (company_id, side, payment_date desc, created_at desc);
create trigger audit after insert or update or delete on public.payments for each row execute function private.audit_row();
create function private.guard_payment() returns trigger language plpgsql set search_path = '' as $$
declare may text[] := array['reversed_on', 'reversal_journal_id', 'reversal_reason'];
begin
  if tg_op = 'UPDATE' and old.reversed_on is null and new.reversed_on is not null and to_jsonb(new) - may = to_jsonb(old) - may then return new; end if;
  raise exception using errcode = 'P0001', message = 'A payment cannot be changed or deleted. Reverse it instead.', detail = 'payment_immutable';
end $$;
create trigger immutable before update or delete on public.payments for each row execute function private.guard_payment();

-- What settles what. From a payment, write-off or credit note, to an invoice, bill or refund.
create table public.allocations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  from_payment_id uuid,
  from_document_id uuid,
  to_document_id uuid,
  to_payment_id uuid,
  amount bigint not null check (amount between 1 and 99999999999),
  allocated_on date not null,
  journal_id uuid,
  in_payment_journal boolean not null default false,
  removed_on date,
  removal_journal_id uuid,
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (company_id, id),
  foreign key (company_id, from_payment_id) references public.payments (company_id, id),
  foreign key (company_id, from_document_id) references public.documents (company_id, id),
  foreign key (company_id, to_document_id) references public.documents (company_id, id),
  foreign key (company_id, to_payment_id) references public.payments (company_id, id),
  foreign key (company_id, journal_id) references public.journals (company_id, id),
  foreign key (company_id, removal_journal_id) references public.journals (company_id, id),
  check (num_nonnulls(from_payment_id, from_document_id) = 1), check (num_nonnulls(to_document_id, to_payment_id) = 1),
  check (removed_on >= allocated_on), check (not in_payment_journal or journal_id is null)
);
comment on column public.allocations.journal_id is 'The transfer between advances and trade debtors or creditors. Empty for credit notes, and when the payment''s own journal already covers it.';
create index allocations_from_payment on public.allocations (company_id, from_payment_id) where from_payment_id is not null;
create index allocations_from_document on public.allocations (company_id, from_document_id) where from_document_id is not null;
create index allocations_to_document on public.allocations (company_id, to_document_id) where to_document_id is not null;
create index allocations_to_payment on public.allocations (company_id, to_payment_id) where to_payment_id is not null;
create trigger audit after insert or update or delete on public.allocations for each row execute function private.audit_row();
create function private.guard_allocation() returns trigger language plpgsql set search_path = '' as $$
declare may text[] := array['removed_on', 'removal_journal_id'];
begin
  if tg_op = 'UPDATE' and old.removed_on is null and new.removed_on is not null and to_jsonb(new) - may = to_jsonb(old) - may then return new; end if;
  raise exception using errcode = 'P0001', message = 'An allocation cannot be changed or deleted. Remove it instead.', detail = 'allocation_immutable';
end $$;
create trigger immutable before update or delete on public.allocations for each row execute function private.guard_allocation();

-- What was still open on a date: unpaid invoices and bills, unused credit notes, unused payments. Every balance and aged report uses this.
-- 'infinity' means now, whatever the dates are.
create function private.open_items(p_company uuid, p_as_of date) returns table (kind text, id uuid, side public.trade_side, contact_id uuid, type text, number text, reference text, item_date date, due_date date, total bigint, remaining bigint)
language sql stable security definer set search_path = '' as $$
  with a as (select * from public.allocations x where x.company_id = p_company and x.allocated_on <= p_as_of and (x.removed_on is null or x.removed_on > p_as_of)),
  td as (select to_document_id i, sum(amount) s from a where to_document_id is not null group by 1), fd as (select from_document_id i, sum(amount) s from a where from_document_id is not null group by 1), fp as (select from_payment_id i, sum(amount) s from a where from_payment_id is not null group by 1)
  select 'document', d.id, d.side, d.contact_id, d.type::text, d.number, d.reference, d.doc_date, d.due_date, d.total, (d.total - coalesce(td.s, 0) - coalesce(fd.s, 0))::bigint
    from public.documents d left join td on td.i = d.id left join fd on fd.i = d.id
    where d.company_id = p_company and d.type <> 'expense' and d.status in ('approved', 'void') and d.posting_date <= p_as_of and (d.void_date is null or d.void_date > p_as_of)
  union all
  select 'payment', p.id, p.side, p.contact_id, 'payment', p.number, p.reference, p.payment_date, p.payment_date, p.amount, (p.amount - coalesce(fp.s, 0))::bigint
    from public.payments p left join fp on fp.i = p.id
    where p.company_id = p_company and p.kind = 'payment' and p.payment_date <= p_as_of and (p.reversed_on is null or p.reversed_on > p_as_of);
$$;
