-- Lists for the bank pages. All read-only and open to every member of the company.
create function api.list_bank_accounts(p_company uuid) returns table (id uuid, code text, name text, last4 text, is_active boolean, ledger bigint, waiting bigint, statement_date date, statement_balance bigint, reconciled_to date)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select a.id, a.code, a.name, a.bank_last4, a.is_active, coalesce((select sum(l.debit - l.credit) from public.journal_lines l where l.company_id = p_company and l.account_id = a.id and l.journal_date <= private.uk_today()), 0)::bigint,
      (select count(*) from public.bank_lines b where b.company_id = p_company and b.account_id = a.id and b.status = 'review'), i.last_date, i.closing_balance, private.reconciled_to(p_company, a.id)
    from public.accounts a left join lateral (select x.last_date, x.closing_balance from public.bank_imports x where x.company_id = p_company and x.account_id = a.id and x.removed_at is null order by x.last_date desc, x.created_at desc limit 1) i on true
    where a.company_id = p_company and a.is_bank order by a.code;
end $$;

-- suggest_kind says what one click would do. entry: the only free entry for that exact amount within 10 days.
-- document: the only unpaid invoice or bill for that exact amount. Two possibilities give no suggestion, so nothing is guessed.
create function api.list_bank_lines(p_company uuid, p_account uuid, p_status text default null, p_search text default null, p_offset int default 0, p_limit int default 50)
returns table (id uuid, line_date date, description text, amount bigint, status public.bank_line_status, possible_duplicate boolean, exclude_reason text, match_id uuid, match_kind public.bank_match_kind, suggest_kind text, suggest_id uuid, suggest_contact uuid, suggest_text text)
language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(nullif(btrim(coalesce(p_search, '')), ''));
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query with p as materialized (select b.* from public.bank_lines b where b.company_id = p_company and b.account_id = p_account and b.status <> 'removed' and (p_status is null or b.status::text = p_status or (p_status = 'duplicates' and b.possible_duplicate and b.status = 'review'))
      and (q is null or position(q in lower(b.description)) > 0 or private.money(abs(b.amount)) = q or replace(private.money(abs(b.amount)), ',', '') = q) order by b.line_date desc, b.import_id, b.row_no offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 200)),
    e as materialized (select * from private.bank_entries(p_company, p_account) x where x.match_id is null and not x.cancelled and exists (select 1 from p where p.status = 'review' and p.amount = x.amount)),
    o as materialized (select i.*, c.name from private.open_items(p_company, 'infinity') i join public.contacts c on c.id = i.contact_id where i.type in ('invoice', 'bill') and i.remaining > 0 and exists (select 1 from p where p.status = 'review' and abs(p.amount) = i.remaining))
    select p.id, p.line_date, p.description, p.amount, p.status, p.possible_duplicate, p.exclude_reason, m.id, m.kind,
      case when s.n = 1 then s.k when s.n is null and d.n = 1 then 'document' end, case when s.n = 1 then s.i when s.n is null and d.n = 1 then d.i end, case when s.n is null and d.n = 1 then d.c end, case when s.n = 1 then s.t when s.n is null and d.n = 1 then d.t end
    from p left join public.bank_match_lines x on x.line_id = p.id and x.active left join public.bank_matches m on m.id = x.match_id
      left join lateral (select count(*) n, min(e.kind) k, (array_agg(e.id))[1] i, min(e.description) t from e where p.status = 'review' and not p.possible_duplicate and e.amount = p.amount and (e.kind = 'item' or abs(e.entry_date - p.line_date) <= 10) having count(*) > 0) s on true
      left join lateral (select count(*) n, (array_agg(o.id))[1] i, (array_agg(o.contact_id))[1] c, min(o.number || ' ' || o.name) t from o where p.status = 'review' and not p.possible_duplicate and o.type = case when p.amount > 0 then 'invoice' else 'bill' end and o.remaining = abs(p.amount) having count(*) > 0) d on true
    order by p.line_date desc, p.import_id, p.row_no;
end $$;

-- Everything one line could be matched to, closest first.
create function api.list_bank_entries(p_company uuid, p_line uuid, p_limit int default 100) returns table (kind text, id uuid, entry_date date, amount bigint, description text, number bigint, cancelled boolean)
language plpgsql stable security definer set search_path = '' as $$
declare l public.bank_lines;
begin
  perform private.require_user(); perform private.can_read(p_company); select * into l from public.bank_lines where company_id = p_company and bank_lines.id = p_line; if l.id is null then perform private.fail('not_found', 'Bank line not found.'); end if;
  return query select e.kind, e.id, e.entry_date, e.amount, e.description, e.number, e.cancelled from private.bank_entries(p_company, l.account_id) e where e.match_id is null
    order by e.cancelled, e.amount <> l.amount, sign(e.amount) <> sign(l.amount), abs(e.entry_date - l.line_date), e.number limit least(greatest(coalesce(p_limit, 100), 1), 500);
end $$;
-- How the last line with the same words was coded, to fill in the form.
create function api.last_bank_coding(p_company uuid, p_line uuid) returns table (account_id uuid, vat_code text)
language plpgsql stable security definer set search_path = '' as $$
declare l public.bank_lines;
begin
  perform private.require_user(); perform private.can_read(p_company); select * into l from public.bank_lines where company_id = p_company and bank_lines.id = p_line; if l.id is null then perform private.fail('not_found', 'Bank line not found.'); end if;
  return query select g.account_id, coalesce(g.vat_code, 'outside') from (select m.created_journal_id j from public.bank_lines b join public.bank_match_lines x on x.line_id = b.id and x.active join public.bank_matches m on m.id = x.match_id and m.kind = 'coded'
      where b.company_id = p_company and sign(b.amount) = sign(l.amount) and private.bank_words(b.description) = private.bank_words(l.description) and private.bank_words(l.description) <> '' order by b.line_date desc, m.created_at desc limit 1) z
    join public.journal_lines g on g.company_id = p_company and g.journal_id = z.j join public.accounts a on a.company_id = p_company and a.id = g.account_id and not a.is_bank and a.is_active and a.system_key is distinct from 'vat_control' order by g.line_no limit 1;
