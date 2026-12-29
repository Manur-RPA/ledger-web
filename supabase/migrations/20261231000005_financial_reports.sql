-- Reports. All read-only, worked out from journal lines each time, and open to every member of the company.
create function api.vat_return_figures(p_company uuid, p_return uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r public.vat_returns; f record;
begin
  perform private.require_user(); perform private.can_read(p_company); select * into r from public.vat_returns where company_id = p_company and id = p_return; if r.id is null then perform private.fail('not_found', 'VAT return not found.'); end if;
  select * into f from private.vat_figures(p_company, r.start_date, r.end_date);
  return jsonb_build_object('boxes', jsonb_build_array(f.box1, 0, f.box1, f.box4, abs(f.box1 - f.box4), (trunc(f.sales / 100.0) * 100)::bigint, (trunc(f.purchases / 100.0) * 100)::bigint, 0, 0), 'to_pay', f.box1 >= f.box4, 'corrected', f.corrected, 'error_limit', private.error_limit(f.sales), 'outside_sales', f.outside_sales,
    'unchanged', r.fingerprint is null or r.fingerprint = f.fingerprint, 'notes', case when r.status = 'approved' then '[]'::jsonb else coalesce((select jsonb_agg(to_jsonb(b)) from private.vat_blocks(p_company, r) b), '[]') end);
end $$;
-- The entries behind a return, with the box each one counts in.
create function api.vat_return_entries(p_company uuid, p_return uuid, p_box int default null, p_offset int default 0, p_limit int default 100)
returns table (total_rows bigint, tax_point date, journal_id uuid, journal_number bigint, description text, contact text, vat_name text, side text, net bigint, vat bigint, vat_box int, value_box int)
language plpgsql stable security definer set search_path = '' as $$
declare r public.vat_returns;
begin
  perform private.require_user(); perform private.can_read(p_company); select * into r from public.vat_returns where company_id = p_company and id = p_return; if r.id is null then perform private.fail('not_found', 'VAT return not found.'); end if;
  return query with e as (
      select l.tax_point tp, j.id jid, j.number jn, j.description || case when coalesce(l.description, '') in ('', j.description) then '' else ': ' || l.description end ds, c.name ct, coalesce(v.name, l.vat_code) vn, l.vat_side::text sd, l.vat_net nt, l.vat_amount vt, case l.vat_side when 'sales' then 1 else 4 end b1, case when l.vat_code = 'outside' then null when l.vat_side = 'sales' then 6 else 7 end b2, l.line_no ln
        from public.journal_lines l join public.journals j on j.company_id = l.company_id and j.id = l.journal_id left join public.contacts c on c.company_id = l.company_id and c.id = l.contact_id left join private.vat_codes v on v.code = l.vat_code and l.tax_point between v.valid_from and coalesce(v.valid_to, 'infinity')
        where l.company_id = p_company and l.vat_code is not null and l.tax_point between r.start_date and r.end_date
      union all select a.tax_date, a.journal_id, j.number, 'Adjustment: ' || a.reason, null, 'Adjustment', case when a.box in (1, 6) then 'sales' else 'purchases' end, case when a.box in (6, 7) then a.amount else 0 end, case when a.box in (1, 4) then a.amount else 0 end, case when a.box in (1, 4) then a.box end, case when a.box in (6, 7) then a.box end, 0
        from public.vat_adjustments a left join public.journals j on j.company_id = a.company_id and j.id = a.journal_id where a.company_id = p_company and a.undone_at is null and a.tax_date between r.start_date and r.end_date)
    select count(*) over (), e.tp, e.jid, e.jn, e.ds, e.ct, e.vn, e.sd, e.nt, e.vt, e.b1, e.b2 from e where p_box is null or (p_box in (1, 4) and e.b1 = p_box and e.vt <> 0) or (p_box in (6, 7) and e.b2 = p_box) or (p_box = 0 and e.b2 is null and e.vn <> 'Adjustment')
    order by e.tp, e.jn nulls last, e.ln offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 100), 1), 5000);
