-- ---------- reading values out of a form ----------
create function private.j_int(p jsonb, p_key text, p_label text, p_min bigint, p_max bigint, p_default bigint) returns bigint language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p ->> p_key, '')), '');
begin
  if v is null then if p_default is null then perform private.fail('invalid_input', p_label || ' is required.'); end if; return p_default; end if;
  if v !~ '^-?\d{1,12}$' or v::bigint not between p_min and p_max then perform private.fail('invalid_input', p_label || ' is not valid.'); end if;
  return v::bigint;
end $$;
create function private.j_uuid(p jsonb, p_key text) returns uuid language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p ->> p_key, '')), '');
begin
  if v is not null and v !~ '^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$' then perform private.fail('invalid_input', 'Reload the page and try again.'); end if; return v::uuid;
end $$;
create function private.j_date(p jsonb, p_key text, p_label text, p_default date) returns date language plpgsql stable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p ->> p_key, '')), ''); d date;
begin
  if v is null then d := p_default; else
    begin if v !~ '^\d{4}-\d\d-\d\d$' then raise exception 'bad'; end if; d := v::date; exception when others then perform private.fail('invalid_input', p_label || ' is not a valid date.'); end; end if;
  if d is null then perform private.fail('invalid_input', p_label || ' is required.'); end if;
  if d not between date '2000-01-01' and current_date + 730 then perform private.fail('invalid_input', p_label || ' is too far away.'); end if;
  return d;
end $$;

