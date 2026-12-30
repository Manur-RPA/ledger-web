-- Helpers for the other test files. Local databases only.
create extension if not exists pgtap with schema extensions;
drop schema if exists tests cascade; create schema tests;

create function tests.new_user(p_email text, p_confirmed boolean default true) returns uuid language sql as $$
  insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values (gen_random_uuid(), p_email, case when p_confirmed then now() end, jsonb_build_object('full_name', split_part(p_email, '@', 1))) returning id;
$$;
-- Runs SQL exactly as the API would: with the user's role and token. Returns 'ok', our error code, or the Postgres error code.
create function tests.try(p_user uuid, p_sql text, p_aal text default 'aal2', p_role text default 'authenticated') returns text language plpgsql as $$
declare d text; s text; r text := 'ok';
begin
  perform set_config('request.jwt.claims', case when p_user is null then '{}' else jsonb_build_object('sub', p_user, 'role', p_role, 'aal', p_aal)::text end, true);
  begin
    perform set_config('role', p_role, true); execute p_sql;
  exception when others then get stacked diagnostics d = pg_exception_detail, s = returned_sqlstate; r := case when s = 'P0001' then d else s end;
  end;
  perform set_config('role', 'none', true), set_config('request.jwt.claims', '', true); return r;
end $$;
-- Same, but returns the single value the SQL gives.
create function tests.val(p_user uuid, p_sql text, p_aal text default 'aal2') returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true), set_config('role', 'authenticated', true);
  execute p_sql into v; perform set_config('role', 'none', true), set_config('request.jwt.claims', '', true); return v;
end $$;
create function tests.new_company(p_user uuid, p_name text) returns uuid language plpgsql as $$
declare o text;
begin
  o := tests.val(p_user, format('select api.create_organisation(gen_random_uuid(), %L)', p_name || ' Org'));
  return tests.val(p_user, format('select api.create_company(gen_random_uuid(), %L, %L, null, null, true, ''123456789'', ''{}'', 4, 1)', o, p_name))::uuid;
end $$;
create function tests.join(p_owner uuid, p_company uuid, p_user uuid, p_role text) returns void language plpgsql as $$
declare t text;
begin
  t := tests.val(p_owner, format('select api.invite_member(gen_random_uuid(), %L, %L, %L) ->> ''token''', p_company, (select email from auth.users where id = p_user), p_role));
  perform tests.val(p_user, format('select api.accept_invitation(gen_random_uuid(), %L)', t));
end $$;
create function tests.acc(p_company uuid, p_code text) returns uuid language sql stable as $$ select id from public.accounts where company_id = p_company and code = p_code $$;
-- tests.lines(company, 'code:debit:credit', ...) in pence
create function tests.lines(p_company uuid, variadic p text[]) returns jsonb language sql stable as $$
  select jsonb_agg(jsonb_build_object('account_id', tests.acc(p_company, split_part(x, ':', 1)), 'debit', split_part(x, ':', 2)::bigint, 'credit', split_part(x, ':', 3)::bigint) order by o) from unnest(p) with ordinality y(x, o);
$$;
-- Saves and posts. Returns 'posted', 'submitted' or the refusal code.
create function tests.post(p_user uuid, p_company uuid, p_date date, variadic p text[]) returns text language plpgsql as $$
declare k uuid := gen_random_uuid(); r text;
begin
  r := tests.try(p_user, format('select api.save_journal_draft(%L, %L, null, null, ''manual'', %L, ''Test'', %L, true)', k, p_company, p_date, tests.lines(p_company, variadic p)));
  return case when r = 'ok' then (select response ->> 'status' from private.idempotency_records where key = k) else r end;
end $$;
create function tests.tb(p_user uuid, p_company uuid, p_to date, p_code text) returns bigint language sql as $$
  select coalesce(tests.val(p_user, format('select debit - credit from api.trial_balance(%L, %L) where code = %L', p_company, p_to, p_code)), '0')::bigint;
$$;
create function tests.contact(p_user uuid, p_company uuid, p_name text, p_customer boolean, p_supplier boolean, p_more jsonb default '{}') returns uuid language sql as $$
  select tests.val(p_user, format('select api.save_contact(gen_random_uuid(), %L, null, null, %L)', p_company, jsonb_build_object('name', p_name, 'is_customer', p_customer, 'is_supplier', p_supplier) || p_more))::uuid;
$$;
-- tests.doc(user, company, type, contact, date, more, 'code:quantity:pence:vat', ...). Returns the document id, or the refusal code.
create function tests.doc(p_user uuid, p_company uuid, p_type text, p_contact uuid, p_date date, p_more jsonb, variadic p text[]) returns text language plpgsql as $$
declare r text; d jsonb := jsonb_build_object('contact_id', p_contact, 'doc_date', p_date, 'lines', (select jsonb_agg(jsonb_build_object('description', 'Item', 'account_id', tests.acc(p_company, split_part(x, ':', 1)), 'quantity', split_part(x, ':', 2), 'unit_price', split_part(x, ':', 3), 'vat_code', split_part(x, ':', 4), 'discount_bp', split_part(x, ':', 5)) order by o) from unnest(p) with ordinality y(x, o))) || (p_more - 'submit');
  k uuid := gen_random_uuid();
begin
  r := tests.try(p_user, format('select api.save_document(%L, %L, null, null, %L, %L, %L)', k, p_company, p_type, d, coalesce(p_more ->> 'submit', 'true')));
  return case when r = 'ok' then (select response ->> 'document_id' from private.idempotency_records where key = k) else r end;
