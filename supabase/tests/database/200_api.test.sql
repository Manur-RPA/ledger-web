-- Keys, licences, test companies and the gate that other software uses. All names are invented.
begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('acc@a.test') acc, tests.new_user('bk@a.test') bk, tests.new_user('bob@b.test') bob, null::uuid c, null::uuid b, null::uuid x, null::text tk, null::text ro, null::text bt, null::uuid cust, null::uuid sup, null::uuid inv;
update t set c = tests.new_company(ann, 'Alpha'), b = tests.new_company(bob, 'Beta'); select tests.join(ann, c, acc, 'accountant'), tests.join(ann, c, bk, 'bookkeeper') from t;
create function pg_temp.st(j jsonb) returns text language sql as $$ select concat_ws(' ', j ->> 'status', j ->> 'code') $$;

/* ---------- a test company ---------- */
select is(tests.try(u, format('select api.create_test_company(gen_random_uuid(), %L)', c)), 'not_allowed', 'only an owner makes a test company') from t, unnest(array[acc, bk]) u;
update t set x = tests.act(ann, format('select api.create_test_company(KEY, %L)', c))::uuid;
select is((select concat_ws('|', name, environment, vat_registered, vat_number) from public.companies where id = x), 'Alpha (test)|test|t|GB999999999', 'it is marked, and has an invented VAT number') from t;
select is((select count(*) from public.contacts where company_id = x) || '/' || (select count(*) from public.items where company_id = x), '4/2', 'it starts with invented customers, suppliers and products') from t;
select is((select count(*) from public.company_members where company_id = x), 1::bigint, 'only the person who made it can open it') from t;
select is((select count(*) from public.journals where company_id = x), 0::bigint, 'and nothing is posted in it') from t;
select is(tests.try(ann, format('select api.create_test_company(gen_random_uuid(), %L)', x)), 'not_allowed', 'a test company cannot have its own') from t;
select throws_ok(format('update public.companies set environment = ''live'' where id = %L', x), 'P0001', 'A test company cannot become a live one.', 'it never becomes live') from t;
select throws_ok(format('update public.companies set environment = ''test'' where id = %L', c), 'P0001', null, 'and a live one never becomes a test') from t;
select is(tests.try(ann, format('select api.create_test_company(gen_random_uuid(), %L)', c)), z.e, 'up to three') from t, (values (1, 'ok'), (2, 'ok'), (3, 'limit_reached')) z(n, e);

/* ---------- making keys ---------- */
select is(tests.try(u, format('select api.create_api_key(gen_random_uuid(), %L, ''x'', ''{read}'', 90)', c)), 'not_allowed', 'only an owner makes a key') from t, unnest(array[acc, bk]) u;
select is(tests.try(u, format('select * from api.list_api_keys(%L)', c)), 'not_allowed', 'or sees them') from t, unnest(array[acc, bk]) u;
select is(tests.try(u, format('select * from api.list_api_requests(%L)', c)), 'not_allowed', 'or sees the request log') from t, unnest(array[acc, bk]) u;
select is(tests.try(ann, format('select api.create_api_key(gen_random_uuid(), %L, ''x'', ''{read}'', 90)', c)), 'licence_needed', 'a live key needs a licence') from t;
select is(tests.try(ann, format('select api.create_api_key(gen_random_uuid(), %L, %L, %L, %L)', x, z.n, z.p, z.d)), 'invalid_input', 'a key needs ' || z.w) from t, (values ('', '{read}', 90, 'a name'), ('x', '{}', 90, 'a permission'), ('x', '{read}', 91, 'a length from the list'), ('x', '{read}', null, 'a length')) z(n, p, d, w);
select is(tests.try(ann, format('select api.create_api_key(gen_random_uuid(), %L, ''x'', ''{admin}'', 90)', x)), '22P02', 'unknown permissions are refused') from t;
update t set tk = tests.api_key(ann, x, 'Flow', 'read', 'write_contacts', 'write_invoices', 'write_bills'), ro = tests.api_key(ann, x, 'Reader', 'read');
select matches(tk, '^lk_test_[0-9a-f]{64}$', 'a test key says so') from t;
select is((select count(*) from public.api_keys k, t where k.token_hash = sha256(convert_to(t.tk, 'UTF8'))), 1::bigint, 'only its fingerprint is stored');
select is((select count(*) from public.audit_log a, t where concat(a.old_values, a.new_values, a.reason) like '%' || right(t.tk, 40) || '%'), 0::bigint, 'the key is not in the activity log');
select is((select count(*) from private.idempotency_records r, t where r.response::text like '%' || right(t.tk, 40) || '%'), 0::bigint, 'or in the saved answers');
select is(tests.try(ann, format('select api.create_api_key(gen_random_uuid(), %L, '' flow '', ''{read}'', 90)', x)), 'already_exists', 'two working keys cannot share a name') from t;
create temp table again as select gen_random_uuid() k; select is(tests.val(ann, format('select api.create_api_key(%L, %L, ''Twice'', ''{read}'', 30) ? ''token''', again.k, x)), z.v, 'asking again makes no second key, and shows nothing secret') from t, again, (values (1, 'true'), (2, 'false')) z(n, v);
select is((select count(*) from public.api_keys where name = 'Twice'), 1::bigint, 'one key');

