-- Everything a return is made of, from the ledger lines that carry VAT and the adjustments, both by tax point.
--   box 1  VAT on sales and other outputs, less VAT on credit notes       box 4  VAT on purchases, less VAT on supplier credits
--   box 6  sales without VAT: standard, reduced, zero-rated and exempt    box 7  purchases without VAT, the same way
-- Boxes 2, 8 and 9 are only for Northern Ireland trade with the EU, which blocks a return here, so they are always zero.
-- "No VAT" sales are left out of box 6 and shown as outside_sales, because the app can't tell a grant from a service sold abroad.
create function private.vat_figures(p_company uuid, p_start date, p_end date) returns table (box1 bigint, box4 bigint, sales bigint, purchases bigint, exempt_sales bigint, outside_sales bigint, corrected bigint, entries int, fingerprint text)
language sql stable security definer set search_path = '' as $$
  with l as (select * from public.journal_lines where company_id = p_company and vat_code is not null and tax_point between p_start and p_end), a as (select * from public.vat_adjustments where company_id = p_company and undone_at is null and tax_date between p_start and p_end),
  -- Reversals in this period of VAT that was already on an earlier return. HMRC's limit on correcting errors counts these.
  c as (select l.* from l join public.journals r on r.company_id = l.company_id and r.id = l.journal_id join public.journal_lines o on o.company_id = l.company_id and o.journal_id = r.reverses_id and o.line_no = l.line_no where o.tax_point < p_start)
  select (coalesce((select sum(vat_amount) from l where vat_side = 'sales'), 0) + coalesce((select sum(amount) from a where box = 1), 0))::bigint, (coalesce((select sum(vat_amount) from l where vat_side = 'purchases'), 0) + coalesce((select sum(amount) from a where box = 4), 0))::bigint,
    (coalesce((select sum(vat_net) from l where vat_side = 'sales' and vat_code <> 'outside'), 0) + coalesce((select sum(amount) from a where box = 6), 0))::bigint, (coalesce((select sum(vat_net) from l where vat_side = 'purchases' and vat_code <> 'outside'), 0) + coalesce((select sum(amount) from a where box = 7), 0))::bigint,
    abs(coalesce((select sum(vat_net) from l where vat_side = 'sales' and vat_code = 'exempt'), 0))::bigint, coalesce((select sum(vat_net) from l where vat_side = 'sales' and vat_code = 'outside'), 0)::bigint,
    -- What is owed to HMRC for earlier returns: positive if too little was declared.
    (coalesce((select sum(case vat_side when 'sales' then vat_amount else -vat_amount end) from c), 0) + coalesce((select sum(case box when 1 then amount else -amount end) from a where kind in ('error', 'reported')), 0))::bigint,
    ((select count(*) from l) + (select count(*) from a))::int,
    md5(coalesce((select string_agg(journal_id::text || line_no, ',' order by journal_id, line_no) from l), '') || '|' || coalesce((select string_agg(id::text, ',' order by id) from a), ''));
$$;
-- HMRC's limit for correcting errors on the next return: £10,000, or 1% of box 6 up to £50,000, whichever is greater.
create function private.error_limit(p_box6 bigint) returns bigint language sql immutable set search_path = '' as $$ select greatest(1000000, least(5000000, floor(greatest(p_box6, 0) / 100.0)))::bigint $$;

