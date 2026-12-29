-- Money without a home sits in customer advances or supplier prepayments. Money that settles something sits in trade debtors or creditors.
-- Amounts below are signed for the sales side, where money comes in. The purchases side is the mirror image.
create function private.advance_account(p_company uuid, p_side public.trade_side) returns uuid language sql stable security definer set search_path = '' as $$ select private.system_account(p_company, case p_side when 'sales' then 'customer_advances' else 'supplier_prepayments' end) $$;
create function private.trade_account(p_company uuid, p_side public.trade_side) returns uuid language sql stable security definer set search_path = '' as $$ select private.system_account(p_company, case p_side when 'sales' then 'trade_debtors' else 'trade_creditors' end) $$;
create function private.sign_of(p_side public.trade_side) returns int language sql immutable set search_path = '' as $$ select case p_side when 'sales' then 1 else -1 end $$;

-- Reads [{document_id, amount}] and checks each against what is still unpaid.
create function private.check_targets(p_company uuid, p_side public.trade_side, p_contact uuid, p_list jsonb, p_available bigint) returns void
language plpgsql stable security definer set search_path = '' as $$
declare x jsonb; o record; a bigint; t bigint := 0; seen uuid[] := '{}'; i uuid;
begin
  if jsonb_typeof(p_list) is distinct from 'array' or jsonb_array_length(p_list) > 200 then perform private.fail('invalid_input', 'The allocations could not be read.'); end if;
  for x in select value from jsonb_array_elements(p_list) loop
    i := private.j_uuid(x, 'document_id'); a := private.j_int(x, 'amount', 'Amount to allocate', 1, 99999999999, null);
    select * into o from private.open_items(p_company, 'infinity') z where z.id = i and z.kind = 'document' and z.side = p_side and z.contact_id = p_contact and z.type in ('invoice', 'bill');
    if o.id is null then perform private.fail('not_found', format('Choose an approved %s for this contact.', case p_side when 'sales' then 'invoice' else 'bill' end)); end if;
    if i = any (seen) then perform private.fail('invalid_input', 'Each document can be listed once.'); end if; seen := seen || i;
    if a > o.remaining then perform private.fail('over_allocated', format('%s has only £%s left to pay.', o.number, private.money(o.remaining))); end if; t := t + a;
  end loop;
  if t > p_available then perform private.fail('over_allocated', format('Only £%s is available to allocate.', private.money(p_available))); end if;
end $$;

