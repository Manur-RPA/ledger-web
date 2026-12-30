-- PHASE 10. Imports for customers, suppliers and opening balances. Recovery codes for a lost phone. A licence screen for the service's own staff.

-- A note on a licence is for the service's staff. It must not reach the customer's activity log either.
create or replace function private.audit_row() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) - 'token_hash' end;
  n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) - 'token_hash' end;
  r jsonb := coalesce(n, o);
  v_company uuid := case when tg_table_name = 'companies' then (r ->> 'id')::uuid else (r ->> 'company_id')::uuid end;
  v_org uuid := case when tg_table_name = 'organisations' then (r ->> 'id')::uuid else (r ->> 'organisation_id')::uuid end;
begin
  if tg_table_name = 'api_licences' then o := o - 'note'; n := n - 'note'; end if;
  if tg_op = 'UPDATE' then
    select jsonb_object_agg(k, o -> k), jsonb_object_agg(k, n -> k) into o, n
      from jsonb_object_keys(n) k where n -> k is distinct from o -> k and k not in ('updated_at', 'version');
    if n is null then return null; end if;
  end if;
  if v_org is null and v_company is not null then select c.organisation_id into v_org from public.companies c where c.id = v_company; end if;
  insert into public.audit_log (actor_id, organisation_id, company_id, action, entity, entity_id, old_values, new_values, reason, request_id)
  values (auth.uid(), v_org, v_company,
    coalesce(nullif(current_setting('app.action', true), ''), 'direct_' || lower(tg_op)), tg_table_name,
    coalesce(r ->> 'id', r ->> 'user_id'), o, n,
    nullif(current_setting('app.reason', true), ''), nullif(current_setting('app.request_id', true), '')::uuid);
  return null;
end $$;

/* ---------- imports. Each one runs the same code to check and to save, so the preview can't promise something else. ---------- */
create function private.log_import(p_company uuid, p_action text, p_values jsonb, p_key uuid) returns void language sql security definer set search_path = '' as $$
  insert into public.audit_log (actor_id, organisation_id, company_id, action, entity, entity_id, new_values, request_id) select auth.uid(), c.organisation_id, c.id, p_action, 'companies', c.id::text, p_values, p_key from public.companies c where c.id = p_company $$;

create function api.import_contacts(p_key uuid, p_company uuid, p_side public.trade_side, p_rows jsonb, p_save boolean) returns jsonb language plpgsql security definer set search_path = '' as $$
declare prior jsonb; x record; c public.contacts; nm text; mail text; days int; why text; res text; seen text[] := '{}'; ot jsonb := '[]'; made int := 0; joined int := 0; r jsonb; f text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if p_save then prior := private.begin_request(p_key, 'import_contacts', jsonb_build_array(p_company, p_side, p_rows)); if prior is not null then return prior -> 'response'; end if; end if;
  if p_side is null or jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) not between 1 and 5000 then perform private.fail('invalid_input', 'The file must have 1 to 5,000 names.'); end if;
  for x in select v, o from jsonb_array_elements(p_rows) with ordinality y(v, o) order by o loop
    nm := left(btrim(private.mask_cards(coalesce(x.v ->> 'name', ''))), 120); why := null;
    if nm = '' then ot := ot || jsonb_build_object('row', x.o, 'name', '', 'result', 'problem', 'note', 'The name is missing.'); continue; end if;
    if lower(nm) = any (seen) then ot := ot || jsonb_build_object('row', x.o, 'name', nm, 'result', 'problem', 'note', 'This name is in the file twice. The first one is used.'); continue; end if; seen := seen || lower(nm);
    select * into c from public.contacts where company_id = p_company and lower(name) = lower(nm) order by created_at, id limit 1;
    if c.id is not null and (case p_side when 'sales' then c.is_customer else c.is_supplier end) then ot := ot || jsonb_build_object('row', x.o, 'name', nm, 'result', 'exists', 'note', 'Already on the list.'); continue; end if;
    if c.id is not null then
      joined := joined + 1; if p_save then update public.contacts set is_customer = true, is_supplier = true, version = version + 1, updated_at = now() where id = c.id; end if;
      ot := ot || jsonb_build_object('row', x.o, 'name', nm, 'result', 'joined', 'note', case p_side when 'sales' then 'Already a supplier. Will be a customer too.' else 'Already a customer. Will be a supplier too.' end); continue; end if;
    mail := lower(btrim(coalesce(x.v ->> 'email', ''))); begin mail := private.clean_email(mail, 'Email', false); exception when raise_exception then mail := null; why := 'The email address could not be read, so it is left empty.'; end;
    f := btrim(coalesce(x.v ->> 'terms_days', '')); days := case when f ~ '^\d{1,3}$' and f::int <= 365 then f::int else 30 end;
    made := made + 1;
    if p_save then insert into public.contacts (company_id, name, is_customer, is_supplier, email, phone, address, vat_number, terms_days)
      values (p_company, nm, p_side = 'sales', p_side = 'purchases', mail, private.clean_text(left(private.mask_cards(x.v ->> 'phone'), 40), 'Phone', 40, false), private.clean_text(left(private.mask_cards(x.v ->> 'address'), 500), 'Address', 500, false), upper(private.clean_text(left(private.mask_cards(x.v ->> 'vat_number'), 20), 'VAT number', 20, false)), days); end if;
    ot := ot || jsonb_strip_nulls(jsonb_build_object('row', x.o, 'name', nm, 'result', 'new', 'detail', mail, 'note', why));
  end loop;
  r := jsonb_build_object('added', made + joined, 'rows', ot); if p_save then perform private.log_import(p_company, 'import_contacts', jsonb_build_object('contacts', made + joined), p_key); perform private.finish_request(p_key, r); end if; return r;