end $$;
create function api.list_bank_match(p_company uuid, p_line uuid) returns table (part text, id uuid, entry_date date, description text, number bigint, amount bigint)
language plpgsql stable security definer set search_path = '' as $$
declare m uuid; a uuid;
begin
  perform private.require_user(); perform private.can_read(p_company); select x.match_id, x.account_id into m, a from public.bank_match_lines x where x.company_id = p_company and x.line_id = p_line and x.active;
  return query select 'line', b.id, b.line_date, b.description, null::bigint, b.amount from public.bank_match_lines x join public.bank_lines b on b.id = x.line_id where x.match_id = m
    union all select e.kind, e.id, e.entry_date, e.description, e.number, e.amount from private.bank_entries(p_company, a) e where e.match_id = m order by 1 desc, 3, 5;
end $$;

create function api.bank_position(p_company uuid, p_account uuid, p_date date) returns table (ledger bigint, cleared bigint, waiting bigint, waiting_count bigint, outstanding bigint, reconciled_to date, last_balance bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company); perform private.take_bank(p_company, p_account); if p_date is null then perform private.fail('invalid_input', 'Choose a date.'); end if;
  return query select p.ledger, p.cleared, p.waiting, p.waiting_count, coalesce((select sum(o.amount) from private.bank_outstanding(p_company, p_account, p_date) o), 0)::bigint, private.reconciled_to(p_company, p_account),
    (select r.statement_balance from public.bank_reconciliations r where r.company_id = p_company and r.account_id = p_account and r.undone_at is null order by r.statement_date desc limit 1) from private.bank_position(p_company, p_account, p_date) p;
end $$;
create function api.bank_outstanding(p_company uuid, p_account uuid, p_date date) returns table (kind text, id uuid, entry_date date, description text, number bigint, amount bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company); perform private.take_bank(p_company, p_account); if p_date is null then perform private.fail('invalid_input', 'Choose a date.'); end if;
  return query select o.kind, o.id, o.entry_date, o.description, o.number, o.amount from private.bank_outstanding(p_company, p_account, p_date) o order by o.entry_date, o.number, o.id;
end $$;
-- gap is true when a later statement doesn't start where the one before it ended, so one may be missing. Overlapping files aren't gaps.
create function api.list_bank_imports(p_company uuid, p_account uuid) returns table (id uuid, file_name text, line_count int, skipped int, first_date date, last_date date, opening_balance bigint, closing_balance bigint, balances_follow boolean, gap boolean, removed boolean, created_at timestamptz, created_by_name text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select i.id, i.file_name, i.line_count, i.skipped, i.first_date, i.last_date, i.opening_balance, i.closing_balance, i.balances_follow,
      i.removed_at is null and i.opening_balance <> lag(i.closing_balance) over w and i.first_date > lag(i.last_date) over w, i.removed_at is not null, i.created_at, coalesce(p.full_name, p.email)
    from public.bank_imports i join public.profiles p on p.id = i.created_by where i.company_id = p_company and i.account_id = p_account window w as (partition by i.removed_at is null order by i.first_date, i.created_at) order by i.created_at desc limit 200;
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
        when 'accounting_periods' then (select private.uk_date(x.start_date) || ' to ' || private.uk_date(x.end_date) from public.accounting_periods x where x.id::text = a.entity_id) end,
      a.old_values, a.new_values, a.reason
    from public.audit_log a left join public.profiles p on p.id = a.actor_id where a.company_id = p_company and (p_before is null or a.id < p_before) order by a.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

-- ---------- permissions ----------
alter table public.bank_imports enable row level security;
create policy read_mine on public.bank_imports for select to authenticated using (company_id in (select private.my_company_ids()));
alter table public.bank_lines enable row level security;
create policy read_mine on public.bank_lines for select to authenticated using (company_id in (select private.my_company_ids()));
alter table public.bank_opening_items enable row level security;
create policy read_mine on public.bank_opening_items for select to authenticated using (company_id in (select private.my_company_ids()));
alter table public.bank_matches enable row level security;
create policy read_mine on public.bank_matches for select to authenticated using (company_id in (select private.my_company_ids()));
alter table public.bank_match_lines enable row level security;
create policy read_mine on public.bank_match_lines for select to authenticated using (company_id in (select private.my_company_ids()));
alter table public.bank_match_entries enable row level security;
create policy read_mine on public.bank_match_entries for select to authenticated using (company_id in (select private.my_company_ids()));
alter table public.bank_reconciliations enable row level security;
create policy read_mine on public.bank_reconciliations for select to authenticated using (company_id in (select private.my_company_ids()));
revoke all on public.bank_imports, public.bank_lines, public.bank_opening_items, public.bank_matches, public.bank_match_lines, public.bank_match_entries, public.bank_reconciliations from public, anon, authenticated, service_role;
grant select on public.bank_imports, public.bank_lines, public.bank_opening_items, public.bank_matches, public.bank_match_lines, public.bank_match_entries, public.bank_reconciliations to authenticated;
revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant execute on function private.has_two_step(), private.my_company_ids(), private.my_owned_company_ids(), private.my_organisation_ids(), private.my_colleague_ids() to authenticated;
revoke all on all functions in schema api from public, anon, service_role;
grant execute on all functions in schema api to authenticated;
