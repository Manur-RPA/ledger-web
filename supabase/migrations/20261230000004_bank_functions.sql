-- Card numbers are 13 to 19 digits, sometimes in groups. Only the last four are kept.
create function private.mask_cards(p text) returns text language sql immutable set search_path = '' as $$
  select regexp_replace(p, '(?<!\d)(?:\d[ -]?){9,15}(\d{4})(?!\d)', '****\1', 'g');
$$;
-- With its sign, as -£12.00.
create function private.signed_money(p numeric) returns text language sql immutable set search_path = '' as $$ select case when p < 0 then '-£' else '£' end || private.money(abs(p)) $$;
-- A bank description without the parts that change, so repeats can be recognised.
create function private.bank_words(p text) returns text language sql immutable set search_path = '' as $$ select btrim(regexp_replace(lower(p), '[^a-z]+', ' ', 'g')) $$;
create function private.take_bank(p_company uuid, p_account uuid) returns public.accounts language plpgsql stable security definer set search_path = '' as $$
declare a public.accounts;
begin
  select * into a from public.accounts where company_id = p_company and id = p_account; if a.id is null or not a.is_bank then perform private.fail('account_not_found', 'Choose a bank or cash account.'); end if; return a;
end $$;

-- Everything the books say happened on a bank account, one row for each journal, plus items brought forward from the old system.
-- cancelled means it and its reversal are both unmatched, so together they never reached the bank.
create function private.bank_entries(p_company uuid, p_account uuid) returns table (kind text, id uuid, entry_date date, amount bigint, description text, number bigint, source public.journal_source, source_id uuid, match_id uuid, partner_date date, cancelled boolean)
language sql stable security definer set search_path = '' as $$
  select 'journal', j.id, j.journal_date, t.a, j.description, j.number, j.source_type, j.source_id, m.match_id, coalesce(later.journal_date, original.journal_date), coalesce(later.id, original.id) is not null and m.match_id is null and other.match_id is null
    from (select l.journal_id, sum(l.debit - l.credit)::bigint a from public.journal_lines l where l.company_id = p_company and l.account_id = p_account group by 1 having sum(l.debit - l.credit) <> 0) t
    join public.journals j on j.company_id = p_company and j.id = t.journal_id and j.source_type <> 'opening'
    left join public.bank_match_entries m on m.account_id = p_account and m.journal_id = j.id and m.active
    left join public.journals later on later.company_id = p_company and later.reverses_id = j.id and later.reverses_id is not null
    left join public.journals original on original.company_id = p_company and original.id = j.reverses_id
    left join public.bank_match_entries other on other.account_id = p_account and other.journal_id = coalesce(later.id, original.id) and other.active
  union all
  select 'item', i.id, i.item_date, i.amount, i.description, null, null, null, m.match_id, null, false from public.bank_opening_items i left join public.bank_match_entries m on m.item_id = i.id and m.active where i.company_id = p_company and i.account_id = p_account;
$$;

-- ---------- setting up ----------
create function api.set_bank_details(p_key uuid, p_company uuid, p_account uuid, p_last4 text) returns void
language plpgsql security definer set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p_last4, '')), '');
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'set_bank_details', jsonb_build_array(p_company, p_account, p_last4)) is not null then return; end if;
  perform private.take_bank(p_company, p_account); if v !~ '^\d{4}$' then perform private.fail('invalid_input', 'Enter only the last four digits of the account number.'); end if;
  update public.accounts set bank_last4 = v where company_id = p_company and id = p_account;
end $$;
create function api.save_bank_opening_item(p_key uuid, p_company uuid, p_account uuid, p_date date, p_description text, p_amount bigint) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; i uuid; o date;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'save_bank_opening_item', jsonb_build_array(p_company, p_account, p_date, p_description, p_amount)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  perform private.take_bank(p_company, p_account); o := private.opening_date(p_company); if o is null then perform private.fail('no_opening', 'Post the opening balances first.'); end if;
  if private.reconciled_to(p_company, p_account) is not null then perform private.fail('bank_reconciled', 'This account has been reconciled. Undo its reconciliations before you change where it started.'); end if;
  if p_date is null or p_date > o or p_date < date '2000-01-01' then perform private.fail('invalid_input', format('Use a date on or before your opening balances, %s.', private.uk_date(o))); end if;
  if p_amount is null or p_amount = 0 or abs(p_amount) > 99999999999 then perform private.fail('invalid_input', 'Enter an amount.'); end if;
  insert into public.bank_opening_items (company_id, account_id, item_date, description, amount, created_by) values (p_company, p_account, p_date, private.mask_cards(private.clean_text(p_description, 'Description', 200, true)), p_amount, auth.uid()) returning id into i;
  perform private.finish_request(p_key, to_jsonb(i)); return i;
