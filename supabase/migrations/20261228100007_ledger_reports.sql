-- Reports, worked out from journal lines every time.
-- Year end needs no journal: income and expenses count from the start of the financial year, and everything earlier shows in retained earnings.

-- Each account's balance (debit positive) from entries before p_before, seen from the financial year that contains p_as_of.
create function private.balances(p_company uuid, p_before date, p_as_of date) returns table (account_id uuid, balance bigint)
language sql stable security definer set search_path = '' as $$
  with y as (select private.financial_year_start(p_company, p_as_of) d),
  s as (select a.id, a.system_key, a.type in ('income', 'expense') pl, coalesce(sum(l.debit - l.credit), 0) total, coalesce(sum(l.debit - l.credit) filter (where l.journal_date >= (select d from y)), 0) this_year
        from public.accounts a left join public.journal_lines l on l.company_id = a.company_id and l.account_id = a.id and l.journal_date < p_before where a.company_id = p_company group by a.id)
  select s.id, (case when s.pl then s.this_year when s.system_key = 'retained_earnings' then s.total + (select coalesce(sum(x.total - x.this_year), 0) from s x where x.pl) else s.total end)::bigint from s;
$$;

create function api.trial_balance(p_company uuid, p_to date) returns table (account_id uuid, code text, name text, type public.account_type, subtype public.account_subtype, debit bigint, credit bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper', 'readonly');
  if p_to is null then perform private.fail('invalid_input', 'Choose a date.'); end if;
  return query select a.id, a.code, a.name, a.type, a.subtype, greatest(b.balance, 0), greatest(-b.balance, 0) from private.balances(p_company, p_to + 1, p_to) b join public.accounts a on a.id = b.account_id where b.balance <> 0 order by a.code;
end $$;

-- year_end is what moved between income, expenses and retained earnings when a financial year ended inside the range.
create function api.general_ledger(p_company uuid, p_from date, p_to date) returns table (account_id uuid, code text, name text, type public.account_type, opening bigint, debits bigint, credits bigint, year_end bigint, closing bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper', 'readonly');
  if p_from is null or p_to is null or p_from > p_to then perform private.fail('invalid_input', 'Choose a start date that is not after the end date.'); end if;
  return query select a.id, a.code, a.name, a.type, o.balance, m.d, m.c, c.balance - o.balance - m.d + m.c, c.balance
    from public.accounts a join private.balances(p_company, p_from, p_from) o on o.account_id = a.id join private.balances(p_company, p_to + 1, p_to) c on c.account_id = a.id
    cross join lateral (select coalesce(sum(l.debit), 0)::bigint d, coalesce(sum(l.credit), 0)::bigint c from public.journal_lines l where l.company_id = p_company and l.account_id = a.id and l.journal_date between p_from and p_to) m
    where a.company_id = p_company and (o.balance <> 0 or c.balance <> 0 or m.d <> 0 or m.c <> 0) order by a.code;
end $$;

-- One account's entries with a running balance. Year-end moves show as rows without a journal, so the last balance always equals the trial balance.
create function api.account_ledger(p_company uuid, p_account uuid, p_from date, p_to date, p_offset int default 0, p_limit int default 100)
returns table (row_no bigint, total_rows bigint, entry_date date, journal_id uuid, journal_number bigint, source_type public.journal_source, description text, note text, debit bigint, credit bigint, balance bigint)
language plpgsql stable security definer set search_path = '' as $$
declare a public.accounts; op bigint;
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper', 'readonly');
  select * into a from public.accounts x where x.company_id = p_company and x.id = p_account; if a.id is null then perform private.fail('not_found', 'Account not found.'); end if;
  if p_from is null or p_to is null or p_from > p_to or p_to - p_from > 366 * 20 then perform private.fail('invalid_input', 'Choose a start date that is not after the end date.'); end if;
  select b.balance into op from private.balances(p_company, p_from, p_from) b where b.account_id = p_account;
  return query
    with years as (select g::date y from generate_series(private.financial_year_start(p_company, p_from) + interval '1 year', p_to, interval '1 year') g where a.type in ('income', 'expense') or a.system_key = 'retained_earnings'),
    moves as (select y.y, case when a.system_key = 'retained_earnings' then (select sum(b.balance) from private.balances(p_company, y.y, y.y - 1) b join public.accounts x on x.id = b.account_id where x.type in ('income', 'expense')) else -(select b.balance from private.balances(p_company, y.y, y.y - 1) b where b.account_id = p_account) end amt from years y),
    e as (select l.journal_date d, 1 k, j.number n, l.line_no ln, j.id jid, j.source_type st, j.description ds, l.description nt, l.debit dr, l.credit cr from public.journal_lines l join public.journals j on j.company_id = l.company_id and j.id = l.journal_id where l.company_id = p_company and l.account_id = p_account and l.journal_date between p_from and p_to
      union all select m.y, 0, null, 0, null, null, case when a.system_key = 'retained_earnings' then 'Profit or loss for the year brought in' else 'Year end: moved to retained earnings' end, null, greatest(m.amt, 0)::bigint, greatest(-m.amt, 0)::bigint from moves m where m.amt <> 0),
    r as (select row_number() over w rn, count(*) over () tot, e.*, (coalesce(op, 0) + sum(e.dr - e.cr) over w)::bigint bal from e window w as (order by e.d, e.k, e.n, e.ln))
    select r.rn, r.tot, r.d, r.jid, r.n, r.st, r.ds, r.nt, r.dr, r.cr, r.bal from r where r.rn > greatest(coalesce(p_offset, 0), 0) order by r.rn limit least(greatest(coalesce(p_limit, 100), 1), 500);
end $$;

create function api.list_journals(p_company uuid, p_search text default null, p_from date default null, p_to date default null, p_before bigint default null, p_limit int default 50)
returns table (id uuid, number bigint, journal_date date, source_type public.journal_source, description text, total bigint, reverses_number bigint, reversed_by_number bigint, posted_by_name text)
language plpgsql stable security definer set search_path = '' as $$
declare q text := nullif(btrim(coalesce(p_search, '')), '');
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper', 'readonly');
  return query select j.id, j.number, j.journal_date, j.source_type, j.description, j.total, o.number, r.number, coalesce(p.full_name, p.email)
    from public.journals j join public.profiles p on p.id = j.posted_by left join public.journals o on o.company_id = j.company_id and o.id = j.reverses_id left join public.journals r on r.company_id = j.company_id and r.reverses_id = j.id
    where j.company_id = p_company and (p_before is null or j.number < p_before) and (p_from is null or j.journal_date >= p_from) and (p_to is null or j.journal_date <= p_to)
      and (q is null or position(lower(q) in lower(j.description)) > 0 or j.number::text = q or private.money(j.total) = q or replace(private.money(j.total), ',', '') = q)
    order by j.number desc limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

-- Everything that happened to one draft: who prepared it, sent it, approved or rejected it, and why.
create function api.list_draft_history(p_draft uuid) returns table (id bigint, occurred_at timestamptz, actor_name text, action text, status text, reason text)
language plpgsql stable security definer set search_path = '' as $$
declare c uuid;
begin
  perform private.require_user(); select d.company_id into c from public.journal_drafts d where d.id = p_draft;
  if c is null or private.company_role(c) is null then perform private.fail('not_found', 'Journal not found.'); end if;
  perform private.require_role(c, 'owner', 'accountant', 'bookkeeper', 'readonly');
  return query select a.id, a.occurred_at, coalesce(p.full_name, p.email, 'System'), a.action, a.new_values ->> 'status', a.reason from public.audit_log a left join public.profiles p on p.id = a.actor_id
    where a.company_id = c and a.entity = 'journal_drafts' and a.entity_id = p_draft::text and (a.old_values is null or a.new_values ? 'status' or a.new_values ? 'lines') order by a.id;
end $$;

-- The activity list now names accounts, journals, drafts and periods.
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
        when 'accounting_periods' then (select private.uk_date(x.start_date) || ' to ' || private.uk_date(x.end_date) from public.accounting_periods x where x.id::text = a.entity_id) end,
      a.old_values, a.new_values, a.reason
    from public.audit_log a left join public.profiles p on p.id = a.actor_id where a.company_id = p_company and (p_before is null or a.id < p_before) order by a.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;
create index audit_log_record on public.audit_log (company_id, entity, entity_id, id);

-- ---------- permissions ----------
alter table public.accounts enable row level security;
alter table public.accounting_periods enable row level security;
alter table public.journals enable row level security;
alter table public.journal_lines enable row level security;
alter table public.opening_balances enable row level security;
alter table public.journal_drafts enable row level security;
alter table private.number_sequences enable row level security;
create policy read_mine on public.accounts for select to authenticated using (company_id in (select private.my_company_ids()));
create policy read_mine on public.accounting_periods for select to authenticated using (company_id in (select private.my_company_ids()));
create policy read_mine on public.journals for select to authenticated using (company_id in (select private.my_company_ids()));
create policy read_mine on public.journal_lines for select to authenticated using (company_id in (select private.my_company_ids()));
create policy read_mine on public.opening_balances for select to authenticated using (company_id in (select private.my_company_ids()));
create policy read_mine on public.journal_drafts for select to authenticated using (company_id in (select private.my_company_ids()));
revoke all on public.accounts, public.accounting_periods, public.journals, public.journal_lines, public.opening_balances, public.journal_drafts, private.number_sequences from public, anon, authenticated, service_role;
grant select on public.accounts, public.accounting_periods, public.journals, public.journal_lines, public.opening_balances, public.journal_drafts to authenticated;
revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant execute on function private.has_two_step(), private.my_company_ids(), private.my_owned_company_ids(), private.my_organisation_ids(), private.my_colleague_ids() to authenticated;
revoke all on all functions in schema api from public, anon, service_role;
grant execute on all functions in schema api to authenticated;
