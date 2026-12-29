-- Invoices, bills, credit notes and expenses: the amounts, the entries, the refusals and the approval steps.
begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('acc@a.test') acc, tests.new_user('bk@a.test') bk, tests.new_user('ro@a.test') ro, null::uuid c, null::uuid cust, null::uuid sup, null::text x, null::text y;
update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, acc, 'accountant'), tests.join(ann, c, bk, 'bookkeeper'), tests.join(ann, c, ro, 'readonly') from t;
update t set cust = tests.contact(bk, c, 'Carter Ltd', true, false, '{"address": "1 Old Street", "terms_days": 14}'), sup = tests.contact(bk, c, 'Smith Supplies', false, true);

-- Posting rules.
update t set x = tests.doc(bk, c, 'invoice', cust, '2025-05-10', '{}', '4000:1:10000:standard', '4010:2:2500:reduced', '4000:1:3000:zero', '4900:1:700:exempt', '4900:1:50:outside');
select is(tests.doc_entries(x), '4000:-10000 4010:-5000 4000:-3000 4900:-700 4900:-50 2200:-2250 1100:21000', 'sales invoice: debit trade debtors, credit income and VAT') from t;
select results_eq(format('select number, net, vat, total, due_date::text from public.documents where id = %L', x), $$values ('INV-0001'::text, 18750::bigint, 2250::bigint, 21000::bigint, '2025-05-24')$$, 'numbered, totalled, and due on the customer''s terms') from t;
select results_eq(format('select l.vat_code, l.vat_side::text, l.vat_net, l.vat_amount, l.tax_point::text from public.journal_lines l join public.documents d on d.journal_id = l.journal_id where d.id = %L and vat_code is not null order by line_no', x), $$values ('standard'::text, 'sales'::text, 10000::bigint, 2000::bigint, '2025-05-10'), ('reduced', 'sales', 5000, 250, '2025-05-10'), ('zero', 'sales', 3000, 0, '2025-05-10'), ('exempt', 'sales', 700, 0, '2025-05-10'), ('outside', 'sales', 50, 0, '2025-05-10')$$, 'the VAT for the return is kept with each line') from t;
update t set y = tests.doc(bk, c, 'sales_credit', cust, '2025-05-11', jsonb_build_object('original_id', x), '4000:1:1000:standard');
select is(tests.doc_entries(y), '4000:1000 2200:200 1100:-1200', 'sales credit note: debit income and VAT, credit trade debtors') from t;
select is((select vat_net || ' ' || vat_amount from public.journal_lines l join public.documents d on d.journal_id = l.journal_id where d.id = y::uuid and vat_code is not null), '-1000 -200', 'and it reduces sales VAT') from t;
update t set x = tests.doc(bk, c, 'bill', sup, '2025-05-10', '{"reference": "S-1"}', '7100:1:10000:standard', '0030:1:50000:standard');
select is(tests.doc_entries(x), '7100:10000 0030:50000 2200:12000 2100:-72000', 'supplier bill: debit expense, asset and VAT, credit trade creditors') from t;
update t set y = tests.doc(bk, c, 'supplier_credit', sup, '2025-05-11', jsonb_build_object('original_id', x), '7100:1:1000:standard');
select is(tests.doc_entries(y), '7100:-1000 2200:-200 2100:1200', 'supplier credit: debit trade creditors, credit expense and VAT') from t;
update t set y = tests.doc(bk, c, 'expense', null, '2025-05-12', jsonb_build_object('bank_account_id', tests.acc(c, '1230')), '7400:1:1200:standard') ;
select is(tests.doc_entries(y), '7400:1200 2200:240 1230:-1440', 'expense: debit expense and VAT, credit bank') from t;
select is(tests.out_of_step(c), 0::bigint, 'the ledger agrees with the documents') from t;

-- Amounts.
create function pg_temp.price(u uuid, c uuid, ty text, more jsonb, variadic p text[]) returns text language sql as $$
  select tests.val(u, format('select (v ->> ''net'') || ''+'' || (v ->> ''vat'') from api.preview_document(%L, %L, %L) v', c, ty, (select jsonb_build_object('contact_id', (select id from public.contacts where company_id = c and case when ty = 'invoice' then is_customer else is_supplier end limit 1), 'doc_date', '2025-05-10', 'lines', jsonb_agg(jsonb_build_object('description', 'x', 'account_id', tests.acc(c, split_part(x, ':', 1)), 'quantity', split_part(x, ':', 2), 'unit_price', split_part(x, ':', 3), 'vat_code', split_part(x, ':', 4), 'discount_bp', split_part(x, ':', 5)))) || more from unnest(p) x)));