/* ---------- who gets in ---------- */
select is(pg_temp.st(tests.gate(z.k, 'company.get')), '401 key_not_valid', 'refused: ' || z.w) from t, lateral (values (null, 'no key'), ('', 'an empty key'), ('lk_test_' || repeat('0', 64), 'a made-up key'), (overlay(tk placing 'live' from 4), 'a test key that claims to be live'), (upper(tk), 'capitals'), (tk || ' ', 'a space'), ('lk_test_%', 'a pattern')) z(k, w);
select is(tests.gate(tk, 'company.get') -> 'body' ->> 'environment', 'test', 'the right key gets in') from t;
select is(tests.gate(tk, 'company.get') -> 'body' ->> 'id', x::text, 'and reaches its own company only') from t;
select is(tests.try(ann, format('select gate.request(%L, ''company.get'')', tk)), '42501', 'a signed-in person cannot use the gate') from t;
select is(tests.try(null, z.q, 'aal2', 'anon'), '42501', 'a visitor cannot reach ' || z.q) from (values ('select api.list_api_keys(gen_random_uuid())'), ('select private.api_run(null, ''company.get'', null, ''{}'', null)'), ('select private.set_api_licence(gen_random_uuid(), ''2030-01-01'')'), ('select * from public.api_keys'), ('select * from private.api_requests'), ('select * from public.companies')) z(q);
select is(tests.try(ann, z.q), '42501', 'a customer cannot give themselves a licence: ' || z.q) from t, (values ('select private.set_api_licence(gen_random_uuid(), ''2030-01-01'')'), ('insert into public.api_licences (company_id, starts_on, ends_on, per_minute, per_day) values (gen_random_uuid(), ''2026-01-01'', ''2030-01-01'', 1, 1)'), ('update public.api_licences set ends_on = ''2099-01-01''')) z(q);
select is(pg_temp.st(tests.gate(ro, z.op, null, '{}', 'abcdefgh1')), '403 permission_needed', 'a read key cannot ' || z.op) from t, unnest(array['contacts.create', 'invoices.create', 'bills.create', 'invoices.attach', 'bills.attach']) z(op);
select is(pg_temp.st(tests.gate(tk, z.op, null, '{}', 'abcdefgh1')), '404 not_found', 'there is no ' || z.op) from t, unnest(array['invoices.approve', 'payments.create', 'journals.create', 'users.list', 'keys.list', '', null]) z(op);
select is(pg_temp.st(tests.gate(tk, 'contacts.create', null, '{"name": "X", "is_customer": true}', z.k)), '400 idempotency_key_needed', 'a change needs a usable Idempotency-Key') from t, (values (null), (''), ('short'), ('with a space in it'), (repeat('a', 201))) z(k);