-- What stops a return (blocks) and what a person must look at first (checks).
create function private.vat_blocks(p_company uuid, p_return public.vat_returns) returns table (level text, code text, message text)
language plpgsql stable security definer set search_path = '' as $$
declare c public.companies; f record; n bigint; m bigint; k text; x record;
begin
  select * into c from public.companies where id = p_company; select * into f from private.vat_figures(p_company, p_return.start_date, p_return.end_date);
  if not c.vat_registered then return query select 'block', 'not_vat_registered', 'This company is not VAT registered.'; end if;
  foreach k in array c.vat_features loop return query select 'block', 'unsupported', format('This company uses %s, which this app cannot calculate. Prepare the return another way.', case k when 'cash_accounting' then 'cash accounting' when 'flat_rate' then 'the flat rate scheme' when 'other_scheme' then 'a special VAT scheme' when 'reverse_charge' then 'the reverse charge' when 'imports' then 'imports' when 'ni_eu_goods' then 'Northern Ireland trade with the EU' else 'exempt sales' end); end loop;
  if f.exempt_sales > 0 then return query select 'block', 'exempt_sales', format('This period has exempt sales of £%s. Some VAT on purchases may not be reclaimable (partial exemption), and this app cannot work that out.', private.money(f.exempt_sales)); end if;
  if p_return.end_date >= private.uk_today() then return query select 'block', 'period_not_ended', 'This VAT period has not ended yet.'; end if;
  if exists (select 1 from public.vat_returns where company_id = p_company and end_date < p_return.start_date and status <> 'approved') then return query select 'block', 'earlier_return', 'Approve the earlier VAT return first.'; end if;
  select count(*) into n from public.documents where company_id = p_company and status = 'submitted' and tax_point <= p_return.end_date;
  if n > 0 then return query select 'block', 'approvals_waiting', format('%s waiting for approval with a tax point in or before this period.', case n when 1 then 'One document is' else n || ' documents are' end); end if;
  if abs(f.corrected) > private.error_limit(f.sales) then return query select 'block', 'error_limit', format('Corrections of earlier returns come to £%s. HMRC only allows up to £%s on this return. Larger errors must be reported to HMRC separately. Once they are, add a "Reported separately" adjustment to take them out of this return.', private.money(abs(f.corrected)), private.money(private.error_limit(f.sales))); end if;
  select count(*) into n from public.documents where company_id = p_company and status in ('draft', 'rejected') and tax_point between p_return.start_date and p_return.end_date;
  if n > 0 then return query select 'check', 'drafts', format('%s in this period not approved, so not included.', case n when 1 then 'One document is a draft' else n || ' documents are drafts' end); end if;
  select count(*) into n from public.bank_lines where company_id = p_company and status = 'review' and line_date between p_return.start_date and p_return.end_date;
  if n > 0 then return query select 'check', 'bank_lines', format('%s bank %s in this period not reviewed. VAT may be missing.', n, case n when 1 then 'line is' else 'lines are' end); end if;
  if f.outside_sales <> 0 then return query select 'check', 'outside_sales', format('Sales of £%s used "No VAT". If any are services to customers outside the UK, they belong in box 6. Add a box 6 adjustment for them.', private.money(f.outside_sales)); end if;
  select coalesce(sum(l.debit - l.credit), 0) into m from public.journal_lines l join public.accounts a on a.id = l.account_id where l.company_id = p_company and a.system_key = 'suspense' and l.journal_date <= p_return.end_date;
  if m <> 0 then return query select 'check', 'suspense', format('The suspense account holds £%s at the end of this period. VAT may be missing.', private.money(abs(m))); end if;
  select count(*), coalesce(sum(o.due), 0) into n, m from private.vat_old_debts(p_company, p_return.end_date) o where o.kind = 'unpaid_bill' and o.due > 0;
  if n > 0 then return query select 'check', 'unpaid_bills', format('%s unpaid for more than six months. £%s of VAT you reclaimed must be repaid.', case n when 1 then 'One bill has been' else n || ' bills have been' end, private.money(m)); end if;
  if f.corrected <> 0 and abs(f.corrected) <= private.error_limit(f.sales) then return query select 'check', 'corrections', format('This return corrects £%s from earlier returns. That is within HMRC''s limit, unless any error was deliberate. Deliberate errors must be reported separately.', private.money(abs(f.corrected))); end if;
  if not exists (select 1 from public.vat_returns where company_id = p_company and start_date < p_return.start_date) then
    select count(*) into n from public.journal_lines where company_id = p_company and vat_code is not null and tax_point < p_return.start_date; if n > 0 then return query select 'check', 'before_first', format('%s VAT %s dated before this first return, so no return here includes %s.', n, case n when 1 then 'entry is' else 'entries are' end, case n when 1 then 'it' else 'them' end); end if;
  end if;
