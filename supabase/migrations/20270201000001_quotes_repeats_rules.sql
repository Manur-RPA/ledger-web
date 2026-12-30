-- PHASE 7. Quotes, repeating entries and bank rules. None of these tables is part of the ledger.
create type public.quote_status as enum ('draft', 'sent', 'accepted', 'declined');
create table public.quotes (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  number text not null,
  status public.quote_status not null default 'draft',
  contact_id uuid not null,
  quote_date date not null,
  expires_on date not null,
  terms_days int check (terms_days between 0 and 365),
  reference text check (length(reference) <= 60),
  notes text check (length(notes) <= 1000),
  delivery_address text check (length(delivery_address) <= 500),
  includes_vat boolean not null default false,
  discount_bp int not null default 0 check (discount_bp between 0 and 10000),
  lines jsonb not null,
  net bigint not null,
  vat bigint not null,
  total bigint not null check (total > 0 and total <= 99999999999),
  snapshot jsonb,
  decision_note text check (length(decision_note) <= 500),
  invoice_id uuid,
  created_by uuid not null references public.profiles (id),
  updated_by uuid not null references public.profiles (id),
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, id), unique (company_id, number),
  foreign key (company_id, contact_id) references public.contacts (company_id, id),
  foreign key (company_id, invoice_id) references public.documents (company_id, id) on delete set null (invoice_id),
  check (total = net + vat), check (expires_on >= quote_date), check ((status = 'draft') = (snapshot is null)), check (invoice_id is null or status = 'accepted')
);
comment on table public.quotes is 'A quote is an offer. It never touches the ledger or a VAT return. Only the invoice made from it does.';
comment on column public.quotes.snapshot is 'Names and addresses on the day it was sent, so the customer''s copy does not change.';
create index quotes_list on public.quotes (company_id, quote_date desc, created_at desc); create index quotes_contact on public.quotes (company_id, contact_id);
create unique index quotes_invoice on public.quotes (company_id, invoice_id) where invoice_id is not null;

create type public.repeat_kind as enum ('invoice', 'bill', 'journal');
create type public.repeat_unit as enum ('week', 'month', 'year');
create type public.repeat_status as enum ('active', 'paused', 'ended');
create table public.repeats (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  kind public.repeat_kind not null,
  name text not null check (length(name) between 1 and 120),
  contact_id uuid,
  details jsonb not null,
  total bigint not null,
  every int not null check (every between 1 and 52),
  unit public.repeat_unit not null,
  month_end boolean not null default false,
  first_date date not null,
  step int not null default 0 check (step >= 0),
  next_date date not null,
  last_date date,
  status public.repeat_status not null default 'active',
  reverse_next_month boolean not null default false,
  created_by uuid not null references public.profiles (id),
  updated_by uuid not null references public.profiles (id),
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, id),
  foreign key (company_id, contact_id) references public.contacts (company_id, id),
  check ((kind = 'journal') = (contact_id is null)), check (kind = 'journal' or not reverse_next_month), check (not month_end or unit <> 'week'), check (last_date is null or last_date >= first_date), check (next_date >= first_date)
);
comment on table public.repeats is 'Makes a draft on each date. It never posts anything: a person checks and approves every draft.';
comment on column public.repeats.step is 'How many dates have passed since first_date. Each date is counted from first_date, so 31 January goes to 28 February and then 31 March.';
create index repeats_due on public.repeats (company_id, next_date) where status = 'active'; create index repeats_contact on public.repeats (company_id, contact_id) where contact_id is not null;
create table public.repeat_runs (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  repeat_id uuid not null,
  run_date date not null,
  skipped boolean not null default false,
  document_id uuid,
  draft_id uuid,
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  unique (company_id, id), unique (repeat_id, run_date),
  foreign key (company_id, repeat_id) references public.repeats (company_id, id),
  foreign key (company_id, document_id) references public.documents (company_id, id) on delete set null (document_id),
  foreign key (company_id, draft_id) references public.journal_drafts (company_id, id) on delete set null (draft_id),
  check (num_nonnulls(document_id, draft_id) <= 1), check (not skipped or num_nonnulls(document_id, draft_id) = 0)
);
comment on table public.repeat_runs is 'One row for each date a repeating entry has dealt with. The unique key means a date can never be made twice.';
create index repeat_runs_document on public.repeat_runs (company_id, document_id) where document_id is not null; create index repeat_runs_draft on public.repeat_runs (company_id, draft_id) where draft_id is not null;

create table public.bank_rules (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  name text not null check (length(name) between 1 and 80),
  position int not null,
  bank_id uuid,
  direction smallint not null check (direction in (-1, 1)),
  match_how text not null check (match_how in ('contains', 'starts', 'is')),
  match_text text not null check (length(match_text) between 3 and 100),
  min_amount bigint check (min_amount between 1 and 99999999999),
  max_amount bigint check (max_amount between 1 and 99999999999),
  account_id uuid not null,
  vat_code text not null check (vat_code in ('standard', 'reduced', 'zero', 'exempt', 'outside')),
  description text check (length(description) <= 300),
  on_import boolean not null default false,
  is_active boolean not null default true,
  version int not null default 1,
  created_at timestamptz not null default now(),
  unique (company_id, id), unique (company_id, position) deferrable initially deferred,
  foreign key (company_id, bank_id) references public.accounts (company_id, id), foreign key (company_id, account_id) references public.accounts (company_id, id),
  check (min_amount is null or max_amount is null or min_amount <= max_amount)
);
comment on table public.bank_rules is 'Chooses an account for a bank line from its description. Rules are tried in order and the first that fits is used.';
create index bank_rules_account on public.bank_rules (company_id, account_id); create index bank_rules_bank on public.bank_rules (company_id, bank_id) where bank_id is not null;
alter table public.bank_matches add column rule_id uuid, add foreign key (company_id, rule_id) references public.bank_rules (company_id, id), add check (rule_id is null or kind = 'coded');
create index bank_matches_rule on public.bank_matches (company_id, rule_id) where rule_id is not null;

alter table public.journal_drafts add column reverse_on date, add check (reverse_on is null or (kind = 'manual' and reverse_on > journal_date));
comment on column public.journal_drafts.reverse_on is 'If set, posting the journal also posts its reversal on this date.';

do $$ declare t text; begin foreach t in array array['quotes', 'repeats', 'repeat_runs', 'bank_rules'] loop
  execute format('create trigger audit after insert or update or delete on public.%I for each row execute function private.audit_row()', t);
  execute format('alter table public.%I enable row level security', t); execute format('create policy read_mine on public.%I for select to authenticated using (company_id in (select private.my_company_ids()))', t);
  execute format('revoke all on public.%I from public, anon, authenticated, service_role', t); execute format('grant select on public.%I to authenticated', t); end loop; end $$;
