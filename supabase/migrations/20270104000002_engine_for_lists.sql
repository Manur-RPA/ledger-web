-- Earlier functions, extended. Each replaces the previous version and keeps its rules.

-- Where a document line can post. Money held for or owed to someone else (a liability, such as residents' pocket money) is allowed, but it is not a sale or a cost, so it never has VAT.
create function private.usable_on(a public.accounts, p_side public.trade_side) returns boolean language sql immutable set search_path = '' as $$
  select a.system_key is null and not a.is_bank and a.type::text = any (case p_side when 'sales' then array['income', 'liability'] else array['expense', 'asset', 'liability'] end) $$;

CREATE OR REPLACE FUNCTION private.price_document(p_company uuid, p_type document_type, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.trade_side := private.side_of(p_type); reg boolean; c public.contacts; a public.accounts; v private.vat_codes; o public.documents; x jsonb; ls jsonb := '[]'; n int := 0; adj int; adjusted boolean := false; dd int; ld int; q text; pr bigint;
  amt numeric; nt bigint; vt bigint; tn numeric := 0; tv numeric := 0; doc_d date; tax_d date; due_d date; incl boolean := coalesce(p ->> 'includes_vat', '') = 'true'; bank uuid; ref text; cid uuid; oid uuid; cr record;
begin
  if jsonb_typeof(p) is distinct from 'object' or p_type is null then perform private.fail('invalid_input', 'The document could not be read.'); end if;
  select vat_registered into reg from public.companies where id = p_company;
  cid := private.j_uuid(p, 'contact_id'); if cid is not null or p_type <> 'expense' then c := private.check_contact(p_company, cid, s); if not c.is_active then perform private.fail('contact_inactive', c.name || ' is switched off.'); end if; end if;
  doc_d := private.j_date(p, 'doc_date', 'Date', null); tax_d := private.j_date(p, 'tax_point', 'Tax point', doc_d);
  due_d := case when p_type in ('invoice', 'bill') then private.j_date(p, 'due_date', 'Due date', doc_d + private.j_int(p, 'terms_days', 'Payment terms', 0, 365, coalesce(c.terms_days, 0))::int) else doc_d end;
  if due_d < doc_d then perform private.fail('invalid_input', 'The due date cannot be before the document date.'); end if;
  if doc_d > current_date + 366 or tax_d > current_date + 366 then perform private.fail('invalid_input', 'Enter a date from 2000 up to a year from now.'); end if;
  if p_type = 'expense' then bank := private.j_uuid(p, 'bank_account_id'); perform private.check_bank(p_company, bank); end if;
  ref := private.clean_text(p ->> 'reference', 'Reference', 60, false); dd := private.j_int(p, 'discount_bp', 'Discount', 0, 10000, 0); adj := private.j_int(p, 'vat_adjustment', 'VAT adjustment', -100, 100, 0);
  if adj <> 0 and s = 'sales' then perform private.fail('invalid_input', 'VAT can only be adjusted on purchases.'); end if;
  oid := private.j_uuid(p, 'original_id');
  if oid is not null then
    if p_type not in ('sales_credit', 'supplier_credit') then perform private.fail('invalid_input', 'Only a credit note can refer to an original document.'); end if;
    select * into o from public.documents where company_id = p_company and id = oid;
    if o.id is null or o.status <> 'approved' or o.contact_id is distinct from c.id or o.type <> (case p_type when 'sales_credit' then 'invoice' else 'bill' end)::public.document_type then perform private.fail('not_found', format('Choose an approved %s for the same contact.', case s when 'sales' then 'invoice' else 'bill' end)); end if;
  end if;
  if jsonb_typeof(p -> 'lines') is distinct from 'array' or jsonb_array_length(p -> 'lines') = 0 then perform private.fail('invalid_input', 'Add at least one line.'); end if;
  if jsonb_array_length(p -> 'lines') > 100 then perform private.fail('invalid_input', 'A document can have up to 100 lines.'); end if;
  for x in select value from jsonb_array_elements(p -> 'lines') loop
    n := n + 1; q := btrim(coalesce(x ->> 'quantity', '')); if jsonb_typeof(x) <> 'object' or q !~ '^\d{1,8}(\.\d{1,4})?$' or q::numeric = 0 then perform private.fail('invalid_input', format('Line %s: enter a quantity above zero with up to 4 decimal places.', n)); end if;
    pr := private.j_int(x, 'unit_price', format('Line %s: the price', n), -99999999999, 99999999999, null); ld := private.j_int(x, 'discount_bp', format('Line %s: the discount', n), 0, 10000, 0);
    select * into a from public.accounts where company_id = p_company and id = private.j_uuid(x, 'account_id');
    if a.id is null then perform private.fail('account_not_found', format('Line %s: choose an account.', n)); end if;
    if not private.usable_on(a, s) then perform private.fail('account_not_found', format('Line %s: %s %s cannot be used here.', n, a.code, a.name)); end if;
    if not a.is_active then perform private.fail('account_inactive', format('Line %s: %s %s is switched off.', n, a.code, a.name)); end if;
    select * into v from private.vat_codes where code = x ->> 'vat_code' and tax_d between valid_from and coalesce(valid_to, 'infinity');
    if v.code is null then perform private.fail('invalid_input', format('Line %s: choose a VAT rate that applies on %s.', n, private.uk_date(tax_d))); end if;
    if a.type = 'liability' and v.code <> 'outside' then perform private.fail('invalid_input', format('Line %s: %s holds money for someone else, so choose "No VAT (outside scope)".', n, a.name)); end if;
    if private.j_uuid(x, 'item_id') is not null and not exists (select 1 from public.items where company_id = p_company and id = private.j_uuid(x, 'item_id')) then perform private.fail('not_found', format('Line %s: the product or service was not found.', n)); end if;
    if not reg and v.code <> 'outside' then perform private.fail('not_vat_registered', format('Line %s: this company is not VAT registered, so choose "No VAT (outside scope)".', n)); end if;
    amt := round(q::numeric * pr * (10000 - ld) * (10000 - dd) / 100000000); if abs(amt) > 99999999999 then perform private.fail('invalid_input', format('Line %s: the amount is too large.', n)); end if;
    if incl then vt := round(amt * v.rate_bp / (10000 + v.rate_bp)); nt := amt - vt; else nt := amt; vt := round(amt * v.rate_bp / 10000); end if;
    if adj <> 0 and not adjusted and v.rate_bp > 0 and nt > 0 then vt := vt + adj; if incl then nt := nt - adj; end if; adjusted := true; if vt < 0 or nt <= 0 then perform private.fail('invalid_input', 'The VAT adjustment is too large.'); end if; end if;
    tn := tn + nt; tv := tv + vt;
    ls := ls || (jsonb_build_object('description', private.clean_text(x ->> 'description', format('Line %s: the description', n), 300, true), 'quantity', q, 'unit_price', pr, 'discount_bp', ld, 'account_id', a.id, 'vat_code', v.code, 'vat_name', v.name, 'rate_bp', v.rate_bp, 'net', nt, 'vat', vt) || case when private.j_uuid(x, 'item_id') is null then '{}'::jsonb else jsonb_build_object('item_id', private.j_uuid(x, 'item_id')) end);
  end loop;
  if adj <> 0 and not adjusted then perform private.fail('invalid_input', 'VAT can only be adjusted when a line has VAT.'); end if;
  if tn + tv <= 0 then perform private.fail('invalid_input', 'The total must be more than zero.'); end if; if tn + tv > 99999999999 then perform private.fail('invalid_input', 'The total is too large. The limit is £999,999,999.99.'); end if;
  return jsonb_build_object('contact_id', c.id, 'doc_date', doc_d, 'tax_point', tax_d, 'due_date', due_d, 'bank_account_id', bank, 'original_id', oid, 'reference', ref, 'notes', private.clean_text(p ->> 'notes', 'Notes', 1000, false),
    'delivery_address', private.clean_text(p ->> 'delivery_address', 'Delivery address', 500, false), 'includes_vat', incl, 'discount_bp', dd, 'vat_adjustment', adj, 'lines', ls, 'net', tn::bigint, 'vat', tv::bigint, 'total', (tn + tv)::bigint);
end $function$;

CREATE OR REPLACE FUNCTION private.post_document(p_document uuid, p_key uuid, p_decided boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d public.documents; co public.companies; c public.contacts; sg int; ls jsonb := '[]'; x jsonb; num text; who text; j uuid; reg boolean;
begin
  select * into d from public.documents where id = p_document for update; select * into co from public.companies where id = d.company_id; reg := co.vat_registered; if d.contact_id is not null then select * into c from public.contacts where id = d.contact_id; end if;
  sg := case when d.type in ('invoice', 'supplier_credit') then -1 else 1 end; -- the income or cost side: debit is positive
  for x in select value from jsonb_array_elements(d.lines) loop
    if (x ->> 'net')::bigint <> 0 then ls := ls || jsonb_build_array((private.entry((x ->> 'account_id')::uuid, sg * (x ->> 'net')::bigint, d.contact_id, x ->> 'description') -> 0)
      || case when reg and (select type from public.accounts where company_id = d.company_id and id = (x ->> 'account_id')::uuid) <> 'liability' then jsonb_build_object('tax_point', d.tax_point, 'vat_code', x ->> 'vat_code', 'vat_side', d.side, 'vat_net', case when d.type in ('sales_credit', 'supplier_credit') then -1 else 1 end * (x ->> 'net')::bigint, 'vat_amount', case when d.type in ('sales_credit', 'supplier_credit') then -1 else 1 end * (x ->> 'vat')::bigint) else '{}'::jsonb end); end if;
  end loop;
  num := private.next_number(d.company_id, d.type::text, case d.type when 'invoice' then 'INV-' when 'sales_credit' then 'CN-' when 'bill' then 'BILL-' when 'supplier_credit' then 'SC-' else 'EXP-' end); who := coalesce(c.name, 'No supplier');
  ls := ls || private.entry(private.system_account(d.company_id, 'vat_control'), sg * d.vat, d.contact_id, 'VAT')
    || private.entry(case when d.type = 'expense' then d.bank_account_id else private.system_account(d.company_id, case d.side when 'sales' then 'trade_debtors' else 'trade_creditors' end) end, -sg * d.total, d.contact_id, who);
  j := private.post_journal(d.company_id, d.posting_date, d.type::text::public.journal_source, d.id, left(private.document_name(d.type) || ' ' || num || ' ' || who, 300), ls, d.created_by, p_key);
  update public.documents set status = 'approved', number = num, journal_id = j, submitted_by = coalesce(submitted_by, auth.uid()), submitted_at = coalesce(submitted_at, now()), decided_by = case when p_decided then auth.uid() end, decided_at = case when p_decided then now() end, decision_reason = null, version = version + 1, updated_at = now(),
    snapshot = jsonb_build_object('company', jsonb_build_object('name', co.name, 'address', co.address, 'email', co.email, 'vat_number', co.vat_number, 'payment_details', co.payment_details), 'contact', case when c.id is not null then jsonb_build_object('name', c.name, 'address', c.address, 'vat_number', c.vat_number) end, 'original_number', (select number from public.documents where id = d.original_id)) where id = d.id;
  return j;
end $function$;

drop function api.record_payment(uuid, uuid, public.trade_side, uuid, uuid, date, bigint, text, jsonb);

-- p_method says how it was paid. A bank line that becomes a payment has none.
drop function private.new_payment(uuid, uuid, public.trade_side, uuid, uuid, date, bigint, text, jsonb);

CREATE OR REPLACE FUNCTION private.new_payment(p_key uuid, p_company uuid, p_side trade_side, p_contact uuid, p_bank uuid, p_date date, p_amount bigint, p_reference text, p_allocations jsonb, p_method uuid DEFAULT NULL)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pid uuid := gen_random_uuid(); c public.contacts; num text; j uuid; now_part bigint; sg int; ref text;
begin
  if p_side is null then perform private.fail('invalid_input', 'Choose money in or money out.'); end if; c := private.check_contact(p_company, p_contact, p_side); perform private.check_bank(p_company, p_bank); ref := private.clean_text(p_reference, 'Reference', 200, false);
  if p_method is not null and not exists (select 1 from public.payment_methods where company_id = p_company and id = p_method and is_active) then perform private.fail('not_found', 'Choose a payment method from the list.'); end if;
  if p_amount is null or p_amount not between 1 and 99999999999 then perform private.fail('invalid_input', 'Enter an amount above zero.'); end if;
  perform private.check_date(p_company, p_date, 'payment', false); perform private.check_targets(p_company, p_side, p_contact, coalesce(p_allocations, '[]'), p_amount);
  -- What settles something on the payment date goes straight to trade debtors or creditors. The rest starts as an advance.
  select coalesce(sum((x ->> 'amount')::bigint), 0) into now_part from jsonb_array_elements(coalesce(p_allocations, '[]')) x join public.documents d on d.id = (x ->> 'document_id')::uuid where greatest(d.posting_date, private.last_removed(p_company, d.id, null)) <= p_date;
  sg := private.sign_of(p_side); num := private.next_number(p_company, 'payment_' || p_side, case p_side when 'sales' then 'REC-' else 'PAY-' end);
  j := private.post_journal(p_company, p_date, 'payment', pid, left(format('Payment %s %s %s', case p_side when 'sales' then 'from' else 'to' end, c.name, num), 300),
    private.entry(p_bank, sg * p_amount, c.id, coalesce(ref, c.name)) || private.entry(private.trade_account(p_company, p_side), -sg * now_part, c.id, num) || private.entry(private.advance_account(p_company, p_side), -sg * (p_amount - now_part), c.id, num), auth.uid(), p_key);
  insert into public.payments (id, company_id, kind, side, number, contact_id, bank_account_id, payment_date, amount, reference, journal_id, created_by, method_id) values (pid, p_company, 'payment', p_side, num, c.id, p_bank, p_date, p_amount, ref, j, auth.uid(), p_method);
  perform private.allocate(p_company, pid, null, coalesce(p_allocations, '[]'), true, p_key);
  return pid;
end $function$;

CREATE OR REPLACE FUNCTION api.record_payment(p_key uuid, p_company uuid, p_side trade_side, p_contact uuid, p_bank uuid, p_date date, p_amount bigint, p_reference text, p_allocations jsonb, p_method uuid DEFAULT NULL)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare prior jsonb; pid uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'record_payment', jsonb_build_array(p_company, p_side, p_contact, p_bank, p_date, p_amount, p_reference, p_allocations, p_method)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  pid := private.new_payment(p_key, p_company, p_side, p_contact, p_bank, p_date, p_amount, p_reference, p_allocations, p_method);
  perform private.finish_request(p_key, to_jsonb(pid)); return pid;
end $function$;

CREATE OR REPLACE FUNCTION api.list_audit_events(p_company uuid, p_before bigint DEFAULT NULL::bigint, p_limit integer DEFAULT 50)
 RETURNS TABLE(id bigint, occurred_at timestamp with time zone, actor_id uuid, actor_name text, action text, entity text, entity_id text, subject text, old_values jsonb, new_values jsonb, reason text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        when 'payment_terms' then coalesce(a.new_values ->> 'name', (select x.name from public.payment_terms x where x.id::text = a.entity_id))
        when 'payment_methods' then coalesce(a.new_values ->> 'name', (select x.name from public.payment_methods x where x.id::text = a.entity_id))
        when 'items' then coalesce(a.new_values ->> 'name', (select x.name from public.items x where x.id::text = a.entity_id))
        when 'attachments' then (select x.file_name from public.attachments x where x.id::text = a.entity_id)
        when 'accounting_periods' then (select private.uk_date(x.start_date) || ' to ' || private.uk_date(x.end_date) from public.accounting_periods x where x.id::text = a.entity_id) end,
      a.old_values, a.new_values, a.reason
    from public.audit_log a left join public.profiles p on p.id = a.actor_id where a.company_id = p_company and (p_before is null or a.id < p_before) order by a.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $function$;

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
  if exists (select 1 from public.accounts where company_id = p_company and parent_id = p_account) then perform private.fail('account_in_use', 'Move the accounts under this one first.'); end if;
  delete from public.accounts where company_id = p_company and id = p_account;
end $function$;
