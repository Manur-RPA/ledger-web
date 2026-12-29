-- Earlier functions, extended for banking. Each replaces the previous version and keeps its rules.

-- The date up to which an account is reconciled. Matches on or before it are closed.
create function private.reconciled_to(p_company uuid, p_account uuid) returns date language sql stable security definer set search_path = '' as $$
  select max(statement_date) from public.bank_reconciliations where company_id = p_company and account_id = p_account and undone_at is null;
$$;
-- VAT may also come from a bank line that the database split into net and VAT itself.
create or replace function private.post_journal(p_company uuid, p_date date, p_source public.journal_source, p_source_id uuid, p_description text, p_lines jsonb, p_created_by uuid, p_key uuid, p_reverses uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare j uuid := gen_random_uuid(); n bigint;
begin
  perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper');
  perform private.check_date(p_company, p_date, p_source, p_reverses is not null);
  perform private.check_lines(p_company, p_lines, p_source, p_reverses is not null or p_source <> 'manual');
  if p_source not in ('invoice', 'sales_credit', 'bill', 'supplier_credit', 'expense', 'bank') and exists (select 1 from jsonb_array_elements(p_lines) x where x ?| array['vat_code', 'tax_point', 'vat_side', 'vat_net', 'vat_amount']) then perform private.fail('invalid_input', 'VAT can only be posted by an invoice, bill, credit note, expense or bank line.'); end if;
  if p_reverses is null and exists (select 1 from public.journals where company_id = p_company and source_type = p_source and source_id = p_source_id and reverses_id is null) then perform private.fail('already_posted', 'This has already been posted.'); end if;
  insert into private.number_sequences as s (company_id, kind, last) values (p_company, 'journal', 1) on conflict (company_id, kind) do update set last = s.last + 1 returning last into n;
  insert into public.journals (id, company_id, number, journal_date, period_id, source_type, source_id, description, total, reverses_id, created_by, posted_by, request_key)
  values (j, p_company, n, p_date, (private.ensure_period(p_company, p_date)).id, p_source, p_source_id, private.clean_text(p_description, 'Description', 300, true), private.lines_total(p_lines), p_reverses, p_created_by, auth.uid(), p_key);
  insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit, description, contact_id, tax_point, vat_code, vat_side, vat_net, vat_amount)
  select p_company, j, x.ord, p_date, (x.v ->> 'account_id')::uuid, (x.v ->> 'debit')::bigint, (x.v ->> 'credit')::bigint, left(x.v ->> 'description', 300),
    (x.v ->> 'contact_id')::uuid, (x.v ->> 'tax_point')::date, x.v ->> 'vat_code', (x.v ->> 'vat_side')::public.tax_behaviour, (x.v ->> 'vat_net')::bigint, (x.v ->> 'vat_amount')::bigint from jsonb_array_elements(p_lines) with ordinality x(v, ord);
  return j;
end $$;
-- A payment that bounced is a real second bank entry, so it can be reversed on a later date while it stays matched. One that never happened
-- must be unmatched first, or the statement line would be left pointing at nothing.
create or replace function private.check_reversal(p_company uuid, p_journal uuid, p_date date) returns public.journals
language plpgsql stable security definer set search_path = '' as $$
declare o public.journals;
begin
  select * into o from public.journals where company_id = p_company and id = p_journal;
  if o.id is null then perform private.fail('not_found', 'Journal not found.'); end if;
  if o.reverses_id is not null then perform private.fail('cannot_reverse', 'A reversal cannot be reversed. Post a new journal instead.'); end if;
  if exists (select 1 from public.journals where company_id = p_company and reverses_id = o.id) then perform private.fail('already_reversed', format('Journal %s has already been reversed.', o.number)); end if;
  if p_date < o.journal_date then perform private.fail('invalid_input', format('The reversal cannot be dated before the original, %s.', private.uk_date(o.journal_date))); end if;
  if o.source_type = 'opening' and p_date <> o.journal_date then perform private.fail('invalid_input', format('Opening balances must be reversed on their own date, %s.', private.uk_date(o.journal_date))); end if;
  if o.source_type = 'opening' and exists (select 1 from public.journals i where i.company_id = p_company and i.source_type = 'opening_item' and i.reverses_id is null and not exists (select 1 from public.journals r where r.company_id = p_company and r.reverses_id = i.id)) then
    perform private.fail('opening_items_exist', 'Void the unpaid invoices, bills and advances you entered from the old system first.'); end if;
  if o.source_type = 'opening' and exists (select 1 from public.bank_reconciliations where company_id = p_company and undone_at is null) then perform private.fail('bank_reconciled', 'A bank account has been reconciled from these opening balances. Undo its reconciliations first.'); end if;
  if (p_date = o.journal_date or o.source_type = 'expense') and exists (select 1 from public.bank_match_entries where company_id = p_company and journal_id = o.id and active) then
    perform private.fail('bank_matched', 'This is matched to a bank statement line. Undo the match on the Bank page first. If a payment bounced, reverse it on the date it bounced.'); end if;
  return o;