end $$;

-- Unpaid invoices and bills from the old system. Each row goes through save_opening_item, so every rule is the same as typing it in.
create function api.import_opening_items(p_key uuid, p_company uuid, p_side public.trade_side, p_rows jsonb, p_save boolean) returns jsonb language plpgsql security definer set search_path = '' as $$
declare prior jsonb; x record; who uuid; nm text; amt bigint; t text; ot jsonb := '[]'; made int := 0; total bigint := 0; r jsonb; code text; msg text; k uuid := case when p_save then p_key else gen_random_uuid() end;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if p_save then prior := private.begin_request(p_key, 'import_opening_items', jsonb_build_array(p_company, p_side, p_rows)); if prior is not null then return prior -> 'response'; end if; end if;
  if p_side is null or jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) not between 1 and 1000 then perform private.fail('invalid_input', 'The file must have 1 to 1,000 invoices or bills.'); end if;
  if private.opening_date(p_company) is null then perform private.fail('no_opening', 'Post the opening balances first.'); end if;
  begin
    for x in select v, o from jsonb_array_elements(p_rows) with ordinality y(v, o) order by o loop
      nm := left(btrim(coalesce(x.v ->> 'contact', '')), 120); amt := null;
      begin
        select id into who from public.contacts where company_id = p_company and lower(name) = lower(nm) order by (case p_side when 'sales' then is_customer else is_supplier end) desc, created_at, id limit 1;
        if who is null then perform private.fail('contact_not_found', case when nm = '' then 'The name is missing.' else format('No contact is called "%s". Import it first.', nm) end); end if;
        if coalesce(x.v ->> 'amount', '') !~ '^-?\d{1,11}$' then perform private.fail('invalid_input', 'The amount could not be read.'); end if; amt := (x.v ->> 'amount')::bigint;
        t := case when p_side = 'sales' then case when amt < 0 then 'sales_credit' else 'invoice' end else case when amt < 0 then 'supplier_credit' else 'bill' end end;
        perform api.save_opening_item(md5(k::text || ':' || x.o)::uuid, p_company, t, who, private.j_date(x.v, 'date', 'The date', null), private.j_date(x.v, 'due_date', 'The due date', private.j_date(x.v, 'date', 'The date', null)), x.v ->> 'reference', abs(amt));
        made := made + 1; total := total + amt; ot := ot || jsonb_strip_nulls(jsonb_build_object('row', x.o, 'name', nm, 'result', 'new', 'detail', x.v ->> 'reference', 'amount', amt, 'note', case when amt < 0 then 'A credit note.' end));
      exception when raise_exception then get stacked diagnostics code = pg_exception_detail, msg = message_text;
        ot := ot || jsonb_strip_nulls(jsonb_build_object('row', x.o, 'name', nm, 'result', case code when 'duplicate_reference' then 'exists' else 'problem' end, 'detail', x.v ->> 'reference', 'amount', amt, 'note', msg));
      end;
    end loop;
    if not coalesce(p_save, false) then raise exception using errcode = 'P0009', message = 'preview'; end if; -- undoes everything the check did
  exception when sqlstate 'P0009' then null; end;
  r := jsonb_build_object('added', made, 'total', total, 'rows', ot);
  if p_save then perform set_config('app.action', 'import_opening_items', true), set_config('app.request_id', p_key::text, true); perform private.log_import(p_company, 'import_opening_items', jsonb_build_object('items', made, 'total', total), p_key); perform private.finish_request(p_key, r); end if; return r;
