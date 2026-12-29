-- Lists and reports. All read-only and open to every member of the company.
create function private.uk_today() returns date language sql stable set search_path = '' as $$ select (now() at time zone 'Europe/London')::date $$;
create function private.can_read(p_company uuid) returns void language plpgsql stable security definer set search_path = '' as $$
begin perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper', 'readonly'); end $$;

create function api.list_vat_codes(p_company uuid, p_date date) returns table (code text, name text, rate_bp int)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select v.code, v.name, v.rate_bp from private.vat_codes v where coalesce(p_date, private.uk_today()) between v.valid_from and coalesce(v.valid_to, 'infinity') and (v.code = 'outside' or (select vat_registered from public.companies where id = p_company)) order by v.sort;
end $$;

-- owed is what the contact owes, or what the company owes them, less unused credits and advances.
create function api.list_contacts(p_company uuid, p_side public.trade_side, p_search text default null, p_offset int default 0, p_limit int default 50) returns table (id uuid, name text, email text, phone text, is_active boolean, owed bigint, overdue bigint)
language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(nullif(btrim(coalesce(p_search, '')), ''));
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query with o as (select i.contact_id c, sum(case when i.type in ('invoice', 'bill') then i.remaining else -i.remaining end)::bigint s, coalesce(sum(i.remaining) filter (where i.type in ('invoice', 'bill') and i.due_date < private.uk_today()), 0)::bigint od from private.open_items(p_company, 'infinity') i where i.side = p_side group by 1)
    select c.id, c.name, c.email, c.phone, c.is_active, coalesce(o.s, 0), coalesce(o.od, 0) from public.contacts c left join o on o.c = c.id
    where c.company_id = p_company and case p_side when 'sales' then c.is_customer else c.is_supplier end and (q is null or position(q in lower(c.name || ' ' || coalesce(c.email, ''))) > 0) order by lower(c.name), c.id offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 500);
end $$;

-- state: draft, submitted, rejected, void, unpaid, part_paid, overdue, paid, unused, part_used, used.
create function api.list_documents(p_company uuid, p_type public.document_type default null, p_state text default null, p_contact uuid default null, p_search text default null, p_offset int default 0, p_limit int default 50)
returns table (id uuid, type public.document_type, number text, doc_date date, due_date date, contact_id uuid, contact_name text, reference text, total bigint, remaining bigint, state text)
language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(nullif(btrim(coalesce(p_search, '')), ''));
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query with r as (select d.id, d.type, d.number, d.doc_date, d.due_date, d.contact_id, c.name contact_name, d.reference, d.total, coalesce(o.remaining, 0) remaining, d.created_at,
      case when d.status <> 'approved' then d.status::text when d.type = 'expense' then 'paid' when d.type in ('invoice', 'bill') then case when o.remaining = 0 then 'paid' when d.due_date < private.uk_today() then 'overdue' when o.remaining < d.total then 'part_paid' else 'unpaid' end
        else case when o.remaining = 0 then 'used' when o.remaining < d.total then 'part_used' else 'unused' end end state
      from public.documents d left join public.contacts c on c.company_id = d.company_id and c.id = d.contact_id left join private.open_items(p_company, 'infinity') o on o.id = d.id where d.company_id = p_company and (p_type is null or d.type = p_type) and (p_contact is null or d.contact_id = p_contact))
    select r.id, r.type, r.number, r.doc_date, r.due_date, r.contact_id, r.contact_name, r.reference, r.total, r.remaining, r.state from r
    where (p_state is null or r.state = p_state or (p_state = 'open' and r.remaining > 0 and r.state <> 'void')) and (q is null or position(q in lower(concat_ws(' ', r.number, r.contact_name, r.reference))) > 0 or private.money(r.total) = q or replace(private.money(r.total), ',', '') = q)
    order by r.doc_date desc, r.created_at desc, r.id offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

create function api.list_payments(p_company uuid, p_side public.trade_side default null, p_contact uuid default null, p_search text default null, p_offset int default 0, p_limit int default 50)
returns table (id uuid, kind public.payment_kind, side public.trade_side, number text, payment_date date, contact_id uuid, contact_name text, reference text, amount bigint, remaining bigint, reversed_on date)
language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(nullif(btrim(coalesce(p_search, '')), ''));
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select p.id, p.kind, p.side, p.number, p.payment_date, p.contact_id, c.name, p.reference, p.amount, coalesce(o.remaining, 0), p.reversed_on
    from public.payments p join public.contacts c on c.company_id = p.company_id and c.id = p.contact_id left join private.open_items(p_company, 'infinity') o on o.id = p.id
    where p.company_id = p_company and (p_side is null or p.side = p_side) and (p_contact is null or p.contact_id = p_contact) and (q is null or position(q in lower(concat_ws(' ', p.number, c.name, p.reference))) > 0 or private.money(p.amount) = q or replace(private.money(p.amount), ',', '') = q)
    order by p.payment_date desc, p.created_at desc, p.id offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