end $$;

-- Bills unpaid, and invoices written off, six months after the later of the supply and the due date. Only VAT that was on an approved return counts.
-- due is the VAT still to adjust, after any adjustments already made for the same document.
create function private.vat_old_debts(p_company uuid, p_date date) returns table (kind public.vat_adjustment_kind, document_id uuid, number text, contact_id uuid, contact text, relevant_date date, unpaid bigint, vat bigint, due bigint)
language sql stable security definer set search_path = '' as $$
  with a as (select x.document_id d, sum(x.amount) s from public.vat_adjustments x where x.company_id = p_company and x.undone_at is null and x.document_id is not null and x.tax_date <= p_date group by 1),
  w as (select l.to_document_id d, sum(l.amount) s from public.allocations l join public.payments p on p.id = l.from_payment_id and p.kind = 'write_off' where l.company_id = p_company and l.allocated_on <= p_date and (l.removed_on is null or l.removed_on > p_date) group by 1),
  z as (select d.*, greatest(d.due_date, d.tax_point) rel, case d.type when 'bill' then coalesce(o.remaining, 0) else coalesce(w.s, 0) end left_over, coalesce(a.s, 0) done
        from public.documents d left join private.open_items(p_company, p_date) o on o.id = d.id left join w on w.d = d.id left join a on a.d = d.id
        where d.company_id = p_company and d.type in ('invoice', 'bill') and d.status in ('approved', 'void') and d.vat > 0 and not d.is_opening and d.tax_point <= private.vat_closed_to(p_company))
  select (case type when 'bill' then 'unpaid_bill' else 'bad_debt_relief' end)::public.vat_adjustment_kind, z.id, z.number, z.contact_id, c.name, z.rel, z.left_over, v.x, case type when 'bill' then v.x + z.done else v.x - z.done end
    from z join public.contacts c on c.id = z.contact_id cross join lateral (select case when (z.rel + interval '6 months')::date <= p_date then round(z.left_over::numeric * z.vat / z.total)::bigint else 0 end x) v
    where v.x <> 0 or z.done <> 0;
$$;

-- ---------- returns ----------
create function private.take_return(p_company uuid, p_return uuid, p_version int, variadic p_status public.vat_return_status[]) returns public.vat_returns
language plpgsql security definer set search_path = '' as $$
declare r public.vat_returns;
begin
  select * into r from public.vat_returns where company_id = p_company and id = p_return for update; if r.id is null then perform private.fail('not_found', 'VAT return not found.'); end if;
  if r.version is distinct from p_version then perform private.fail('changed_elsewhere', 'Someone else changed this return. Reload the page to see the latest.'); end if;
  if not r.status = any (p_status) then perform private.fail('wrong_status', case r.status when 'approved' then 'This return is already approved.' when 'prepared' then 'This return is already prepared.' else 'This return has not been prepared.' end); end if; return r;
end $$;
-- The first return can start on any date. Each later one starts the day after the last, so no day is missed or counted twice.
create function api.create_vat_return(p_key uuid, p_company uuid, p_start date, p_end date) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; l date; i uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'create_vat_return', jsonb_build_array(p_company, p_start, p_end)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if not (select vat_registered from public.companies where id = p_company) then perform private.fail('not_vat_registered', 'This company is not VAT registered.'); end if;
  if p_start is null or p_end is null or p_start < date '2011-01-04' or p_end > current_date + 366 then perform private.fail('invalid_input', 'Enter the first and last day of the VAT period.'); end if;
  if p_end < p_start or p_end > (p_start + interval '1 year' - interval '1 day')::date then perform private.fail('invalid_input', 'A VAT period ends after it starts and is a year at most.'); end if;
  select max(end_date) into l from public.vat_returns where company_id = p_company; if p_start <> l + 1 then perform private.fail('invalid_input', format('The next return must start on %s, the day after the last one.', private.uk_date(l + 1))); end if;
  insert into public.vat_returns (company_id, start_date, end_date) values (p_company, p_start, p_end) returning id into i; perform private.finish_request(p_key, to_jsonb(i)); return i;
