-- The parts of earlier phases that Phase 7 extends. Everything not mentioned in a comment is unchanged.


-- A journal can carry the date of its own reversal. Both post together, so nothing has to run on the later date.

CREATE OR REPLACE FUNCTION private.post_draft(d journal_drafts, p_key uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare j uuid;
begin
  if d.kind = 'reversal' then return private.reverse_journal(d.company_id, d.reverses_id, d.journal_date, d.description, d.created_by, p_key); end if;
  if d.kind = 'opening' then return private.post_opening(d.company_id, d.journal_date, d.id, d.lines, d.created_by, p_key); end if;
  j := private.post_journal(d.company_id, d.journal_date, 'manual', d.id, d.description, d.lines, d.created_by, p_key);
  if d.reverse_on is not null then perform private.reverse_journal(d.company_id, j, d.reverse_on, d.description, d.created_by, p_key); end if;
  return j;
end $function$;

drop function api.save_journal_draft(uuid, uuid, uuid, int, public.draft_kind, date, text, jsonb, boolean);

CREATE OR REPLACE FUNCTION api.save_journal_draft(p_key uuid, p_company uuid, p_draft uuid, p_version integer, p_kind draft_kind, p_date date, p_description text, p_lines jsonb, p_submit boolean, p_reverse_on date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare prior jsonb; d public.journal_drafts; l jsonb; r jsonb; txt text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'save_journal_draft', jsonb_build_array(p_company, p_draft, p_version, p_kind, p_date, p_description, p_lines, p_submit, p_reverse_on)); if prior is not null then return prior -> 'response'; end if;
  if p_kind is null or p_kind = 'reversal' then perform private.fail('invalid_input', 'Reverse a journal from its own page.'); end if;
  if p_date is null or p_date not between date '2000-01-01' and current_date + 366 then perform private.fail('invalid_input', 'Enter a date from 2000 up to a year from now.'); end if;
  if p_reverse_on is not null and p_kind <> 'manual' then perform private.fail('invalid_input', 'Opening balances cannot reverse themselves.'); end if;
  if p_reverse_on <= p_date then perform private.fail('invalid_input', 'The reversal must be dated after the journal.'); end if; if p_reverse_on > current_date + 366 then perform private.fail('invalid_input', 'The reversal must be within a year from now.'); end if;
  l := private.clean_lines(p_company, p_lines); txt := case p_kind when 'opening' then 'Opening balances' else private.clean_text(p_description, 'Description', 300, true) end;
  if p_draft is null then
    if p_kind = 'opening' and exists (select 1 from public.journal_drafts where company_id = p_company and kind = 'opening' and status <> 'posted') then perform private.fail('changed_elsewhere', 'Someone already started the opening balances. Reload the page to see them.'); end if;
    insert into public.journal_drafts (company_id, kind, journal_date, description, lines, total, reverse_on, created_by, updated_by) values (p_company, p_kind, p_date, txt, l, private.lines_total(l), p_reverse_on, auth.uid(), auth.uid()) returning * into d;
  else
    d := private.take_draft(p_draft, p_version, 'draft', 'rejected');
    if d.company_id <> p_company or d.kind <> p_kind then perform private.fail('not_found', 'Journal not found.'); end if;
    update public.journal_drafts set journal_date = p_date, description = txt, lines = l, total = private.lines_total(l), reverse_on = p_reverse_on, status = 'draft', updated_by = auth.uid(), version = version + 1, updated_at = now() where id = d.id returning * into d;
  end if;
  r := case when p_submit then private.submit_draft(d.id, p_key) else jsonb_build_object('status', 'draft', 'draft_id', d.id) end;
  perform private.finish_request(p_key, r); return r;
end $function$;


-- A match remembers the rule that made it.
drop function private.save_match(uuid, uuid, public.bank_match_kind, bigint, uuid[], uuid[], uuid[], uuid, uuid);

CREATE OR REPLACE FUNCTION private.save_match(p_company uuid, p_account uuid, p_kind bank_match_kind, p_amount bigint, p_lines uuid[], p_journals uuid[], p_items uuid[], p_payment uuid, p_created uuid, p_rule uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m uuid;
begin
  insert into public.bank_matches (company_id, account_id, kind, amount, created_payment_id, created_journal_id, rule_id, created_by) values (p_company, p_account, p_kind, p_amount, p_payment, p_created, p_rule, auth.uid()) returning id into m;
  insert into public.bank_match_lines (company_id, account_id, match_id, line_id) select p_company, p_account, m, z from unnest(p_lines) z;
  insert into public.bank_match_entries (company_id, account_id, match_id, journal_id) select p_company, p_account, m, z from unnest(p_journals) z;
  insert into public.bank_match_entries (company_id, account_id, match_id, item_id) select p_company, p_account, m, z from unnest(p_items) z;
  update public.bank_lines set status = 'matched' where id = any (p_lines); return m;
end $function$;


-- Coding a line by hand and by rule use the same code, so a rule can never do more than a person can.
CREATE OR REPLACE FUNCTION private.code_line(p_key uuid, p_company uuid, p_line uuid, p_splits jsonb, p_rule uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l public.bank_lines; a public.accounts; v private.vat_codes; co public.companies; x jsonb; n int := 0; g bigint; vt bigint; nt bigint; t bigint := 0; si int; ls jsonb; j uuid; m uuid := gen_random_uuid(); pl boolean; sg int; note text; first_name text; big bigint := 0; other bigint := 0;
begin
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
  m := private.save_match(p_company, l.account_id, 'coded', l.amount, array[p_line], array[j], null, null, j, p_rule); return m;
end $function$;

create or replace function api.code_bank_line(p_key uuid, p_company uuid, p_line uuid, p_splits jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare prior jsonb; m uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'code_bank_line', jsonb_build_array(p_company, p_line, p_splits)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  m := private.code_line(p_key, p_company, p_line, p_splits, null); perform private.finish_request(p_key, to_jsonb(m)); return m;
end $$;


-- Accounts and contacts that a quote, repeating entry or rule needs can't disappear.

CREATE OR REPLACE FUNCTION api.delete_account(p_key uuid, p_company uuid, p_account uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.accounts;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'delete_account', jsonb_build_array(p_company, p_account)) is not null then return; end if;
  select * into a from public.accounts where company_id = p_company and id = p_account; if a.id is null then perform private.fail('not_found', 'Account not found.'); end if;
  if a.system_key is not null then perform private.fail('account_controlled', a.name || ' is needed by the system, so it cannot be deleted.'); end if;
  if exists (select 1 from public.journal_lines where company_id = p_company and account_id = p_account) then perform private.fail('account_in_use', 'This account has entries, so it cannot be deleted. Switch it off instead.'); end if;
  if exists (select 1 from public.journal_drafts where company_id = p_company and lines @> jsonb_build_array(jsonb_build_object('account_id', p_account))) then perform private.fail('account_in_use', 'An unposted journal uses this account.'); end if;
  if exists (select 1 from public.documents where company_id = p_company and (bank_account_id = p_account or lines @> jsonb_build_array(jsonb_build_object('account_id', p_account)))) then perform private.fail('account_in_use', 'An invoice, bill or expense uses this account.'); end if;
  if exists (select 1 from public.bank_imports where company_id = p_company and account_id = p_account) then perform private.fail('account_in_use', 'This account has bank statements.'); end if;
  if exists (select 1 from public.items where company_id = p_company and p_account in (sales_account_id, purchase_account_id)) then perform private.fail('account_in_use', 'A product or service uses this account.'); end if;
  if exists (select 1 from public.quotes where company_id = p_company and lines @> jsonb_build_array(jsonb_build_object('account_id', p_account))) then perform private.fail('account_in_use', 'A quote uses this account.'); end if;
  if exists (select 1 from public.repeats where company_id = p_company and details -> 'lines' @> jsonb_build_array(jsonb_build_object('account_id', p_account))) then perform private.fail('account_in_use', 'A repeating entry uses this account.'); end if;
  if exists (select 1 from public.bank_rules where company_id = p_company and p_account in (account_id, bank_id)) then perform private.fail('account_in_use', 'A bank rule uses this account.'); end if;
  if exists (select 1 from public.accounts where company_id = p_company and parent_id = p_account) then perform private.fail('account_in_use', 'Move the accounts under this one first.'); end if;
  delete from public.accounts where company_id = p_company and id = p_account;
end $function$;

CREATE OR REPLACE FUNCTION api.update_account(p_key uuid, p_company uuid, p_account uuid, p_code text, p_name text, p_subtype account_subtype, p_parent uuid, p_tax_behaviour tax_behaviour, p_active boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.accounts; used boolean;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'update_account', jsonb_build_array(p_company, p_account, p_code, p_name, p_subtype, p_parent, p_tax_behaviour, p_active)) is not null then return; end if;
  select * into a from public.accounts where company_id = p_company and id = p_account; if a.id is null then perform private.fail('not_found', 'Account not found.'); end if;
  used := exists (select 1 from public.journal_lines where company_id = p_company and account_id = p_account);
  if p_subtype is distinct from a.subtype and (used or a.system_key is not null or a.is_bank) then perform private.fail('account_in_use', 'The type cannot change, because it would alter past reports.'); end if;
  if p_subtype is distinct from a.subtype and exists (select 1 from public.accounts where company_id = p_company and parent_id = p_account) then perform private.fail('account_in_use', 'Move the accounts under this one first.'); end if;
  if a.system_key is not null and p_tax_behaviour is distinct from a.tax_behaviour then perform private.fail('account_controlled', 'VAT settings cannot change on a system account.'); end if;
  if not coalesce(p_active, true) and a.is_active then
    if a.system_key is not null then perform private.fail('account_controlled', a.name || ' is needed by the system, so it must stay on.'); end if;
    if a.type in ('asset', 'liability', 'equity') and (select coalesce(sum(debit - credit), 0) from public.journal_lines where company_id = p_company and account_id = p_account) <> 0 then perform private.fail('account_in_use', 'Bring the balance to zero before you switch this account off.'); end if;
    if exists (select 1 from public.journal_drafts where company_id = p_company and status <> 'posted' and kind <> 'reversal' and lines @> jsonb_build_array(jsonb_build_object('account_id', p_account))) then perform private.fail('account_in_use', 'An unposted journal uses this account.'); end if;
    if exists (select 1 from public.repeats where company_id = p_company and status <> 'ended' and details -> 'lines' @> jsonb_build_array(jsonb_build_object('account_id', p_account))) then perform private.fail('account_in_use', 'A repeating entry uses this account. Change or end it first.'); end if;
    if exists (select 1 from public.bank_rules where company_id = p_company and is_active and account_id = p_account) then perform private.fail('account_in_use', 'A bank rule uses this account. Change it or switch it off first.'); end if;
  end if;
  perform private.check_parent(p_company, p_account, p_parent, p_subtype);
  update public.accounts set code = private.check_code(p_company, p_account, p_code), name = private.clean_text(p_name, 'Name', 80, true), subtype = p_subtype, parent_id = p_parent, tax_behaviour = coalesce(p_tax_behaviour, 'none'), is_active = coalesce(p_active, true) where company_id = p_company and id = p_account;
end $function$;

CREATE OR REPLACE FUNCTION api.delete_contact(p_key uuid, p_company uuid, p_contact uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'delete_contact', jsonb_build_array(p_company, p_contact)) is not null then return; end if;
  if not exists (select 1 from public.contacts where company_id = p_company and id = p_contact) then perform private.fail('not_found', 'Contact not found.'); end if;
  if exists (select 1 from public.documents where company_id = p_company and contact_id = p_contact) or exists (select 1 from public.payments where company_id = p_company and contact_id = p_contact) or exists (select 1 from public.quotes where company_id = p_company and contact_id = p_contact) or exists (select 1 from public.repeats where company_id = p_company and contact_id = p_contact) then perform private.fail('contact_in_use', 'This contact has history, so it cannot be deleted. Switch it off instead.'); end if;
  delete from public.contacts where company_id = p_company and id = p_contact;
end $function$;


-- The coding suggested for a line: the first rule that fits, then what was chosen last time.

CREATE OR REPLACE FUNCTION api.last_bank_coding(p_company uuid, p_line uuid)
 RETURNS TABLE(account_id uuid, vat_code text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l public.bank_lines; r public.bank_rules;
begin
  perform private.require_user(); perform private.can_read(p_company); select * into l from public.bank_lines where company_id = p_company and bank_lines.id = p_line; if l.id is null then perform private.fail('not_found', 'Bank line not found.'); end if;
  select x.* into r from public.bank_rules x where x.id = private.rule_for(p_company, l.account_id, l.amount, l.description); if r.id is not null then return query select r.account_id, r.vat_code; return; end if;
  return query select g.account_id, coalesce(g.vat_code, 'outside') from (select m.created_journal_id j from public.bank_lines b join public.bank_match_lines x on x.line_id = b.id and x.active join public.bank_matches m on m.id = x.match_id and m.kind = 'coded'
      where b.company_id = p_company and sign(b.amount) = sign(l.amount) and private.bank_words(b.description) = private.bank_words(l.description) and private.bank_words(l.description) <> '' order by b.line_date desc, m.created_at desc limit 1) z
    join public.journal_lines g on g.company_id = p_company and g.journal_id = z.j join public.accounts a on a.company_id = p_company and a.id = g.account_id and not a.is_bank and a.is_active and a.system_key is distinct from 'vat_control' order by g.line_no limit 1;
end $function$;

CREATE OR REPLACE FUNCTION api.neighbours(p_company uuid, p_kind text, p_record uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p uuid; n uuid; d public.documents; y public.payments; j public.journals; nm text;
begin
  perform private.require_user(); perform private.can_read(p_company);
  if p_kind = 'document' then select * into d from public.documents where company_id = p_company and id = p_record;
    select id into p from public.documents where company_id = p_company and type = d.type and (doc_date, created_at, id) > (d.doc_date, d.created_at, d.id) order by doc_date, created_at, id limit 1;
    select id into n from public.documents where company_id = p_company and type = d.type and (doc_date, created_at, id) < (d.doc_date, d.created_at, d.id) order by doc_date desc, created_at desc, id desc limit 1;
  elsif p_kind = 'payment' then select * into y from public.payments where company_id = p_company and id = p_record;
    select id into p from public.payments where company_id = p_company and side = y.side and (payment_date, created_at, id) > (y.payment_date, y.created_at, y.id) order by payment_date, created_at, id limit 1;
    select id into n from public.payments where company_id = p_company and side = y.side and (payment_date, created_at, id) < (y.payment_date, y.created_at, y.id) order by payment_date desc, created_at desc, id desc limit 1;
  elsif p_kind = 'journal' then select * into j from public.journals where company_id = p_company and id = p_record;
    select id into p from public.journals where company_id = p_company and number > j.number order by number limit 1; select id into n from public.journals where company_id = p_company and number < j.number order by number desc limit 1;
  elsif p_kind in ('customer', 'supplier') then select lower(name) into nm from public.contacts where company_id = p_company and id = p_record;
    select id into p from public.contacts where company_id = p_company and (case p_kind when 'customer' then is_customer else is_supplier end) and (lower(name), id) < (nm, p_record) order by lower(name) desc, id desc limit 1;
    select id into n from public.contacts where company_id = p_company and (case p_kind when 'customer' then is_customer else is_supplier end) and (lower(name), id) > (nm, p_record) order by lower(name), id limit 1;
  elsif p_kind = 'item' then select lower(name) into nm from public.items where company_id = p_company and id = p_record;
    select id into p from public.items where company_id = p_company and (lower(name), id) < (nm, p_record) order by lower(name) desc, id desc limit 1; select id into n from public.items where company_id = p_company and (lower(name), id) > (nm, p_record) order by lower(name), id limit 1;
  elsif p_kind = 'quote' then
    select x.id into p from public.quotes x, public.quotes q where q.company_id = p_company and q.id = p_record and x.company_id = p_company and (x.quote_date, x.created_at, x.id) > (q.quote_date, q.created_at, q.id) order by x.quote_date, x.created_at, x.id limit 1;
    select x.id into n from public.quotes x, public.quotes q where q.company_id = p_company and q.id = p_record and x.company_id = p_company and (x.quote_date, x.created_at, x.id) < (q.quote_date, q.created_at, q.id) order by x.quote_date desc, x.created_at desc, x.id desc limit 1;
  else perform private.fail('invalid_input', 'This list has no order.'); end if;
  return jsonb_build_object('previous', p, 'next', n);
end $function$;