end $$;
create function api.delete_bank_opening_item(p_key uuid, p_company uuid, p_item uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.bank_opening_items;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'delete_bank_opening_item', jsonb_build_array(p_company, p_item)) is not null then return; end if;
  select * into i from public.bank_opening_items where company_id = p_company and id = p_item; if i.id is null then perform private.fail('not_found', 'Item not found.'); end if;
  if private.reconciled_to(p_company, i.account_id) is not null then perform private.fail('bank_reconciled', 'This account has been reconciled. Undo its reconciliations before you change where it started.'); end if;
  if exists (select 1 from public.bank_match_entries where item_id = i.id) then perform private.fail('bank_matched', 'This item has been matched to a bank line, so it must stay on record.'); end if;
  delete from public.bank_opening_items where id = i.id;
end $$;

-- ---------- statements ----------
-- p_rows: [{date, description, amount, balance}] in the order of the file, whole pence, money in positive.
-- Rows already covered by the opening balances or a finished reconciliation are left out and counted.
create function api.import_bank_statement(p_key uuid, p_company uuid, p_account uuid, p_file_name text, p_file_hash text, p_rows jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; r jsonb; x jsonb; n int := 0; d date; amt bigint; bal bigint; txt text; after date; keep jsonb[] := '{}'; skipped int := 0; i uuid := gen_random_uuid(); ok_down boolean := true; ok_up boolean := true; prev jsonb; has_bal boolean := true; first_row jsonb; last_row jsonb; dup int; open_b bigint; close_b bigint; follows boolean; o date;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'import_bank_statement', jsonb_build_array(p_company, p_account, p_file_name, p_file_hash, p_rows)); if prior is not null then return prior -> 'response'; end if;
  if not (private.take_bank(p_company, p_account)).is_active then perform private.fail('account_inactive', 'This bank account is switched off.'); end if;
  if p_file_hash is null or p_file_hash !~ '^[0-9a-f]{64}$' or jsonb_typeof(p_rows) is distinct from 'array' then perform private.fail('invalid_input', 'The file could not be read.'); end if;
  if exists (select 1 from public.bank_imports where company_id = p_company and account_id = p_account and file_hash = p_file_hash and removed_at is null) then perform private.fail('already_imported', 'This file has already been imported into this account.'); end if;
  if jsonb_array_length(p_rows) not between 1 and 5000 then perform private.fail('invalid_input', 'A statement needs between 1 and 5,000 rows. Export a shorter date range.'); end if;
  o := private.opening_date(p_company); after := greatest(coalesce(o, '-infinity'), coalesce(private.reconciled_to(p_company, p_account), '-infinity'));
  for x in select value from jsonb_array_elements(p_rows) loop
    n := n + 1; d := private.j_date(x, 'date', format('Row %s: the date', n), null); if d > current_date + 7 then perform private.fail('invalid_input', format('Row %s is dated in the future. Check the date format.', n)); end if;
    amt := private.j_int(x, 'amount', format('Row %s: the amount', n), -99999999999, 99999999999, null); if amt = 0 then skipped := skipped + 1; continue; end if;
    txt := left(private.mask_cards(coalesce(nullif(btrim(regexp_replace(coalesce(x ->> 'description', ''), '\s+', ' ', 'g')), ''), 'No description')), 300);
    if nullif(x ->> 'balance', '') is null then has_bal := false; bal := null; else bal := private.j_int(x, 'balance', format('Row %s: the balance', n), -999999999999, 999999999999, null); end if;
    -- Banks list either the oldest or the newest line first. The balances must follow one way or the other.
    if prev is not null and has_bal then ok_down := ok_down and (prev ->> 'balance')::bigint + amt = bal; ok_up := ok_up and bal + (prev ->> 'amount')::bigint = (prev ->> 'balance')::bigint; end if;
    prev := jsonb_build_object('n', n, 'date', d, 'description', txt, 'amount', amt, 'balance', bal); first_row := coalesce(first_row, prev); last_row := prev;
    if d <= after then skipped := skipped + 1; else keep := array_append(keep, prev); end if;
  end loop;
  if cardinality(keep) = 0 then perform private.fail('nothing_to_import', case when after > '-infinity' then format('Every row is dated on or before %s, which is already covered by your opening balances or a finished reconciliation.', private.uk_date(after)) else 'The file has no rows with an amount.' end); end if;
  if has_bal then
    follows := ok_down or ok_up;
    if ok_down and (first_row ->> 'date')::date <= (last_row ->> 'date')::date then open_b := (first_row ->> 'balance')::bigint - (first_row ->> 'amount')::bigint; close_b := (last_row ->> 'balance')::bigint;
    elsif ok_up then open_b := (last_row ->> 'balance')::bigint - (last_row ->> 'amount')::bigint; close_b := (first_row ->> 'balance')::bigint; end if;
  end if;
  insert into public.bank_imports (id, company_id, account_id, file_name, file_hash, line_count, skipped, first_date, last_date, opening_balance, closing_balance, balances_follow, created_by)
    select i, p_company, p_account, private.clean_text(p_file_name, 'File name', 200, true), p_file_hash, count(*), skipped, min((k ->> 'date')::date), max((k ->> 'date')::date), open_b, close_b, follows, auth.uid() from unnest(keep) k;
  -- If a line is already here twice and the file has it three times, the first two are possible duplicates and the third is new.
  insert into public.bank_lines (company_id, account_id, import_id, row_no, line_date, description, amount, balance, possible_duplicate)
    select p_company, p_account, i, k.n, k.d, k.t, k.a, k.b, k.nth <= coalesce(h.c, 0)
    from (select (v ->> 'n')::int n, (v ->> 'date')::date d, v ->> 'description' t, (v ->> 'amount')::bigint a, (v ->> 'balance')::bigint b, row_number() over (partition by v ->> 'date', v ->> 'amount', lower(v ->> 'description') order by (v ->> 'n')::int) nth from unnest(keep) v) k
      left join (select b.line_date d, b.amount a, lower(b.description) t, count(*) c from public.bank_lines b where b.company_id = p_company and b.account_id = p_account and b.status <> 'removed'
        and b.line_date between (select min((v ->> 'date')::date) from unnest(keep) v) and (select max((v ->> 'date')::date) from unnest(keep) v) group by 1, 2, 3) h on h.d = k.d and h.a = k.a and h.t = lower(k.t);
  select count(*) into dup from public.bank_lines where import_id = i and possible_duplicate;
  r := jsonb_build_object('import_id', i, 'added', cardinality(keep), 'skipped', skipped, 'duplicates', dup, 'balances_follow', follows); perform private.finish_request(p_key, r); return r;