end $$;
create function api.delete_vat_return(p_key uuid, p_company uuid, p_return uuid, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.vat_returns;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'delete_vat_return', jsonb_build_array(p_company, p_return, p_version)) is not null then return; end if;
  r := private.take_return(p_company, p_return, p_version, 'open'); if exists (select 1 from public.vat_returns where company_id = p_company and start_date > r.start_date) then perform private.fail('wrong_status', 'Delete the later VAT period first.'); end if;
  delete from public.vat_returns where id = r.id;
end $$;
create function api.prepare_vat_return(p_key uuid, p_company uuid, p_return uuid, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); r public.vat_returns; f record; b record; b6 bigint; b7 bigint;
begin
  perform private.lock_company(p_company, 'owner', 'accountant'); if private.begin_request(p_key, 'prepare_vat_return', jsonb_build_array(p_company, p_return, p_version)) is not null then return; end if;
  r := private.take_return(p_company, p_return, p_version, 'open');
  select * into b from private.vat_blocks(p_company, r) x where x.level = 'block' limit 1; if b.code is not null then perform private.fail(b.code, b.message); end if;
  select * into f from private.vat_figures(p_company, r.start_date, r.end_date); b6 := trunc(f.sales / 100.0) * 100; b7 := trunc(f.purchases / 100.0) * 100; -- whole pounds, pence dropped
  update public.vat_returns set status = 'prepared', box1 = f.box1, box2 = 0, box3 = f.box1, box4 = f.box4, box5 = abs(f.box1 - f.box4), box6 = b6, box7 = b7, box8 = 0, box9 = 0, entry_count = f.entries, fingerprint = f.fingerprint, prepared_by = u, prepared_at = now(), version = version + 1 where id = r.id;