-- ---------- contacts ----------
create function api.save_contact(p_key uuid, p_company uuid, p_contact uuid, p_version int, p_details jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; c public.contacts; n public.contacts;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'save_contact', jsonb_build_array(p_company, p_contact, p_version, p_details)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if jsonb_typeof(p_details) is distinct from 'object' then perform private.fail('invalid_input', 'The details could not be read.'); end if;
  n.name := private.clean_text(p_details ->> 'name', 'Name', 120, true); n.is_customer := coalesce(p_details ->> 'is_customer', '') = 'true'; n.is_supplier := coalesce(p_details ->> 'is_supplier', '') = 'true';
  if not (n.is_customer or n.is_supplier) then perform private.fail('invalid_input', 'Choose customer, supplier or both.'); end if;
  n.email := private.clean_email(p_details ->> 'email', 'Email', false); n.phone := private.clean_text(p_details ->> 'phone', 'Phone', 40, false); n.address := private.clean_text(p_details ->> 'address', 'Address', 500, false);
  n.delivery_address := private.clean_text(p_details ->> 'delivery_address', 'Delivery address', 500, false); n.vat_number := upper(private.clean_text(p_details ->> 'vat_number', 'VAT number', 20, false));
  n.terms_days := private.j_int(p_details, 'terms_days', 'Payment terms', 0, 365, 30); n.is_active := coalesce(p_details ->> 'is_active', 'true') = 'true';
  if nullif(btrim(coalesce(p_details ->> 'credit_limit', '')), '') is not null then n.credit_limit := private.j_int(p_details, 'credit_limit', 'Credit limit', 0, 99999999999, null); end if;
  if p_contact is null then
    insert into public.contacts (company_id, name, is_customer, is_supplier, email, phone, address, delivery_address, vat_number, terms_days, credit_limit, is_active)
    values (p_company, n.name, n.is_customer, n.is_supplier, n.email, n.phone, n.address, n.delivery_address, n.vat_number, n.terms_days, n.credit_limit, true) returning * into c;
  else
    select * into c from public.contacts where company_id = p_company and id = p_contact; if c.id is null then perform private.fail('not_found', 'Contact not found.'); end if;
    if c.version is distinct from p_version then perform private.fail('changed_elsewhere', 'Someone else changed this contact. Reload the page to see the latest.'); end if;
    if private.company_role(p_company) = 'bookkeeper' and n.credit_limit is distinct from c.credit_limit then perform private.fail('not_allowed', 'Only an owner or accountant can change a credit limit.'); end if;
    if c.is_customer and not n.is_customer and (exists (select 1 from public.documents where company_id = p_company and contact_id = c.id and side = 'sales') or exists (select 1 from public.payments where company_id = p_company and contact_id = c.id and side = 'sales')) then perform private.fail('contact_in_use', 'This contact has sales, so it must stay a customer.'); end if;
    if c.is_supplier and not n.is_supplier and (exists (select 1 from public.documents where company_id = p_company and contact_id = c.id and side = 'purchases') or exists (select 1 from public.payments where company_id = p_company and contact_id = c.id and side = 'purchases')) then perform private.fail('contact_in_use', 'This contact has purchases, so it must stay a supplier.'); end if;
    if c.is_active and not n.is_active and exists (select 1 from private.open_items(p_company, 'infinity') o where o.contact_id = c.id and o.remaining <> 0) then perform private.fail('contact_in_use', 'Settle the open items before you switch this contact off.'); end if;
    update public.contacts set name = n.name, is_customer = n.is_customer, is_supplier = n.is_supplier, email = n.email, phone = n.phone, address = n.address, delivery_address = n.delivery_address, vat_number = n.vat_number, terms_days = n.terms_days, credit_limit = n.credit_limit, is_active = n.is_active, version = version + 1, updated_at = now() where id = c.id;
  end if;
  perform private.finish_request(p_key, to_jsonb(c.id)); return c.id;
end $$;
create function api.delete_contact(p_key uuid, p_company uuid, p_contact uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'delete_contact', jsonb_build_array(p_company, p_contact)) is not null then return; end if;
  if not exists (select 1 from public.contacts where company_id = p_company and id = p_contact) then perform private.fail('not_found', 'Contact not found.'); end if;
  if exists (select 1 from public.documents where company_id = p_company and contact_id = p_contact) or exists (select 1 from public.payments where company_id = p_company and contact_id = p_contact) then perform private.fail('contact_in_use', 'This contact has history, so it cannot be deleted. Switch it off instead.'); end if;
  delete from public.contacts where company_id = p_company and id = p_contact;
end $$;

create function private.check_contact(p_company uuid, p_contact uuid, p_side public.trade_side) returns public.contacts language plpgsql stable security definer set search_path = '' as $$
declare c public.contacts; who text := case p_side when 'sales' then 'customer' else 'supplier' end;
begin
  select * into c from public.contacts where company_id = p_company and id = p_contact;
  if c.id is null then perform private.fail('contact_not_found', format('Choose a %s.', who)); end if;
  if not (case p_side when 'sales' then c.is_customer else c.is_supplier end) then perform private.fail('contact_not_found', format('%s is not set up as a %s.', c.name, who)); end if;
  return c;
end $$;
create function private.check_bank(p_company uuid, p_account uuid) returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.accounts where company_id = p_company and id = p_account and is_bank and is_active) then perform private.fail('account_not_found', 'Choose a bank or cash account.'); end if;
end $$;
create function private.system_account(p_company uuid, p_key text) returns uuid language sql stable security definer set search_path = '' as $$ select id from public.accounts where company_id = p_company and system_key = p_key $$;
create function private.next_number(p_company uuid, p_kind text, p_prefix text) returns text language plpgsql security definer set search_path = '' as $$
declare n bigint;
begin
  insert into private.number_sequences as s (company_id, kind, last) values (p_company, p_kind, 1) on conflict (company_id, kind) do update set last = s.last + 1 returning last into n;
  return p_prefix || lpad(n::text, greatest(4, length(n::text)), '0');
end $$;
-- One ledger line from a signed amount: positive is a debit. Zero gives nothing.
create function private.entry(p_account uuid, p_amount bigint, p_contact uuid, p_note text) returns jsonb language sql immutable set search_path = '' as $$
  select case when p_amount = 0 then '[]'::jsonb else jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('account_id', p_account, 'debit', greatest(p_amount, 0), 'credit', greatest(-p_amount, 0), 'contact_id', p_contact, 'description', p_note))) end;
$$;