end $$;

create function api.remove_bank_import(p_key uuid, p_company uuid, p_import uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.bank_imports; why text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  if private.begin_request(p_key, 'remove_bank_import', jsonb_build_array(p_company, p_import, p_reason)) is not null then return; end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true);
  select * into i from public.bank_imports where company_id = p_company and id = p_import; if i.id is null or i.removed_at is not null then perform private.fail('not_found', 'Statement not found.'); end if;
  if exists (select 1 from public.bank_lines where import_id = i.id and status = 'matched') then perform private.fail('bank_matched', 'Some of its lines are matched. Undo those first.'); end if;
  if i.first_date <= private.reconciled_to(p_company, i.account_id) then perform private.fail('bank_reconciled', 'Some of its lines are in a finished reconciliation.'); end if;
  update public.bank_lines set status = 'removed', exclude_reason = null where import_id = i.id; update public.bank_imports set removed_at = now() where id = i.id;
end $$;

-- ---------- matching ----------
-- Reads the lines, checks they are free and in the same account, and returns their total.
create function private.take_lines(p_company uuid, p_account uuid, p_lines uuid[]) returns bigint
language plpgsql security definer set search_path = '' as $$
declare l public.bank_lines; i uuid; t bigint := 0;
begin
  if coalesce(cardinality(p_lines), 0) not between 1 and 200 or (select count(distinct z) from unnest(p_lines) z) <> cardinality(p_lines) then perform private.fail('invalid_input', 'Choose the bank lines again.'); end if;
  foreach i in array p_lines loop
    select * into l from public.bank_lines where company_id = p_company and id = i and (p_account is null or account_id = p_account);
    if l.id is null or l.status = 'removed' then perform private.fail('not_found', 'Bank line not found.'); end if;
    if l.status <> 'review' then perform private.fail('wrong_status', 'This bank line has already been dealt with. Reload the page to see the latest.'); end if; t := t + l.amount;
  end loop; return t;
