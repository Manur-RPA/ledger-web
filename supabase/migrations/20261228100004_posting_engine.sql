-- The posting engine. Every module posts through private.post_journal. Nothing else inserts into the ledger.

-- Checks the role, locks the company, then checks the role again. Everything that posts or changes the rules for posting
-- takes this lock, so two people can't post against a period, account or balance that the other is changing.
create function private.lock_company(p_company uuid, variadic p_roles public.company_role[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_role(p_company, variadic p_roles);
  perform 1 from public.companies where id = p_company for update;
  perform private.require_role(p_company, variadic p_roles);
end $$;

-- Tidies lines from a form: [{account_id, debit, credit, description}], whole pence. Blank lines are dropped.
-- It doesn't check that they balance, because a draft may be unfinished.
create function private.clean_lines(p_company uuid, p_lines jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare x jsonb; r jsonb := '[]'; n int := 0; a uuid; d text; c text;
begin
  if jsonb_typeof(p_lines) is distinct from 'array' then perform private.fail('invalid_input', 'The journal lines could not be read.'); end if;
  if jsonb_array_length(p_lines) > 500 then perform private.fail('invalid_input', 'A journal can have up to 500 lines.'); end if;
  for x in select value from jsonb_array_elements(p_lines) loop
    n := n + 1; d := coalesce(x ->> 'debit', '0'); c := coalesce(x ->> 'credit', '0');
    if jsonb_typeof(x) <> 'object' or d !~ '^\d{1,11}$' or c !~ '^\d{1,11}$' then perform private.fail('invalid_input', format('Line %s: enter a positive amount of up to £999,999,999.99.', n)); end if;
    if d::bigint = 0 and c::bigint = 0 and nullif(x ->> 'account_id', '') is null then continue; end if;
    if d::bigint > 0 and c::bigint > 0 then perform private.fail('invalid_input', format('Line %s: enter a debit or a credit, not both.', n)); end if;
    if nullif(x ->> 'account_id', '') !~ '^[0-9a-fA-F-]{36}$' or nullif(x ->> 'account_id', '') is null then perform private.fail('invalid_input', format('Line %s: choose an account.', n)); end if;
    a := (x ->> 'account_id')::uuid;
    if not exists (select 1 from public.accounts where company_id = p_company and id = a) then perform private.fail('account_not_found', format('Line %s: choose an account.', n)); end if;
    r := r || jsonb_build_object('account_id', a, 'debit', d::bigint, 'credit', c::bigint, 'description', private.clean_text(x ->> 'description', format('Line %s: the note', n), 300, false));
  end loop;
  return r;
end $$;
create function private.lines_total(p_lines jsonb) returns bigint language sql immutable set search_path = '' as $$
  select greatest(coalesce(sum((x ->> 'debit')::bigint), 0), coalesce(sum((x ->> 'credit')::bigint), 0))::bigint from jsonb_array_elements(p_lines) x;
$$;

-- Rules for lines that are about to be posted or sent for approval.
-- p_from_engine is true only for reversals and prepared opening lines, whose accounts the engine chose itself.
create function private.check_lines(p_company uuid, p_lines jsonb, p_source public.journal_source, p_from_engine boolean) returns void
language plpgsql stable security definer set search_path = '' as $$
declare d numeric; c numeric; n int; bad text;
begin
  select count(*), coalesce(sum((x ->> 'debit')::bigint), 0), coalesce(sum((x ->> 'credit')::bigint), 0) into n, d, c from jsonb_array_elements(p_lines) x where (x ->> 'debit')::bigint + (x ->> 'credit')::bigint > 0;
  if n < 2 then perform private.fail('journal_unbalanced', 'A journal needs at least two lines with amounts.'); end if;
  if n < jsonb_array_length(p_lines) then perform private.fail('invalid_input', 'Enter an amount on every line, or remove the line.'); end if;
  if d <> c then perform private.fail('journal_unbalanced', format('Debits (£%s) and credits (£%s) must be equal. Difference: £%s.', private.money(d), private.money(c), private.money(abs(d - c)))); end if;
  if d > 99999999999 then perform private.fail('invalid_input', 'The total is too large. The limit is £999,999,999.99.'); end if;
  if p_from_engine then return; end if; -- reversals must stay possible after an account is switched off, and opening lines were checked before
  select a.code || ' ' || a.name into bad from jsonb_array_elements(p_lines) x join public.accounts a on a.company_id = p_company and a.id = (x ->> 'account_id')::uuid where not a.is_active limit 1;
  if bad is not null then perform private.fail('account_inactive', bad || ' is switched off. Choose another account.'); end if;
  select a.name into bad from jsonb_array_elements(p_lines) x join public.accounts a on a.company_id = p_company and a.id = (x ->> 'account_id')::uuid
   where a.system_key = 'opening_balances' or (p_source = 'manual' and a.system_key in ('trade_debtors', 'trade_creditors', 'customer_advances', 'supplier_prepayments')) limit 1;
  if bad = (select name from public.accounts where company_id = p_company and system_key = 'opening_balances') then perform private.fail('account_controlled', bad || ' is filled in by the system.'); end if;
  if bad is not null then perform private.fail('account_controlled', bad || ' changes only through invoices, bills and payments, so it always agrees with them.'); end if;
end $$;
create function private.money(p numeric) returns text language sql immutable set search_path = '' as $$ select to_char(p / 100, 'FM999,999,999,990.00') $$;

create function private.opening_date(p_company uuid) returns date language sql stable security definer set search_path = '' as $$
  select o.journal_date from public.journals o where o.company_id = p_company and o.source_type = 'opening' and o.reverses_id is null
    and not exists (select 1 from public.journals r where r.company_id = o.company_id and r.reverses_id = o.id);
$$;

-- Refuses a date in a locked period, or one the user's role can't post to.
create function private.check_date(p_company uuid, p_date date, p_source public.journal_source, p_reversal boolean) returns void
language plpgsql stable security definer set search_path = '' as $$
declare l date := private.locked_to(p_company); o date := private.opening_date(p_company);
begin
  if p_date is null then perform private.fail('invalid_input', 'Enter a date.'); end if;
  if p_date < date '2000-01-01' or p_date > current_date + 366 then perform private.fail('invalid_input', 'Enter a date from 2000 up to a year from now.'); end if;
  if p_date <= l then perform private.fail('period_locked', format('%s is in a locked period. The books are locked up to %s.', private.uk_date(p_date), private.uk_date(l))); end if;
  if exists (select 1 from public.accounting_periods where company_id = p_company and status = 'review' and p_date between start_date and end_date) and private.company_role(p_company) not in ('owner', 'accountant') then
    perform private.fail('period_in_review', 'This period is being reviewed, so only an owner or accountant can post to it.'); end if;
  if p_source <> 'opening' and not p_reversal and p_date <= o then perform private.fail('before_opening', format('Use a date after your opening balances, %s.', private.uk_date(o))); end if;
end $$;

-- The one way into the ledger. The caller must already hold the company lock.
create function private.post_journal(p_company uuid, p_date date, p_source public.journal_source, p_source_id uuid, p_description text, p_lines jsonb, p_created_by uuid, p_key uuid, p_reverses uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare j uuid := gen_random_uuid(); n bigint;
begin
  perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper');
  perform private.check_date(p_company, p_date, p_source, p_reverses is not null);
  perform private.check_lines(p_company, p_lines, p_source, p_reverses is not null or p_source = 'opening');
  if exists (select 1 from jsonb_array_elements(p_lines) x where x ?| array['vat_code', 'tax_point', 'vat_side', 'vat_net', 'vat_amount']) then perform private.fail('invalid_input', 'VAT details cannot be posted yet.'); end if;
  if p_reverses is null and exists (select 1 from public.journals where company_id = p_company and source_type = p_source and source_id = p_source_id and reverses_id is null) then perform private.fail('already_posted', 'This has already been posted.'); end if;
  insert into private.number_sequences as s (company_id, kind, last) values (p_company, 'journal', 1) on conflict (company_id, kind) do update set last = s.last + 1 returning last into n;
  insert into public.journals (id, company_id, number, journal_date, period_id, source_type, source_id, description, total, reverses_id, created_by, posted_by, request_key)
  values (j, p_company, n, p_date, (private.ensure_period(p_company, p_date)).id, p_source, p_source_id, private.clean_text(p_description, 'Description', 300, true), private.lines_total(p_lines), p_reverses, p_created_by, auth.uid(), p_key);
  insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit, description)
  select p_company, j, x.ord, p_date, (x.v ->> 'account_id')::uuid, (x.v ->> 'debit')::bigint, (x.v ->> 'credit')::bigint, x.v ->> 'description' from jsonb_array_elements(p_lines) with ordinality x(v, ord);
  return j;
end $$;

create function private.check_reversal(p_company uuid, p_journal uuid, p_date date) returns public.journals
language plpgsql stable security definer set search_path = '' as $$
declare o public.journals;
begin
  select * into o from public.journals where company_id = p_company and id = p_journal;
  if o.id is null then perform private.fail('not_found', 'Journal not found.'); end if;
  if o.reverses_id is not null then perform private.fail('cannot_reverse', 'A reversal cannot be reversed. Post a new journal instead.'); end if;
  if exists (select 1 from public.journals where company_id = p_company and reverses_id = o.id) then perform private.fail('already_reversed', format('Journal %s has already been reversed.', o.number)); end if;
  if p_date < o.journal_date then perform private.fail('invalid_input', format('The reversal cannot be dated before the original, %s.', private.uk_date(o.journal_date))); end if;
  if o.source_type = 'opening' and p_date <> o.journal_date then perform private.fail('invalid_input', format('Opening balances must be reversed on their own date, %s.', private.uk_date(o.journal_date))); end if;
  return o;
end $$;
create function private.reversed_lines(p_company uuid, p_journal uuid) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_agg(jsonb_build_object('account_id', account_id, 'debit', credit, 'credit', debit, 'description', description) order by line_no) from public.journal_lines where company_id = p_company and journal_id = p_journal;
$$;
-- Posts the exact opposite of a journal and links the two. The original stays as it is.
create function private.reverse_journal(p_company uuid, p_journal uuid, p_date date, p_reason text, p_created_by uuid, p_key uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare o public.journals := private.check_reversal(p_company, p_journal, p_date);
begin
  return private.post_journal(p_company, p_date, o.source_type, o.source_id, left(format('Reversal of journal %s: %s', o.number, p_reason), 300), private.reversed_lines(p_company, p_journal), p_created_by, p_key, o.id);
end $$;

-- Opening balances come from the old system's trial balance, which must balance. Amounts for customers and suppliers go to the
-- opening balances account until Phase 3 enters each unpaid invoice and bill, which brings that account back to zero.
create function private.post_opening(p_company uuid, p_date date, p_source_id uuid, p_lines jsonb, p_created_by uuid, p_key uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare j uuid; ob uuid; t jsonb; posted jsonb;
begin
  if private.opening_date(p_company) is not null then perform private.fail('already_posted', 'Opening balances are already posted. Reverse them first to enter them again.'); end if;
  if exists (select 1 from public.journals o where o.company_id = p_company and o.journal_date <= p_date and o.reverses_id is null and not exists (select 1 from public.journals r where r.company_id = p_company and r.reverses_id = o.id)) then
    perform private.fail('entries_before_opening', 'Entries exist on or before this date. Opening balances must come first.'); end if;
  perform private.check_lines(p_company, p_lines, 'opening', false);
  select id into ob from public.accounts where company_id = p_company and system_key = 'opening_balances';
  select jsonb_object_agg(k, coalesce((select sum((x ->> 'debit')::bigint - (x ->> 'credit')::bigint) from jsonb_array_elements(p_lines) x join public.accounts a on a.company_id = p_company and a.id = (x ->> 'account_id')::uuid where a.system_key = k), 0)) into t
    from unnest(array['trade_debtors', 'trade_creditors', 'customer_advances', 'supplier_prepayments']) k;
  select jsonb_agg(case when a.system_key in ('trade_debtors', 'trade_creditors', 'customer_advances', 'supplier_prepayments') then x.v || jsonb_build_object('account_id', ob, 'description', a.name || ' to be entered') else x.v end order by x.ord) into posted
    from jsonb_array_elements(p_lines) with ordinality x(v, ord) join public.accounts a on a.company_id = p_company and a.id = (x.v ->> 'account_id')::uuid;
  j := private.post_journal(p_company, p_date, 'opening', p_source_id, 'Opening balances', posted, p_created_by, p_key);
  insert into public.opening_balances (company_id, journal_id, opening_date, trade_debtors, trade_creditors, customer_advances, supplier_prepayments)
  values (p_company, j, p_date, (t ->> 'trade_debtors')::bigint, (t ->> 'trade_creditors')::bigint, (t ->> 'customer_advances')::bigint, (t ->> 'supplier_prepayments')::bigint);
  return j;
end $$;