$$;
select is(pg_temp.price(ann, c, 'invoice', more, variadic ls), want, why) from t, (values
  ('{}'::jsonb, array['4000:1:1:standard'], '1+0', '20% of 1p rounds to nothing'), ('{}', array['4000:1:3:standard'], '3+1', '20% of 3p rounds up'), ('{}', array['4000:1:10:reduced'], '10+1', 'half a penny rounds up'),
  ('{}', array['4000:3:333:standard', '4000:3:333:standard'], '1998+400', 'VAT rounds on each line'), ('{}', array['4000:0.3333:10000:standard'], '3333+667', 'part quantities'), ('{}', array['4000:1.005:100:zero'], '101+0', 'half pennies in a line round up'),
  ('{"includes_vat": true}', array['4000:1:12000:standard'], '10000+2000', 'VAT taken out of an inclusive price'), ('{"includes_vat": true}', array['4000:1:1000:standard'], '833+167', 'inclusive prices always add back to the total'), ('{"includes_vat": true}', array['4000:1:1000:reduced'], '952+48', 'reduced rate inside a price'),
  ('{}', array['4000:1:10000:standard:1000'], '9000+1800', 'a line discount comes off before VAT'), ('{"discount_bp": 500}', array['4000:1:10000:standard:1000', '4000:1:10000:zero'], '18050+1710', 'and so does a document discount'),
  ('{}', array['4000:1:10000:standard', '4000:1:-1000:standard'], '9000+1800', 'a minus line reduces net and VAT'), ('{}', array['4000:99999999:100:zero'], '9999999900+0', 'large amounts stay exact')) v(more, ls, want, why);
select is(pg_temp.price(ann, c, 'bill', '{"vat_adjustment": -1}', '7100:1:10000:standard'), '10000+1999', 'a bill can match the supplier''s rounding') from t;
select is(pg_temp.price(ann, c, 'bill', '{"vat_adjustment": 1, "includes_vat": true}', '7100:1:12000:standard'), '9999+2001', 'without changing an inclusive total') from t;

-- Refusals.
select is(tests.doc(bk, c, ty, case who when 'cust' then cust when 'sup' then sup end, d::date, more::jsonb, l), want, why) from t, (values
  ('invoice', 'sup', '2025-05-10', '{}', '4000:1:100:standard', 'contact_not_found', 'a supplier cannot be invoiced'), ('bill', 'cust', '2025-05-10', '{}', '7100:1:100:standard', 'contact_not_found', 'a customer cannot send a bill'), ('invoice', '', '2025-05-10', '{}', '4000:1:100:standard', 'contact_not_found', 'an invoice needs a customer'),
  ('invoice', 'cust', '2025-05-10', '{}', '7100:1:100:standard', 'account_not_found', 'sales use income accounts'), ('bill', 'sup', '2025-05-10', '{}', '4000:1:100:standard', 'account_not_found', 'purchases use cost or asset accounts'),
  ('bill', 'sup', '2025-05-10', '{}', '1100:1:100:standard', 'account_not_found', 'never a control account'), ('bill', 'sup', '2025-05-10', '{}', '1200:1:100:standard', 'account_not_found', 'never a bank account'), ('bill', 'sup', '2025-05-10', '{}', '8110:1:100:standard', 'account_not_found', 'never bad debts'),
  ('invoice', 'cust', '2025-05-10', '{}', '4000:1:100:magic', 'invalid_input', 'the VAT rate must exist'), ('invoice', 'cust', '2010-05-10', '{}', '4000:1:100:standard', 'invalid_input', 'and apply on the tax point'), ('invoice', 'cust', '2025-05-10', '{}', '4000:0:100:standard', 'invalid_input', 'a quantity cannot be zero'),
  ('invoice', 'cust', '2025-05-10', '{}', '4000:-1:100:standard', 'invalid_input', 'or negative'), ('invoice', 'cust', '2025-05-10', '{}', '4000:1.00001:100:standard', 'invalid_input', 'or too precise'), ('invoice', 'cust', '2025-05-10', '{}', '4000:1:1.5:standard', 'invalid_input', 'prices are whole pence'),
  ('invoice', 'cust', '2025-05-10', '{}', '4000:1:-100:standard', 'invalid_input', 'the total must be above zero'), ('invoice', 'cust', '2025-05-10', '{}', '4000:99999999:99999999999:zero', 'invalid_input', 'and not absurd'), ('invoice', 'cust', '2025-05-10', '{}', '4000:1:100:standard:10001', 'invalid_input', 'a discount stops at 100%'),
  ('invoice', 'cust', '2025-05-10', '{"due_date": "2025-05-09"}', '4000:1:100:standard', 'invalid_input', 'it cannot be due before it is dated'), ('invoice', 'cust', '2025-05-10', '{"doc_date": "2025-02-30"}', '4000:1:100:standard', 'invalid_input', 'dates must exist'), ('invoice', 'cust', '2025-05-10', '{"lines": []}', '4000:1:100:standard', 'invalid_input', 'it needs a line'),
  ('invoice', 'cust', '2025-05-10', '{"vat_adjustment": 1}', '4000:1:100:standard', 'invalid_input', 'sales VAT cannot be adjusted'), ('bill', 'sup', '2025-05-10', '{"vat_adjustment": 101}', '7100:1:100:standard', 'invalid_input', 'purchase VAT only by up to a pound'), ('bill', 'sup', '2025-05-10', '{"vat_adjustment": 1}', '7100:1:100:zero', 'invalid_input', 'and only where there is VAT'),
  ('expense', '', '2025-05-10', '{}', '7100:1:100:standard', 'account_not_found', 'an expense needs a bank account'), ('bill', 'sup', '2025-05-10', '{"reference": "s-1"}', '7100:1:100:standard', 'duplicate_reference', 'the same bill cannot be entered twice')) v(ty, who, d, more, l, want, why);
