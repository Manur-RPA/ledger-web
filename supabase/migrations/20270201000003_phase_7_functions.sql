-- ---------- shared ----------
-- What a person typed on each line, without the amounts the database worked out.
create function private.line_inputs(p_lines jsonb) returns jsonb language sql immutable set search_path = '' as $$ select jsonb_agg(x - array['net', 'vat', 'vat_name', 'rate_bp'] order by o) from jsonb_array_elements(p_lines) with ordinality y(x, o) $$;
-- Saves a priced document as a draft. Approving it goes through the same checks as any other.
create function private.add_draft(p_company uuid, p_type public.document_type, v jsonb) returns uuid language sql security definer set search_path = '' as $$
  insert into public.documents (company_id, type, contact_id, doc_date, tax_point, due_date, posting_date, reference, notes, delivery_address, includes_vat, discount_bp, lines, net, vat, total, created_by, updated_by)
  values (p_company, p_type, (v ->> 'contact_id')::uuid, (v ->> 'doc_date')::date, (v ->> 'tax_point')::date, (v ->> 'due_date')::date, (v ->> 'doc_date')::date, v ->> 'reference', v ->> 'notes', v ->> 'delivery_address', (v ->> 'includes_vat')::boolean, (v ->> 'discount_bp')::int, v -> 'lines', (v ->> 'net')::bigint, (v ->> 'vat')::bigint, (v ->> 'total')::bigint, auth.uid(), auth.uid()) returning id $$;

-- ---------- quotes ----------
create function private.quote_snapshot(q public.quotes) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('company', jsonb_build_object('name', c.name, 'address', c.address, 'email', c.email, 'vat_number', c.vat_number), 'contact', jsonb_build_object('name', k.name, 'address', k.address, 'vat_number', k.vat_number)) from public.companies c, public.contacts k where c.id = q.company_id and k.id = q.contact_id $$;
create function private.take_quote(p_quote uuid, p_version int) returns public.quotes language plpgsql security definer set search_path = '' as $$
declare q public.quotes; c uuid;
begin
  select company_id into c from public.quotes where id = p_quote; if c is null or private.company_role(c) is null then perform private.fail('not_found', 'Quote not found.'); end if;
  perform private.lock_company(c, 'owner', 'accountant', 'bookkeeper'); select * into q from public.quotes where id = p_quote for update; if q.id is null then perform private.fail('not_found', 'Quote not found.'); end if;
  if q.version is distinct from p_version then perform private.fail('changed_elsewhere', 'Someone else changed this quote. Reload the page to see the latest.'); end if; return q;