-- Links a payment or credit note to documents. Each link takes effect on the first day both sides exist and the books are open.
create function private.allocate(p_company uuid, p_payment uuid, p_credit uuid, p_list jsonb, p_new_payment boolean, p_key uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare x jsonb; d public.documents; p public.payments; c public.documents; f date; on_day date; al uuid; j uuid; a bigint; s public.trade_side; sg int; inside boolean;
begin
  if p_payment is not null then select * into p from public.payments where id = p_payment; f := p.payment_date; s := p.side; else select * into c from public.documents where id = p_credit; f := c.posting_date; s := c.side; end if; sg := private.sign_of(s);
  for x in select value from jsonb_array_elements(p_list) loop
    select * into d from public.documents where company_id = p_company and id = (x ->> 'document_id')::uuid; a := (x ->> 'amount')::bigint; al := gen_random_uuid(); j := null;
    on_day := greatest(f, d.posting_date, private.last_removed(p_company, d.id, null), private.last_removed(p_company, p_credit, p_payment), coalesce(private.locked_to(p_company) + 1, '-infinity'));
    inside := p_new_payment and on_day = f;
    if p_payment is not null and not inside then
      j := private.post_journal(p_company, on_day, 'allocation', al, left(format('%s allocated to %s', p.number, d.number), 300), private.entry(private.advance_account(p_company, s), sg * a, p.contact_id, d.number) || private.entry(private.trade_account(p_company, s), -sg * a, p.contact_id, p.number), auth.uid(), p_key);
    elsif p_credit is not null then perform private.check_date(p_company, on_day, 'allocation', false); end if;
    insert into public.allocations (id, company_id, from_payment_id, from_document_id, to_document_id, amount, allocated_on, journal_id, in_payment_journal, created_by) values (al, p_company, p_payment, p_credit, d.id, a, on_day, j, inside, auth.uid());
  end loop;
end $$;

create function api.record_payment(p_key uuid, p_company uuid, p_side public.trade_side, p_contact uuid, p_bank uuid, p_date date, p_amount bigint, p_reference text, p_allocations jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; pid uuid := gen_random_uuid(); c public.contacts; num text; j uuid; now_part bigint; sg int; ref text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'record_payment', jsonb_build_array(p_company, p_side, p_contact, p_bank, p_date, p_amount, p_reference, p_allocations)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if p_side is null then perform private.fail('invalid_input', 'Choose money in or money out.'); end if; c := private.check_contact(p_company, p_contact, p_side); perform private.check_bank(p_company, p_bank); ref := private.clean_text(p_reference, 'Reference', 200, false);
  if p_amount is null or p_amount not between 1 and 99999999999 then perform private.fail('invalid_input', 'Enter an amount above zero.'); end if;
  perform private.check_date(p_company, p_date, 'payment', false); perform private.check_targets(p_company, p_side, p_contact, coalesce(p_allocations, '[]'), p_amount);
  -- What settles something on the payment date goes straight to trade debtors or creditors. The rest starts as an advance.
  select coalesce(sum((x ->> 'amount')::bigint), 0) into now_part from jsonb_array_elements(coalesce(p_allocations, '[]')) x join public.documents d on d.id = (x ->> 'document_id')::uuid where greatest(d.posting_date, private.last_removed(p_company, d.id, null)) <= p_date;
  sg := private.sign_of(p_side); num := private.next_number(p_company, 'payment_' || p_side, case p_side when 'sales' then 'REC-' else 'PAY-' end);
  j := private.post_journal(p_company, p_date, 'payment', pid, left(format('Payment %s %s %s', case p_side when 'sales' then 'from' else 'to' end, c.name, num), 300),
    private.entry(p_bank, sg * p_amount, c.id, coalesce(ref, c.name)) || private.entry(private.trade_account(p_company, p_side), -sg * now_part, c.id, num) || private.entry(private.advance_account(p_company, p_side), -sg * (p_amount - now_part), c.id, num), auth.uid(), p_key);
  insert into public.payments (id, company_id, kind, side, number, contact_id, bank_account_id, payment_date, amount, reference, journal_id, created_by) values (pid, p_company, 'payment', p_side, num, c.id, p_bank, p_date, p_amount, ref, j, auth.uid());
  perform private.allocate(p_company, pid, null, coalesce(p_allocations, '[]'), true, p_key);
  perform private.finish_request(p_key, to_jsonb(pid)); return pid;
end $$;

-- p_from_kind is 'payment' or 'document' (a credit note).
create function private.take_source(p_company uuid, p_from_kind text, p_from uuid) returns table (side public.trade_side, contact_id uuid, number text, item_date date, remaining bigint)
language plpgsql stable security definer set search_path = '' as $$
begin
  return query select o.side, o.contact_id, o.number, coalesce((select d.posting_date from public.documents d where d.id = o.id), o.item_date), o.remaining from private.open_items(p_company, 'infinity') o where o.id = p_from and o.kind = p_from_kind and o.type in ('payment', 'sales_credit', 'supplier_credit');
  if not found then perform private.fail('not_found', 'Payment or credit note not found.'); end if;
end $$;

create function api.allocate(p_key uuid, p_company uuid, p_from_kind text, p_from uuid, p_allocations jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare s record;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  if private.begin_request(p_key, 'allocate', jsonb_build_array(p_company, p_from_kind, p_from, p_allocations)) is not null then return; end if;
  select * into s from private.take_source(p_company, p_from_kind, p_from); perform private.check_targets(p_company, s.side, s.contact_id, p_allocations, s.remaining);
  if jsonb_array_length(p_allocations) = 0 then perform private.fail('invalid_input', 'Enter an amount to allocate.'); end if;
  perform private.allocate(p_company, case p_from_kind when 'payment' then p_from end, case p_from_kind when 'document' then p_from end, p_allocations, false, p_key);
end $$;

create function api.remove_allocation(p_key uuid, p_company uuid, p_allocation uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.allocations; p public.payments; d public.documents; on_day date; j uuid; sg int;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  if private.begin_request(p_key, 'remove_allocation', jsonb_build_array(p_company, p_allocation)) is not null then return; end if;
  select * into a from public.allocations where company_id = p_company and id = p_allocation; if a.id is null then perform private.fail('not_found', 'Allocation not found.'); end if;
  if a.removed_on is not null then perform private.fail('wrong_status', 'This allocation has already been removed.'); end if;
  if a.to_payment_id is not null then perform private.fail('wrong_status', 'Reverse the refund instead.'); end if;
  select * into p from public.payments where id = a.from_payment_id; if p.kind = 'write_off' then perform private.fail('wrong_status', 'Reverse the write-off instead.'); end if;
  select * into d from public.documents where id = a.to_document_id; on_day := greatest(a.allocated_on, coalesce(private.locked_to(p_company) + 1, '-infinity'));
  if a.journal_id is not null then j := private.reverse_journal(p_company, a.journal_id, on_day, 'allocation removed', auth.uid(), p_key);
  elsif a.in_payment_journal then sg := private.sign_of(p.side);
    j := private.post_journal(p_company, on_day, 'allocation', a.id, left(format('%s no longer allocated to %s', p.number, d.number), 300), private.entry(private.trade_account(p_company, p.side), sg * a.amount, p.contact_id, d.number) || private.entry(private.advance_account(p_company, p.side), -sg * a.amount, p.contact_id, p.number), auth.uid(), p_key);
  else perform private.check_date(p_company, on_day, 'allocation', false); end if;
  update public.allocations set removed_on = on_day, removal_journal_id = j where id = a.id;
end $$;

-- Pays back an advance or a credit note, or records a supplier doing so.
create function api.record_refund(p_key uuid, p_company uuid, p_from_kind text, p_from uuid, p_bank uuid, p_date date, p_amount bigint, p_reference text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; s record; pid uuid := gen_random_uuid(); num text; j uuid; sg int; ref text; l date; nm text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'record_refund', jsonb_build_array(p_company, p_from_kind, p_from, p_bank, p_date, p_amount, p_reference)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  select * into s from private.take_source(p_company, p_from_kind, p_from); perform private.check_bank(p_company, p_bank); perform private.check_date(p_company, p_date, 'refund', false); ref := private.clean_text(p_reference, 'Reference', 200, false);
  if p_amount is null or p_amount < 1 then perform private.fail('invalid_input', 'Enter an amount above zero.'); end if;
  if p_amount > s.remaining then perform private.fail('over_allocated', format('%s has only £%s left to refund.', s.number, private.money(s.remaining))); end if;
  l := greatest(s.item_date, private.last_removed(p_company, case p_from_kind when 'document' then p_from end, case p_from_kind when 'payment' then p_from end)); if p_date < l then perform private.fail('invalid_input', format('Use a date on or after %s.', private.uk_date(l))); end if;
  select name into nm from public.contacts where id = s.contact_id; sg := private.sign_of(s.side); num := private.next_number(p_company, 'refund', 'REF-');
  j := private.post_journal(p_company, p_date, 'refund', pid, left(format('Refund %s %s %s', case s.side when 'sales' then 'to' else 'from' end, nm, num), 300),
    private.entry(case p_from_kind when 'payment' then private.advance_account(p_company, s.side) else private.trade_account(p_company, s.side) end, sg * p_amount, s.contact_id, s.number) || private.entry(p_bank, -sg * p_amount, s.contact_id, coalesce(ref, nm)), auth.uid(), p_key);
  insert into public.payments (id, company_id, kind, side, number, contact_id, bank_account_id, payment_date, amount, reference, journal_id, created_by) values (pid, p_company, 'refund', s.side, num, s.contact_id, p_bank, p_date, p_amount, ref, j, auth.uid());
  insert into public.allocations (company_id, from_payment_id, from_document_id, to_payment_id, amount, allocated_on, in_payment_journal, created_by) values (p_company, case p_from_kind when 'payment' then p_from end, case p_from_kind when 'document' then p_from end, pid, p_amount, p_date, true, auth.uid());
  perform private.finish_request(p_key, to_jsonb(pid)); return pid;
end $$;

-- The full amount goes to bad debts. VAT is not adjusted: bad debt relief has its own conditions and is claimed separately.
create function api.write_off(p_key uuid, p_company uuid, p_document uuid, p_date date, p_amount bigint, p_reason text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; o record; d public.documents; pid uuid := gen_random_uuid(); num text; j uuid; why text; l date;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'write_off', jsonb_build_array(p_company, p_document, p_date, p_amount, p_reason)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  select * into o from private.open_items(p_company, 'infinity') x where x.id = p_document and x.type = 'invoice'; if o.id is null then perform private.fail('not_found', 'Choose an approved invoice.'); end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true); perform private.check_date(p_company, p_date, 'write_off', false);
  if p_amount is null or p_amount < 1 then perform private.fail('invalid_input', 'Enter an amount above zero.'); end if; if p_amount > o.remaining then perform private.fail('over_allocated', format('%s has only £%s left to pay.', o.number, private.money(o.remaining))); end if;
  select * into d from public.documents where id = p_document; l := greatest(d.posting_date, private.last_removed(p_company, d.id, null)); if p_date < l then perform private.fail('invalid_input', format('Use a date on or after %s.', private.uk_date(l))); end if;
  num := private.next_number(p_company, 'write_off', 'WO-');
  j := private.post_journal(p_company, p_date, 'write_off', pid, left(format('Write-off %s of %s: %s', num, d.number, why), 300), private.entry(private.system_account(p_company, 'bad_debts'), p_amount, d.contact_id, d.number) || private.entry(private.trade_account(p_company, 'sales'), -p_amount, d.contact_id, num), auth.uid(), p_key);
  insert into public.payments (id, company_id, kind, side, number, contact_id, payment_date, amount, reference, journal_id, created_by) values (pid, p_company, 'write_off', 'sales', num, d.contact_id, p_date, p_amount, why, j, auth.uid());
  insert into public.allocations (company_id, from_payment_id, to_document_id, amount, allocated_on, in_payment_journal, created_by) values (p_company, pid, d.id, p_amount, p_date, true, auth.uid());
  perform private.finish_request(p_key, to_jsonb(pid)); return pid;
end $$;

-- Undoes a payment, refund or write-off: its own journal and every transfer made since.
create function api.reverse_payment(p_key uuid, p_company uuid, p_payment uuid, p_date date, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); p public.payments; a public.allocations; why text; j uuid; r uuid; l date;
begin
  perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'reverse_payment', jsonb_build_array(p_company, p_payment, p_date, p_reason)) is not null then return; end if;
  select * into p from public.payments where company_id = p_company and id = p_payment; if p.id is null then perform private.fail('not_found', 'Payment not found.'); end if;
  if p.reversed_on is not null then perform private.fail('already_reversed', p.number || ' has already been reversed.'); end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true);
  if exists (select 1 from public.allocations where company_id = p_company and from_payment_id = p.id and to_payment_id is not null and removed_on is null) then perform private.fail('has_allocations', 'Part of this has been refunded. Reverse the refund first.'); end if;
  select greatest(p.payment_date, max(greatest(allocated_on, coalesce(removed_on, '-infinity')))) into l from public.allocations where company_id = p_company and p.id in (from_payment_id, to_payment_id);
  if p_date is null then perform private.fail('invalid_input', 'Enter a date.'); end if; if p_date < l then perform private.fail('invalid_input', format('Use a date on or after %s, when this was last used.', private.uk_date(l))); end if;
  for a in select * from public.allocations where company_id = p_company and p.id in (from_payment_id, to_payment_id) order by created_at, id loop
    r := null;
    if a.removed_on is null then
      if a.journal_id is not null then r := private.reverse_journal(p_company, a.journal_id, p_date, p.number || ' reversed', u, p_key); end if;
      update public.allocations set removed_on = p_date, removal_journal_id = r where id = a.id;
    elsif a.in_payment_journal and a.removal_journal_id is not null then perform private.reverse_journal(p_company, a.removal_journal_id, p_date, p.number || ' reversed', u, p_key); end if;
  end loop;
  j := private.reverse_journal(p_company, p.journal_id, p_date, why, u, p_key);
  update public.payments set reversed_on = p_date, reversal_journal_id = j, reversal_reason = why where id = p.id;
end $$;

-- ---------- unpaid items from the old system ----------
-- p_type: a document type, 'customer_advance' or 'supplier_prepayment'. Each one moves its amount out of the opening balances account. No VAT, because the old system reported it.
create function api.save_opening_item(p_key uuid, p_company uuid, p_type text, p_contact uuid, p_date date, p_due date, p_reference text, p_amount bigint) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; i uuid := gen_random_uuid(); od date; s public.trade_side; c public.contacts; ob uuid; control uuid; sg int; j uuid; num text; ref text; nm text; co public.companies;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'save_opening_item', jsonb_build_array(p_company, p_type, p_contact, p_date, p_due, p_reference, p_amount)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if p_type is null or p_type not in ('invoice', 'sales_credit', 'bill', 'supplier_credit', 'customer_advance', 'supplier_prepayment') then perform private.fail('invalid_input', 'Choose a type.'); end if;
  od := private.opening_date(p_company); if od is null then perform private.fail('no_opening', 'Post the opening balances first.'); end if;
  s := case when p_type in ('invoice', 'sales_credit', 'customer_advance') then 'sales' else 'purchases' end; c := private.check_contact(p_company, p_contact, s); ref := private.clean_text(p_reference, 'The number from your old system', 60, true);
  if p_amount is null or p_amount not between 1 and 99999999999 then perform private.fail('invalid_input', 'Enter an amount above zero.'); end if;
  if p_date is null or p_date < date '2000-01-01' or p_date > od then perform private.fail('invalid_input', format('Use a date on or before your opening balances, %s.', private.uk_date(od))); end if;
  if coalesce(p_due, p_date) < p_date then perform private.fail('invalid_input', 'The due date cannot be before the document date.'); end if;
  if exists (select 1 from public.documents where company_id = p_company and is_opening and status = 'approved' and type::text = p_type and contact_id = c.id and lower(reference) = lower(ref)) then perform private.fail('duplicate_reference', format('%s is already entered for %s.', ref, c.name)); end if;
  ob := private.system_account(p_company, 'opening_balances'); control := case when p_type in ('customer_advance', 'supplier_prepayment') then private.advance_account(p_company, s) else private.trade_account(p_company, s) end;
  sg := case when p_type in ('invoice', 'supplier_credit', 'supplier_prepayment') then 1 else -1 end; num := private.next_number(p_company, 'opening_item', 'OB-');
  nm := case p_type when 'customer_advance' then 'Customer advance' when 'supplier_prepayment' then 'Supplier prepayment' else private.document_name(p_type::public.document_type) end;
  j := private.post_journal(p_company, od, 'opening_item', i, left(format('Opening %s %s %s', lower(nm), ref, c.name), 300), private.entry(control, sg * p_amount, c.id, c.name) || private.entry(ob, -sg * p_amount, c.id, ref), auth.uid(), p_key);
  if p_type in ('customer_advance', 'supplier_prepayment') then
    insert into public.payments (id, company_id, kind, side, number, contact_id, payment_date, amount, reference, is_opening, journal_id, created_by) values (i, p_company, 'payment', s, num, c.id, od, p_amount, ref, true, j, auth.uid());
  else select * into co from public.companies where id = p_company;
    insert into public.documents (id, company_id, type, status, number, contact_id, doc_date, tax_point, due_date, posting_date, reference, lines, net, vat, total, is_opening, snapshot, journal_id, created_by, updated_by, submitted_by)
    values (i, p_company, p_type::public.document_type, 'approved', num, c.id, p_date, p_date, coalesce(p_due, p_date), od, ref, jsonb_build_array(jsonb_build_object('description', 'Balance brought forward', 'quantity', '1', 'unit_price', p_amount, 'discount_bp', 0, 'account_id', ob, 'vat_code', 'outside', 'vat_name', 'Brought forward', 'rate_bp', 0, 'net', p_amount, 'vat', 0)), p_amount, 0, p_amount, true,
      jsonb_build_object('company', jsonb_build_object('name', co.name, 'address', co.address, 'email', co.email, 'vat_number', co.vat_number), 'contact', jsonb_build_object('name', c.name, 'address', c.address, 'vat_number', c.vat_number)), j, auth.uid(), auth.uid(), auth.uid());
  end if;
  perform private.finish_request(p_key, to_jsonb(i)); return i;
end $$;