end $$;

-- A trial balance from the old system. It only ever makes a draft. A person checks it, adds anything that wasn't found, and posts it.
create function api.import_opening_balances(p_key uuid, p_company uuid, p_date date, p_rows jsonb, p_save boolean) returns jsonb language plpgsql security definer set search_path = '' as $$
declare prior jsonb; x record; a public.accounts; nm text; low text; n int; ot jsonb := '[]'; ls jsonb := '[]'; made int := 0; d bigint; c bigint; td bigint := 0; tc bigint := 0; r jsonb; s jsonb;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if p_save then prior := private.begin_request(p_key, 'import_opening_balances', jsonb_build_array(p_company, p_date, p_rows)); if prior is not null then return prior -> 'response'; end if; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) not between 1 and 500 then perform private.fail('invalid_input', 'The file must have 1 to 500 accounts.'); end if;
  if private.opening_date(p_company) is not null then perform private.fail('already_exists', 'Opening balances are already posted. Reverse them first to start again.'); end if;
  if exists (select 1 from public.journal_drafts where company_id = p_company and kind = 'opening' and status <> 'posted') then perform private.fail('already_exists', 'There is already a draft of the opening balances. Open it, or delete it to import again.'); end if;
  for x in select v, o from jsonb_array_elements(p_rows) with ordinality y(v, o) order by o loop
    nm := left(btrim(private.mask_cards(coalesce(x.v ->> 'account', ''))), 300); low := lower(nm); a := null;
    if coalesce(x.v ->> 'debit', '') !~ '^\d{1,11}$' or coalesce(x.v ->> 'credit', '') !~ '^\d{1,11}$' then ot := ot || jsonb_build_object('row', x.o, 'name', nm, 'result', 'problem', 'note', 'The amount could not be read.'); continue; end if;
    d := (x.v ->> 'debit')::bigint; c := (x.v ->> 'credit')::bigint; if d > 0 and c > 0 then if d >= c then d := d - c; c := 0; else c := c - d; d := 0; end if; end if;
    if d = 0 and c = 0 then ot := ot || jsonb_build_object('row', x.o, 'name', nm, 'result', 'exists', 'note', 'Its balance is zero, so there is nothing to bring in.'); continue; end if; td := td + d; tc := tc + c;
    -- Its own code, then its full path, then one that this ledger needs, then its last name if only one account has it. Never a guess between two.
    if nullif(x.v ->> 'code', '') is not null then select * into a from public.accounts where company_id = p_company and code = x.v ->> 'code'; end if;
    if a.id is null then select count(*) into n from private.account_paths(p_company) p where p.path = low; if n = 1 then select y.* into a from private.account_paths(p_company) p join public.accounts y on y.id = p.id where p.path = low; end if; end if;
    if a.id is null and nullif(x.v ->> 'system', '') is not null then select * into a from public.accounts where company_id = p_company and system_key = x.v ->> 'system'; end if;
    if a.id is null then select count(*) into n from public.accounts where company_id = p_company and lower(name) = btrim(regexp_replace(low, '^.*:', '')); if n = 1 then select * into a from public.accounts where company_id = p_company and lower(name) = btrim(regexp_replace(low, '^.*:', '')); end if; end if;
    if a.id is null then ot := ot || jsonb_build_object('row', x.o, 'name', nm, 'result', 'problem', 'amount', d - c, 'note', case when n > 1 then 'More than one account has this name. Add it in the draft.' else 'No account has this name. Add it in the draft.' end); continue; end if;
    if not a.is_active then ot := ot || jsonb_build_object('row', x.o, 'name', nm, 'result', 'problem', 'amount', d - c, 'note', a.code || ' ' || a.name || ' is switched off.'); continue; end if;
    made := made + 1; ls := ls || jsonb_build_object('account_id', a.id, 'debit', d, 'credit', c, 'description', case when lower(a.name) <> low then left(nm, 300) end); ot := ot || jsonb_build_object('row', x.o, 'name', nm, 'result', 'new', 'detail', a.code || ' ' || a.name, 'amount', d - c);
  end loop;
  r := jsonb_build_object('added', made, 'debit', td, 'credit', tc, 'rows', ot);
  if p_save then
    if made = 0 then perform private.fail('invalid_input', 'None of these accounts was found. Import the chart of accounts first.'); end if;
    s := api.save_journal_draft(md5(p_key::text || ':draft')::uuid, p_company, null, null, 'opening', p_date, null, ls, false, null); r := r || jsonb_build_object('draft_id', s ->> 'draft_id'); perform private.finish_request(p_key, r);
  end if; return r;