end $$;
-- p_details is the same as for an invoice, plus expires_on. The invoice's own pricing is used, so a quote and its invoice always agree.
create function api.save_quote(p_key uuid, p_company uuid, p_quote uuid, p_version int, p_details jsonb, p_send boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; q public.quotes; v jsonb; ends date; terms int;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'save_quote', jsonb_build_array(p_company, p_quote, p_version, p_details, p_send)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if p_quote is not null then q := private.take_quote(p_quote, p_version); if q.company_id <> p_company then perform private.fail('not_found', 'Quote not found.'); end if; if q.status <> 'draft' then perform private.fail('wrong_status', 'This quote has been sent. Take it back to a draft before you change it.'); end if; end if;
  if jsonb_typeof(p_details) is distinct from 'object' then perform private.fail('invalid_input', 'The quote could not be read.'); end if;
  p_details := p_details - array['due_date', 'tax_point', 'original_id', 'bank_account_id', 'vat_adjustment']; v := private.price_document(p_company, 'invoice', p_details);
  ends := private.j_date(p_details, 'expires_on', 'Valid until', (v ->> 'doc_date')::date + 30); if ends < (v ->> 'doc_date')::date then perform private.fail('invalid_input', 'The quote cannot expire before its own date.'); end if; if ends > (v ->> 'doc_date')::date + 366 then perform private.fail('invalid_input', 'A quote can be valid for up to a year.'); end if;
  if nullif(btrim(coalesce(p_details ->> 'terms_days', '')), '') is not null then terms := private.j_int(p_details, 'terms_days', 'Payment terms', 0, 365, null); end if;
  if p_quote is null then
    insert into public.quotes (company_id, number, contact_id, quote_date, expires_on, terms_days, reference, notes, delivery_address, includes_vat, discount_bp, lines, net, vat, total, created_by, updated_by)
    values (p_company, private.next_number(p_company, 'quote', 'QU-'), (v ->> 'contact_id')::uuid, (v ->> 'doc_date')::date, ends, terms, v ->> 'reference', v ->> 'notes', v ->> 'delivery_address', (v ->> 'includes_vat')::boolean, (v ->> 'discount_bp')::int, v -> 'lines', (v ->> 'net')::bigint, (v ->> 'vat')::bigint, (v ->> 'total')::bigint, auth.uid(), auth.uid()) returning * into q;
  else
    update public.quotes set contact_id = (v ->> 'contact_id')::uuid, quote_date = (v ->> 'doc_date')::date, expires_on = ends, terms_days = terms, reference = v ->> 'reference', notes = v ->> 'notes', delivery_address = v ->> 'delivery_address', includes_vat = (v ->> 'includes_vat')::boolean, discount_bp = (v ->> 'discount_bp')::int, lines = v -> 'lines', net = (v ->> 'net')::bigint, vat = (v ->> 'vat')::bigint, total = (v ->> 'total')::bigint, updated_by = auth.uid(), version = version + 1, updated_at = now() where id = q.id returning * into q;
  end if;
  if p_send then update public.quotes set status = 'sent', snapshot = private.quote_snapshot(q), decision_note = null, version = version + 1, updated_at = now() where id = q.id; end if;
  perform private.finish_request(p_key, to_jsonb(q.id)); return q.id;
end $$;
create function api.set_quote_status(p_key uuid, p_quote uuid, p_version int, p_status public.quote_status, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare q public.quotes; note text;
begin
  perform private.require_user(); if private.begin_request(p_key, 'set_quote_status', jsonb_build_array(p_quote, p_version, p_status, p_note)) is not null then return; end if;
  q := private.take_quote(p_quote, p_version); note := private.clean_text(p_note, 'The note', 500, false);
  if q.invoice_id is not null and (select status from public.documents where id = q.invoice_id) <> 'void' then perform private.fail('wrong_status', 'This quote already has an invoice, so its answer cannot change.'); end if;
  if p_status is null or not (q.status::text || '>' || p_status::text) = any (array['draft>sent', 'sent>draft', 'sent>accepted', 'sent>declined', 'accepted>sent', 'declined>sent']) then perform private.fail('wrong_status', 'This quote cannot change that way. Reload the page to see the latest.'); end if;
  update public.quotes set status = p_status, snapshot = case p_status when 'draft' then null else coalesce(q.snapshot, private.quote_snapshot(q)) end, decision_note = case when p_status in ('accepted', 'declined') then note end, invoice_id = null, updated_by = auth.uid(), version = version + 1, updated_at = now() where id = q.id;
end $$;
-- Makes one draft invoice. Prices are worked out again on the invoice date, because a VAT rate may have changed.
create function api.quote_to_invoice(p_key uuid, p_quote uuid, p_version int, p_date date) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; q public.quotes; v jsonb; d uuid; r jsonb;
begin
  perform private.require_user(); prior := private.begin_request(p_key, 'quote_to_invoice', jsonb_build_array(p_quote, p_version, p_date)); if prior is not null then return prior -> 'response'; end if;
  q := private.take_quote(p_quote, p_version); if q.status not in ('sent', 'accepted') then perform private.fail('wrong_status', case q.status when 'draft' then 'Send the quote first.' else 'The customer declined this quote.' end); end if;
  if q.invoice_id is not null and (select status from public.documents where id = q.invoice_id) <> 'void' then perform private.fail('already_invoiced', 'This quote already has an invoice.'); end if;
  v := private.price_document(q.company_id, 'invoice', jsonb_build_object('contact_id', q.contact_id, 'doc_date', p_date, 'terms_days', q.terms_days, 'reference', coalesce(q.reference, q.number), 'notes', q.notes, 'delivery_address', q.delivery_address, 'includes_vat', q.includes_vat, 'discount_bp', q.discount_bp, 'lines', private.line_inputs(q.lines)));
  d := private.add_draft(q.company_id, 'invoice', v); update public.quotes set status = 'accepted', invoice_id = d, updated_by = auth.uid(), version = version + 1, updated_at = now() where id = q.id;
  r := jsonb_build_object('document_id', d, 'changed', (v ->> 'total')::bigint <> q.total); perform private.finish_request(p_key, r); return r;
end $$;
create function api.delete_quote(p_key uuid, p_quote uuid, p_version int) returns void language plpgsql security definer set search_path = '' as $$
declare q public.quotes;
begin
  perform private.require_user(); if private.begin_request(p_key, 'delete_quote', jsonb_build_array(p_quote, p_version)) is not null then return; end if;
  q := private.take_quote(p_quote, p_version); if q.status <> 'draft' then perform private.fail('wrong_status', 'Only a draft can be deleted. Mark the quote as declined instead.'); end if; delete from public.quotes where id = q.id;
end $$;
create function api.list_quotes(p_company uuid, p_state text default null, p_search text default null, p_offset int default 0, p_limit int default 50)
returns table (id uuid, number text, quote_date date, expires_on date, contact_id uuid, contact_name text, reference text, total bigint, state text) language plpgsql stable security definer set search_path = '' as $$
declare s text := lower(nullif(btrim(coalesce(p_search, '')), ''));
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select * from (select q.id, q.number, q.quote_date, q.expires_on, q.contact_id, c.name, q.reference, q.total, case when i.status <> 'void' then 'invoiced' when q.status = 'sent' and q.expires_on < private.uk_today() then 'expired' else q.status::text end st from public.quotes q join public.contacts c on c.company_id = q.company_id and c.id = q.contact_id left join public.documents i on i.id = q.invoice_id where q.company_id = p_company order by q.quote_date desc, q.created_at desc, q.id) r (id, number, quote_date, expires_on, contact_id, contact_name, reference, total, state)
    where (p_state is null or r.state = p_state) and (s is null or position(s in lower(concat_ws(' ', r.number, r.contact_name, r.reference))) > 0 or replace(private.money(r.total), ',', '') = replace(s, ',', '')) offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;
create function api.list_quote_history(p_quote uuid) returns table (id bigint, occurred_at timestamptz, actor_name text, action text, status text, reason text) language plpgsql stable security definer set search_path = '' as $$
declare c uuid;
begin
  perform private.require_user(); select q.company_id into c from public.quotes q where q.id = p_quote; if c is null or private.company_role(c) is null then perform private.fail('not_found', 'Quote not found.'); end if;
  return query select a.id, a.occurred_at, coalesce(p.full_name, p.email, 'System'), a.action, a.new_values ->> 'status', a.new_values ->> 'decision_note' from public.audit_log a left join public.profiles p on p.id = a.actor_id where a.company_id = c and a.entity = 'quotes' and a.entity_id = p_quote::text order by a.id;
end $$;

-- ---------- repeating entries ----------
create function private.repeat_date(p_first date, p_every int, p_unit public.repeat_unit, p_step int, p_month_end boolean) returns date language sql immutable set search_path = '' as $$
  select case when p_month_end then (date_trunc('month', x) + interval '1 month - 1 day')::date else x end from (select case p_unit when 'week' then p_first + 7 * p_every * p_step when 'month' then (p_first + make_interval(months => p_every * p_step))::date else (p_first + make_interval(months => 12 * p_every * p_step))::date end x) z $$;
-- {month} becomes "January 2027". Only the wording changes, never an amount.
create function private.fill_dates(p text, p_date date) returns text language sql immutable set search_path = '' as $$ select replace(p, '{month}', to_char(p_date, 'FMMonth YYYY')) $$;
create function private.fill_lines(p_lines jsonb, p_date date) returns jsonb language sql immutable set search_path = '' as $$ select jsonb_agg(case when x ->> 'description' is null then x else x || jsonb_build_object('description', private.fill_dates(x ->> 'description', p_date)) end order by o) from jsonb_array_elements(p_lines) with ordinality y(x, o) $$;
create function private.can_repeat(p_company uuid, p_kind public.repeat_kind) returns void language plpgsql stable security definer set search_path = '' as $$
begin if p_kind = 'journal' then perform private.require_role(p_company, 'owner', 'accountant'); else perform private.require_role(p_company, 'owner', 'accountant', 'bookkeeper'); end if; end $$;
create function private.take_repeat(p_company uuid, p_repeat uuid, p_version int) returns public.repeats language plpgsql security definer set search_path = '' as $$
declare r public.repeats;
begin
  select * into r from public.repeats where company_id = p_company and id = p_repeat for update; if r.id is null then perform private.fail('not_found', 'Repeating entry not found.'); end if; perform private.can_repeat(p_company, r.kind);
  if r.version is distinct from p_version then perform private.fail('changed_elsewhere', 'Someone else changed this. Reload the page to see the latest.'); end if; return r;
end $$;
-- p_timing: {every, unit, month_end, next_date, last_date}. p_details: an invoice's or bill's details without dates, or {description, lines, reverse_next_month} for a journal.
create function api.save_repeat(p_key uuid, p_company uuid, p_repeat uuid, p_version int, p_kind public.repeat_kind, p_name text, p_details jsonb, p_timing jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; o public.repeats; n public.repeats; v jsonb; l jsonb; done date;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  prior := private.begin_request(p_key, 'save_repeat', jsonb_build_array(p_company, p_repeat, p_version, p_kind, p_name, p_details, p_timing)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if p_kind is null or jsonb_typeof(p_details) is distinct from 'object' or jsonb_typeof(p_timing) is distinct from 'object' then perform private.fail('invalid_input', 'The details could not be read.'); end if; perform private.can_repeat(p_company, p_kind);
  if p_repeat is not null then o := private.take_repeat(p_company, p_repeat, p_version); if o.kind <> p_kind then perform private.fail('not_found', 'Repeating entry not found.'); end if; end if;
  n.name := private.clean_text(p_name, 'Name', 120, true); n.every := private.j_int(p_timing, 'every', 'How often', 1, 52, null); if coalesce(p_timing ->> 'unit', '') not in ('week', 'month', 'year') then perform private.fail('invalid_input', 'Choose weeks, months or years.'); end if; n.unit := (p_timing ->> 'unit')::public.repeat_unit;
  n.month_end := coalesce(p_timing ->> 'month_end', '') = 'true' and n.unit <> 'week'; n.next_date := private.repeat_date(private.j_date(p_timing, 'next_date', 'Next date', null), 1, 'month', 0, n.month_end); n.last_date := case when nullif(p_timing ->> 'last_date', '') is not null then private.j_date(p_timing, 'last_date', 'Last date', null) end;
  if (n.every * case n.unit when 'year' then 12 when 'month' then 1 else 0 end) > 60 then perform private.fail('invalid_input', 'The longest gap is 5 years.'); end if;
  if p_repeat is not null and (o.next_date, o.every, o.unit, o.month_end) = (n.next_date, n.every, n.unit, n.month_end) then n.first_date := o.first_date; n.step := o.step; -- the same dates carry on, so the 31st stays the 31st
  else
    n.first_date := n.next_date; n.step := 0; if n.next_date not between current_date - 366 and current_date + 1830 then perform private.fail('invalid_input', 'The next date must be from a year ago up to 5 years from now.'); end if;
    select max(run_date) into done from public.repeat_runs where repeat_id = o.id; if n.next_date <= done then perform private.fail('invalid_input', format('Choose a next date after %s, which has already been dealt with.', private.uk_date(done))); end if;
  end if;
  if n.last_date < n.next_date then perform private.fail('invalid_input', 'The last date cannot be before the next date.'); end if;
  if p_kind = 'journal' then
    l := private.clean_lines(p_company, p_details -> 'lines'); perform private.check_lines(p_company, l, 'manual', false); n.reverse_next_month := coalesce(p_details ->> 'reverse_next_month', '') = 'true'; n.total := private.lines_total(l);
    n.details := jsonb_build_object('description', private.clean_text(p_details ->> 'description', 'Description', 250, true), 'lines', l);
  else
    n.reverse_next_month := false; v := private.price_document(p_company, p_kind::text::public.document_type, p_details - array['due_date', 'tax_point', 'original_id', 'vat_adjustment'] || jsonb_build_object('doc_date', private.uk_today())); n.contact_id := (v ->> 'contact_id')::uuid; n.total := (v ->> 'total')::bigint;
    -- A bill's reference is the supplier's own invoice number, which is new each time.
    n.details := jsonb_build_object('contact_id', v ->> 'contact_id', 'terms_days', nullif(btrim(coalesce(p_details ->> 'terms_days', '')), ''), 'reference', case p_kind when 'invoice' then v ->> 'reference' end, 'notes', v ->> 'notes', 'delivery_address', v ->> 'delivery_address', 'includes_vat', v -> 'includes_vat', 'discount_bp', v -> 'discount_bp', 'lines', private.line_inputs(v -> 'lines'));
  end if;
  if p_repeat is null then
    insert into public.repeats (company_id, kind, name, contact_id, details, total, every, unit, month_end, first_date, step, next_date, last_date, reverse_next_month, created_by, updated_by)
    values (p_company, p_kind, n.name, n.contact_id, n.details, n.total, n.every, n.unit, n.month_end, n.first_date, n.step, n.next_date, n.last_date, n.reverse_next_month, auth.uid(), auth.uid()) returning * into o;
  else
    update public.repeats set name = n.name, contact_id = n.contact_id, details = n.details, total = n.total, every = n.every, unit = n.unit, month_end = n.month_end, first_date = n.first_date, step = n.step, next_date = n.next_date, last_date = n.last_date, reverse_next_month = n.reverse_next_month, status = case o.status when 'ended' then 'active' else o.status end, updated_by = auth.uid(), version = version + 1, updated_at = now() where id = o.id;
  end if;
  perform private.finish_request(p_key, to_jsonb(o.id)); return o.id;
end $$;
-- Moves to the next date, and ends the entry after the last one.
create function private.move_on(r public.repeats) returns public.repeats language plpgsql security definer set search_path = '' as $$
declare nx date := private.repeat_date(r.first_date, r.every, r.unit, r.step + 1, r.month_end); o public.repeats;
begin
  update public.repeats set step = case when nx > last_date then step else step + 1 end, next_date = case when nx > last_date then next_date else nx end, status = case when nx > last_date then 'ended' else status end, version = version + 1, updated_at = now() where id = r.id returning * into o; return o;
end $$;
-- Makes a draft for every date that has come, oldest first, up to 100 at a time. One that can't be made is reported and doesn't stop the others.
create function api.run_repeats(p_key uuid, p_company uuid, p_repeat uuid default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; r public.repeats; v jsonb; made int := 0; bad uuid[] := '{}'; problems jsonb := '[]'; d uuid; j uuid; why text; books boolean; today date := private.uk_today(); lines jsonb; out jsonb; more boolean;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper'); prior := private.begin_request(p_key, 'run_repeats', jsonb_build_array(p_company, p_repeat)); if prior is not null then return prior -> 'response'; end if;
  books := private.company_role(p_company) in ('owner', 'accountant'); if p_repeat is not null then select * into r from public.repeats where company_id = p_company and id = p_repeat; if r.id is null then perform private.fail('not_found', 'Repeating entry not found.'); end if; perform private.can_repeat(p_company, r.kind); end if;
  loop
    select * into r from public.repeats x where x.company_id = p_company and (p_repeat is null or x.id = p_repeat) and x.status = 'active' and x.next_date <= today and (books or x.kind <> 'journal') and x.id <> all (bad) order by x.next_date, x.created_at, x.id limit 1; more := found; exit when not found or made >= 100;
    begin
      lines := private.fill_lines(r.details -> 'lines', r.next_date); d := null; j := null;
      if r.kind = 'journal' then
        perform private.check_lines(p_company, lines, 'manual', false);
        insert into public.journal_drafts (company_id, kind, journal_date, description, lines, total, reverse_on, created_by, updated_by) values (p_company, 'manual', r.next_date, private.fill_dates(r.details ->> 'description', r.next_date), lines, r.total, case when r.reverse_next_month then (date_trunc('month', r.next_date) + interval '1 month')::date end, auth.uid(), auth.uid()) returning id into j;
      else
        v := private.price_document(p_company, r.kind::text::public.document_type, r.details || jsonb_build_object('doc_date', r.next_date, 'lines', lines, 'notes', private.fill_dates(r.details ->> 'notes', r.next_date))); d := private.add_draft(p_company, r.kind::text::public.document_type, v);
      end if;
      insert into public.repeat_runs (company_id, repeat_id, run_date, document_id, draft_id, created_by) values (p_company, r.id, r.next_date, d, j, auth.uid()); perform private.move_on(r); made := made + 1;
    exception when raise_exception then get stacked diagnostics why = message_text; bad := bad || r.id; problems := problems || jsonb_build_object('id', r.id, 'name', r.name, 'date', r.next_date, 'note', why);
    end;
  end loop;
  out := jsonb_build_object('made', made, 'problems', problems, 'more', more); perform private.finish_request(p_key, out); return out;
end $$;
create function api.skip_repeat(p_key uuid, p_company uuid, p_repeat uuid, p_version int) returns void language plpgsql security definer set search_path = '' as $$
declare r public.repeats;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper'); if private.begin_request(p_key, 'skip_repeat', jsonb_build_array(p_company, p_repeat, p_version)) is not null then return; end if;
  r := private.take_repeat(p_company, p_repeat, p_version); if r.status <> 'active' then perform private.fail('wrong_status', 'This is not active.'); end if;
  insert into public.repeat_runs (company_id, repeat_id, run_date, skipped, created_by) values (p_company, r.id, r.next_date, true, auth.uid()); perform private.move_on(r);
end $$;
-- Dates missed while paused are not made afterwards. It starts again from the first date that hasn't passed.
create function api.set_repeat_status(p_key uuid, p_company uuid, p_repeat uuid, p_version int, p_status public.repeat_status) returns void language plpgsql security definer set search_path = '' as $$
declare r public.repeats; s int; nx date;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper'); if private.begin_request(p_key, 'set_repeat_status', jsonb_build_array(p_company, p_repeat, p_version, p_status)) is not null then return; end if; r := private.take_repeat(p_company, p_repeat, p_version);
  if p_status is null or r.status = 'ended' or r.status = p_status then perform private.fail('wrong_status', case r.status when 'ended' then 'This has ended. Change its dates to start it again.' else 'Nothing to change. Reload the page to see the latest.' end); end if;
  s := r.step; nx := r.next_date; if p_status = 'active' then while nx < private.uk_today() loop s := s + 1; nx := private.repeat_date(r.first_date, r.every, r.unit, s, r.month_end); end loop; if nx > r.last_date then perform private.fail('wrong_status', 'Its last date has passed. Change its dates to start it again.'); end if; end if;
  update public.repeats set status = p_status, step = s, next_date = nx, updated_by = auth.uid(), version = version + 1, updated_at = now() where id = r.id;
end $$;
create function api.delete_repeat(p_key uuid, p_company uuid, p_repeat uuid, p_version int) returns void language plpgsql security definer set search_path = '' as $$
declare r public.repeats;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper'); if private.begin_request(p_key, 'delete_repeat', jsonb_build_array(p_company, p_repeat, p_version)) is not null then return; end if; r := private.take_repeat(p_company, p_repeat, p_version);
  if exists (select 1 from public.repeat_runs where repeat_id = r.id) then perform private.fail('wrong_status', 'This has already been used, so it stays on record. End it instead.'); end if; delete from public.repeats where id = r.id;
end $$;
create function api.list_repeats(p_company uuid) returns table (id uuid, kind public.repeat_kind, name text, contact_name text, total bigint, every int, unit public.repeat_unit, month_end boolean, next_date date, last_date date, status public.repeat_status, due boolean) language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select r.id, r.kind, r.name, c.name, r.total, r.every, r.unit, r.month_end, r.next_date, r.last_date, r.status, r.status = 'active' and r.next_date <= private.uk_today() from public.repeats r left join public.contacts c on c.id = r.contact_id where r.company_id = p_company order by r.status, r.next_date, lower(r.name), r.id;
end $$;
-- How many repeating entries are waiting to be made that this person may make.
create function api.repeats_due(p_company uuid) returns int language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company); if private.company_role(p_company) = 'readonly' then return 0; end if;
  return (select count(*)::int from public.repeats where company_id = p_company and status = 'active' and next_date <= private.uk_today() and (kind <> 'journal' or private.company_role(p_company) in ('owner', 'accountant')));
end $$;

-- ---------- bank rules ----------
create function private.rule_fits(r public.bank_rules, p_bank uuid, p_amount bigint, p_description text) returns boolean language sql immutable set search_path = '' as $$
  select (r.bank_id is null or r.bank_id = p_bank) and sign(p_amount) = r.direction and abs(p_amount) between coalesce(r.min_amount, 0) and coalesce(r.max_amount, 99999999999)
    and case r.match_how when 'is' then lower(p_description) = lower(r.match_text) when 'starts' then starts_with(lower(p_description), lower(r.match_text)) else position(lower(r.match_text) in lower(p_description)) > 0 end $$;
create function private.rule_for(p_company uuid, p_bank uuid, p_amount bigint, p_description text) returns uuid language sql stable security definer set search_path = '' as $$
  select r.id from public.bank_rules r where r.company_id = p_company and r.is_active and private.rule_fits(r, p_bank, p_amount, p_description) order by r.position limit 1 $$;
create function api.save_bank_rule(p_key uuid, p_company uuid, p_rule uuid, p_version int, p_details jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; o public.bank_rules; n public.bank_rules; a public.accounts; reg boolean; way text := p_details ->> 'direction';
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'save_bank_rule', jsonb_build_array(p_company, p_rule, p_version, p_details)); if prior is not null then return (prior ->> 'response')::uuid; end if; if jsonb_typeof(p_details) is distinct from 'object' then perform private.fail('invalid_input', 'The details could not be read.'); end if;
  if p_rule is not null then select * into o from public.bank_rules where company_id = p_company and id = p_rule; if o.id is null then perform private.fail('not_found', 'Rule not found.'); end if; if o.version is distinct from p_version then perform private.fail('changed_elsewhere', 'Someone else changed this rule. Reload the page to see the latest.'); end if; end if;
  n.name := private.clean_text(p_details ->> 'name', 'Name', 80, true); n.match_text := private.clean_text(regexp_replace(p_details ->> 'match_text', '\s+', ' ', 'g'), 'The words to look for', 100, true); if length(n.match_text) < 3 then perform private.fail('invalid_input', 'Enter at least 3 characters to look for, so the rule does not fit too much.'); end if; if n.match_text <> private.mask_cards(n.match_text) then perform private.fail('invalid_input', 'Never put a card number in a rule.'); end if;
  n.match_how := p_details ->> 'match_how'; if coalesce(n.match_how, '') not in ('contains', 'starts', 'is') then perform private.fail('invalid_input', 'Choose how the words must match.'); end if; if coalesce(way, '') not in ('in', 'out') then perform private.fail('invalid_input', 'Choose money in or money out.'); end if; n.direction := case way when 'in' then 1 else -1 end;
  if nullif(p_details ->> 'min_amount', '') is not null then n.min_amount := private.j_int(p_details, 'min_amount', 'The smallest amount', 1, 99999999999, null); end if; if nullif(p_details ->> 'max_amount', '') is not null then n.max_amount := private.j_int(p_details, 'max_amount', 'The largest amount', 1, 99999999999, null); end if; if n.min_amount > n.max_amount then perform private.fail('invalid_input', 'The smallest amount is more than the largest.'); end if;
  n.bank_id := private.j_uuid(p_details, 'bank_id'); if n.bank_id is not null then perform private.check_bank(p_company, n.bank_id); end if; n.description := private.clean_text(p_details ->> 'description', 'Description', 300, false); n.on_import := coalesce(p_details ->> 'on_import', '') = 'true'; n.is_active := coalesce(p_details ->> 'is_active', 'true') = 'true';
  select * into a from public.accounts where company_id = p_company and id = private.j_uuid(p_details, 'account_id'); if a.id is null then perform private.fail('account_not_found', 'Choose an account.'); end if; if a.is_bank then perform private.fail('account_not_found', 'A rule cannot make a transfer between bank accounts. Record transfers yourself.'); end if;
  if a.system_key is not null then perform private.fail('account_controlled', a.name || ' cannot be used in a rule.'); end if; if not a.is_active and n.is_active then perform private.fail('account_inactive', a.name || ' is switched off.'); end if;
  n.vat_code := coalesce(private.item_vat(p_details ->> 'vat_code'), 'outside'); select vat_registered into reg from public.companies where id = p_company; if n.vat_code <> 'outside' and not reg then perform private.fail('not_vat_registered', 'This company is not VAT registered, so choose "No VAT (outside scope)".'); end if; if n.vat_code <> 'outside' and a.type not in ('income', 'expense', 'asset') then perform private.fail('invalid_input', a.name || ' has no VAT. Choose "No VAT (outside scope)".'); end if;
  if p_rule is null then
    if (select count(*) from public.bank_rules where company_id = p_company) >= 500 then perform private.fail('limit_reached', 'A company can have up to 500 rules.'); end if;
    insert into public.bank_rules (company_id, name, position, bank_id, direction, match_how, match_text, min_amount, max_amount, account_id, vat_code, description, on_import, is_active) values (p_company, n.name, (select coalesce(max(position), 0) + 1 from public.bank_rules where company_id = p_company), n.bank_id, n.direction, n.match_how, n.match_text, n.min_amount, n.max_amount, a.id, n.vat_code, n.description, n.on_import, n.is_active) returning * into o;
  else update public.bank_rules set name = n.name, bank_id = n.bank_id, direction = n.direction, match_how = n.match_how, match_text = n.match_text, min_amount = n.min_amount, max_amount = n.max_amount, account_id = a.id, vat_code = n.vat_code, description = n.description, on_import = n.on_import, is_active = n.is_active, version = version + 1 where id = o.id; end if;
  perform private.finish_request(p_key, to_jsonb(o.id)); return o.id;
end $$;
create function api.move_bank_rule(p_key uuid, p_company uuid, p_rule uuid, p_up boolean) returns void language plpgsql security definer set search_path = '' as $$
declare r public.bank_rules; s public.bank_rules;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant'); if private.begin_request(p_key, 'move_bank_rule', jsonb_build_array(p_company, p_rule, p_up)) is not null then return; end if;
  select * into r from public.bank_rules where company_id = p_company and id = p_rule; if r.id is null then perform private.fail('not_found', 'Rule not found.'); end if;
  if p_up then select * into s from public.bank_rules where company_id = p_company and position < r.position order by position desc limit 1; else select * into s from public.bank_rules where company_id = p_company and position > r.position order by position limit 1; end if; if s.id is null then return; end if;
  update public.bank_rules set position = case id when r.id then s.position else r.position end where id in (r.id, s.id);
end $$;
create function api.delete_bank_rule(p_key uuid, p_company uuid, p_rule uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant'); if private.begin_request(p_key, 'delete_bank_rule', jsonb_build_array(p_company, p_rule)) is not null then return; end if; if not exists (select 1 from public.bank_rules where company_id = p_company and id = p_rule) then perform private.fail('not_found', 'Rule not found.'); end if;
  if exists (select 1 from public.bank_matches where company_id = p_company and rule_id = p_rule) then perform private.fail('wrong_status', 'This rule has been used, so it stays on record. Switch it off instead.'); end if; delete from public.bank_rules where company_id = p_company and id = p_rule;
end $$;
create function api.list_bank_rules(p_company uuid) returns table (id uuid, name text, bank_id uuid, bank_name text, direction int, match_how text, match_text text, min_amount bigint, max_amount bigint, account_id uuid, account_name text, vat_code text, description text, on_import boolean, is_active boolean, version int, used bigint) language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select r.id, r.name, r.bank_id, b.name, r.direction::int, r.match_how, r.match_text, r.min_amount, r.max_amount, r.account_id, a.code || ' ' || a.name, r.vat_code, r.description, r.on_import, r.is_active, r.version, (select count(*) from public.bank_matches m where m.company_id = p_company and m.rule_id = r.id and m.undone_at is null) from public.bank_rules r join public.accounts a on a.id = r.account_id left join public.accounts b on b.id = r.bank_id where r.company_id = p_company order by r.position;
end $$;
-- Every waiting line that a rule fits, and why a person should look at it first if they should.
create function private.rule_lines(p_company uuid, p_account uuid, p_import boolean) returns table (line_id uuid, line_date date, description text, amount bigint, rule_id uuid, hold text) language sql stable security definer set search_path = '' as $$
  with l as materialized (select b.*, private.rule_for(p_company, p_account, b.amount, b.description) rid from public.bank_lines b where b.company_id = p_company and b.account_id = p_account and b.status = 'review'),
    f as materialized (select l.*, r.on_import, a.is_active on_, a.type from l join public.bank_rules r on r.id = l.rid join public.accounts a on a.id = r.account_id where not p_import or r.on_import),
    e as materialized (select x.kind, x.entry_date, x.amount from private.bank_entries(p_company, p_account) x where x.match_id is null and not x.cancelled and x.amount in (select f.amount from f)),
    o as materialized (select i.type, i.remaining from private.open_items(p_company, 'infinity') i where i.type in ('invoice', 'bill') and i.remaining in (select abs(f.amount) from f)), c as (select * from public.companies where id = p_company)
  select f.id, f.line_date, f.description, f.amount, f.rid, case when f.possible_duplicate then 'It may already have been imported.'
      when exists (select 1 from public.bank_match_lines x join public.bank_matches m on m.id = x.match_id where x.line_id = f.id and m.rule_id is not null and m.undone_at is not null) then 'You undid a rule on this line before.'
      when exists (select 1 from e where e.amount = f.amount and (e.kind = 'item' or abs(e.entry_date - f.line_date) <= 10)) then 'An entry for the same amount is already in the books.'
      when exists (select 1 from o where o.remaining = abs(f.amount) and o.type = case when f.amount > 0 then 'invoice' else 'bill' end) then 'It may pay an invoice or bill for the same amount.'
      when not f.on_ then 'The rule''s account is switched off.'
      when abs(f.amount) >= case when f.type in ('liability', 'equity') then c.journal_approval_limit else c.document_approval_limit end then 'The amount needs approval.' end
  from f, c order by f.line_date, f.import_id, f.row_no $$;
create function api.preview_bank_rules(p_company uuid, p_account uuid) returns table (line_id uuid, line_date date, description text, amount bigint, rule_name text, account_name text, hold text) language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.can_read(p_company); perform private.take_bank(p_company, p_account);
  return query select x.line_id, x.line_date, x.description, x.amount, r.name, a.code || ' ' || a.name, x.hold from private.rule_lines(p_company, p_account, false) x join public.bank_rules r on r.id = x.rule_id join public.accounts a on a.id = r.account_id order by x.hold is not null, x.line_date, x.line_id limit 500;
end $$;
-- Codes up to 300 lines a call, so it stays quick. "left" says how many still fit a rule.
create function api.apply_bank_rules(p_key uuid, p_company uuid, p_account uuid, p_import boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; x record; r public.bank_rules; done int := 0; held int := 0; ready int := 0; problems jsonb := '[]'; why text; out jsonb;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper'); prior := private.begin_request(p_key, 'apply_bank_rules', jsonb_build_array(p_company, p_account, p_import)); if prior is not null then return prior -> 'response'; end if;
  if not (private.take_bank(p_company, p_account)).is_active then perform private.fail('account_inactive', 'This bank account is switched off.'); end if;
  for x in select * from private.rule_lines(p_company, p_account, coalesce(p_import, false)) loop
    if x.hold is not null then held := held + 1; continue; end if; ready := ready + 1; if done + jsonb_array_length(problems) >= 300 then continue; end if; select * into r from public.bank_rules where id = x.rule_id;
    begin perform private.code_line(p_key, p_company, x.line_id, jsonb_build_array(jsonb_build_object('account_id', r.account_id, 'amount', abs(x.amount), 'vat_code', r.vat_code, 'description', r.description)), r.id); done := done + 1;
    exception when raise_exception then get stacked diagnostics why = message_text; problems := problems || jsonb_build_object('description', x.description, 'date', x.line_date, 'note', why); end;
  end loop;
  out := jsonb_build_object('done', done, 'held', held, 'problems', problems, 'left', ready - done - jsonb_array_length(problems)); perform private.finish_request(p_key, out); return out;
end $$;

-- ---------- permissions ----------
revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant execute on function private.has_two_step(), private.my_company_ids(), private.my_owned_company_ids(), private.my_organisation_ids(), private.my_colleague_ids() to authenticated;
revoke all on all functions in schema api from public, anon, service_role;
grant execute on all functions in schema api to authenticated;