-- Each permission opens its own requests and no others.
create temp table each as select p, tests.api_key(ann, x, 'Only ' || p, p) k from t, unnest(array['write_contacts', 'write_invoices', 'write_bills']) p;
select is((select string_agg(op, ' ' order by op) from unnest(array['company.get', 'invoices.list', 'contacts.create', 'invoices.create', 'invoices.attach', 'bills.create', 'bills.attach']) op where tests.gate(each.k, op, gen_random_uuid(), '{}', 'only-' || op) ->> 'code' <> 'permission_needed'), z.can, 'a key for ' || p || ' opens only that') from each join (values ('write_contacts', 'contacts.create'), ('write_invoices', 'invoices.attach invoices.create'), ('write_bills', 'bills.attach bills.create')) z(w, can) on z.w = p;

/* ---------- contacts ---------- */
create temp table made as select tests.gate(tk, 'contacts.create', null, '{"name": "Riverside Shop", "is_customer": true, "email": "a@shop.example", "payment_terms_days": 14, "credit_limit": 5}', 'contact-0001') j from t;
select is((select concat_ws(' ', j ->> 'status', j -> 'body' ->> 'name', j -> 'body' ->> 'payment_terms_days') from made), '201 Riverside Shop 14', 'a customer is added'); update t set cust = (select (j -> 'body' ->> 'id')::uuid from made);
select is((select credit_limit from public.contacts where id = cust), null, 'a field the API does not offer is not passed on') from t;
select is(tests.gate(tk, 'contacts.create', null, '{"name": "Riverside Shop", "is_customer": true, "email": "a@shop.example", "payment_terms_days": 14, "credit_limit": 5}', 'contact-0001') -> 'body' ->> 'id', cust::text, 'sending it again returns the same one') from t;
select is((select count(*) from public.contacts where company_id = x and name = 'Riverside Shop'), 1::bigint, 'and does not make a second') from t;
select is(pg_temp.st(tests.gate(tk, 'contacts.create', null, '{"name": "Other", "is_customer": true}', 'contact-0001')), '409 request_reused', 'the same Idempotency-Key with other details is refused') from t;
select is(pg_temp.st(tests.gate(tk, 'contacts.create', null, '{"name": "No side"}', 'contact-0002')), '422 invalid_input', 'the usual rules apply') from t;
select is(pg_temp.st(tests.gate(tk, 'contacts.get', gen_random_uuid())), '404 not_found', 'an unknown contact') from t; select is(tests.gate(tk, 'contacts.get', cust) -> 'body' ->> 'name', 'Riverside Shop', 'one contact') from t;
update t set sup = (select id from public.contacts where company_id = x and name = 'City Cleaning');
select is(jsonb_array_length(tests.gate(ro, 'contacts.list', null, jsonb_build_object('type', z.k)) -> 'body' -> 'data'), z.n, 'contacts by type') from t, (values ('customer', 3), ('supplier', 2), (null, 5)) z(k, n);
select is(tests.gate(ro, 'contacts.list', null, '{"search": "HARBOUR"}') -> 'body' -> 'data' -> 0 ->> 'name', 'Harbour Cafe', 'contacts by name') from t;
select is(pg_temp.st(tests.gate(ro, 'contacts.list', null, z.q)), '422 invalid_input', 'refused: ' || z.q::text) from t, (values ('{"type": "x"}'::jsonb), ('{"limit": 0}'), ('{"limit": 101}'), ('{"cursor": "nonsense"}'), ('{"cursor": "MjAyNg=="}'), ('{"updated_since": "yesterday"}'), ('[]')) z(q);

