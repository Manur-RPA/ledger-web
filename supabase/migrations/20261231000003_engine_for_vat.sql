-- Earlier functions, extended for VAT returns. Each replaces the previous version and keeps its rules.

-- The engine itself refuses VAT in a period that has been returned, whichever screen it comes from.
create or replace function private.post_journal(p_company uuid, p_date date, p_source public.journal_source, p_source_id uuid, p_description text, p_lines jsonb, p_created_by uuid, p_key uuid, p_reverses uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare j uuid := gen_random_uuid(); n bigint;
begin
  perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper');
  perform private.check_date(p_company, p_date, p_source, p_reverses is not null);
  perform private.check_lines(p_company, p_lines, p_source, p_reverses is not null or p_source <> 'manual');
  -- "No VAT" costs change no box, so a late one can still be recorded there, but it leaves no mark on the return.
  p_lines := (select jsonb_agg(case when x ->> 'vat_code' = 'outside' and (x ->> 'tax_point')::date <= private.vat_closed_to(p_company) then x - array['tax_point', 'vat_code', 'vat_side', 'vat_net', 'vat_amount'] else x end order by o) from jsonb_array_elements(p_lines) with ordinality y(x, o));
  if exists (select 1 from jsonb_array_elements(p_lines) x where (x ->> 'tax_point')::date <= private.vat_closed_to(p_company)) then perform private.fail('vat_period_closed', format('A VAT return has been approved up to %s, so VAT cannot be recorded on or before then. %s', private.uk_date(private.vat_closed_to(p_company)), case when p_reverses is null then 'Enter it as a bill or expense with a later tax point instead.' else 'Choose a later date, so the correction goes on the next return.' end)); end if;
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
-- The opposite of a journal, with its VAT negated. The tax point stays the same only if the date does and nothing has closed since:
-- not the books, and not the VAT return. Otherwise the correction belongs to the reversal date.
create or replace function private.reversed_lines(p_company uuid, p_journal uuid, p_date date) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('account_id', account_id, 'debit', credit, 'credit', debit, 'description', description, 'contact_id', contact_id, 'vat_code', vat_code, 'vat_side', vat_side, 'vat_net', -vat_net, 'vat_amount', -vat_amount,
    'tax_point', case when tax_point is null then null when p_date = journal_date and tax_point > greatest(coalesce(private.locked_to(p_company), '-infinity'), coalesce(private.vat_closed_to(p_company), '-infinity')) then tax_point else p_date end)) order by line_no) from public.journal_lines where company_id = p_company and journal_id = p_journal;
$$;
create or replace function private.check_document(d public.documents, p_over_limit boolean) returns void
language plpgsql stable security definer set search_path = '' as $$
declare lim bigint; owed bigint; o public.documents; cn bigint; cv bigint; c public.contacts;
begin
  perform private.check_date(d.company_id, d.posting_date, d.type::text::public.journal_source, false);
  if d.tax_point <= private.locked_to(d.company_id) then perform private.fail('period_locked', format('The tax point %s is in a locked period. The books are locked up to %s.', private.uk_date(d.tax_point), private.uk_date(private.locked_to(d.company_id)))); end if;
  if d.tax_point <= private.vat_closed_to(d.company_id) and (select vat_registered from public.companies where id = d.company_id) then
    perform private.fail('vat_period_closed', format('A VAT return has been approved up to %s. %s', private.uk_date(private.vat_closed_to(d.company_id)), case d.side when 'purchases' then 'For a bill that arrived late, set the tax point to a later date to reclaim the VAT on the next return.' else 'A sale missed from a return is an error on that return. Ask your accountant how to correct it before you set a later tax point.' end)); end if;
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
create or replace function api.undo_bank_match(p_key uuid, p_company uuid, p_match uuid, p_reason text) returns void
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
    select * into j from public.journals where id = m.created_journal_id; perform private.reverse_journal(p_company, j.id, greatest(j.journal_date, open_from, case when exists (select 1 from public.journal_lines where company_id = p_company and journal_id = j.id and tax_point <= private.vat_closed_to(p_company)) then private.vat_closed_to(p_company) + 1 end), why, auth.uid(), p_key);
  end if;