create function api.list_open_items(p_company uuid, p_contact uuid) returns table (kind text, id uuid, side public.trade_side, type text, number text, reference text, item_date date, due_date date, total bigint, remaining bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select o.kind, o.id, o.side, o.type, o.number, o.reference, o.item_date, o.due_date, o.total, o.remaining from private.open_items(p_company, 'infinity') o where o.contact_id = p_contact and o.remaining > 0 order by o.due_date, o.number;
end $$;

-- Everything that settles, or is settled by, one document or payment.
create function api.list_allocations(p_company uuid, p_item uuid) returns table (id uuid, amount bigint, allocated_on date, removed_on date, other_kind text, other_type text, other_id uuid, other_number text, can_remove boolean)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select a.id, a.amount, a.allocated_on, a.removed_on, case when d.id is not null then 'document' else 'payment' end, coalesce(d.type::text, p.kind::text), coalesce(d.id, p.id), coalesce(d.number, p.number), a.removed_on is null and a.to_document_id is not null and coalesce((select x.kind from public.payments x where x.id = a.from_payment_id), 'payment') = 'payment'
    from public.allocations a
    left join public.documents d on d.company_id = a.company_id and d.id = case when p_item in (a.from_payment_id, a.from_document_id) then a.to_document_id else a.from_document_id end
    left join public.payments p on p.company_id = a.company_id and p.id = case when p_item in (a.from_payment_id, a.from_document_id) then a.to_payment_id else a.from_payment_id end
    where a.company_id = p_company and p_item in (a.from_payment_id, a.from_document_id, a.to_document_id, a.to_payment_id) order by a.created_at, a.id;
end $$;

-- By how late each unpaid item was on the date chosen. Unused credits and advances are shown separately and taken off the total.
create function api.aged_balances(p_company uuid, p_side public.trade_side, p_date date) returns table (contact_id uuid, name text, not_due bigint, days_30 bigint, days_60 bigint, days_90 bigint, older bigint, credits bigint, total bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company); if p_date is null or p_side is null then perform private.fail('invalid_input', 'Choose a date.'); end if;
  return query with o as (select i.contact_id c, i.type in ('invoice', 'bill') owed, p_date - i.due_date late, i.remaining r from private.open_items(p_company, p_date) i where i.side = p_side and i.remaining <> 0)
    select c.id, c.name, coalesce(sum(r) filter (where owed and late <= 0), 0)::bigint, coalesce(sum(r) filter (where owed and late between 1 and 30), 0)::bigint, coalesce(sum(r) filter (where owed and late between 31 and 60), 0)::bigint, coalesce(sum(r) filter (where owed and late between 61 and 90), 0)::bigint, coalesce(sum(r) filter (where owed and late > 90), 0)::bigint,
      coalesce(sum(r) filter (where not owed), 0)::bigint, sum(case when owed then r else -r end)::bigint from o join public.contacts c on c.id = o.c group by c.id order by lower(c.name), c.id;
end $$;

-- Proves that the documents and the ledger agree. difference must always be zero.
create function api.control_check(p_company uuid, p_date date) returns table (account text, code text, name text, ledger bigint, documents bigint, difference bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query with o as (select * from private.open_items(p_company, p_date)),
    want as (select 'trade_debtors' k, coalesce(sum(case type when 'invoice' then remaining when 'sales_credit' then -remaining end), 0) v from o where side = 'sales' union all select 'trade_creditors', coalesce(sum(case type when 'bill' then -remaining when 'supplier_credit' then remaining end), 0) from o where side = 'purchases'
      union all select 'customer_advances', coalesce(sum(-remaining) filter (where type = 'payment'), 0) from o where side = 'sales' union all select 'supplier_prepayments', coalesce(sum(remaining) filter (where type = 'payment'), 0) from o where side = 'purchases')
    select a.system_key, a.code, a.name, l.v, w.v::bigint, (l.v - w.v)::bigint from want w join public.accounts a on a.company_id = p_company and a.system_key = w.k
      cross join lateral (select coalesce(sum(x.debit - x.credit), 0)::bigint v from public.journal_lines x where x.company_id = p_company and x.account_id = a.id and x.journal_date <= p_date) l order by a.code;
end $$;

-- The totals from the old system against the items entered so far.
create function api.opening_progress(p_company uuid) returns table (account text, name text, expected bigint, entered bigint, difference bigint)
language plpgsql stable security definer set search_path = '' as $$
declare b public.opening_balances;
begin
  perform private.require_user(); perform private.can_read(p_company);
  select o.* into b from public.opening_balances o join public.journals j on j.company_id = o.company_id and j.id = o.journal_id where o.company_id = p_company and not exists (select 1 from public.journals r where r.company_id = p_company and r.reverses_id = j.id);
  if b.id is null then return; end if;
  return query with e as (select v.* from (values ('trade_debtors', b.trade_debtors), ('trade_creditors', b.trade_creditors), ('customer_advances', b.customer_advances), ('supplier_prepayments', b.supplier_prepayments)) v(k, x))
    select e.k, a.name, e.x, g.v, e.x - g.v from e join public.accounts a on a.company_id = p_company and a.system_key = e.k
      cross join lateral (select coalesce(sum(l.debit - l.credit), 0)::bigint v from public.journal_lines l join public.journals j on j.company_id = l.company_id and j.id = l.journal_id where l.company_id = p_company and l.account_id = a.id and j.source_type = 'opening_item') g order by a.code;
end $$;

create function api.list_document_history(p_document uuid) returns table (id bigint, occurred_at timestamptz, actor_name text, action text, status text, reason text)
language plpgsql stable security definer set search_path = '' as $$
declare c uuid;
begin
  perform private.require_user(); select d.company_id into c from public.documents d where d.id = p_document;
  if c is null or private.company_role(c) is null then perform private.fail('not_found', 'Document not found.'); end if;
  return query select a.id, a.occurred_at, coalesce(p.full_name, p.email, 'System'), a.action, a.new_values ->> 'status', a.reason from public.audit_log a left join public.profiles p on p.id = a.actor_id
    where a.company_id = c and a.entity = 'documents' and a.entity_id = p_document::text and (a.old_values is null or a.new_values ? 'status' or a.new_values ? 'lines') order by a.id;
end $$;

create or replace function api.list_audit_events(p_company uuid, p_before bigint default null, p_limit int default 50)
returns table (id bigint, occurred_at timestamptz, actor_id uuid, actor_name text, action text, entity text, entity_id text, subject text, old_values jsonb, new_values jsonb, reason text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant');
  return query
    select a.id, a.occurred_at, a.actor_id, coalesce(p.full_name, p.email, 'System'), a.action, a.entity, a.entity_id,
      case a.entity when 'company_members' then (select coalesce(s.full_name, s.email) from public.profiles s where s.id::text = a.entity_id)
        when 'invitations' then coalesce(a.new_values ->> 'email', (select i.email from public.invitations i where i.id::text = a.entity_id))
        when 'accounts' then coalesce((select x.code || ' ' || x.name from public.accounts x where x.id::text = a.entity_id), (a.old_values ->> 'code') || ' ' || (a.old_values ->> 'name'))
        when 'journals' then 'Journal ' || (a.new_values ->> 'number') || ': ' || (a.new_values ->> 'description')
        when 'journal_drafts' then coalesce(a.new_values ->> 'description', (select x.description from public.journal_drafts x where x.id::text = a.entity_id), a.old_values ->> 'description')
        when 'contacts' then coalesce(a.new_values ->> 'name', (select x.name from public.contacts x where x.id::text = a.entity_id), a.old_values ->> 'name')
        when 'documents' then (select private.document_name(x.type) || coalesce(' ' || x.number, '') || coalesce(' ' || c.name, '') from public.documents x left join public.contacts c on c.id = x.contact_id where x.id::text = a.entity_id)
        when 'payments' then (select x.number || ' ' || c.name from public.payments x join public.contacts c on c.id = x.contact_id where x.id::text = a.entity_id)
        when 'allocations' then (select coalesce(p1.number, d1.number) || ' to ' || coalesce(d2.number, p2.number) from public.allocations x left join public.payments p1 on p1.id = x.from_payment_id left join public.documents d1 on d1.id = x.from_document_id left join public.documents d2 on d2.id = x.to_document_id left join public.payments p2 on p2.id = x.to_payment_id where x.id::text = a.entity_id)
        when 'accounting_periods' then (select private.uk_date(x.start_date) || ' to ' || private.uk_date(x.end_date) from public.accounting_periods x where x.id::text = a.entity_id) end,
      a.old_values, a.new_values, a.reason
    from public.audit_log a left join public.profiles p on p.id = a.actor_id where a.company_id = p_company and (p_before is null or a.id < p_before) order by a.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

-- ---------- permissions ----------
alter table public.contacts enable row level security; alter table public.documents enable row level security; alter table public.payments enable row level security; alter table public.allocations enable row level security; alter table private.vat_codes enable row level security;
create policy read_mine on public.contacts for select to authenticated using (company_id in (select private.my_company_ids()));
create policy read_mine on public.documents for select to authenticated using (company_id in (select private.my_company_ids()));
create policy read_mine on public.payments for select to authenticated using (company_id in (select private.my_company_ids()));
create policy read_mine on public.allocations for select to authenticated using (company_id in (select private.my_company_ids()));
revoke all on public.contacts, public.documents, public.payments, public.allocations, private.vat_codes from public, anon, authenticated, service_role;
grant select on public.contacts, public.documents, public.payments, public.allocations to authenticated;
revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant execute on function private.has_two_step(), private.my_company_ids(), private.my_owned_company_ids(), private.my_organisation_ids(), private.my_colleague_ids() to authenticated;
revoke all on all functions in schema api from public, anon, service_role;
grant execute on all functions in schema api to authenticated;
