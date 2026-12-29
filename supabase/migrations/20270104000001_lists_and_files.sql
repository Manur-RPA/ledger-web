-- PHASE 6. Payment terms, payment methods, products and services, and attachments.
create table public.payment_terms (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  name text not null check (length(name) between 1 and 40),
  days int not null check (days between 0 and 365),
  is_default boolean not null default false,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, id), unique (company_id, days), check (is_active or not is_default)
);
create unique index payment_terms_default on public.payment_terms (company_id) where is_default;
comment on table public.payment_terms is 'Choices for the due date. A document keeps the due date itself, so changing a term never changes an old invoice.';
create table public.payment_methods (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  name text not null check (length(name) between 1 and 40),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company_id, id)
);
create unique index payment_methods_name on public.payment_methods (company_id, lower(name));
alter table public.payments add column method_id uuid, add foreign key (company_id, method_id) references public.payment_methods (company_id, id), add check (method_id is null or kind = 'payment');

create table public.items (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  name text not null check (length(name) between 1 and 120),
  code text check (length(code) <= 40),
  sales_description text check (length(sales_description) <= 300),
  sales_price bigint check (sales_price between 0 and 99999999999),
  sales_account_id uuid,
  sales_vat text check (sales_vat in ('standard', 'reduced', 'zero', 'exempt', 'outside')),
  purchase_description text check (length(purchase_description) <= 300),
  purchase_price bigint check (purchase_price between 0 and 99999999999),
  purchase_account_id uuid,
  purchase_vat text check (purchase_vat in ('standard', 'reduced', 'zero', 'exempt', 'outside')),
  is_active boolean not null default true,
  version int not null default 1,
  created_at timestamptz not null default now(),
  unique (company_id, id),
  foreign key (company_id, sales_account_id) references public.accounts (company_id, id), foreign key (company_id, purchase_account_id) references public.accounts (company_id, id)
);
create unique index items_name on public.items (company_id, lower(name));
create index items_sales_account on public.items (company_id, sales_account_id); create index items_purchase_account on public.items (company_id, purchase_account_id);
comment on table public.items is 'Products and services. They fill in a line on an invoice or bill. The line keeps its own copy, so changing an item never changes an old document. Prices are in pence.';

alter table public.companies add column payment_details text check (length(payment_details) <= 500);
comment on column public.companies.payment_details is 'How to pay, printed on invoices and statements.';

-- Files sit in Postgres, so they move and are backed up with the books. The content is in the private schema, where only read_attachment can reach it.
create type public.attachment_kind as enum ('document', 'payment', 'journal', 'contact', 'vat_return');
create table public.attachments (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  kind public.attachment_kind not null,
  record_id uuid not null,
  file_name text not null check (length(file_name) between 1 and 160),
  content_type text not null check (content_type in ('application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/csv', 'text/plain', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document')),
  size int not null check (size between 1 and 10485760),
  sha256 text not null,
  uploaded_by uuid not null references public.profiles (id),
  uploaded_at timestamptz not null default now(),
  removed_at timestamptz,
  removed_by uuid references public.profiles (id),
  unique (company_id, id), check ((removed_at is null) = (removed_by is null))
);
create index attachments_record on public.attachments (company_id, kind, record_id);
create unique index attachments_once on public.attachments (company_id, kind, record_id, sha256) where removed_at is null;
create table private.attachment_content (attachment_id uuid primary key references public.attachments (id), content bytea not null);
alter table private.attachment_content enable row level security;
alter table private.attachment_content alter column content set storage external; -- PDFs and photos are already compressed

create trigger audit after insert or update or delete on public.payment_terms for each row when (coalesce(current_setting('app.seeding', true), '') <> 'on') execute function private.audit_row();
create trigger audit after insert or update or delete on public.payment_methods for each row when (coalesce(current_setting('app.seeding', true), '') <> 'on') execute function private.audit_row();
create trigger audit after insert or update or delete on public.items for each row when (coalesce(current_setting('app.seeding', true), '') <> 'on') execute function private.audit_row();
create trigger audit after insert or update or delete on public.attachments for each row execute function private.audit_row();
create function private.guard_attachment() returns trigger language plpgsql set search_path = '' as $$
declare may text[] := array['removed_at', 'removed_by'];
begin
  if tg_op = 'UPDATE' and old.removed_at is null and new.removed_at is not null and to_jsonb(new) - may = to_jsonb(old) - may then return new; end if;
  raise exception using errcode = 'P0001', message = 'An attachment cannot be changed or deleted. Remove it instead.', detail = 'attachment_immutable';
end $$;
create trigger immutable before update or delete on public.attachments for each row execute function private.guard_attachment();

create function private.seed_lists(p_company uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('app.seeding', 'on', true);
  insert into public.payment_terms (company_id, name, days, is_default) values (p_company, 'Due on receipt', 0, false), (p_company, '7 days', 7, false), (p_company, '14 days', 14, false), (p_company, '15 days', 15, false), (p_company, '30 days', 30, true);
  insert into public.payment_methods (company_id, name) select p_company, x from unnest(array['Bank transfer (BACS)', 'Cheque', 'Cash', 'Card', 'Direct debit', 'Standing order']) x;
  perform set_config('app.seeding', '', true);
end $$;
create or replace function private.set_up_company() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform private.seed_accounts(new.id); perform private.add_bad_debts(new.id); perform private.seed_lists(new.id); return null; end $$;
do $$ begin perform private.seed_lists(id) from public.companies; end $$;
