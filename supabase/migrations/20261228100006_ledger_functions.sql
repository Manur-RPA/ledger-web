-- ---------- accounts ----------
create function private.check_parent(p_company uuid, p_account uuid, p_parent uuid, p_subtype public.account_subtype) returns void
language plpgsql stable security definer set search_path = '' as $$
declare t public.account_type;
begin
  if p_parent is null then return; end if;
  select type into t from public.accounts where company_id = p_company and id = p_parent;
  if t is null then perform private.fail('account_not_found', 'Choose a parent account from the list.'); end if;
  if t <> private.account_type_of(p_subtype) then perform private.fail('invalid_input', 'The parent account must be the same type.'); end if;
  if exists (with recursive up as (select id, parent_id from public.accounts where company_id = p_company and id = p_parent union select a.id, a.parent_id from public.accounts a join up on a.company_id = p_company and a.id = up.parent_id) select 1 from up where id = p_account) then
    perform private.fail('invalid_input', 'An account cannot sit under itself.'); end if;
end $$;
create function private.check_code(p_company uuid, p_account uuid, p_code text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare v text := btrim(coalesce(p_code, ''));
begin
  if v !~ '^\d{3,8}$' then perform private.fail('invalid_input', 'The code must be 3 to 8 digits.'); end if;
  if exists (select 1 from public.accounts where company_id = p_company and code = v and id is distinct from p_account) then perform private.fail('duplicate_code', format('Code %s is already used.', v)); end if;
  return v;
end $$;

create function api.create_account(p_key uuid, p_company uuid, p_code text, p_name text, p_subtype public.account_subtype, p_parent uuid, p_is_bank boolean, p_tax_behaviour public.tax_behaviour) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; v uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'create_account', jsonb_build_array(p_company, p_code, p_name, p_subtype, p_parent, p_is_bank, p_tax_behaviour)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if p_subtype is null then perform private.fail('invalid_input', 'Choose a type.'); end if;
  if p_is_bank and p_subtype not in ('current_asset', 'current_liability') then perform private.fail('invalid_input', 'A bank account must be a current asset or current liability.'); end if;
  perform private.check_parent(p_company, null, p_parent, p_subtype);
  insert into public.accounts (company_id, code, name, subtype, parent_id, is_bank, tax_behaviour) values (p_company, private.check_code(p_company, null, p_code), private.clean_text(p_name, 'Name', 80, true), p_subtype, p_parent, coalesce(p_is_bank, false), coalesce(p_tax_behaviour, 'none')) returning id into v;
  perform private.finish_request(p_key, to_jsonb(v)); return v;
end $$;

create function api.update_account(p_key uuid, p_company uuid, p_account uuid, p_code text, p_name text, p_subtype public.account_subtype, p_parent uuid, p_tax_behaviour public.tax_behaviour, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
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
  end if;
  perform private.check_parent(p_company, p_account, p_parent, p_subtype);
  update public.accounts set code = private.check_code(p_company, p_account, p_code), name = private.clean_text(p_name, 'Name', 80, true), subtype = p_subtype, parent_id = p_parent, tax_behaviour = coalesce(p_tax_behaviour, 'none'), is_active = coalesce(p_active, true) where company_id = p_company and id = p_account;
end $$;

create function api.delete_account(p_key uuid, p_company uuid, p_account uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.accounts;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if private.begin_request(p_key, 'delete_account', jsonb_build_array(p_company, p_account)) is not null then return; end if;
  select * into a from public.accounts where company_id = p_company and id = p_account; if a.id is null then perform private.fail('not_found', 'Account not found.'); end if;
  if a.system_key is not null then perform private.fail('account_controlled', a.name || ' is needed by the system, so it cannot be deleted.'); end if;
  if exists (select 1 from public.journal_lines where company_id = p_company and account_id = p_account) then perform private.fail('account_in_use', 'This account has entries, so it cannot be deleted. Switch it off instead.'); end if;
  if exists (select 1 from public.journal_drafts where company_id = p_company and lines @> jsonb_build_array(jsonb_build_object('account_id', p_account))) then perform private.fail('account_in_use', 'An unposted journal uses this account.'); end if;
  if exists (select 1 from public.accounts where company_id = p_company and parent_id = p_account) then perform private.fail('account_in_use', 'Move the accounts under this one first.'); end if;
  delete from public.accounts where company_id = p_company and id = p_account;
end $$;

-- ---------- periods ----------
create function api.set_period_status(p_key uuid, p_company uuid, p_start date, p_status public.period_status, p_reason text) returns void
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
    select count(*) into n from public.journal_drafts where company_id = p_company and status = 'submitted' and journal_date <= p.end_date;
    if n > 0 then perform private.fail('approvals_waiting', format('%s %s waiting for approval up to this date. Approve or reject %s first.', n, case n when 1 then 'journal is' else 'journals are' end, case n when 1 then 'it' else 'them' end)); end if;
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

create function api.list_periods(p_company uuid, p_year_containing date) returns table (start_date date, end_date date, status public.period_status, journals bigint, waiting bigint, ended boolean)
language plpgsql stable security definer set search_path = '' as $$
declare y date; l date := private.locked_to(p_company);
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper', 'readonly');
  y := private.financial_year_start(p_company, least(greatest(coalesce(p_year_containing, current_date), date '2001-01-01'), current_date + 366));
  return query select g.s, g.e, case when g.e <= l then 'locked' else coalesce(p.status, 'open') end::public.period_status,
      (select count(*) from public.journals j where j.company_id = p_company and j.journal_date between g.s and g.e), (select count(*) from public.journal_drafts d where d.company_id = p_company and d.status = 'submitted' and d.journal_date between g.s and g.e), g.e < current_date
    from (select (y + make_interval(months => m))::date s, (y + make_interval(months => m + 1) - interval '1 day')::date e from generate_series(0, 11) m) g left join public.accounting_periods p on p.company_id = p_company and p.start_date = g.s order by g.s;
end $$;

-- ---------- journals ----------
-- p_draft null makes a new draft. With p_submit it is also posted, or sent for approval, in the same step.
create function api.save_journal_draft(p_key uuid, p_company uuid, p_draft uuid, p_version int, p_kind public.draft_kind, p_date date, p_description text, p_lines jsonb, p_submit boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; d public.journal_drafts; l jsonb; r jsonb; txt text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'save_journal_draft', jsonb_build_array(p_company, p_draft, p_version, p_kind, p_date, p_description, p_lines, p_submit)); if prior is not null then return prior -> 'response'; end if;
  if p_kind is null or p_kind = 'reversal' then perform private.fail('invalid_input', 'Reverse a journal from its own page.'); end if;
  if p_date is null or p_date not between date '2000-01-01' and current_date + 366 then perform private.fail('invalid_input', 'Enter a date from 2000 up to a year from now.'); end if;
  l := private.clean_lines(p_company, p_lines); txt := case p_kind when 'opening' then 'Opening balances' else private.clean_text(p_description, 'Description', 300, true) end;
  if p_draft is null then
    if p_kind = 'opening' and exists (select 1 from public.journal_drafts where company_id = p_company and kind = 'opening' and status <> 'posted') then perform private.fail('changed_elsewhere', 'Someone already started the opening balances. Reload the page to see them.'); end if;
    insert into public.journal_drafts (company_id, kind, journal_date, description, lines, total, created_by, updated_by) values (p_company, p_kind, p_date, txt, l, private.lines_total(l), auth.uid(), auth.uid()) returning * into d;
  else
    d := private.take_draft(p_draft, p_version, 'draft', 'rejected');
    if d.company_id <> p_company or d.kind <> p_kind then perform private.fail('not_found', 'Journal not found.'); end if;
    update public.journal_drafts set journal_date = p_date, description = txt, lines = l, total = private.lines_total(l), status = 'draft', updated_by = auth.uid(), version = version + 1, updated_at = now() where id = d.id returning * into d;
  end if;
  r := case when p_submit then private.submit_draft(d.id, p_key) else jsonb_build_object('status', 'draft', 'draft_id', d.id) end;
  perform private.finish_request(p_key, r); return r;
end $$;

create function api.approve_journal_draft(p_key uuid, p_draft uuid, p_version int) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); prior jsonb; d public.journal_drafts; j uuid; r jsonb;
begin
  prior := private.begin_request(p_key, 'approve_journal_draft', jsonb_build_array(p_draft, p_version)); if prior is not null then return prior -> 'response'; end if;
  d := private.take_draft(p_draft, p_version, 'submitted');
  if u in (d.created_by, d.updated_by, d.submitted_by) and (select separate_approver from public.companies where id = d.company_id) then perform private.fail('needs_other_person', 'A different person must approve this journal, because you prepared it.'); end if;
  j := private.post_draft(d, p_key); -- every rule is checked again here
  update public.journal_drafts set status = 'posted', journal_id = j, decided_by = u, decided_at = now(), version = version + 1, updated_at = now() where id = d.id;
  r := jsonb_build_object('status', 'posted', 'draft_id', d.id, 'journal_id', j); perform private.finish_request(p_key, r); return r;
end $$;

create function api.reject_journal_draft(p_key uuid, p_draft uuid, p_version int, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); d public.journal_drafts; why text;
begin
  if private.begin_request(p_key, 'reject_journal_draft', jsonb_build_array(p_draft, p_version, p_reason)) is not null then return; end if;
  d := private.take_draft(p_draft, p_version, 'submitted'); why := private.clean_text(p_reason, 'A reason', 500, true); perform set_config('app.reason', why, true);
  update public.journal_drafts set status = 'rejected', decided_by = u, decided_at = now(), decision_reason = why, version = version + 1, updated_at = now() where id = d.id;
end $$;

-- Takes a journal back from approval so it can be changed.
create function api.withdraw_journal_draft(p_key uuid, p_draft uuid, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); d public.journal_drafts;
begin
  if private.begin_request(p_key, 'withdraw_journal_draft', jsonb_build_array(p_draft, p_version)) is not null then return; end if;
  d := private.take_draft(p_draft, p_version, 'submitted');
  if u not in (d.created_by, d.updated_by, d.submitted_by) then perform private.fail('not_allowed', 'Only someone who prepared this journal can take it back. You can reject it instead.'); end if;
  if d.kind = 'reversal' then delete from public.journal_drafts where id = d.id; else update public.journal_drafts set status = 'draft', submitted_by = null, submitted_at = null, version = version + 1, updated_at = now() where id = d.id; end if;
end $$;

create function api.delete_journal_draft(p_key uuid, p_draft uuid, p_version int) returns void
language plpgsql security definer set search_path = '' as $$
declare d public.journal_drafts;
begin
  perform private.require_user();
  if private.begin_request(p_key, 'delete_journal_draft', jsonb_build_array(p_draft, p_version)) is not null then return; end if;
  d := private.take_draft(p_draft, p_version, 'draft', 'rejected'); delete from public.journal_drafts where id = d.id;
end $$;

create function api.reverse_journal(p_key uuid, p_company uuid, p_journal uuid, p_date date, p_reason text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; o public.journals; d uuid; r jsonb; why text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'reverse_journal', jsonb_build_array(p_company, p_journal, p_date, p_reason)); if prior is not null then return prior -> 'response'; end if;
  why := private.clean_text(p_reason, 'A reason', 200, true); perform set_config('app.reason', why, true);
  perform private.check_date(p_company, p_date, 'manual', true); o := private.check_reversal(p_company, p_journal, p_date);
  if exists (select 1 from public.journal_drafts where company_id = p_company and reverses_id = o.id and status = 'submitted') then perform private.fail('already_reversed', 'A reversal of this journal is already waiting for approval.'); end if;
  insert into public.journal_drafts (company_id, kind, journal_date, description, lines, total, reverses_id, created_by, updated_by) values (p_company, 'reversal', p_date, why, private.reversed_lines(p_company, o.id), o.total, o.id, auth.uid(), auth.uid()) returning id into d;
  r := private.submit_draft(d, p_key); perform private.finish_request(p_key, r); return r;
end $$;

create function api.set_journal_approval_limit(p_key uuid, p_company uuid, p_version int, p_limit bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner');
  if private.begin_request(p_key, 'set_journal_approval_limit', jsonb_build_array(p_company, p_version, p_limit)) is not null then return; end if;
  if p_limit not between 0 and 99999999999 then perform private.fail('invalid_input', 'Enter an amount of zero or more.'); end if;
  update public.companies set journal_approval_limit = p_limit, version = version + 1, updated_at = now() where id = p_company and version = p_version;
  if not found then perform private.fail('changed_elsewhere', 'Someone else changed these settings. Reload the page to see the latest, then try again.'); end if;
end $$;