/* ---------- invoices and bills: drafts only ---------- */
create temp table i as select tests.gate(tk, 'invoices.create', null, jsonb_build_object('contact_id', cust, 'date', '2026-10-01', 'reference', 'PO 7', 'submit', true, 'status', 'approved', 'over_limit', true, 'lines', '[{"description": "Work", "quantity": "2.5", "unit_price": "100.10", "account_code": "4000", "vat_code": "standard"}, {"description": "Fares", "quantity": 1, "unit_price": 9.5, "discount_percent": "10", "account_code": "4010", "vat_code": "zero"}]'::jsonb), 'invoice-0001') j from t;
update t set inv = (select (j -> 'body' ->> 'id')::uuid from i);
select is((select concat_ws('|', j ->> 'status', j -> 'body' ->> 'status', j -> 'body' ->> 'number', j -> 'body' ->> 'net', j -> 'body' ->> 'vat', j -> 'body' ->> 'total', j -> 'body' ->> 'due_date', j -> 'body' ->> 'left_to_pay') from i), '201|draft|258.80|50.05|308.85|2026-10-15', 'an invoice is a draft with no number, even when it asks to be approved. The database works out the VAT and the due date');
select is((select concat_ws('|', status, over_limit, journal_id) from public.documents where id = inv), 'draft|f', 'nothing is posted') from t; select is((select count(*) from public.journals where company_id = x), 0::bigint, 'and the ledger is untouched') from t;
select is(tests.gate(ro, 'invoices.get', inv) -> 'body' -> 'lines' -> 1, '{"net": "8.55", "vat": "0.00", "quantity": "1", "vat_code": "zero", "unit_price": "9.50", "description": "Fares", "account_code": "4010", "discount_percent": "10.00"}'::jsonb, 'lines come back as they went in') from t;
select is(tests.gate(tk, 'invoices.create', null, jsonb_build_object('contact_id', cust, 'date', '2026-10-01', 'lines', jsonb_build_array(jsonb_build_object('item_id', (select id from public.items where company_id = x and name = 'Consulting'), 'quantity', 3))), 'invoice-0002') -> 'body' ->> 'total', '288.00', 'a product fills in its own price, account and VAT') from t;
select is(pg_temp.st(tests.gate(tk, 'invoices.create', null, jsonb_build_object('contact_id', cust, 'date', '2026-10-01', 'lines', jsonb_build_array('{"description": "x", "quantity": "1", "unit_price": "1.00", "account_code": "4000", "vat_code": "standard"}'::jsonb || z.m)), 'invoice-bad-' || z.n)), '422 ' || z.e, 'refused: ' || z.w) from t, (values
  (1, '{"unit_price": "1.005"}'::jsonb, 'invalid_input', 'part of a penny'), (2, '{"unit_price": "1,000"}', 'invalid_input', 'a comma'), (3, '{"unit_price": null}', 'invalid_input', 'no price'), (4, '{"unit_price": 1e20}', 'invalid_input', 'a huge price'), (5, '{"quantity": "-1"}', 'invalid_input', 'a negative quantity'),
  (6, '{"account_code": "9999"}', 'account_not_found', 'an unknown account'), (7, '{"account_code": "1200"}', 'account_not_found', 'a bank account'), (8, '{"account_code": ""}', 'account_not_found', 'no account'), (9, '{"vat_code": "20%"}', 'invalid_input', 'an unknown VAT code'), (10, '{"vat_code": null}', 'invalid_input', 'no VAT code'), (11, '{"discount_percent": 101}', 'invalid_input', 'too much discount'), (12, '{"description": ""}', 'invalid_input', 'no description')) z(n, m, e, w);