end $$;
create function api.reopen_vat_return(p_key uuid, p_company uuid, p_return uuid, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.vat_returns;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant'); if private.begin_request(p_key, 'reopen_vat_return', jsonb_build_array(p_company, p_return, p_version)) is not null then return; end if;
  r := private.take_return(p_company, p_return, p_version, 'prepared');
  update public.vat_returns set status = 'open', box1 = null, box2 = null, box3 = null, box4 = null, box5 = null, box6 = null, box7 = null, box8 = null, box9 = null, entry_count = null, fingerprint = null, prepared_by = null, prepared_at = null, version = version + 1 where id = r.id;
end $$;
create function api.approve_vat_return(p_key uuid, p_company uuid, p_return uuid, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); r public.vat_returns; f record; b record;
begin
  perform private.lock_company(p_company, 'owner', 'accountant'); if private.begin_request(p_key, 'approve_vat_return', jsonb_build_array(p_company, p_return, p_version)) is not null then return; end if;
  r := private.take_return(p_company, p_return, p_version, 'prepared');
  if u = r.prepared_by and (select separate_approver from public.companies where id = p_company) then perform private.fail('needs_other_person', 'A different person must approve this, because you prepared it.'); end if;
  select * into b from private.vat_blocks(p_company, r) x where x.level = 'block' limit 1; if b.code is not null then perform private.fail(b.code, b.message); end if;
  select * into f from private.vat_figures(p_company, r.start_date, r.end_date);
  if f.fingerprint <> r.fingerprint or f.box1 <> r.box1 or f.box4 <> r.box4 or trunc(f.sales / 100.0) * 100 <> r.box6 or trunc(f.purchases / 100.0) * 100 <> r.box7 then perform private.fail('changed_since', 'Entries have changed since this return was prepared. Reopen it and prepare it again.'); end if;
  update public.vat_returns set status = 'approved', approved_by = u, approved_at = now(), version = version + 1 where id = r.id;
end $$;
-- Records that the return was sent to HMRC with other software. This app doesn't send it.
create function api.record_vat_filing(p_key uuid, p_company uuid, p_return uuid, p_version int, p_date date, p_reference text) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.vat_returns; ref text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant'); if private.begin_request(p_key, 'record_vat_filing', jsonb_build_array(p_company, p_return, p_version, p_date, p_reference)) is not null then return; end if;
  r := private.take_return(p_company, p_return, p_version, 'approved'); ref := private.clean_text(p_reference, 'HMRC''s receipt reference', 60, true);
  if r.filed_on is not null then perform private.fail('wrong_status', 'This return is already recorded as filed.'); end if; if p_date is null or p_date <= r.end_date or p_date > private.uk_today() then perform private.fail('invalid_input', 'Enter the date it was filed, after the period ended and not in the future.'); end if;
  update public.vat_returns set filed_on = p_date, filing_reference = ref, version = version + 1 where id = r.id;
end $$;

-- ---------- adjustments ----------
-- p_amount is what to add to the box, so a minus reduces it.
create function api.add_vat_adjustment(p_key uuid, p_company uuid, p_kind public.vat_adjustment_kind, p_box int, p_amount bigint, p_date date, p_account uuid, p_document uuid, p_error_period text, p_discovered date, p_reason text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; u uuid := private.require_user(); a public.accounts; o record; why text; ep text; i uuid := gen_random_uuid(); j uuid; v bigint; r public.vat_returns; closed date;
begin
  perform private.lock_company(p_company, 'owner', 'accountant'); prior := private.begin_request(p_key, 'add_vat_adjustment', jsonb_build_array(p_company, p_kind, p_box, p_amount, p_date, p_account, p_document, p_error_period, p_discovered, p_reason)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if not (select vat_registered from public.companies where id = p_company) then perform private.fail('not_vat_registered', 'This company is not VAT registered.'); end if;
  if p_kind is null or p_box is null or p_box not in (1, 4, 6, 7) or (p_kind = 'value') <> (p_box in (6, 7)) or (p_kind in ('bad_debt_relief', 'unpaid_bill') and p_box <> 4) then perform private.fail('invalid_input', 'Choose the type of adjustment and the box.'); end if;
  if p_amount is null or p_amount = 0 or abs(p_amount) > 99999999999 then perform private.fail('invalid_input', 'Enter an amount.'); end if; why := private.clean_text(p_reason, 'A reason', 500, true); closed := private.vat_closed_to(p_company);
  if p_date is null or p_date > current_date + 366 then perform private.fail('invalid_input', 'Enter a date in the VAT period this belongs to.'); end if; if p_date <= closed then perform private.fail('vat_period_closed', format('A VAT return has been approved up to %s. Use a later date.', private.uk_date(closed))); end if;
  select * into r from public.vat_returns where company_id = p_company and p_date between start_date and end_date; if r.status = 'prepared' then perform private.fail('wrong_status', 'The return for this date is already prepared. Reopen it first.'); end if;
  if p_kind in ('error', 'reported') then
    ep := private.clean_text(p_error_period, 'The period the error was in', 60, true); if p_discovered is null or p_discovered > private.uk_today() then perform private.fail('invalid_input', 'Enter the date the error was found.'); end if;
  end if;
  if p_kind in ('bad_debt_relief', 'unpaid_bill') then
    select * into o from private.vat_old_debts(p_company, p_date) z where z.document_id = p_document and z.kind = p_kind;
    if o.document_id is null then perform private.fail('not_allowed_yet', case p_kind when 'bad_debt_relief' then 'Relief needs an invoice that was written off, whose VAT was on an approved return, at least six months after it was due.' else 'Choose a bill whose VAT was on an approved return and that has been unpaid for six months.' end); end if;
    if p_kind = 'bad_debt_relief' then
      if p_amount > o.due or p_amount < -(o.vat - o.due) then perform private.fail('invalid_input', format('Up to £%s of VAT can be claimed for this invoice.', private.money(greatest(o.due, 0)))); end if;
      if p_date > (o.relevant_date + interval '4 years 6 months')::date then perform private.fail('not_allowed_yet', 'It is more than four years and six months since this was due, so relief can no longer be claimed.'); end if;
    elsif -p_amount > o.due or p_amount > (o.vat - o.due) then perform private.fail('invalid_input', case when o.due >= 0 then format('£%s of VAT must be repaid for this bill. Enter it with a minus.', private.money(o.due)) else format('Up to £%s can be reclaimed, now that this bill has been paid.', private.money(-o.due)) end); end if;
  elsif p_document is not null then perform private.fail('invalid_input', 'Only relief and unpaid bills belong to a document.'); end if;
  if p_kind in ('reported', 'value') then if p_account is not null then perform private.fail('invalid_input', 'This type of adjustment posts nothing, so it has no account.'); end if;
  else
    select * into a from public.accounts where company_id = p_company and id = p_account; if a.id is null then perform private.fail('account_not_found', 'Choose the account for the other side.'); end if;
    if a.is_bank or coalesce(a.system_key, 'bad_debts') <> 'bad_debts' then perform private.fail('account_controlled', a.name || ' cannot be used here.'); end if; if not a.is_active then perform private.fail('account_inactive', a.name || ' is switched off.'); end if;
    v := case p_box when 1 then -p_amount else p_amount end; -- the VAT control side: a debit means HMRC owes more
    j := private.post_journal(p_company, p_date, 'vat_adjustment', i, left('VAT adjustment, box ' || p_box || ': ' || why, 300), private.entry(private.system_account(p_company, 'vat_control'), v, null, 'VAT') || private.entry(a.id, -v, null, why), u, p_key);
  end if;
  insert into public.vat_adjustments (id, company_id, kind, box, amount, tax_date, account_id, document_id, error_period, discovered_on, reason, journal_id, created_by) values (i, p_company, p_kind, p_box, p_amount, p_date, p_account, p_document, ep, case when ep is not null then p_discovered end, why, j, u);
  perform private.finish_request(p_key, to_jsonb(i)); return i;
end $$;
create function api.undo_vat_adjustment(p_key uuid, p_company uuid, p_adjustment uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); a public.vat_adjustments; why text; j uuid; closed date;
begin
  perform private.lock_company(p_company, 'owner', 'accountant'); if private.begin_request(p_key, 'undo_vat_adjustment', jsonb_build_array(p_company, p_adjustment, p_reason)) is not null then return; end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true); closed := private.vat_closed_to(p_company);
  select * into a from public.vat_adjustments where company_id = p_company and id = p_adjustment; if a.id is null then perform private.fail('not_found', 'Adjustment not found.'); end if;
  if a.undone_at is not null then perform private.fail('wrong_status', 'This adjustment has already been undone.'); end if; if a.tax_date <= closed then perform private.fail('vat_period_closed', 'This is on an approved VAT return. Add an opposite adjustment to a later return instead.'); end if;
  if exists (select 1 from public.vat_returns where company_id = p_company and status = 'prepared' and a.tax_date between start_date and end_date) then perform private.fail('wrong_status', 'The return for this date is already prepared. Reopen it first.'); end if;
  if a.journal_id is not null then j := private.reverse_journal(p_company, a.journal_id, greatest(a.tax_date, private.locked_to(p_company) + 1), why, u, p_key); end if;
  update public.vat_adjustments set undone_at = now(), undone_by = u, undo_journal_id = j where id = a.id;
end $$;