end $$;
-- Decision 6: a month covered by an approved VAT return can't be unlocked. Correct it in a later open month.
create or replace function api.set_period_status(p_key uuid, p_company uuid, p_start date, p_status public.period_status, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare p public.accounting_periods; l date; prev public.accounting_periods; n int;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'set_period_status', jsonb_build_array(p_company, p_start, p_status, p_reason)) is not null then return; end if;
  if p_status is null or p_start is null or p_start not between date '2000-01-01' and current_date + 366 or p_start <> private.period_start(p_company, p_start) then perform private.fail('invalid_input', 'Choose a period from the list.'); end if;
  p := private.ensure_period(p_company, p_start); l := private.locked_to(p_company);
  if p_status = 'locked' then
    if p.end_date <= l then perform private.fail('wrong_status', 'This period is already locked.'); end if;
    if p.end_date >= current_date then perform private.fail('period_not_ended', 'This period has not ended yet.'); end if;
    select (select count(*) from public.journal_drafts where company_id = p_company and status = 'submitted' and journal_date <= p.end_date) + (select count(*) from public.documents where company_id = p_company and status = 'submitted' and least(posting_date, tax_point) <= p.end_date) into n;
    if n > 0 then perform private.fail('approvals_waiting', format('%s %s waiting for approval up to this date. Approve or reject %s first.', n, case n when 1 then 'entry is' else 'entries are' end, case n when 1 then 'it' else 'them' end)); end if;
    update public.accounting_periods set status = 'locked' where company_id = p_company and start_date <= p.start_date and status <> 'locked';
  elsif p.end_date <= l then
    if p.end_date < l then perform private.fail('wrong_status', format('Unlock the later periods first. The books are locked up to %s.', private.uk_date(l))); end if;
    if p.start_date <= private.vat_closed_to(p_company) then perform private.fail('vat_period_closed', format('This period is covered by the VAT return approved up to %s, so it cannot be unlocked. Post a correction in a later period.', private.uk_date(private.vat_closed_to(p_company)))); end if;
    perform set_config('app.reason', private.clean_text(p_reason, 'A reason for unlocking', 500, true), true);
    prev := private.ensure_period(p_company, p.start_date - 1);
    update public.accounting_periods set status = 'locked' where id = prev.id and status <> 'locked'; -- only this period opens
    update public.accounting_periods set status = p_status where id = p.id;
  else
    update public.accounting_periods set status = p_status where id = p.id and status <> p_status;
  end if;
end $$;
create or replace function api.reverse_journal(p_key uuid, p_company uuid, p_journal uuid, p_date date, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; o public.journals; d uuid; r jsonb; why text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'reverse_journal', jsonb_build_array(p_company, p_journal, p_date, p_reason)); if prior is not null then return prior -> 'response'; end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true);
  perform private.check_date(p_company, p_date, 'manual', true); o := private.check_reversal(p_company, p_journal, p_date);
  if o.source_type not in ('manual', 'opening', 'transfer') then perform private.fail('cannot_reverse', case when o.source_type in ('payment', 'refund', 'write_off') then 'Reverse the payment instead.' when o.source_type = 'allocation' then 'Remove the allocation instead.' when o.source_type = 'bank' then 'Undo it on the Bank page instead.' when o.source_type = 'vat_adjustment' then 'Undo the adjustment on the VAT page instead.' else 'Void the document instead.' end); end if;
  if exists (select 1 from public.journal_drafts where company_id = p_company and reverses_id = o.id and status = 'submitted') then perform private.fail('already_reversed', 'A reversal of this journal is already waiting for approval.'); end if;
  insert into public.journal_drafts (company_id, kind, journal_date, description, lines, total, reverses_id, created_by, updated_by) values (p_company, 'reversal', p_date, why, private.reversed_lines(p_company, o.id), o.total, o.id, auth.uid(), auth.uid()) returning id into d;
  r := private.submit_draft(d, p_key); perform private.finish_request(p_key, r); return r;
end $$;