end $$;
create function api.vat_old_debts(p_company uuid, p_date date) returns table (kind public.vat_adjustment_kind, document_id uuid, number text, contact text, relevant_date date, unpaid bigint, vat bigint, due bigint)
language plpgsql stable security definer set search_path = '' as $$
begin perform private.require_user(); perform private.can_read(p_company); return query select o.kind, o.document_id, o.number, o.contact, o.relevant_date, o.unpaid, o.vat, o.due from private.vat_old_debts(p_company, coalesce(p_date, private.uk_today())) o where o.due <> 0 order by o.kind, o.relevant_date, o.number; end $$;
-- What makes up the VAT control account. Positive is owed to HMRC. The parts always add up to the ledger.
create function api.vat_account(p_company uuid) returns table (part text, id uuid, label text, amount bigint)
language plpgsql stable security definer set search_path = '' as $$
declare closed date := private.vat_closed_to(p_company); vc uuid := private.system_account(p_company, 'vat_control');
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query with d as (select l.tax_point tp, sum(case l.vat_side when 'sales' then l.vat_amount else -l.vat_amount end)::bigint a from public.journal_lines l where l.company_id = p_company and l.vat_code is not null group by 1),
      x as (select a.tax_date tp, sum(case a.box when 1 then a.amount else -a.amount end)::bigint a from public.vat_adjustments a where a.company_id = p_company and a.journal_id is not null and a.undone_at is null group by 1), v as (select tp, a from d union all select tp, a from x),
      led as (select coalesce(sum(l.credit - l.debit), 0)::bigint a from public.journal_lines l where l.company_id = p_company and l.account_id = vc)
    select 'return', r.id, 'Return to ' || private.uk_date(r.end_date), coalesce((select sum(v.a) from v where v.tp between r.start_date and r.end_date), 0)::bigint from public.vat_returns r where r.company_id = p_company and r.status = 'approved'
    union all select 'before', null, 'Before the first return here', coalesce(sum(v.a), 0)::bigint from v where v.tp < (select min(r.start_date) from public.vat_returns r where r.company_id = p_company) having coalesce(sum(v.a), 0) <> 0
    union all select 'open', null, 'Not on an approved return yet', coalesce(sum(v.a), 0)::bigint from v where (closed is null or v.tp > closed) and v.tp >= coalesce((select min(r.start_date) from public.vat_returns r where r.company_id = p_company), '-infinity')
    union all select 'other', null, 'Payments, refunds, opening balance and journals', (led.a - coalesce((select sum(v.a) from v), 0))::bigint from led
    union all select 'ledger', null, 'VAT control account', led.a from led;
end $$;