end $$;

/* ---------- recovery codes ---------- */
create table private.recovery_codes (user_id uuid not null references auth.users (id) on delete cascade, code_hash bytea not null, created_at timestamptz not null default now(), used_at timestamptz, primary key (user_id, code_hash));
comment on table private.recovery_codes is 'SHA-256 of each code with its owner''s id. The codes are shown once and never stored.';
create table private.recovery_tries (user_id uuid primary key references auth.users (id) on delete cascade, n int not null, since timestamptz not null);
alter table private.recovery_codes enable row level security; alter table private.recovery_tries enable row level security; revoke all on private.recovery_codes, private.recovery_tries from public, anon, authenticated, service_role;
create function private.recovery_hash(p_user uuid, p_code text) returns bytea language sql immutable set search_path = '' as $$ select sha256(convert_to(p_user::text || ':' || lower(regexp_replace(coalesce(p_code, ''), '[^0-9A-Za-z]', '', 'g')), 'UTF8')) $$;

create function api.make_recovery_codes(p_key uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); prior jsonb; cs text[] := '{}'; t text;
begin
  perform pg_advisory_xact_lock(hashtextextended('recovery:' || u, 0)); prior := private.begin_request(p_key, 'make_recovery_codes', '[]'); if prior is not null then return jsonb_build_object('codes', null); end if; -- they can't be shown twice
  delete from private.recovery_codes where user_id = u;
  for i in 1..10 loop t := left(replace(gen_random_uuid()::text, '-', ''), 8) || left(replace(gen_random_uuid()::text, '-', ''), 8); insert into private.recovery_codes (user_id, code_hash) values (u, private.recovery_hash(u, t)); cs := cs || regexp_replace(t, '(....)(?=.)', '\1-', 'g'); end loop;
  delete from private.recovery_tries where user_id = u; perform private.finish_request(p_key, '{"codes": null}'); return jsonb_build_object('codes', cs);
end $$;
create function api.recovery_codes_left() returns int language plpgsql stable security definer set search_path = '' as $$
declare u uuid := private.require_user(); begin return (select count(*) from private.recovery_codes where user_id = u and used_at is null); end $$;

-- The one place that touches Supabase's login tables, so it is the one thing to change when the login system changes.
create function private.forget_phone(p_user uuid, p_session text) returns void language plpgsql security definer set search_path = '' as $$
begin delete from auth.mfa_factors where user_id = p_user; delete from auth.sessions where user_id = p_user and id::text is distinct from p_session; end $$;

-- For someone who has given their password but has no phone. It can't ask for two-step login, because that is what they lost.
-- It answers instead of failing, so that wrong tries are counted.
create function api.use_recovery_code(p_code text) returns text language plpgsql security definer set search_path = '' as $$
declare u uuid := auth.uid(); t private.recovery_tries;
begin
  if u is null then perform private.fail('not_signed_in', 'Sign in to continue.'); end if; perform pg_advisory_xact_lock(hashtextextended('recovery:' || u, 0));
  insert into private.recovery_tries as x values (u, 1, now()) on conflict (user_id) do update set n = case when x.since < now() - interval '15 minutes' then 1 else x.n + 1 end, since = case when x.since < now() - interval '15 minutes' then now() else x.since end returning * into t;
  if t.n > 5 then return 'locked'; end if;
  update private.recovery_codes set used_at = now() where user_id = u and code_hash = private.recovery_hash(u, p_code) and used_at is null; if not found then return 'wrong'; end if;
  delete from private.recovery_codes where user_id = u; delete from private.recovery_tries where user_id = u; -- the rest stop too, in case somebody else has the list
  perform private.forget_phone(u, auth.jwt() ->> 'session_id'); return 'ok';
end $$;