select is(tests.doc(ro, c, 'invoice', cust, '2025-05-10', '{}', '4000:1:100:standard'), 'not_allowed', 'a read-only user cannot create documents') from t;
select is(tests.try(ro, format('select api.save_contact(gen_random_uuid(), %L, null, null, ''{"name": "x", "is_customer": true}'')', c)), 'not_allowed', 'or contacts') from t;
select is((select count(*) from public.documents where company_id = c and status <> 'approved'), 0::bigint, 'a refused document leaves nothing behind') from t;
select is((select string_agg(number, ' ' order by number) from public.documents where company_id = c and type = 'bill'), 'BILL-0001', 'and uses no number') from t;

-- Credit notes stay within the original.
update t set x = tests.doc(bk, c, 'invoice', cust, '2025-05-20', '{}', '4000:1:10000:standard');
select is(tests.doc(bk, c, 'sales_credit', cust, '2025-05-19', jsonb_build_object('original_id', x), '4000:1:100:standard'), 'invalid_input', 'a credit note cannot come before its invoice') from t;
select is(tests.doc(bk, c, 'sales_credit', cust, '2025-05-21', jsonb_build_object('original_id', x), '4000:1:10001:standard'), 'over_credited', 'or be for more') from t;
select is(tests.doc(bk, c, 'sales_credit', cust, '2025-05-21', jsonb_build_object('original_id', x), '4000:1:12000:zero') like '%-%-%', true, 'the full amount is allowed') from t;
select is(tests.doc(bk, c, 'sales_credit', cust, '2025-05-21', jsonb_build_object('original_id', x), '4000:1:1:zero'), 'over_credited', 'but not a penny more') from t;
update t set x = tests.doc(bk, c, 'invoice', cust, '2025-05-20', '{}', '4000:1:10000:standard', '4000:1:10000:zero');
select is(tests.doc(bk, c, 'sales_credit', cust, '2025-05-21', jsonb_build_object('original_id', x), '4000:1:12000:standard'), 'over_credited', 'the VAT credited cannot exceed the VAT charged') from t;
select is(tests.act(acc, format('select api.void_document(KEY, %L, 2, ''2025-05-20'', ''x'')', (select original_id from public.documents where company_id = c and type = 'sales_credit' order by created_at desc, number desc limit 1))), 'has_credit_notes', 'an invoice with a credit note cannot be voided') from t;

