-- Phase 2 functions, extended for documents and payments. Each replaces the earlier version and keeps its rules.

-- Unpaid items from the old system post on the opening balance date itself, and can settle each other there. An allocation is never
-- dated before either of its sides, so it can't fall before the opening balances.
create or replace function private.check_date(p_company uuid, p_date date, p_source public.journal_source, p_reversal boolean) returns void
language plpgsql stable security definer set search_path = '' as $$
declare l date := private.locked_to(p_company); o date := private.opening_date(p_company);
begin
  if p_date is null then perform private.fail('invalid_input', 'Enter a date.'); end if;
  if p_date < date '2000-01-01' or p_date > current_date + 366 then perform private.fail('invalid_input', 'Enter a date from 2000 up to a year from now.'); end if;
  if p_date <= l then perform private.fail('period_locked', format('%s is in a locked period. The books are locked up to %s.', private.uk_date(p_date), private.uk_date(l))); end if;
  if exists (select 1 from public.accounting_periods where company_id = p_company and status = 'review' and p_date between start_date and end_date) and private.company_role(p_company) not in ('owner', 'accountant') then
    perform private.fail('period_in_review', 'This period is being reviewed, so only an owner or accountant can post to it.'); end if;
  if p_source not in ('opening', 'opening_item', 'allocation') and not p_reversal and p_date <= o then perform private.fail('before_opening', format('Use a date after your opening balances, %s.', private.uk_date(o))); end if;
end $$;
-- Lines may now carry a contact and VAT. VAT is accepted only from documents, whose VAT the database worked out itself.
create or replace function private.post_journal(p_company uuid, p_date date, p_source public.journal_source, p_source_id uuid, p_description text, p_lines jsonb, p_created_by uuid, p_key uuid, p_reverses uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare j uuid := gen_random_uuid(); n bigint;
begin
  perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper');
  perform private.check_date(p_company, p_date, p_source, p_reverses is not null);
  perform private.check_lines(p_company, p_lines, p_source, p_reverses is not null or p_source <> 'manual');
  if p_source not in ('invoice', 'sales_credit', 'bill', 'supplier_credit', 'expense') and exists (select 1 from jsonb_array_elements(p_lines) x where x ?| array['vat_code', 'tax_point', 'vat_side', 'vat_net', 'vat_amount']) then perform private.fail('invalid_input', 'VAT can only be posted by an invoice, bill, credit note or expense.'); end if;
  if p_reverses is null and exists (select 1 from public.journals where company_id = p_company and source_type = p_source and source_id = p_source_id and reverses_id is null) then perform private.fail('already_posted', 'This has already been posted.'); end if;
  insert into private.number_sequences as s (company_id, kind, last) values (p_company, 'journal', 1) on conflict (company_id, kind) do update set last = s.last + 1 returning last into n;
  insert into public.journals (id, company_id, number, journal_date, period_id, source_type, source_id, description, total, reverses_id, created_by, posted_by, request_key)
  values (j, p_company, n, p_date, (private.ensure_period(p_company, p_date)).id, p_source, p_source_id, private.clean_text(p_description, 'Description', 300, true), private.lines_total(p_lines), p_reverses, p_created_by, auth.uid(), p_key);
  insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit, description, contact_id, tax_point, vat_code, vat_side, vat_net, vat_amount)
  select p_company, j, x.ord, p_date, (x.v ->> 'account_id')::uuid, (x.v ->> 'debit')::bigint, (x.v ->> 'credit')::bigint, left(x.v ->> 'description', 300),
    (x.v ->> 'contact_id')::uuid, (x.v ->> 'tax_point')::date, x.v ->> 'vat_code', (x.v ->> 'vat_side')::public.tax_behaviour, (x.v ->> 'vat_net')::bigint, (x.v ->> 'vat_amount')::bigint from jsonb_array_elements(p_lines) with ordinality x(v, ord);
  return j;
end $$;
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
  return o;
