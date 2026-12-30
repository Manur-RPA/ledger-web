-- PHASE 8. A record of every email sent to a customer. The app's server sends the email; the database decides whether it may.
create type public.email_kind as enum ('invoice', 'credit_note', 'quote', 'reminder');
create type public.email_status as enum ('sending', 'sent', 'failed');
create table public.email_log (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  kind public.email_kind not null,
  record_id uuid not null,
  to_email text not null check (length(to_email) <= 254),
  status public.email_status not null default 'sending',
  provider_id text check (length(provider_id) <= 100),
  problem text check (length(problem) <= 60),
  sent_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  finished_at timestamptz,
  unique (company_id, id), check ((status = 'sending') = (finished_at is null)), check (problem is null or status = 'failed')
);
comment on table public.email_log is 'The message itself is not kept. "sent" means the email service accepted it, not that anyone read it.';
create index email_log_record on public.email_log (company_id, record_id, created_at desc); create index email_log_recent on public.email_log (company_id, created_at desc); create index email_log_sender on public.email_log (sent_by, created_at desc);
create trigger audit after insert or update or delete on public.email_log for each row execute function private.audit_row();
alter table public.email_log enable row level security; create policy read_mine on public.email_log for select to authenticated using (company_id in (select private.my_company_ids()));
revoke all on public.email_log from public, anon, authenticated, service_role; grant select on public.email_log to authenticated;

-- Checks the record, the person and the limits, and returns the id to send with. Asking again with the same key returns the same id.
create function api.start_email(p_key uuid, p_company uuid, p_kind public.email_kind, p_record uuid, p_to text) returns uuid language plpgsql security definer set search_path = '' as $$
declare prior jsonb; d public.documents; q public.quotes; i uuid; addr text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'start_email', jsonb_build_array(p_company, p_kind, p_record, p_to)); if prior is not null then return (prior ->> 'response')::uuid; end if; addr := private.clean_email(p_to, 'Email', true);
  if p_kind is null then perform private.fail('invalid_input', 'Choose what to send.'); end if;
  if p_kind = 'quote' then select * into q from public.quotes where company_id = p_company and id = p_record; if q.id is null then perform private.fail('not_found', 'Quote not found.'); end if; if q.status not in ('sent', 'accepted') then perform private.fail('wrong_status', 'Mark the quote as sent first.'); end if;
  else
    select * into d from public.documents where company_id = p_company and id = p_record and type = (case p_kind when 'credit_note' then 'sales_credit' else 'invoice' end)::public.document_type and not is_opening; if d.id is null then perform private.fail('not_found', 'Document not found.'); end if;
    if d.status <> 'approved' then perform private.fail('wrong_status', 'Only an approved document can be emailed.'); end if;
    if p_kind = 'reminder' and coalesce((select o.remaining from private.open_items(p_company, 'infinity') o where o.id = d.id), 0) <= 0 then perform private.fail('wrong_status', 'This invoice has nothing left to pay.'); end if;
  end if;
  -- The limits protect customers from repeats, and everyone from an account that has been taken over.
  if (select count(*) from public.email_log where company_id = p_company and record_id = p_record and to_email = addr and status <> 'failed' and created_at > now() - interval '1 hour') >= 3 then perform private.fail('limit_reached', 'This has gone to that address 3 times in the last hour. Try again later.'); end if;
  if (select count(*) from public.email_log where company_id = p_company and created_at > now() - interval '1 day') >= 200 or (select count(*) from public.email_log where sent_by = auth.uid() and created_at > now() - interval '1 hour') >= 60 then perform private.fail('limit_reached', 'You have reached the limit for sending emails. Try again later.'); end if;
  insert into public.email_log (company_id, kind, record_id, to_email, sent_by) values (p_company, p_kind, p_record, addr, auth.uid()) returning id into i; perform private.finish_request(p_key, to_jsonb(i)); return i;
end $$;
-- Only the person who sent it can record the outcome, and only once.
create function api.finish_email(p_key uuid, p_company uuid, p_email uuid, p_sent boolean, p_provider text, p_problem text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper'); if private.begin_request(p_key, 'finish_email', jsonb_build_array(p_company, p_email, p_sent, p_provider, p_problem)) is not null then return; end if;
  update public.email_log set status = case when p_sent then 'sent' else 'failed' end::public.email_status, provider_id = case when p_sent then left(p_provider, 100) end, problem = case when not p_sent then left(coalesce(p_problem, 'unknown'), 60) end, finished_at = now() where company_id = p_company and id = p_email and sent_by = auth.uid() and status = 'sending';
  if not found then perform private.fail('not_found', 'Email not found.'); end if;
end $$;
create function api.list_emails(p_company uuid, p_record uuid) returns table (id uuid, kind public.email_kind, to_email text, status public.email_status, sent_by_name text, created_at timestamptz) language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select e.id, e.kind, e.to_email, e.status, coalesce(p.full_name, p.email), e.created_at from public.email_log e join public.profiles p on p.id = e.sent_by where e.company_id = p_company and e.record_id = p_record order by e.created_at desc limit 50;
end $$;
-- Everything the first page needs, in one call: counts of what is waiting. Amounts come from the reports.
create function api.home(p_company uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare c public.companies; books boolean; edits boolean; r public.company_role; t date := private.uk_today();
begin
  perform private.require_user(); perform private.can_read(p_company); r := private.company_role(p_company); books := r in ('owner', 'accountant'); edits := r <> 'readonly'; select * into c from public.companies where id = p_company;
  return jsonb_build_object(
    'bank_lines', (select count(*) from public.bank_lines where company_id = p_company and status = 'review'),
    'approvals', case when books then (select count(*) from public.documents where company_id = p_company and status = 'submitted') + (select count(*) from public.journal_drafts where company_id = p_company and status = 'submitted') else 0 end,
    'drafts', case when edits then (select count(*) from public.documents where company_id = p_company and status in ('draft', 'rejected')) else 0 end,
    'repeats', case when edits then (select count(*) from public.repeats where company_id = p_company and status = 'active' and next_date <= t and (kind <> 'journal' or books)) else 0 end,
    'quotes', (select count(*) from public.quotes where company_id = p_company and status = 'sent' and expires_on between t and t + 7),
    'overdue', (select count(*) from private.open_items(p_company, 'infinity') o where o.type = 'invoice' and o.remaining > 0 and o.due_date < t),
    'bills', (select count(*) from private.open_items(p_company, 'infinity') o where o.type = 'bill' and o.remaining > 0 and o.due_date <= t + 7),
    'steps', jsonb_build_object('address', c.address is not null, 'details', c.payment_details is not null, 'customer', exists (select 1 from public.contacts where company_id = p_company and is_customer), 'invoice', exists (select 1 from public.documents where company_id = p_company and type = 'invoice' and status = 'approved'), 'bank', exists (select 1 from public.bank_imports where company_id = p_company and removed_at is null), 'people', (select count(*) > 1 from public.company_members where company_id = p_company)));
end $$;
revoke all on all functions in schema api from public, anon, service_role; grant execute on all functions in schema api to authenticated;