-- What was issued stays as issued.
select is(tests.act(acc, format('select api.save_contact(KEY, %L, %L, 1, ''{"name": "Carter Holdings", "is_customer": true, "address": "2 New Road"}'')', c, cust)) is not null, true, 'a customer moves') from t;
select is((select snapshot #>> '{contact,address}' from public.documents where company_id = c and number = 'INV-0001'), '1 Old Street', 'but the old invoice keeps the old address') from t;
select throws_ok(format('update public.documents set total = 1, net = 1, vat = 0 where company_id = %L and number = ''INV-0001''', c), 'P0001', 'An approved document cannot be changed or deleted. Void it or raise a credit note.', 'an approved document cannot be edited, even with full rights') from t;
select throws_ok(format('delete from public.documents where company_id = %L and number = ''INV-0001''', c), 'P0001', null, 'or deleted') from t;
select is(tests.act(bk, format('select api.save_document(KEY, %L, %L, 2, ''invoice'', ''{}'', true)', c, x)), 'wrong_status', 'or saved again') from t;

-- Voiding.
select is(tests.act(bk, format('select api.void_document(KEY, %L, 2, ''2025-06-02'', ''Wrong customer'')', x)), 'not_allowed', 'a bookkeeper cannot void') from t;
select is(tests.act(acc, format('select api.void_document(KEY, %L, 2, ''2025-06-02'', '' '')', x)), 'invalid_input', 'voiding needs a reason') from t;
select is(tests.act(acc, format('select api.void_document(KEY, %L, 2, ''2025-05-19'', ''x'')', x)), 'invalid_input', 'and a date after the original') from t;
select is(tests.act(acc, format('select api.void_document(KEY, %L, 2, ''2025-06-02'', ''Wrong customer'')', x)), 'ok', 'an accountant can void') from t;
select is(tests.entries((select void_journal_id from public.documents where id = x::uuid)), '4000:10000 4000:10000 2200:2000 1100:-22000', 'which posts the exact opposite') from t;
select is((select string_agg(vat_net || ' ' || vat_amount || ' ' || tax_point, ', ' order by line_no) from public.journal_lines where vat_code is not null and journal_id = (select void_journal_id from public.documents where id = x::uuid)), '-10000 -2000 2025-06-02, -10000 0 2025-06-02', 'and takes the VAT out on the day it was voided') from t;
select is(array[tests.left_on(c, x, '2025-06-01'), tests.left_on(c, x, '2025-06-02')], array[22000, null]::bigint[], 'the invoice was owed until then') from t;
select is(tests.act(acc, format('select api.void_document(KEY, %L, 3, ''2025-06-02'', ''x'')', x)), 'wrong_status', 'only once') from t;
select is(tests.act(acc, format('select api.reverse_journal(KEY, %L, (select journal_id from public.documents where number = ''INV-0001'' and company_id = %L), ''2025-06-02'', ''x'')', c, c)), 'cannot_reverse', 'a document''s journal cannot be reversed behind its back') from t;
update t set x = tests.doc(bk, c, 'invoice', cust, '2025-05-20', '{"tax_point": "2025-04-30"}', '4000:1:10000:standard');
select is(tests.act(acc, format('select api.void_document(KEY, %L, 2, ''2025-05-20'', ''x'')', x)), 'ok', 'voiding on the same date') from t;
select is((select max(tax_point)::text from public.journal_lines where journal_id = (select void_journal_id from public.documents where id = x::uuid)), '2025-04-30', 'keeps the original tax point, so the VAT cancels out') from t;

-- Locked periods cover the tax point too.
select is(tests.try(acc, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-04-01'', ''locked'', null)', c)), 'ok', 'April is locked') from t;
select is(tests.doc(bk, c, 'invoice', cust, '2025-04-30', '{}', '4000:1:100:standard'), 'period_locked', 'nothing can be dated in April') from t;
select is(tests.doc(bk, c, 'invoice', cust, '2025-05-02', '{"tax_point": "2025-04-30"}', '4000:1:100:standard'), 'period_locked', 'or have an April tax point') from t;

-- Credit limits.
select is(tests.act(bk, format('select api.save_contact(KEY, %L, %L, 2, ''{"name": "Carter Holdings", "is_customer": true, "credit_limit": 999999}'')', c, cust)), 'not_allowed', 'a bookkeeper cannot raise a credit limit') from t;
update t set y = tests.contact(acc, c, 'Limited Ltd', true, false, '{"credit_limit": 10000}');
select is(tests.doc(bk, c, 'invoice', y::uuid, '2025-06-01', '{}', '4000:1:10000:zero') like '%-%-%', true, 'up to the limit is fine') from t;
select is(tests.doc(bk, c, 'invoice', y::uuid, '2025-06-01', '{}', '4000:1:1:zero'), 'over_credit_limit', 'a penny more is refused') from t;
create function pg_temp.over(u uuid, c uuid, k uuid) returns text language sql as $$ select tests.act(u, format('select api.save_document(KEY, %L, null, null, ''invoice'', %L, true, true)', c, jsonb_build_object('contact_id', k, 'doc_date', '2025-06-01', 'lines', jsonb_build_array(jsonb_build_object('description', 'x', 'quantity', '1', 'unit_price', 1, 'account_id', tests.acc(c, '4000'), 'vat_code', 'zero'))))) $$;
select is(pg_temp.over(bk, c, y::uuid), 'over_credit_limit', 'a bookkeeper cannot allow it') from t;
select is(pg_temp.over(acc, c, y::uuid) like '%approved%', true, 'an accountant can') from t;
select is((select over_limit from public.documents where company_id = c and total = 1), true, 'and it is on record') from t;

-- Approval.
select is(tests.try(acc, format('select api.set_document_approval_limit(gen_random_uuid(), %L, (select version from public.companies where id = %L), 50000)', c, c)), 'not_allowed', 'only an owner sets the approval limit') from t;
select is(tests.try(ann, format('select api.set_document_approval_limit(gen_random_uuid(), %L, (select version from public.companies where id = %L), 50000)', c, c)), 'ok', 'documents from £500 need approval') from t;
update t set y = tests.doc(bk, c, 'bill', sup, '2025-06-01', '{"reference": "S-2"}', '7100:1:49999:zero'); select is((select status::text from public.documents where id = y::uuid), 'approved', 'a smaller bill posts straight away') from t;
update t set x = tests.doc(bk, c, 'bill', sup, '2025-06-01', '{"reference": "S-3"}', '7100:1:50000:zero');
select results_eq(format('select status::text, number, journal_id from public.documents where id = %L', x), $$values ('submitted'::text, null::text, null::uuid)$$, 'a larger one waits, with no number and no entries') from t;
select is(tests.doc(bk, c, 'bill', sup, '2025-06-01', '{"reference": "s-3"}', '7100:1:100:zero'), 'duplicate_reference', 'a waiting bill also counts as entered') from t;
create function pg_temp.do(u uuid, fn text, d text, more text default '') returns text language sql as $$ select tests.act(u, format('select api.%s(KEY, %L, %s%s)', fn, d, (select version from public.documents where id = d::uuid), more)) $$;
select is(pg_temp.do(bk, 'approve_document', x), 'not_allowed', 'a bookkeeper cannot approve') from t;
select is(pg_temp.do(acc, 'reject_document', x, ', '' '''), 'invalid_input', 'rejecting needs a reason') from t;
select is(pg_temp.do(acc, 'reject_document', x, ', ''Wrong account'''), 'ok', 'an accountant can reject') from t;
select is(tests.act(acc, format('select api.save_document(KEY, %L, %L, (select version from public.documents where id = %L), ''bill'', (select to_jsonb(d) from public.documents d where id = %L), true)', c, x, x, x)) like '%submitted%', true, 'the accountant corrects and sends it again') from t;
select is(pg_temp.do(acc, 'approve_document', x), 'needs_other_person', 'so cannot approve it') from t;
select is(tests.try(acc, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-06-01'', ''locked'', null)', c)), 'approvals_waiting', 'June cannot lock while it waits') from t;
select is(pg_temp.do(ro, 'withdraw_document', x), 'not_allowed', 'a read-only user cannot take it back') from t;
select is(pg_temp.do(ann, 'withdraw_document', x), 'not_allowed', 'nor can someone who did not prepare it') from t;
select is(tests.act(ann, format('select api.approve_document(KEY, %L, 1)', x)), 'changed_elsewhere', 'an old copy cannot be approved') from t;
select is(pg_temp.do(ann, 'approve_document', x) like '%approved%', true, 'someone else approves it') from t;
select results_eq(format('select d.number, d.created_by, d.decided_by, j.created_by, j.posted_by from public.documents d join public.journals j on j.id = d.journal_id where d.id = %L', x), $$select 'BILL-0003'::text, bk, ann, bk, ann from t$$, 'and both names are kept') from t;
select is(tests.val(ro, format('select string_agg(coalesce(status, ''edited''), '' '' order by id) from api.list_document_history(%L)', x)), 'draft submitted rejected draft submitted approved', 'the history shows every step') from t;
update t set x = tests.doc(bk, c, 'bill', sup, '2025-06-01', '{"reference": "S-4"}', '7100:1:50000:zero');
select is(pg_temp.do(bk, 'withdraw_document', x), 'ok', 'the preparer can take it back') from t;
select is(pg_temp.do(bk, 'delete_document', x), 'ok', 'and delete the draft') from t;

-- A company that isn't VAT registered.
select is(tests.val(ann, format('select string_agg(code, '' '') from api.list_vat_codes(%L, ''2025-06-01'')', c)), 'standard reduced zero exempt outside', 'five VAT choices') from t;
create function pg_temp.vat(u uuid, c uuid, reg boolean) returns text language sql as $$ select tests.act(u, format('select api.update_company(KEY, %L, %s, ''N'', null, null, %L, %L, ''{}'', 4, 1, true)', c, (select version from public.companies where id = c), reg, case when reg then '123456789' end)) $$;
select is(pg_temp.vat(ann, c, false), 'has_entries', 'VAT cannot be switched off once it is recorded') from t;
update t set c = tests.new_company(ann, 'Small'); select is(pg_temp.vat(ann, c, false) ~ '^\d+$', true, 'a new company can switch it off') from t; update t set cust = tests.contact(ann, c, 'Walk-in', true, true);
select is(tests.doc(ann, c, 'invoice', cust, '2025-05-10', '{}', '4000:1:100:standard'), 'not_vat_registered', 'then it cannot charge VAT') from t;
update t set x = tests.doc(ann, c, 'invoice', cust, '2025-05-10', '{}', '4000:1:100:outside'); select is(tests.doc_entries(x), '4000:-100 1100:100', 'only plain amounts') from t;
select is((select count(*) from public.journal_lines where company_id = c and vat_code is not null), 0::bigint, 'and nothing reaches a VAT return') from t;
-- Contacts.
select is(tests.act(ann, format('select api.save_contact(KEY, %L, %L, 1, ''{"name": "x", "is_supplier": true}'')', c, cust)), 'contact_in_use', 'someone with sales stays a customer') from t;
select is(tests.act(ann, format('select api.save_contact(KEY, %L, %L, 1, ''{"name": "x", "is_customer": true, "is_active": false}'')', c, cust)), 'contact_in_use', 'and stays on while money is owed') from t;
select is(tests.act(ann, format('select api.delete_contact(KEY, %L, %L)', c, cust)), 'contact_in_use', 'and cannot be deleted') from t;
select is(tests.act(ann, format('select api.save_contact(KEY, %L, null, null, ''{"name": "x"}'')', c)), 'invalid_input', 'a contact is a customer, a supplier or both') from t;
select is(tests.act(ann, format('select api.delete_contact(KEY, %L, %L)', c, tests.contact(ann, c, 'Mistake', true, false))), 'ok', 'an unused one can go') from t;
select is(tests.try(ann, format('select api.delete_account(gen_random_uuid(), %L, %L)', c, tests.acc(c, '4000'))), 'account_in_use', 'an account on an invoice cannot be deleted') from t;
select is(tests.doc(ann, c, 'invoice', cust, '2025-05-10', '{"submit": false}', '4010:1:100:outside') like '%-%-%', true, 'an account on a draft only') from t;
select is(tests.try(ann, format('select api.delete_account(gen_random_uuid(), %L, %L)', c, tests.acc(c, '4010'))), 'account_in_use', 'cannot be deleted either') from t;
-- VAT can't be slipped in through a journal.
create function pg_temp.sneaky(c uuid) returns jsonb language sql as $$ select jsonb_agg(x || '{"vat_code": "standard", "vat_side": "purchases", "vat_net": 500, "vat_amount": 100, "tax_point": "2025-05-05"}') from jsonb_array_elements(tests.lines(c, '7100:500:0', '1200:0:500')) x $$;
select is(tests.act(ann, format('select api.save_journal_draft(KEY, %L, null, null, ''manual'', ''2025-05-05'', ''x'', %L, true)', c, pg_temp.sneaky(c))) like '%posted%', true, 'a journal sent with VAT details') from t;
select is((select count(*) from public.journal_lines where company_id = c and vat_code is not null), 0::bigint, 'posts without them') from t;
select set_config('request.jwt.claims', jsonb_build_object('sub', ann, 'role', 'authenticated', 'aal', 'aal2')::text, true) from t;
select throws_ok(format('select private.post_journal(%L, ''2025-05-05'', ''manual'', gen_random_uuid(), ''x'', %L, %L, gen_random_uuid())', c, pg_temp.sneaky(c), ann), 'P0001', 'VAT can only be posted by an invoice, bill, credit note, expense or bank line.', 'and the engine itself refuses them') from t;
select * from finish(); rollback;