end $$;
create function private.save_match(p_company uuid, p_account uuid, p_kind public.bank_match_kind, p_amount bigint, p_lines uuid[], p_journals uuid[], p_items uuid[], p_payment uuid, p_created uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare m uuid;
begin
  insert into public.bank_matches (company_id, account_id, kind, amount, created_payment_id, created_journal_id, created_by) values (p_company, p_account, p_kind, p_amount, p_payment, p_created, auth.uid()) returning id into m;
  insert into public.bank_match_lines (company_id, account_id, match_id, line_id) select p_company, p_account, m, z from unnest(p_lines) z;
  insert into public.bank_match_entries (company_id, account_id, match_id, journal_id) select p_company, p_account, m, z from unnest(p_journals) z;
  insert into public.bank_match_entries (company_id, account_id, match_id, item_id) select p_company, p_account, m, z from unnest(p_items) z;
  update public.bank_lines set status = 'matched' where id = any (p_lines); return m;
end $$;

-- Joins lines to entries already in the books. Posts nothing. p_entries: [{kind: 'journal' or 'item', id}].
create function api.match_bank_lines(p_key uuid, p_company uuid, p_account uuid, p_lines uuid[], p_entries jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; t bigint; e bigint; n int; js uuid[]; its uuid[]; m uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'match_bank_lines', jsonb_build_array(p_company, p_account, p_lines, p_entries)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  perform private.take_bank(p_company, p_account); t := private.take_lines(p_company, p_account, p_lines);
  if jsonb_typeof(p_entries) is distinct from 'array' or jsonb_array_length(p_entries) not between 1 and 200 then perform private.fail('invalid_input', 'Choose at least one entry.'); end if;
  if cardinality(p_lines) > 1 and jsonb_array_length(p_entries) > 1 then perform private.fail('invalid_input', 'Match one bank line to several entries, or several bank lines to one entry, but not several to several.'); end if;
  select coalesce(sum(b.amount), 0), count(*), array_agg(b.id) filter (where b.kind = 'journal'), array_agg(b.id) filter (where b.kind = 'item') into e, n, js, its
    from private.bank_entries(p_company, p_account) b where b.match_id is null and (b.kind, b.id) in (select x ->> 'kind', private.j_uuid(x, 'id') from jsonb_array_elements(p_entries) x);
  if n <> jsonb_array_length(p_entries) then perform private.fail('not_found', 'One of the entries is no longer available. Reload the page to see the latest.'); end if;
  if e <> t then perform private.fail('amounts_differ', format('The bank shows %s but the entries chosen come to %s.', private.signed_money(t), private.signed_money(e))); end if;
  m := private.save_match(p_company, p_account, 'matched', t, p_lines, js, its, null, null); perform private.finish_request(p_key, to_jsonb(m)); return m;
end $$;

-- Records the customer or supplier payment behind one line, and matches it.
create function api.pay_from_bank(p_key uuid, p_company uuid, p_line uuid, p_contact uuid, p_allocations jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; l public.bank_lines; pid uuid; m uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'pay_from_bank', jsonb_build_array(p_company, p_line, p_contact, p_allocations)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  perform private.take_lines(p_company, null, array[p_line]); select * into l from public.bank_lines where id = p_line;
  pid := private.new_payment(p_key, p_company, case when l.amount > 0 then 'sales' else 'purchases' end::public.trade_side, p_contact, l.account_id, l.line_date, abs(l.amount), left(l.description, 200), p_allocations);
  m := private.save_match(p_company, l.account_id, 'payment', l.amount, array[p_line], array[(select journal_id from public.payments where id = pid)], null, pid, null); perform private.finish_request(p_key, to_jsonb(m)); return m;
end $$;

-- Puts a line straight to one or more accounts. p_splits: [{account_id, amount, vat_code, description}], amounts include VAT and add up to the line.
create function api.code_bank_line(p_key uuid, p_company uuid, p_line uuid, p_splits jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; l public.bank_lines; a public.accounts; v private.vat_codes; co public.companies; x jsonb; n int := 0; g bigint; vt bigint; nt bigint; t bigint := 0; si int; ls jsonb; j uuid; m uuid := gen_random_uuid(); pl boolean; sg int; note text; first_name text; big bigint := 0; other bigint := 0;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'code_bank_line', jsonb_build_array(p_company, p_line, p_splits)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  perform private.take_lines(p_company, null, array[p_line]); select * into l from public.bank_lines where id = p_line; select * into co from public.companies where id = p_company; si := sign(l.amount)::int;
  if jsonb_typeof(p_splits) is distinct from 'array' or jsonb_array_length(p_splits) not between 1 and 50 then perform private.fail('invalid_input', 'Choose an account.'); end if;
  ls := private.entry(l.account_id, l.amount, null, l.description);
  for x in select value from jsonb_array_elements(p_splits) loop
    n := n + 1; g := private.j_int(x, 'amount', format('Line %s: the amount', n), 1, 99999999999, null); t := t + g;
    select * into a from public.accounts where company_id = p_company and id = private.j_uuid(x, 'account_id'); if a.id is null then perform private.fail('account_not_found', format('Line %s: choose an account.', n)); end if;
    if a.is_bank then perform private.fail('account_not_found', 'Record this as a transfer between your bank accounts.'); end if;
    if a.system_key in ('trade_debtors', 'trade_creditors', 'customer_advances', 'supplier_prepayments') then perform private.fail('account_controlled', 'Choose the customer or supplier instead, so their balance stays right.'); end if;
    if a.system_key is not null and a.system_key not in ('vat_control', 'suspense') then perform private.fail('account_controlled', a.name || ' cannot be used here.'); end if;
    if not a.is_active then perform private.fail('account_inactive', a.name || ' is switched off.'); end if;
    pl := a.system_key is null and a.type in ('income', 'expense', 'asset');
    select * into v from private.vat_codes where code = coalesce(nullif(x ->> 'vat_code', ''), 'outside') and l.line_date between valid_from and coalesce(valid_to, 'infinity');
    if v.code is null then perform private.fail('invalid_input', format('Line %s: choose a VAT rate that applies on %s.', n, private.uk_date(l.line_date))); end if;
    if v.code <> 'outside' and not co.vat_registered then perform private.fail('not_vat_registered', 'This company is not VAT registered, so choose "No VAT (outside scope)".'); end if;
    if v.code <> 'outside' and not pl then perform private.fail('invalid_input', a.name || ' has no VAT. Choose "No VAT (outside scope)".'); end if;
    if pl then big := big + g; elsif a.system_key is null then other := other + g; end if;
    vt := round(g::numeric * v.rate_bp / (10000 + v.rate_bp)); nt := g - vt; note := coalesce(private.clean_text(x ->> 'description', 'Description', 300, false), l.description); first_name := coalesce(first_name, a.name);
    -- Money in is a sale, or a refund of a cost. Money out is a cost, or a refund of a sale.
    sg := case when a.type = 'income' then si else -si end;
    if nt > 0 then ls := ls || jsonb_build_array((private.entry(a.id, -si * nt, null, note) -> 0) || case when pl and co.vat_registered then jsonb_build_object('tax_point', l.line_date, 'vat_code', v.code, 'vat_side', case when a.type = 'income' then 'sales' else 'purchases' end, 'vat_net', sg * nt, 'vat_amount', sg * vt) else '{}'::jsonb end); end if;
    ls := ls || private.entry(private.system_account(p_company, 'vat_control'), -si * vt, null, 'VAT');
  end loop;
  if t <> abs(l.amount) then perform private.fail('amounts_differ', format('The bank line is £%s but the amounts come to £%s.', private.money(abs(l.amount)), private.money(t))); end if;
  -- A bank line must not be a way around the approval limits.
  if big > 0 and big >= co.document_approval_limit then perform private.fail('needs_approval', format('Amounts of £%s or more need approval. Record this as an expense, bill or invoice, then match it here.', private.money(co.document_approval_limit))); end if;
  if other > 0 and other >= co.journal_approval_limit then perform private.fail('needs_approval', format('Amounts of £%s or more need approval. Post a journal for it, then match it here.', private.money(co.journal_approval_limit))); end if;
  j := private.post_journal(p_company, l.line_date, 'bank', m, left(first_name || ': ' || l.description, 300), ls, auth.uid(), p_key);
  m := private.save_match(p_company, l.account_id, 'coded', l.amount, array[p_line], array[j], null, null, j); perform private.finish_request(p_key, to_jsonb(m)); return m;
end $$;

create function private.new_transfer(p_key uuid, p_company uuid, p_from uuid, p_to uuid, p_date date, p_amount bigint, p_reference text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare f public.accounts := private.take_bank(p_company, p_from); g public.accounts := private.take_bank(p_company, p_to);
begin
  if p_from = p_to then perform private.fail('invalid_input', 'Choose two different bank accounts.'); end if; if not (f.is_active and g.is_active) then perform private.fail('account_inactive', 'One of these bank accounts is switched off.'); end if;
  if p_amount is null or p_amount not between 1 and 99999999999 then perform private.fail('invalid_input', 'Enter an amount above zero.'); end if;
  return private.post_journal(p_company, p_date, 'transfer', gen_random_uuid(), left(format('Transfer from %s to %s%s', f.name, g.name, coalesce(': ' || private.clean_text(p_reference, 'Reference', 200, false), '')), 300), private.entry(p_to, p_amount, null, f.name) || private.entry(p_from, -p_amount, null, g.name), auth.uid(), p_key);
end $$;
create function api.record_transfer(p_key uuid, p_company uuid, p_from uuid, p_to uuid, p_date date, p_amount bigint, p_reference text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; j uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'record_transfer', jsonb_build_array(p_company, p_from, p_to, p_date, p_amount, p_reference)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  j := private.new_transfer(p_key, p_company, p_from, p_to, p_date, p_amount, p_reference); perform private.finish_request(p_key, to_jsonb(j)); return j;
end $$;
-- Records the transfer behind a line. The other account's line is then matched to the same transfer when it arrives.
create function api.transfer_from_bank(p_key uuid, p_company uuid, p_line uuid, p_other uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; l public.bank_lines; j uuid; m uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'transfer_from_bank', jsonb_build_array(p_company, p_line, p_other)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  perform private.take_lines(p_company, null, array[p_line]); select * into l from public.bank_lines where id = p_line;
  j := private.new_transfer(p_key, p_company, case when l.amount < 0 then l.account_id else p_other end, case when l.amount < 0 then p_other else l.account_id end, l.line_date, abs(l.amount), l.description);
  m := private.save_match(p_company, l.account_id, 'transfer', l.amount, array[p_line], array[j], null, null, j); perform private.finish_request(p_key, to_jsonb(m)); return m;
end $$;

-- Puts the lines back for review. Anything the match itself created is reversed; entries that were already there stay.
create function api.undo_bank_match(p_key uuid, p_company uuid, p_match uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.bank_matches; why text; first_day date; on_day date; p public.payments; j public.journals; open_from date;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  if private.begin_request(p_key, 'undo_bank_match', jsonb_build_array(p_company, p_match, p_reason)) is not null then return; end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true);
  select * into m from public.bank_matches where company_id = p_company and id = p_match; if m.id is null then perform private.fail('not_found', 'Match not found.'); end if;
  if m.undone_at is not null then perform private.fail('wrong_status', 'This match has already been undone.'); end if;
  select min(l.line_date) into first_day from public.bank_match_lines x join public.bank_lines l on l.id = x.line_id where x.match_id = m.id;
  if first_day <= private.reconciled_to(p_company, m.account_id) then perform private.fail('bank_reconciled', format('This line is in a finished reconciliation up to %s. Undo the reconciliation first.', private.uk_date(private.reconciled_to(p_company, m.account_id)))); end if;
  update public.bank_match_lines set active = false where match_id = m.id; update public.bank_match_entries set active = false where match_id = m.id;
  update public.bank_lines set status = 'review' where id in (select line_id from public.bank_match_lines where match_id = m.id);
  update public.bank_matches set undone_at = now(), undone_by = auth.uid() where id = m.id;
  open_from := coalesce(private.locked_to(p_company) + 1, '-infinity');
  if m.created_payment_id is not null then
    select * into p from public.payments where id = m.created_payment_id;
    if p.reversed_on is null then
      select greatest(p.payment_date, open_from, max(greatest(allocated_on, coalesce(removed_on, '-infinity')))) into on_day from public.allocations where company_id = p_company and p.id in (from_payment_id, to_payment_id);
      perform private.undo_payment(p_key, p_company, p.id, on_day, why);
    end if;
  elsif m.created_journal_id is not null and not exists (select 1 from public.journals where company_id = p_company and reverses_id = m.created_journal_id) then
    if exists (select 1 from public.bank_match_entries where company_id = p_company and journal_id = m.created_journal_id and active) then perform private.fail('bank_matched', 'The other bank account is matched to this transfer. Undo that match first.'); end if;
    select * into j from public.journals where id = m.created_journal_id; perform private.reverse_journal(p_company, j.id, greatest(j.journal_date, open_from), why, auth.uid(), p_key);
  end if;
end $$;

create function api.exclude_bank_lines(p_key uuid, p_company uuid, p_account uuid, p_lines uuid[], p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare why text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  if private.begin_request(p_key, 'exclude_bank_lines', jsonb_build_array(p_company, p_account, p_lines, p_reason)) is not null then return; end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform private.take_lines(p_company, p_account, p_lines); update public.bank_lines set status = 'excluded', exclude_reason = why where id = any (p_lines);
end $$;
create function api.restore_bank_line(p_key uuid, p_company uuid, p_line uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.bank_lines;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  if private.begin_request(p_key, 'restore_bank_line', jsonb_build_array(p_company, p_line)) is not null then return; end if;
  select * into l from public.bank_lines where company_id = p_company and id = p_line; if l.id is null then perform private.fail('not_found', 'Bank line not found.'); end if;
  if l.status <> 'excluded' then perform private.fail('wrong_status', 'This line is not excluded.'); end if;
  if l.line_date <= private.reconciled_to(p_company, l.account_id) then perform private.fail('bank_reconciled', 'This line is in a finished reconciliation. Undo the reconciliation first.'); end if;
  update public.bank_lines set status = 'review', exclude_reason = null where id = l.id;
end $$;

-- ---------- reconciling ----------
-- ledger = what the books say. cleared = the statement's starting point plus every matched line up to the date.
-- The gap between them is made up of the outstanding items, listed by private.bank_outstanding.
create function private.bank_position(p_company uuid, p_account uuid, p_date date) returns table (ledger bigint, cleared bigint, waiting bigint, waiting_count bigint)
language sql stable security definer set search_path = '' as $$
  select (select coalesce(sum(debit - credit), 0)::bigint from public.journal_lines where company_id = p_company and account_id = p_account and journal_date <= p_date),
    ((select coalesce(sum(l.debit - l.credit), 0) from public.journal_lines l join public.journals j on j.company_id = l.company_id and j.id = l.journal_id where l.company_id = p_company and l.account_id = p_account and j.source_type = 'opening' and l.journal_date <= p_date)
      - (select coalesce(sum(amount), 0) from public.bank_opening_items where company_id = p_company and account_id = p_account) + (select coalesce(sum(amount), 0) from public.bank_lines where company_id = p_company and account_id = p_account and status = 'matched' and line_date <= p_date))::bigint,
    (select coalesce(sum(amount), 0)::bigint from public.bank_lines where company_id = p_company and account_id = p_account and status = 'review' and line_date <= p_date),
    (select count(*) from public.bank_lines where company_id = p_company and account_id = p_account and status = 'review' and line_date <= p_date);
$$;
create function private.bank_outstanding(p_company uuid, p_account uuid, p_date date) returns table (kind text, id uuid, entry_date date, description text, number bigint, amount bigint)
language sql stable security definer set search_path = '' as $$
  with e as (select * from private.bank_entries(p_company, p_account) b where b.kind = 'item' or b.entry_date <= p_date),
  l as (select x.match_id, sum(b.amount) s, min(b.line_date) d, min(b.description) t from public.bank_match_lines x join public.bank_lines b on b.id = x.line_id where x.company_id = p_company and x.account_id = p_account and x.active and b.line_date <= p_date group by 1)
  select e.kind, e.id, e.entry_date, e.description, e.number, e.amount from e where e.match_id is null and not (e.cancelled and e.partner_date <= p_date)
  union all
  -- Matched, but one side falls after the date: in the books and not yet on the statement, or the other way round.
  select 'timing', coalesce(g.match_id, l.match_id), coalesce(g.d, l.d), case when l.match_id is null then g.t when g.match_id is null then 'On the statement, in the books later: ' || l.t else 'Partly on the statement: ' || g.t end, g.n, (coalesce(g.s, 0) - coalesce(l.s, 0))::bigint
    from (select match_id, sum(amount) s, min(entry_date) d, min(description) t, min(number) n from e where match_id is not null group by 1) g full join l on l.match_id = g.match_id where coalesce(g.s, 0) <> coalesce(l.s, 0);
$$;

create function api.finish_reconciliation(p_key uuid, p_company uuid, p_account uuid, p_date date, p_balance bigint) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; p record; l date; i uuid; its jsonb; o bigint;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'finish_reconciliation', jsonb_build_array(p_company, p_account, p_date, p_balance)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  perform private.take_bank(p_company, p_account); if p_date is null or p_balance is null or abs(p_balance) > 999999999999 then perform private.fail('invalid_input', 'Enter the statement date and closing balance.'); end if;
  if p_date > private.uk_today() then perform private.fail('invalid_input', 'The statement date cannot be in the future.'); end if;
  l := greatest(private.reconciled_to(p_company, p_account), private.opening_date(p_company)); if p_date <= l then perform private.fail('invalid_input', format('Use a date after %s.', private.uk_date(l))); end if;
  select * into p from private.bank_position(p_company, p_account, p_date);
  if p.waiting_count > 0 then perform private.fail('lines_waiting', format('%s bank %s still to be reviewed up to this date.', p.waiting_count, case when p.waiting_count = 1 then 'line is' else 'lines are' end)); end if;
  if p.cleared <> p_balance then perform private.fail('not_reconciled', format('The statement says %s but the matched lines come to %s. Difference: %s.', private.signed_money(p_balance), private.signed_money(p.cleared), private.signed_money(p_balance - p.cleared))); end if;
  select coalesce(jsonb_agg(to_jsonb(z) order by z.entry_date, z.number), '[]'), coalesce(sum(z.amount), 0) into its, o from private.bank_outstanding(p_company, p_account, p_date) z;
  if p.ledger - o <> p.cleared then perform private.fail('not_reconciled', 'The outstanding items do not explain the difference between the books and the statement. Stop and report this.'); end if;
  insert into public.bank_reconciliations (company_id, account_id, number, statement_date, statement_balance, ledger_balance, outstanding, items, completed_by)
  values (p_company, p_account, (select coalesce(max(number), 0) + 1 from public.bank_reconciliations where company_id = p_company and account_id = p_account), p_date, p_balance, p.ledger, o, its, auth.uid()) returning id into i;
  perform private.finish_request(p_key, to_jsonb(i)); return i;
end $$;
create function api.undo_reconciliation(p_key uuid, p_company uuid, p_reconciliation uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.bank_reconciliations; why text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'undo_reconciliation', jsonb_build_array(p_company, p_reconciliation, p_reason)) is not null then return; end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true);
  select * into r from public.bank_reconciliations where company_id = p_company and id = p_reconciliation; if r.id is null then perform private.fail('not_found', 'Reconciliation not found.'); end if;
  if r.undone_at is not null then perform private.fail('wrong_status', 'This reconciliation has already been undone.'); end if;
  if r.statement_date < private.reconciled_to(p_company, r.account_id) then perform private.fail('wrong_status', 'Undo the latest reconciliation first.'); end if;
  update public.bank_reconciliations set undone_at = now(), undone_by = auth.uid(), undo_reason = why where id = r.id;
end $$;