end $$;
-- The opposite of a journal, with its VAT negated. On the original date the tax point stays the same. On a later date, or if the
-- tax point has since been locked, the correction belongs to the reversal date.
create function private.reversed_lines(p_company uuid, p_journal uuid, p_date date) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('account_id', account_id, 'debit', credit, 'credit', debit, 'description', description, 'contact_id', contact_id, 'vat_code', vat_code, 'vat_side', vat_side, 'vat_net', -vat_net, 'vat_amount', -vat_amount,
    'tax_point', case when tax_point is null then null when p_date = journal_date and tax_point > coalesce(private.locked_to(p_company), '-infinity') then tax_point else p_date end)) order by line_no) from public.journal_lines where company_id = p_company and journal_id = p_journal;
$$;
create or replace function private.reverse_journal(p_company uuid, p_journal uuid, p_date date, p_reason text, p_created_by uuid, p_key uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare o public.journals := private.check_reversal(p_company, p_journal, p_date);
begin
  return private.post_journal(p_company, p_date, o.source_type, o.source_id, left(format('Reversal of journal %s: %s', o.number, p_reason), 300), private.reversed_lines(p_company, p_journal, p_date), p_created_by, p_key, o.id);
end $$;
-- Only manual journals and opening balances are reversed here. Documents are voided and payments are reversed, so their own records stay in step.
create or replace function api.reverse_journal(p_key uuid, p_company uuid, p_journal uuid, p_date date, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; o public.journals; d uuid; r jsonb; why text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'reverse_journal', jsonb_build_array(p_company, p_journal, p_date, p_reason)); if prior is not null then return prior -> 'response'; end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true);
  perform private.check_date(p_company, p_date, 'manual', true); o := private.check_reversal(p_company, p_journal, p_date);
  if o.source_type not in ('manual', 'opening') then perform private.fail('cannot_reverse', case when o.source_type in ('payment', 'refund', 'write_off') then 'Reverse the payment instead.' when o.source_type = 'allocation' then 'Remove the allocation instead.' else 'Void the document instead.' end); end if;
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
  if exists (select 1 from public.accounts where company_id = p_company and parent_id = p_account) then perform private.fail('account_in_use', 'Move the accounts under this one first.'); end if;
  delete from public.accounts where company_id = p_company and id = p_account;
end $$;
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
    perform set_config('app.reason', private.clean_text(p_reason, 'A reason for unlocking', 500, true), true);
    prev := private.ensure_period(p_company, p.start_date - 1);
    update public.accounting_periods set status = 'locked' where id = prev.id and status <> 'locked'; -- only this period opens
    update public.accounting_periods set status = p_status where id = p.id;
  else
    update public.accounting_periods set status = p_status where id = p.id and status <> p_status;
  end if;
end $$;
create or replace function api.list_periods(p_company uuid, p_year_containing date) returns table (start_date date, end_date date, status public.period_status, journals bigint, waiting bigint, ended boolean)
language plpgsql stable security definer set search_path = '' as $$
declare y date; l date := private.locked_to(p_company);
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper', 'readonly');
  y := private.financial_year_start(p_company, least(greatest(coalesce(p_year_containing, current_date), date '2001-01-01'), current_date + 366));
  return query select g.s, g.e, case when g.e <= l then 'locked' else coalesce(p.status, 'open') end::public.period_status,
      (select count(*) from public.journals j where j.company_id = p_company and j.journal_date between g.s and g.e), (select count(*) from public.journal_drafts d where d.company_id = p_company and d.status = 'submitted' and d.journal_date between g.s and g.e) + (select count(*) from public.documents d where d.company_id = p_company and d.status = 'submitted' and d.posting_date between g.s and g.e), g.e < current_date
    from (select (y + make_interval(months => m))::date s, (y + make_interval(months => m + 1) - interval '1 day')::date e from generate_series(0, 11) m) g left join public.accounting_periods p on p.company_id = p_company and p.start_date = g.s order by g.s;
end $$;