end $$;
-- Runs one action that returns an id. Gives the id, or the refusal code.
create function tests.act(p_user uuid, p_sql text) returns text language plpgsql as $$
declare k uuid := gen_random_uuid(); r text;
begin r := tests.try(p_user, replace(p_sql, 'KEY', quote_literal(k))); return case when r = 'ok' then coalesce((select response #>> '{}' from private.idempotency_records where key = k), 'ok') else r end; end $$;
create function tests.pay(p_user uuid, p_company uuid, p_side text, p_contact uuid, p_date date, p_amount bigint, p_to jsonb default '[]') returns text language sql as $$
  select tests.act(p_user, format('select api.record_payment(KEY, %L, %L, %L, %L, %L, %s, null, %L)', p_company, p_side, p_contact, tests.acc(p_company, '1200'), p_date, p_amount, p_to));
$$;
create function tests.to_docs(variadic p text[]) returns jsonb language sql as $$ select jsonb_agg(jsonb_build_object('document_id', split_part(x, '=', 1), 'amount', split_part(x, '=', 2)::bigint)) from unnest(p) x $$;
-- A journal as text, such as '1100:120 4000:-100 2200:-20'. Debits are positive.
create function tests.entries(p_journal uuid) returns text language sql as $$ select string_agg(a.code || ':' || (l.debit - l.credit), ' ' order by l.line_no) from public.journal_lines l join public.accounts a on a.id = l.account_id where l.journal_id = p_journal $$;
create function tests.doc_entries(p_document text) returns text language sql as $$ select tests.entries(journal_id) from public.documents where id = p_document::uuid $$;
create function tests.pay_entries(p_payment text) returns text language sql as $$ select tests.entries(journal_id) from public.payments where id = p_payment::uuid $$;
create function tests.left_on(p_company uuid, p_item text, p_date date default 'infinity') returns bigint language sql as $$ select remaining from private.open_items(p_company, p_date) where id = p_item::uuid $$;
-- Differences between documents and the ledger on every date anything happened. Must always be none.
create function tests.out_of_step(p_company uuid) returns bigint language plpgsql as $$
declare n bigint := 0; m bigint; d date; o uuid := (select user_id from public.company_members where company_id = p_company and role = 'owner' limit 1);
begin
  for d in select distinct journal_date from public.journals where company_id = p_company loop n := n + tests.val(o, format('select count(*) from api.control_check(%L, %L) where difference <> 0', p_company, d))::bigint; end loop; return n;
end $$;
-- tests.bank(user, company, account code, 'date|description|pence|balance', ...). Returns the result as JSON text, or the refusal code.
create function tests.bank(p_user uuid, p_company uuid, p_account text, variadic p text[]) returns text language sql as $$
  select tests.act(p_user, format('select api.import_bank_statement(KEY, %L, %L, ''s.csv'', %L, %L)', p_company, tests.acc(p_company, p_account), encode(sha256(convert_to(array_to_string(p, chr(10)), 'UTF8')), 'hex'),
    (select jsonb_agg(jsonb_build_object('date', split_part(x, '|', 1), 'description', split_part(x, '|', 2), 'amount', split_part(x, '|', 3), 'balance', split_part(x, '|', 4)) order by o) from unnest(p) with ordinality y(x, o))));
$$;
create function tests.bl(p_company uuid, p_text text) returns uuid language sql as $$ select id from public.bank_lines where company_id = p_company and description = p_text and status <> 'removed' order by row_no desc limit 1 $$;
create function tests.match(p_user uuid, p_company uuid, p_account text, p_lines uuid[], variadic p uuid[]) returns text language sql as $$
  select tests.act(p_user, format('select api.match_bank_lines(KEY, %L, %L, %L, %L)', p_company, tests.acc(p_company, p_account), p_lines, (select jsonb_agg(jsonb_build_object('kind', case when exists (select 1 from public.bank_opening_items i where i.id = z) then 'item' else 'journal' end, 'id', z)) from unnest(p) z)));
$$;
create function tests.code(p_user uuid, p_company uuid, p_line uuid, variadic p text[]) returns text language sql as $$
  select tests.act(p_user, format('select api.code_bank_line(KEY, %L, %L, %L)', p_company, p_line, (select jsonb_agg(jsonb_build_object('account_id', tests.acc(p_company, split_part(x, ':', 1)), 'amount', split_part(x, ':', 2), 'vat_code', split_part(x, ':', 3)) order by o) from unnest(p) with ordinality y(x, o))));
$$;
create function tests.match_entries(p_match text) returns text language sql as $$ select string_agg(tests.entries(e.journal_id), ' / ') from public.bank_match_entries e where e.match_id = p_match::uuid $$;
-- Another program's request: no login, only a key. Runs as a visitor, exactly as the web server sends it.
create function tests.gate(p_token text, p_op text, p_id uuid default null, p_input jsonb default '{}', p_idem text default null) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', '{"role": "anon"}', true), set_config('role', 'anon', true);
  v := gate.request(p_token, p_op, p_id, p_input, p_idem, 'test'); perform set_config('role', 'none', true), set_config('request.jwt.claims', '', true); return v;
end $$;
-- Makes a key and returns it whole.
create function tests.api_key(p_user uuid, p_company uuid, p_name text, variadic p_permissions text[]) returns text language sql as $$ select tests.val(p_user, format('select api.create_api_key(gen_random_uuid(), %L, %L, %L, 90) ->> ''token''', p_company, p_name, p_permissions)) $$;
set search_path = extensions, public; select plan(1); select pass('helpers are ready'); select * from finish();