select is(pg_temp.st(tests.gate(tk, 'invoices.create', null, jsonb_build_object('contact_id', cust, 'date', '2026-10-01') || z.m, 'invoice-worse-' || z.n)), '422 invalid_input', 'refused: lines ' || z.m::text) from t, (values (1, '{"lines": []}'::jsonb), (2, '{"lines": "x"}'), (3, '{"lines": ["x"]}'), (4, '{}')) z(n, m);
select is(pg_temp.st(tests.gate(tk, 'invoices.create', null, jsonb_build_object('contact_id', sup, 'date', '2026-10-01', 'lines', '[{"description": "x", "unit_price": 1, "account_code": "4000", "vat_code": "zero"}]'::jsonb), 'invoice-0003')), '422 contact_not_found', 'a supplier cannot be invoiced') from t;
create temp table bill as select tests.gate(tk, 'bills.create', null, jsonb_build_object('contact_id', sup, 'date', '2026-10-02', 'reference', 'CC-91', 'vat_adjustment', '-0.01', 'lines', '[{"description": "Cleaning", "unit_price": "50.00", "account_code": "7100", "vat_code": "standard"}]'::jsonb), 'bill-0001') j from t;
select is((select concat_ws('|', j ->> 'status', j -> 'body' ->> 'status', j -> 'body' ->> 'vat', j -> 'body' ->> 'total') from bill), '201|draft|9.99|59.99', 'a bill is a draft, and can match the supplier''s VAT to the penny');
select is(pg_temp.st(tests.gate(tk, 'bills.get', inv)), '404 not_found', 'an invoice is not a bill') from t;