end $$;
create or replace function api.reverse_journal(p_key uuid, p_company uuid, p_journal uuid, p_date date, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; o public.journals; d uuid; r jsonb; why text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'reverse_journal', jsonb_build_array(p_company, p_journal, p_date, p_reason)); if prior is not null then return prior -> 'response'; end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true);
  perform private.check_date(p_company, p_date, 'manual', true); o := private.check_reversal(p_company, p_journal, p_date);
  if o.source_type not in ('manual', 'opening', 'transfer') then perform private.fail('cannot_reverse', case when o.source_type in ('payment', 'refund', 'write_off') then 'Reverse the payment instead.' when o.source_type = 'allocation' then 'Remove the allocation instead.' when o.source_type = 'bank' then 'Undo it on the Bank page instead.' else 'Void the document instead.' end); end if;
  if exists (select 1 from public.journal_drafts where company_id = p_company and reverses_id = o.id and status = 'submitted') then perform private.fail('already_reversed', 'A reversal of this journal is already waiting for approval.'); end if;
  insert into public.journal_drafts (company_id, kind, journal_date, description, lines, total, reverses_id, created_by, updated_by) values (p_company, 'reversal', p_date, why, private.reversed_lines(p_company, o.id), o.total, o.id, auth.uid(), auth.uid()) returning id into d;
  r := private.submit_draft(d, p_key); perform private.finish_request(p_key, r); return r;
end $$;
create or replace function api.delete_account(p_key uuid, p_company uuid, p_account uuid) returns void
language plpgsql security definer set search_path = '' as $$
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
  if exists (select 1 from public.accounts where company_id = p_company and parent_id = p_account) then perform private.fail('account_in_use', 'Move the accounts under this one first.'); end if;
  delete from public.accounts where company_id = p_company and id = p_account;
end $$;
-- Recording and undoing a payment, shared by the payment screens and the bank page.
create function private.new_payment(p_key uuid, p_company uuid, p_side public.trade_side, p_contact uuid, p_bank uuid, p_date date, p_amount bigint, p_reference text, p_allocations jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare pid uuid := gen_random_uuid(); c public.contacts; num text; j uuid; now_part bigint; sg int; ref text;
begin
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
  return pid;
end $$;
create or replace function api.record_payment(p_key uuid, p_company uuid, p_side public.trade_side, p_contact uuid, p_bank uuid, p_date date, p_amount bigint, p_reference text, p_allocations jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; pid uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'record_payment', jsonb_build_array(p_company, p_side, p_contact, p_bank, p_date, p_amount, p_reference, p_allocations)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  pid := private.new_payment(p_key, p_company, p_side, p_contact, p_bank, p_date, p_amount, p_reference, p_allocations);
  perform private.finish_request(p_key, to_jsonb(pid)); return pid;
end $$;
create function private.undo_payment(p_key uuid, p_company uuid, p_payment uuid, p_date date, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); p public.payments; a public.allocations; why text; j uuid; r uuid; l date;
begin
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
create or replace function api.reverse_payment(p_key uuid, p_company uuid, p_payment uuid, p_date date, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user();
begin
  perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'reverse_payment', jsonb_build_array(p_company, p_payment, p_date, p_reason)) is not null then return; end if;
  perform private.undo_payment(p_key, p_company, p_payment, p_date, p_reason);
end $$;