-- ---------- documents ----------
-- Checks a document and works out every amount. Used for the preview, saving and approval, so all three always agree.
-- Each line: quantity x price, less line and document discount, rounded once to the nearest penny. VAT is then rounded to the
-- nearest penny on each line, a method that VAT Notice 700, paragraph 17.5 allows.
create function private.price_document(p_company uuid, p_type public.document_type, p jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare s public.trade_side := private.side_of(p_type); reg boolean; c public.contacts; a public.accounts; v private.vat_codes; o public.documents; x jsonb; ls jsonb := '[]'; n int := 0; adj int; adjusted boolean := false; dd int; ld int; q text; pr bigint;
  amt numeric; nt bigint; vt bigint; tn numeric := 0; tv numeric := 0; doc_d date; tax_d date; due_d date; incl boolean := coalesce(p ->> 'includes_vat', '') = 'true'; bank uuid; ref text; cid uuid; oid uuid; cr record;
begin
  if jsonb_typeof(p) is distinct from 'object' or p_type is null then perform private.fail('invalid_input', 'The document could not be read.'); end if;
  select vat_registered into reg from public.companies where id = p_company;
  cid := private.j_uuid(p, 'contact_id'); if cid is not null or p_type <> 'expense' then c := private.check_contact(p_company, cid, s); if not c.is_active then perform private.fail('contact_inactive', c.name || ' is switched off.'); end if; end if;
  doc_d := private.j_date(p, 'doc_date', 'Date', null); tax_d := private.j_date(p, 'tax_point', 'Tax point', doc_d);
  due_d := case when p_type in ('invoice', 'bill') then private.j_date(p, 'due_date', 'Due date', doc_d + coalesce(c.terms_days, 0)) else doc_d end;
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
    if a.system_key is not null or a.is_bank or (case s when 'sales' then a.type <> 'income' else a.type not in ('expense', 'asset') end) then perform private.fail('account_not_found', format('Line %s: %s %s cannot be used here.', n, a.code, a.name)); end if;
    if not a.is_active then perform private.fail('account_inactive', format('Line %s: %s %s is switched off.', n, a.code, a.name)); end if;
    select * into v from private.vat_codes where code = x ->> 'vat_code' and tax_d between valid_from and coalesce(valid_to, 'infinity');
    if v.code is null then perform private.fail('invalid_input', format('Line %s: choose a VAT rate that applies on %s.', n, private.uk_date(tax_d))); end if;
    if not reg and v.code <> 'outside' then perform private.fail('not_vat_registered', format('Line %s: this company is not VAT registered, so choose "No VAT (outside scope)".', n)); end if;
    amt := round(q::numeric * pr * (10000 - ld) * (10000 - dd) / 100000000); if abs(amt) > 99999999999 then perform private.fail('invalid_input', format('Line %s: the amount is too large.', n)); end if;
    if incl then vt := round(amt * v.rate_bp / (10000 + v.rate_bp)); nt := amt - vt; else nt := amt; vt := round(amt * v.rate_bp / 10000); end if;
    if adj <> 0 and not adjusted and v.rate_bp > 0 and nt > 0 then vt := vt + adj; if incl then nt := nt - adj; end if; adjusted := true; if vt < 0 or nt <= 0 then perform private.fail('invalid_input', 'The VAT adjustment is too large.'); end if; end if;
    tn := tn + nt; tv := tv + vt;
    ls := ls || jsonb_build_object('description', private.clean_text(x ->> 'description', format('Line %s: the description', n), 300, true), 'quantity', q, 'unit_price', pr, 'discount_bp', ld, 'account_id', a.id, 'vat_code', v.code, 'vat_name', v.name, 'rate_bp', v.rate_bp, 'net', nt, 'vat', vt);
  end loop;
  if adj <> 0 and not adjusted then perform private.fail('invalid_input', 'VAT can only be adjusted when a line has VAT.'); end if;
  if tn + tv <= 0 then perform private.fail('invalid_input', 'The total must be more than zero.'); end if; if tn + tv > 99999999999 then perform private.fail('invalid_input', 'The total is too large. The limit is £999,999,999.99.'); end if;
  return jsonb_build_object('contact_id', c.id, 'doc_date', doc_d, 'tax_point', tax_d, 'due_date', due_d, 'bank_account_id', bank, 'original_id', oid, 'reference', ref, 'notes', private.clean_text(p ->> 'notes', 'Notes', 1000, false),
    'delivery_address', private.clean_text(p ->> 'delivery_address', 'Delivery address', 500, false), 'includes_vat', incl, 'discount_bp', dd, 'vat_adjustment', adj, 'lines', ls, 'net', tn::bigint, 'vat', tv::bigint, 'total', (tn + tv)::bigint);
end $$;

-- Rules that matter only when a document posts or goes for approval.
create function private.check_document(d public.documents, p_over_limit boolean) returns void
language plpgsql stable security definer set search_path = '' as $$
declare lim bigint; owed bigint; o public.documents; cn bigint; cv bigint; c public.contacts;
begin
  perform private.check_date(d.company_id, d.posting_date, d.type::text::public.journal_source, false);
  if d.tax_point <= private.locked_to(d.company_id) then perform private.fail('period_locked', format('The tax point %s is in a locked period. The books are locked up to %s.', private.uk_date(d.tax_point), private.uk_date(private.locked_to(d.company_id)))); end if;
  if d.side = 'purchases' and d.reference is not null and d.contact_id is not null then
    select * into o from public.documents x where x.company_id = d.company_id and x.type = d.type and x.contact_id = d.contact_id and lower(x.reference) = lower(d.reference) and x.id <> d.id and x.status in ('approved', 'submitted') limit 1;
    if o.id is not null then perform private.fail('duplicate_reference', format('%s already has a %s with the reference %s, dated %s.', (select name from public.contacts where id = d.contact_id), lower(private.document_name(d.type)), d.reference, private.uk_date(o.doc_date))); end if;
  end if;
  if d.original_id is not null then
    select * into o from public.documents where id = d.original_id; if o.status <> 'approved' then perform private.fail('not_found', 'The original document has been voided.'); end if;
    if d.posting_date < o.posting_date then perform private.fail('invalid_input', format('The credit note cannot be dated before the original, %s.', private.uk_date(o.posting_date))); end if;
    select coalesce(sum(net), 0), coalesce(sum(vat), 0) into cn, cv from public.documents where company_id = d.company_id and original_id = d.original_id and id <> d.id and status in ('approved', 'submitted');
    if cn + cv + d.total > o.total or cv + d.vat > o.vat then perform private.fail('over_credited', format('%s was for £%s including £%s VAT, and £%s including £%s VAT is already credited. This credit note is for more than what is left.', o.number, private.money(o.total), private.money(o.vat), private.money(cn + cv), private.money(cv))); end if;
  end if;
  if d.type = 'invoice' then
    select * into c from public.contacts where id = d.contact_id;
    if c.credit_limit is not null then
      select coalesce(sum(case when i.type = 'invoice' then i.remaining else -i.remaining end), 0) into owed from private.open_items(d.company_id, 'infinity') i where i.contact_id = c.id and i.side = 'sales';
      if owed + d.total > c.credit_limit and not (p_over_limit and private.company_role(d.company_id) in ('owner', 'accountant')) then
        perform private.fail('over_credit_limit', format('This takes %s to £%s, over the credit limit of £%s. An owner or accountant can allow it.', c.name, private.money(owed + d.total), private.money(c.credit_limit))); end if;
    end if;
  end if;
end $$;

-- Numbers a document, posts it and records the names and addresses it was issued with.
create function private.post_document(p_document uuid, p_key uuid, p_decided boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare d public.documents; co public.companies; c public.contacts; sg int; ls jsonb := '[]'; x jsonb; num text; who text; j uuid; reg boolean;
begin
  select * into d from public.documents where id = p_document for update; select * into co from public.companies where id = d.company_id; reg := co.vat_registered; if d.contact_id is not null then select * into c from public.contacts where id = d.contact_id; end if;
  sg := case when d.type in ('invoice', 'supplier_credit') then -1 else 1 end; -- the income or cost side: debit is positive
  for x in select value from jsonb_array_elements(d.lines) loop
    if (x ->> 'net')::bigint <> 0 then ls := ls || jsonb_build_array((private.entry((x ->> 'account_id')::uuid, sg * (x ->> 'net')::bigint, d.contact_id, x ->> 'description') -> 0)
      || case when reg then jsonb_build_object('tax_point', d.tax_point, 'vat_code', x ->> 'vat_code', 'vat_side', d.side, 'vat_net', case when d.type in ('sales_credit', 'supplier_credit') then -1 else 1 end * (x ->> 'net')::bigint, 'vat_amount', case when d.type in ('sales_credit', 'supplier_credit') then -1 else 1 end * (x ->> 'vat')::bigint) else '{}'::jsonb end); end if;
  end loop;
  num := private.next_number(d.company_id, d.type::text, case d.type when 'invoice' then 'INV-' when 'sales_credit' then 'CN-' when 'bill' then 'BILL-' when 'supplier_credit' then 'SC-' else 'EXP-' end); who := coalesce(c.name, 'No supplier');
  ls := ls || private.entry(private.system_account(d.company_id, 'vat_control'), sg * d.vat, d.contact_id, 'VAT')
    || private.entry(case when d.type = 'expense' then d.bank_account_id else private.system_account(d.company_id, case d.side when 'sales' then 'trade_debtors' else 'trade_creditors' end) end, -sg * d.total, d.contact_id, who);
  j := private.post_journal(d.company_id, d.posting_date, d.type::text::public.journal_source, d.id, left(private.document_name(d.type) || ' ' || num || ' ' || who, 300), ls, d.created_by, p_key);
  update public.documents set status = 'approved', number = num, journal_id = j, submitted_by = coalesce(submitted_by, auth.uid()), submitted_at = coalesce(submitted_at, now()), decided_by = case when p_decided then auth.uid() end, decided_at = case when p_decided then now() end, decision_reason = null, version = version + 1, updated_at = now(),
    snapshot = jsonb_build_object('company', jsonb_build_object('name', co.name, 'address', co.address, 'email', co.email, 'vat_number', co.vat_number), 'contact', case when c.id is not null then jsonb_build_object('name', c.name, 'address', c.address, 'vat_number', c.vat_number) end, 'original_number', (select number from public.documents where id = d.original_id)) where id = d.id;
  return j;
end $$;

create function private.take_document(p_document uuid, p_version int, p_roles public.company_role[], variadic p_status public.document_status[]) returns public.documents
language plpgsql security definer set search_path = '' as $$
declare d public.documents; c uuid;
begin
  select company_id into c from public.documents where id = p_document;
  if c is null or private.company_role(c) is null then perform private.fail('not_found', 'Document not found.'); end if;
  perform private.lock_company(c, variadic p_roles);
  select * into d from public.documents where id = p_document for update;
  if d.id is null then perform private.fail('not_found', 'Document not found.'); end if;
  if d.version is distinct from p_version then perform private.fail('changed_elsewhere', 'Someone else changed this document. Reload the page to see the latest.'); end if;
  if not d.status = any (p_status) then perform private.fail('wrong_status', case d.status when 'submitted' then 'This document is waiting for approval.' when 'approved' then 'This document is already approved.' when 'void' then 'This document is void.' when 'rejected' then 'This document was rejected.' else 'This document has not been sent for approval.' end); end if;
  return d;
end $$;

create function api.preview_document(p_company uuid, p_type public.document_type, p_details jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper'); return private.price_document(p_company, p_type, p_details); end $$;

-- p_document null makes a new draft. With p_submit it is also approved, or sent for approval if it reaches the limit.
create function api.save_document(p_key uuid, p_company uuid, p_document uuid, p_version int, p_type public.document_type, p_details jsonb, p_submit boolean, p_over_limit boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; d public.documents; v jsonb; r jsonb; lim bigint; st text := 'draft';
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'save_document', jsonb_build_array(p_company, p_document, p_version, p_type, p_details, p_submit, p_over_limit)); if prior is not null then return prior -> 'response'; end if;
  if p_document is not null then d := private.take_document(p_document, p_version, array['owner', 'accountant', 'bookkeeper']::public.company_role[], 'draft', 'rejected'); if d.company_id <> p_company or d.type is distinct from p_type then perform private.fail('not_found', 'Document not found.'); end if; end if;
  v := private.price_document(p_company, p_type, p_details);
  if p_document is null then
    insert into public.documents (company_id, type, contact_id, doc_date, tax_point, due_date, posting_date, reference, notes, delivery_address, bank_account_id, original_id, includes_vat, discount_bp, vat_adjustment, lines, net, vat, total, over_limit, created_by, updated_by)
    values (p_company, p_type, (v ->> 'contact_id')::uuid, (v ->> 'doc_date')::date, (v ->> 'tax_point')::date, (v ->> 'due_date')::date, (v ->> 'doc_date')::date, v ->> 'reference', v ->> 'notes', v ->> 'delivery_address', (v ->> 'bank_account_id')::uuid, (v ->> 'original_id')::uuid, (v ->> 'includes_vat')::boolean, (v ->> 'discount_bp')::int, (v ->> 'vat_adjustment')::int, v -> 'lines', (v ->> 'net')::bigint, (v ->> 'vat')::bigint, (v ->> 'total')::bigint, coalesce(p_over_limit, false), auth.uid(), auth.uid()) returning * into d;
  else
    update public.documents set contact_id = (v ->> 'contact_id')::uuid, doc_date = (v ->> 'doc_date')::date, tax_point = (v ->> 'tax_point')::date, due_date = (v ->> 'due_date')::date, posting_date = (v ->> 'doc_date')::date, reference = v ->> 'reference', notes = v ->> 'notes', delivery_address = v ->> 'delivery_address', bank_account_id = (v ->> 'bank_account_id')::uuid, original_id = (v ->> 'original_id')::uuid,
      includes_vat = (v ->> 'includes_vat')::boolean, discount_bp = (v ->> 'discount_bp')::int, vat_adjustment = (v ->> 'vat_adjustment')::int, lines = v -> 'lines', net = (v ->> 'net')::bigint, vat = (v ->> 'vat')::bigint, total = (v ->> 'total')::bigint, over_limit = coalesce(p_over_limit, false), status = 'draft', updated_by = auth.uid(), version = version + 1, updated_at = now() where id = d.id returning * into d;
  end if;
  if p_submit then
    perform private.check_document(d, p_over_limit); select document_approval_limit into lim from public.companies where id = p_company;
    if d.total >= lim then st := 'submitted'; update public.documents set status = 'submitted', submitted_by = auth.uid(), submitted_at = now(), decided_by = null, decided_at = null, decision_reason = null, version = version + 1, updated_at = now() where id = d.id;
    else st := 'approved'; perform private.post_document(d.id, p_key, false); end if;
  end if;
  r := jsonb_build_object('status', st, 'document_id', d.id); perform private.finish_request(p_key, r); return r;
end $$;

create function api.approve_document(p_key uuid, p_document uuid, p_version int, p_over_limit boolean default false) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); prior jsonb; d public.documents; v jsonb; r jsonb;
begin
  prior := private.begin_request(p_key, 'approve_document', jsonb_build_array(p_document, p_version, p_over_limit)); if prior is not null then return prior -> 'response'; end if;
  d := private.take_document(p_document, p_version, array['owner', 'accountant']::public.company_role[], 'submitted');
  if u in (d.created_by, d.updated_by, d.submitted_by) and (select separate_approver from public.companies where id = d.company_id) then perform private.fail('needs_other_person', 'A different person must approve this, because you prepared it.'); end if;
  v := private.price_document(d.company_id, d.type, to_jsonb(d)); -- everything is checked and worked out again
  if v -> 'lines' is distinct from d.lines or (v ->> 'total')::bigint <> d.total then perform private.fail('changed_elsewhere', 'The amounts have changed since this was sent for approval. Reject it so it can be checked.'); end if;
  if p_over_limit and not d.over_limit then update public.documents set over_limit = true where id = d.id; end if;
  perform private.check_document(d, p_over_limit); perform private.post_document(d.id, p_key, true);
  r := jsonb_build_object('status', 'approved', 'document_id', d.id); perform private.finish_request(p_key, r); return r;
end $$;
create function api.reject_document(p_key uuid, p_document uuid, p_version int, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); d public.documents; why text;
begin
  if private.begin_request(p_key, 'reject_document', jsonb_build_array(p_document, p_version, p_reason)) is not null then return; end if;
  d := private.take_document(p_document, p_version, array['owner', 'accountant']::public.company_role[], 'submitted'); why := private.clean_text(p_reason, 'A reason', 500, true); perform set_config('app.reason', why, true);
  update public.documents set status = 'rejected', decided_by = u, decided_at = now(), decision_reason = why, version = version + 1, updated_at = now() where id = d.id;
end $$;
create function api.withdraw_document(p_key uuid, p_document uuid, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); d public.documents;
begin
  if private.begin_request(p_key, 'withdraw_document', jsonb_build_array(p_document, p_version)) is not null then return; end if;
  d := private.take_document(p_document, p_version, array['owner', 'accountant', 'bookkeeper']::public.company_role[], 'submitted');
  if u not in (d.created_by, d.updated_by, d.submitted_by) then perform private.fail('not_allowed', 'Only someone who prepared this can take it back. You can reject it instead.'); end if;
  update public.documents set status = 'draft', submitted_by = null, submitted_at = null, version = version + 1, updated_at = now() where id = d.id;
end $$;
create function api.delete_document(p_key uuid, p_document uuid, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
declare d public.documents;
begin
  perform private.require_user(); if private.begin_request(p_key, 'delete_document', jsonb_build_array(p_document, p_version)) is not null then return; end if;
  d := private.take_document(p_document, p_version, array['owner', 'accountant', 'bookkeeper']::public.company_role[], 'draft', 'rejected'); delete from public.documents where id = d.id;
end $$;

-- The day an earlier allocation of this item was last removed. New ones can't be dated before it, so old balances stay correct.
create function private.last_removed(p_company uuid, p_document uuid, p_payment uuid) returns date language sql stable security definer set search_path = '' as $$
  select coalesce(max(removed_on), '-infinity') from public.allocations where company_id = p_company and removed_on is not null and (p_document in (to_document_id, from_document_id) or p_payment in (from_payment_id, to_payment_id));
$$;

create function api.void_document(p_key uuid, p_document uuid, p_version int, p_date date, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); d public.documents; why text; j uuid; l date;
begin
  if private.begin_request(p_key, 'void_document', jsonb_build_array(p_document, p_version, p_date, p_reason)) is not null then return; end if;
  d := private.take_document(p_document, p_version, array['owner', 'accountant']::public.company_role[], 'approved'); why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true);
  if exists (select 1 from public.allocations where company_id = d.company_id and d.id in (to_document_id, from_document_id) and removed_on is null) then perform private.fail('has_allocations', 'Remove its payments, credits and refunds first, then void it.'); end if;
  if exists (select 1 from public.documents where company_id = d.company_id and original_id = d.id and status in ('approved', 'submitted')) then perform private.fail('has_credit_notes', 'Void its credit notes first.'); end if;
  l := private.last_removed(d.company_id, d.id, null); if p_date < l then perform private.fail('invalid_input', format('Use a date on or after %s, when its last payment or credit was removed.', private.uk_date(l))); end if;
  j := private.reverse_journal(d.company_id, d.journal_id, p_date, 'void ' || d.number || ', ' || why, u, p_key);
  update public.documents set status = 'void', void_date = p_date, void_journal_id = j, decision_reason = why, decided_by = u, decided_at = now(), version = version + 1, updated_at = now() where id = d.id;
end $$;

create function api.set_document_approval_limit(p_key uuid, p_company uuid, p_version int, p_limit bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner');
  if private.begin_request(p_key, 'set_document_approval_limit', jsonb_build_array(p_company, p_version, p_limit)) is not null then return; end if;
  if p_limit not between 0 and 99999999999 then perform private.fail('invalid_input', 'Enter an amount of zero or more.'); end if;
  update public.companies set document_approval_limit = p_limit, version = version + 1, updated_at = now() where id = p_company and version = p_version;
  if not found then perform private.fail('changed_elsewhere', 'Someone else changed these settings. Reload the page to see the latest, then try again.'); end if;
end $$;