/* ---------- files ---------- */
select is((select tests.gate(tk, 'bills.attach', (j -> 'body' ->> 'id')::uuid, '{"file_name": "../../b.txt", "content_type": "text/plain", "content": "aGVsbG8="}', 'file-0001') #>> '{body,name}' from bill), 'b.txt', 'a file is attached, without its folders') from t;
select is((select pg_temp.st(tests.gate(tk, 'bills.attach', (j -> 'body' ->> 'id')::uuid, '{"file_name": "b.pdf", "content_type": "application/pdf", "content": "aGVsbG8="}', 'file-0002')) from bill), '422 file_refused', 'a file that is not what it says is refused') from t;
select is((select jsonb_array_length(tests.gate(ro, 'bills.get', (j -> 'body' ->> 'id')::uuid) #> '{body,files}') from bill), 1, 'the bill lists its file') from t;
select is(pg_temp.st(tests.gate(tk, 'invoices.attach', (select (j -> 'body' ->> 'id')::uuid from bill), '{"file_name": "c.txt", "content_type": "text/plain", "content": "aGk="}', 'file-0003')), '404 not_found', 'an invoice permission does not reach a bill') from t;

select is((select count(*) from private.api_requests r, bill where r.op = 'bills.attach' and r.status = 201 and r.record_id = (j -> 'body' ->> 'id')::uuid), 1::bigint, 'the log points at the bill, not at the file');

/* ---------- lists: every row once, whatever the page size ---------- */
create function pg_temp.walk(tok text, op text, size int) returns text[] language plpgsql as $$ declare r text[] := '{}'; j jsonb; cur text; begin loop j := tests.gate(tok, op, null, jsonb_build_object('limit', size, 'cursor', cur)) -> 'body'; r := r || array(select e ->> 'id' from jsonb_array_elements(j -> 'data') e); cur := j ->> 'next_cursor'; exit when cur is null or cardinality(r) > 50; end loop; return r; end $$;
select is((select count(distinct z) || '/' || count(*) from unnest(pg_temp.walk(ro, 'contacts.list', n)) z), '5/5', 'pages of ' || n) from t, unnest(array[1, 2, 5, 100]) n; select is(cardinality(pg_temp.walk(ro, op, 1)), k, op) from t, (values ('invoices.list', 2), ('bills.list', 1), ('items.list', 2)) z(op, k);
select is(tests.gate(ro, 'invoices.list') #> '{body,data,0}' ?| array['mark', 'lines'], false, 'a list has no lines and no inner marks') from t;
select is(tests.gate(ro, 'invoices.list', null, z.q) #> '{body,data}' = '[]', z.e, 'invoices with ' || z.q::text) from t, lateral (values ('{"status": "draft"}'::jsonb, false), ('{"status": "paid"}', true), ('{"date_from": "2026-10-02"}', true), ('{"date_to": "2026-09-30"}', true), (jsonb_build_object('contact_id', sup), true), (jsonb_build_object('updated_since', '2099-01-01'), true), ('{"updated_since": "2020-01-01T00:00:00Z"}', false)) z(q, e);
select is(pg_temp.st(tests.gate(ro, 'invoices.list', null, z.q)), '422 invalid_input', 'refused: ' || z.q::text) from t, (values ('{"status": "x"}'::jsonb), ('{"contact_id": "1 or 1=1"}'), ('{"date_from": "01/10/2026"}')) z(q);
select is(tests.val(ann, format('select api.save_document(gen_random_uuid(), %L, %L, 1, ''invoice'', %L, true) ->> ''status''', x, inv, jsonb_build_object('contact_id', cust, 'doc_date', '2026-10-01', 'lines', jsonb_build_array(jsonb_build_object('description', 'Work', 'quantity', '1', 'unit_price', 10000, 'account_id', tests.acc(x, '4000'), 'vat_code', 'standard'))))), 'approved', 'a person approves the draft in the app') from t;
select is((select concat_ws('|', j ->> 'status', j ->> 'number', j ->> 'left_to_pay') from (select tests.gate(ro, 'invoices.get', inv) -> 'body' j from t) z), 'overdue|INV-0001|120.00', 'and the API then shows its number and what is left to pay');
select is(tests.gate(ro, 'invoices.list', null, '{"status": "overdue"}') #>> '{body,data,0,id}', inv::text, 'which can be asked for') from t;
select is(jsonb_array_length(tests.gate(ro, 'vat_codes.list') #> '{body,data}'), 5, 'VAT codes') from t;
select is((select string_agg(e ->> 'code', ' ') from t, jsonb_array_elements(tests.gate(ro, 'accounts.list') #> '{body,data}') e where e ->> 'code' in ('1200', '4000', '7100') and (e ->> 'use_on_invoices')::boolean), '4000', 'accounts say where they can be used');

/* ---------- one company never reaches another ---------- */
update t set bt = tests.api_key(bob, tests.act(bob, format('select api.create_test_company(KEY, %L)', b))::uuid, 'Bob', 'read', 'write_contacts', 'write_invoices', 'write_bills');
select is(pg_temp.st(tests.gate(bt, z.op, z.i)), '404 not_found', 'Bob''s key cannot open Ann''s ' || z.op) from t, lateral (values ('contacts.get', cust), ('invoices.get', inv), ('bills.get', (select (j -> 'body' ->> 'id')::uuid from bill))) z(op, i);
select is(pg_temp.st(tests.gate(bt, 'invoices.create', null, jsonb_build_object('contact_id', cust, 'date', '2026-10-01', 'lines', '[{"description": "x", "unit_price": 1, "account_code": "4000", "vat_code": "zero"}]'::jsonb), 'steal-0001')), '422 contact_not_found', 'or invoice her customer') from t;
select is(pg_temp.st(tests.gate(bt, 'invoices.create', null, jsonb_build_object('contact_id', (select id from public.contacts where name = 'Harbour Cafe' and company_id <> x and company_id in (select company_id from public.company_members where user_id = bob)), 'date', '2026-10-01', 'lines', jsonb_build_array(jsonb_build_object('item_id', (select id from public.items where company_id = x limit 1)))), 'steal-0002')), '404 not_found', 'or use her product') from t;
select is(pg_temp.st(tests.gate(bt, 'invoices.attach', inv, '{"file_name": "c.txt", "content_type": "text/plain", "content": "aGk="}', 'steal-0003')), '404 not_found', 'or add a file to her invoice') from t;
select is(jsonb_array_length(tests.gate(bt, 'contacts.list') #> '{body,data}'), 4, 'his lists hold only his own') from t; select is(tests.gate(bt, 'contacts.create', null, '{"name": "Riverside Shop", "is_customer": true, "email": "a@shop.example", "payment_terms_days": 14, "credit_limit": 5}', 'contact-0001') #>> '{body,id}' <> cust::text, true, 'the same Idempotency-Key from another key is a different request') from t;

/* ---------- the record ---------- */
select is((select action || '|' || actor_id || '|' || (reason like 'Through the API key "Flow (lk_test_%".') from public.audit_log where entity = 'documents' and entity_id = inv::text order by id limit 1), 'save_document|' || ann || '|true', 'the activity log names the person and the key') from t;
select is((select count(*) from public.audit_log where entity = 'documents' and entity_id = t.inv::text and action = 'save_document' and reason is null) > 0, true, 'and not the key for what the person did') from t;
select is(tests.val(ann, format('select count(*) from api.list_api_requests(%L, true) where status < 400', x)), '0', 'the request log can show failures only') from t;
select is(tests.val(ann, format('select concat_ws(''|'', key_name, op, status, ref) from api.list_api_requests(%L, false, null, 200) where record_id = %L and op = ''invoices.create''', x, inv)), 'Flow|invoices.create|201|test', 'and shows what each key did') from t;
select is((select count(*) from information_schema.columns where table_schema = 'private' and table_name = 'api_requests' and column_name in ('body', 'token', 'ip', 'input', 'answer')), 0::bigint, 'it holds no details'); select is(tests.val(ann, format('select last_used_at is not null from api.list_api_keys(%L) where name = ''Flow''', x)), 'true', 'each key shows when it was last used') from t;
select is(tests.try(ann, format('select api.start_email(gen_random_uuid(), %L, ''invoice'', %L, ''real@customer.example'')', x, inv)), 'test_company', 'a test company never emails anyone') from t;

/* ---------- limits ---------- */
create temp table lim as select tests.api_key(ann, x, 'Busy', 'read') k from t; select is(string_agg(distinct pg_temp.st(tests.gate(k, 'company.get')), ','), '200', '60 requests a minute are fine') from lim, generate_series(1, 60);
select is(pg_temp.st(tests.gate(k, 'company.get')), '429 too_many_requests', 'and the next waits') from lim, generate_series(1, 3); select is((select count(*) from private.api_requests where status = 429), 1::bigint, 'a flood writes one line to the log'); select ok((tests.gate(k, 'company.get') ->> 'wait')::int between 1 and 60, 'it says how long') from lim;
update private.api_key_use set minute = minute - interval '1 minute' where key_id = (select id from public.api_keys where name = 'Busy'); select is(tests.gate(k, 'company.get') ->> 'remaining', '59', 'a new minute starts again') from lim;
update private.api_days set n = 999 where company_id = (select x from t); select is(pg_temp.st(tests.gate(k, 'company.get')), z.e, 'the day has a limit too') from lim, (values (1, '200'), (2, '429 daily_limit')) z(n, e); update private.api_days set n = 0;

/* ---------- replacing and stopping ---------- */
create temp table keys as select k.id, null::jsonb j from public.api_keys k, t where k.company_id = t.x and k.name = 'Reader';
update keys set j = tests.val(ann, format('select api.replace_api_key(gen_random_uuid(), %L, %L)', x, id))::jsonb from t; select is(pg_temp.st(tests.gate(ro, 'company.get')), '200', 'the old key works for one more day') from t; select is(pg_temp.st(tests.gate(j ->> 'token', 'company.get')), '200', 'and so does the new one') from keys;
select is((select count(*) from public.api_keys, keys where api_keys.id = keys.id and expires_at between now() + interval '23 hours' and now() + interval '25 hours'), 1::bigint, 'exactly one day'); select is(tests.try(ann, format('select api.replace_api_key(gen_random_uuid(), %L, %L)', x, id)), 'wrong_status', 'a key is replaced once') from t, keys;
update public.api_keys set expires_at = now() - interval '1 second' where id = (select id from keys); select is(pg_temp.st(tests.gate(ro, 'company.get')), '401 key_expired', 'then it stops') from t;
select is(tests.try(bk, format('select api.stop_api_key(gen_random_uuid(), %L, %L)', c, id)), 'not_allowed', 'a bookkeeper cannot stop a key') from t, keys; select is(tests.try(ann, format('select api.stop_api_key(gen_random_uuid(), %L, %L)', c, id)), 'not_found', 'or anyone through another company') from t, keys;
select is(tests.try(ann, format('select api.stop_api_key(gen_random_uuid(), %L, (select id from api.list_api_keys(%L) where name = ''Flow''))', x, x)), 'ok', 'an owner stops one') from t; select is(pg_temp.st(tests.gate(tk, 'company.get')), '401 key_stopped', 'and it stops at once') from t;
select is(tests.val(ann, format('select string_agg(state, '','' order by state) from api.list_api_keys(%L)', x)), 'expired,stopped' || repeat(',working', 6), 'the list shows each state') from t;

/* ---------- the live API needs a licence ---------- */
select throws_ok(format('select private.set_api_licence(%L, ''2030-01-01'')', x), 'P0001', 'No live company has that id.', 'a test company needs none') from t; select lives_ok(format('select private.set_api_licence(%L, current_date + 30, 5, 100, ''Order 1'')', c), 'an administrator gives a licence') from t;
select is(tests.val(ann, format('select per_minute from public.api_licences where company_id = %L', c)), '5', 'the customer sees it') from t; select is(tests.val(bob, format('select count(company_id) from public.api_licences where company_id = %L', c)), '0', 'and nobody else does') from t; select is(tests.try(ann, 'select note from public.api_licences'), '42501', 'the note stays private') from t;
create temp table lk as select tests.api_key(ann, c, 'Live', 'read', 'write_contacts') k, tests.api_key(ann, c, 'Live 2', 'read') k2 from t; select matches(k, '^lk_live_', 'a live key says so') from lk; select is(tests.gate(k, 'company.get') #>> '{body,environment}', 'live', 'and works') from lk; select is(tests.gate(k, 'company.get') ->> 'limit', '5', 'at the licence''s own speed') from lk;
select lives_ok(format('select private.end_api_licence(%L)', c), 'an administrator ends it') from t; select is(pg_temp.st(tests.gate(k, 'company.get')), '403 licence_needed', 'and live keys stop at once') from lk; select is(tests.try(ann, format('select api.create_api_key(gen_random_uuid(), %L, ''New'', ''{read}'', 90)', c)), 'licence_needed', 'and no new ones can be made') from t;
select is((select count(*) from public.audit_log where entity = 'api_licences' and action in ('set_api_licence', 'end_api_licence')), 2::bigint, 'both are in the activity log'); select lives_ok(format('select private.set_api_licence(%L, current_date + 30, 60)', c), 'it can start again') from t;

/* ---------- a key acts for the person who made it ---------- */
select is(tests.try(ann, format('select api.change_member_role(gen_random_uuid(), %L, %L, ''owner'')', c, acc)), 'ok', 'set up') from t; select is(tests.try(acc, format('select api.change_member_role(gen_random_uuid(), %L, %L, ''readonly'')', c, ann)), 'ok', 'Ann may now only read') from t;
select is(pg_temp.st(tests.gate(k, 'contacts.create', null, '{"name": "X", "is_customer": true}', 'demoted-0001')), '403 not_allowed', 'so her key may not write') from lk; select is(pg_temp.st(tests.gate(k, 'contacts.list')), '200', 'but can still read') from lk;
select is(tests.try(acc, format('select api.remove_member(gen_random_uuid(), %L, %L)', c, ann)), 'ok', 'Ann leaves') from t; select is(pg_temp.st(tests.gate(k, 'contacts.list')), '401 key_maker_left', 'and her key stops') from lk; select is(tests.val(acc, format('select state from api.list_api_keys(%L) where name = ''Live''', c)), 'maker_left', 'which the list explains') from t;
select is(coalesce(nullif(current_setting('request.jwt.claims', true), ''), '-') || coalesce(nullif(current_setting('app.api_key', true), ''), '-'), '--', 'the gate leaves nobody signed in behind it');
select * from finish(); rollback;