/* ---------- the service's own staff ---------- */
create table private.staff (user_id uuid primary key references public.profiles (id) on delete cascade, added_at timestamptz not null default now());
comment on table private.staff is 'People who run the service. They can see company names and API licences, and nothing inside a company.';
alter table private.staff enable row level security; revoke all on private.staff from public, anon, authenticated, service_role;
-- Run in the SQL editor. There is no screen for this, so nobody can promote themselves.
create function private.add_staff(p_email text) returns text language plpgsql security definer set search_path = '' as $$
declare p public.profiles; begin select * into p from public.profiles where lower(email) = lower(btrim(p_email)); if p.id is null then perform private.fail('not_found', 'Nobody has signed up with that email.'); end if; insert into private.staff (user_id) values (p.id) on conflict do nothing; return p.email || ' can open /staff.'; end $$;
create function private.remove_staff(p_email text) returns text language plpgsql security definer set search_path = '' as $$
begin delete from private.staff s using public.profiles p where p.id = s.user_id and lower(p.email) = lower(btrim(p_email)); if not found then perform private.fail('not_found', 'That person is not staff.'); end if; return btrim(p_email) || ' can no longer open /staff.'; end $$;
create function private.require_staff() returns void language plpgsql stable security definer set search_path = '' as $$
begin perform private.require_user(); if not exists (select 1 from private.staff where user_id = auth.uid()) then perform private.fail('not_found', 'Page not found.'); end if; end $$;

create function api.staff_companies(p_search text default null, p_offset int default 0, p_limit int default 50) returns table (id uuid, name text, organisation text, created_at timestamptz, starts_on date, ends_on date, per_minute int, per_day int, note text, active boolean, working_keys bigint, requests bigint) language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(nullif(btrim(coalesce(p_search, '')), ''));
begin
  perform private.require_user(); perform private.require_staff();
  return query select c.id, c.name, o.name, c.created_at, l.starts_on, l.ends_on, l.per_minute, l.per_day, l.note, coalesce(private.uk_today() between l.starts_on and l.ends_on, false),
      (select count(*) from public.api_keys k where k.company_id = c.id and k.revoked_at is null and k.expires_at > now()), (select coalesce(sum(d.n), 0)::bigint from private.api_days d where d.company_id = c.id and d.day > private.uk_today() - 30)
    from public.companies c join public.organisations o on o.id = c.organisation_id left join public.api_licences l on l.company_id = c.id
    where c.environment = 'live' and (q is null or position(q in lower(c.name || ' ' || o.name)) > 0 or c.id::text = q) order by (l.ends_on is null), l.ends_on, lower(c.name), c.id offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;
create function api.staff_set_licence(p_key uuid, p_company uuid, p_ends_on date, p_per_minute int, p_per_day int, p_note text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.require_staff(); if private.begin_request(p_key, 'staff_set_licence', jsonb_build_array(p_company, p_ends_on, p_per_minute, p_per_day, p_note)) is not null then return; end if;
  if p_ends_on is null or p_ends_on < private.uk_today() or p_ends_on > private.uk_today() + 1830 then perform private.fail('invalid_input', 'Choose an end date from today up to 5 years away.'); end if;
  if p_per_minute is null or p_per_minute not between 1 and 1000 then perform private.fail('invalid_input', 'Requests a minute must be from 1 to 1,000.'); end if; if p_per_day is null or p_per_day not between 1 and 1000000 then perform private.fail('invalid_input', 'Requests a day must be from 1 to 1,000,000.'); end if;
  perform private.set_api_licence(p_company, p_ends_on, p_per_minute, p_per_day, private.clean_text(p_note, 'The note', 200, false));
end $$;
create function api.staff_end_licence(p_key uuid, p_company uuid) returns void language plpgsql security definer set search_path = '' as $$
begin perform private.require_user(); perform private.require_staff(); if private.begin_request(p_key, 'staff_end_licence', jsonb_build_array(p_company)) is not null then return; end if; perform private.end_api_licence(p_company); end $$;
-- A licence that ended and starts again must start today, not on its first day.
create or replace function private.set_api_licence(p_company uuid, p_ends_on date, p_per_minute int default 120, p_per_day int default 10000, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.companies where id = p_company and environment = 'live') then perform private.fail('not_found', 'No live company has that id.'); end if;
  perform set_config('app.action', 'set_api_licence', true);
  insert into public.api_licences as l (company_id, starts_on, ends_on, per_minute, per_day, note) values (p_company, private.uk_today(), p_ends_on, p_per_minute, p_per_day, p_note)
    on conflict (company_id) do update set starts_on = case when l.ends_on < private.uk_today() then private.uk_today() else l.starts_on end, ends_on = excluded.ends_on, per_minute = excluded.per_minute, per_day = excluded.per_day, note = excluded.note, updated_at = now();
end $$;

revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant execute on function private.has_two_step(), private.my_company_ids(), private.my_owned_company_ids(), private.my_organisation_ids(), private.my_colleague_ids() to authenticated;
revoke all on all functions in schema api from public, anon, service_role; grant execute on all functions in schema api to authenticated;