-- ---------- financial statements ----------
create function private.report_section(p jsonb) returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_build_object('rows', coalesce(p, '[]'), 'total', coalesce((select sum((x ->> 'amount')::bigint) from jsonb_array_elements(p) x), 0), 'compare', coalesce((select sum((x ->> 'compare')::bigint) from jsonb_array_elements(p) x), 0));
$$;
-- p_from2 and p_to2 are an optional second period to compare with.
create function api.profit_and_loss(p_company uuid, p_from date, p_to date, p_from2 date default null, p_to2 date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare s jsonb;
begin
  perform private.require_user(); perform private.can_read(p_company); if p_from is null or p_to is null or p_from > p_to or p_from2 > p_to2 or (p_from2 is null) <> (p_to2 is null) then perform private.fail('invalid_input', 'Choose a start date that is not after the end date.'); end if;
  with b as (select a.id, a.code, a.name, a.subtype, case a.type when 'income' then -1 else 1 end * coalesce(sum(l.debit - l.credit) filter (where l.journal_date between p_from and p_to), 0)::bigint amount, case a.type when 'income' then -1 else 1 end * coalesce(sum(l.debit - l.credit) filter (where l.journal_date between p_from2 and p_to2), 0)::bigint compare
      from public.accounts a join public.journal_lines l on l.company_id = a.company_id and l.account_id = a.id where a.company_id = p_company and a.type in ('income', 'expense') group by a.id),
    g as (select subtype::text k, jsonb_agg(jsonb_build_object('id', id, 'code', code, 'name', name, 'amount', amount, 'compare', compare) order by code) r from b where amount <> 0 or compare <> 0 group by 1)
  select jsonb_object_agg(k, private.report_section((select r from g where g.k = x.k))) into s from unnest(array['income', 'cost_of_sales', 'other_income', 'operating_expense', 'other_expense']) x(k);
  return s || (select jsonb_build_object('headline', jsonb_object_agg(case c when 'total' then 'now' else 'before' end, jsonb_build_object('gross', g, 'profit', g + (s #>> array['other_income', c])::bigint - (s #>> array['operating_expense', c])::bigint - (s #>> array['other_expense', c])::bigint))) from (select c, (s #>> array['income', c])::bigint - (s #>> array['cost_of_sales', c])::bigint g from unnest(array['total', 'compare']) c) z);
end $$;
create function api.balance_sheet(p_company uuid, p_date date, p_date2 date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare s jsonb;
begin
  perform private.require_user(); perform private.can_read(p_company); if p_date is null then perform private.fail('invalid_input', 'Choose a date.'); end if;
  with one as (select * from private.balances(p_company, p_date + 1, p_date)), two as (select * from private.balances(p_company, p_date2 + 1, p_date2) where p_date2 is not null),
    b as (select a.*, case when a.type = 'asset' then 1 else -1 end * coalesce(one.balance, 0) amount, case when a.type = 'asset' then 1 else -1 end * coalesce(two.balance, 0) compare from public.accounts a left join one on one.account_id = a.id left join two on two.account_id = a.id where a.company_id = p_company),
    n as (select id, code, name, subtype::text k, amount, compare from b where type in ('asset', 'liability', 'equity') union all select null, '', 'Profit for the year so far', 'equity', coalesce(sum(case type when 'income' then amount else amount end), 0), coalesce(sum(compare), 0) from b where type in ('income', 'expense')),
    g as (select k, jsonb_agg(jsonb_build_object('id', id, 'code', code, 'name', name, 'amount', amount::bigint, 'compare', compare::bigint) order by code = '', code) r from n where amount <> 0 or compare <> 0 group by 1)
  select jsonb_object_agg(k, private.report_section((select r from g where g.k = x.k))) into s from unnest(array['fixed_asset', 'current_asset', 'current_liability', 'long_term_liability', 'equity']) x(k);
  return s || (select jsonb_build_object('headline', jsonb_object_agg(case c when 'total' then 'now' else 'before' end, jsonb_build_object('net_current', a - l, 'net_assets', f + a - l - t, 'balanced', f + a - l - t = e))) from (select c, (s #>> array['fixed_asset', c])::bigint f, (s #>> array['current_asset', c])::bigint a, (s #>> array['current_liability', c])::bigint l, (s #>> array['long_term_liability', c])::bigint t, (s #>> array['equity', c])::bigint e from unnest(array['total', 'compare']) c) z);
end $$;

-- What one customer or supplier was charged and paid, from the ledger. Moving money between advances and trade accounts changes nothing owed, so it is left out.
-- Positive is owed to the company by a customer, or by the company to a supplier.
create function api.contact_statement(p_company uuid, p_contact uuid, p_side public.trade_side, p_from date, p_to date) returns table (row_no bigint, entry_date date, journal_id uuid, description text, reference text, charge bigint, payment bigint, balance bigint)
language plpgsql stable security definer set search_path = '' as $$
declare sg int := private.sign_of(p_side); op bigint; ids uuid[] := array[private.trade_account(p_company, p_side), private.advance_account(p_company, p_side)];
begin
  perform private.require_user(); perform private.can_read(p_company); if p_from is null or p_to is null or p_from > p_to then perform private.fail('invalid_input', 'Choose a start date that is not after the end date.'); end if;
  if not exists (select 1 from public.contacts where company_id = p_company and id = p_contact) then perform private.fail('not_found', 'Contact not found.'); end if;
  select coalesce(sg * sum(l.debit - l.credit), 0) into op from public.journal_lines l where l.company_id = p_company and l.contact_id = p_contact and l.account_id = any (ids) and l.journal_date < p_from;
  return query with m as (select l.journal_id j, l.journal_date d, (sg * sum(l.debit - l.credit))::bigint a from public.journal_lines l where l.company_id = p_company and l.contact_id = p_contact and l.account_id = any (ids) and l.journal_date between p_from and p_to group by 1, 2 having sum(l.debit - l.credit) <> 0),
      r as (select m.*, j.number n, case when o.id is not null then 'Cancelled: ' || o.description else j.description end t, coalesce(dc.reference, py.reference) rf from m join public.journals j on j.company_id = p_company and j.id = m.j left join public.journals o on o.company_id = p_company and o.id = j.reverses_id left join public.documents dc on dc.company_id = p_company and dc.id = j.source_id left join public.payments py on py.company_id = p_company and py.id = j.source_id)
    select 0::bigint, p_from, null::uuid, 'Balance brought forward'::text, null::text, 0::bigint, 0::bigint, op
    union all select row_number() over (order by r.d, r.n), r.d, r.j, r.t, r.rf, greatest(r.a, 0), greatest(-r.a, 0), (op + sum(r.a) over (order by r.d, r.n))::bigint from r order by 1;
end $$;
create function api.unused_credits(p_company uuid, p_date date) returns table (kind text, id uuid, side public.trade_side, type text, number text, contact_id uuid, contact text, item_date date, total bigint, remaining bigint)
language plpgsql stable security definer set search_path = '' as $$
begin perform private.require_user(); perform private.can_read(p_company); if p_date is null then perform private.fail('invalid_input', 'Choose a date.'); end if;
  return query select o.kind, o.id, o.side, o.type, o.number, o.contact_id, c.name, o.item_date, o.total, o.remaining from private.open_items(p_company, p_date) o join public.contacts c on c.id = o.contact_id where o.type in ('payment', 'sales_credit', 'supplier_credit') and o.remaining > 0 order by o.side, o.item_date, o.number; end $$;

-- Every journal line in a range, for a full copy of the books.
create function api.export_lines(p_company uuid, p_from date, p_to date, p_after bigint default 0, p_limit int default 5000) returns table (journal_number bigint, line_no int, journal_date date, source public.journal_source, description text, account_code text, account_name text, contact text, note text, debit bigint, credit bigint, tax_point date, vat_code text, vat_net bigint, vat_amount bigint)
language plpgsql stable security definer set search_path = '' as $$
begin perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant');
  return query select j.number, l.line_no, j.journal_date, j.source_type, j.description, a.code, a.name, c.name, l.description, l.debit, l.credit, l.tax_point, l.vat_code, l.vat_net, l.vat_amount
    from (select * from public.journals x where x.company_id = p_company and x.journal_date between p_from and p_to and x.number > coalesce(p_after, 0) order by x.number limit least(greatest(coalesce(p_limit, 5000), 1), 5000)) j join public.journal_lines l on l.company_id = p_company and l.journal_id = j.id join public.accounts a on a.id = l.account_id left join public.contacts c on c.id = l.contact_id order by j.number, l.line_no; end $$;

-- Things that must always be true. If one fails, the books can't be relied on.
create function api.check_books(p_company uuid) returns table (name text, passed boolean, detail text)
language plpgsql stable security definer set search_path = '' as $$
declare far date := (select greatest(coalesce(max(journal_date), private.uk_today()), private.uk_today()) from public.journals where company_id = p_company); n bigint; m bigint; bs jsonb;
begin
  perform private.require_user(); perform private.can_read(p_company);
  select count(*), count(*) filter (where d <> c or k < 2) into n, m from (select sum(debit) d, sum(credit) c, count(*) k from public.journal_lines where company_id = p_company group by journal_id) x; return query select 'Every journal balances', m = 0, 'Journals checked: ' || n;
  select coalesce(sum(debit), 0), coalesce(sum(credit), 0) into n, m from api.trial_balance(p_company, far); return query select 'The trial balance agrees', n = m, format('Debits £%s, credits £%s', private.money(n), private.money(m));
  bs := api.balance_sheet(p_company, far); return query select 'The balance sheet balances', (bs #>> '{headline,now,balanced}')::boolean, format('Net assets %s', private.signed_money((bs #>> '{headline,now,net_assets}')::numeric));
  return query select x.name || ' agrees with its documents', x.difference = 0, format('Ledger %s, documents %s', private.signed_money(x.ledger), private.signed_money(x.documents)) from api.control_check(p_company, far) x;
  select count(*), count(*) filter (where o.remaining < 0) into n, m from private.open_items(p_company, 'infinity') o; return query select 'Nothing is paid or used more than once', m = 0, 'Invoices, bills, credits and payments checked: ' || n;
  select sum(v.amount) filter (where part <> 'ledger') - sum(v.amount) filter (where part = 'ledger') into n from api.vat_account(p_company) v; return query select 'The VAT account is explained', n = 0, 'Returns, open VAT and payments add up to the ledger';
  select count(*), count(*) filter (where f.fingerprint <> r.fingerprint or f.box1 <> r.box1 or f.box4 <> r.box4) into n, m from public.vat_returns r cross join lateral private.vat_figures(p_company, r.start_date, r.end_date) f where r.company_id = p_company and r.status = 'approved'; return query select 'Approved VAT returns are unchanged', m = 0, 'Returns checked: ' || n;
  select count(*), count(*) filter (where p.cleared <> r.statement_balance) into n, m from public.bank_reconciliations r cross join lateral private.bank_position(p_company, r.account_id, r.statement_date) p where r.company_id = p_company and r.undone_at is null; return query select 'Finished bank reconciliations still agree', m = 0, 'Reconciliations checked: ' || n;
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
        when 'bank_imports' then (select x.file_name || ', ' || b.name from public.bank_imports x join public.accounts b on b.id = x.account_id where x.id::text = a.entity_id)
        when 'bank_lines' then (select private.uk_date(x.line_date) || ' ' || x.description from public.bank_lines x where x.id::text = a.entity_id)
        when 'bank_matches' then (select b.name || ' ' || string_agg(l.description, ', ') from public.bank_matches x join public.accounts b on b.id = x.account_id join public.bank_match_lines y on y.match_id = x.id join public.bank_lines l on l.id = y.line_id where x.id::text = a.entity_id group by b.name)
        when 'bank_reconciliations' then (select b.name || ' to ' || private.uk_date(x.statement_date) from public.bank_reconciliations x join public.accounts b on b.id = x.account_id where x.id::text = a.entity_id)
        when 'bank_opening_items' then coalesce(a.new_values ->> 'description', a.old_values ->> 'description')
        when 'vat_returns' then (select private.uk_date(x.start_date) || ' to ' || private.uk_date(x.end_date) from public.vat_returns x where x.id::text = a.entity_id)
        when 'vat_adjustments' then coalesce(a.new_values ->> 'reason', (select x.reason from public.vat_adjustments x where x.id::text = a.entity_id))
        when 'accounting_periods' then (select private.uk_date(x.start_date) || ' to ' || private.uk_date(x.end_date) from public.accounting_periods x where x.id::text = a.entity_id) end,
      a.old_values, a.new_values, a.reason
    from public.audit_log a left join public.profiles p on p.id = a.actor_id where a.company_id = p_company and (p_before is null or a.id < p_before) order by a.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

-- ---------- permissions ----------
alter table public.vat_returns enable row level security; alter table public.vat_adjustments enable row level security;
create policy read_mine on public.vat_returns for select to authenticated using (company_id in (select private.my_company_ids()));
create policy read_mine on public.vat_adjustments for select to authenticated using (company_id in (select private.my_company_ids()));
revoke all on public.vat_returns, public.vat_adjustments from public, anon, authenticated, service_role;
grant select on public.vat_returns, public.vat_adjustments to authenticated;
revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant execute on function private.has_two_step(), private.my_company_ids(), private.my_owned_company_ids(), private.my_organisation_ids(), private.my_colleague_ids() to authenticated;
revoke all on all functions in schema api from public, anon, service_role;
grant execute on all functions in schema api to authenticated;
