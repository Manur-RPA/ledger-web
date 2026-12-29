-- Payments, allocations, refunds, write-offs and unpaid items from the old system.
begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('acc@a.test') acc, tests.new_user('bk@a.test') bk, tests.new_user('ro@a.test') ro, null::uuid c, null::uuid cust, null::uuid sup, null::text i1, null::text i2, null::text b1, null::text cn, null::text sc, null::text p, null::text q;
update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, acc, 'accountant'), tests.join(ann, c, bk, 'bookkeeper'), tests.join(ann, c, ro, 'readonly') from t;
update t set cust = tests.contact(bk, c, 'Carter', true, false), sup = tests.contact(bk, c, 'Smith', false, true);
create function pg_temp.fresh() returns void language sql as $$ update t set i1 = tests.doc(bk, c, 'invoice', cust, '2025-05-10', '{}', '4000:1:10000:standard'), i2 = tests.doc(bk, c, 'invoice', cust, '2025-05-20', '{}', '4000:1:5000:zero'), b1 = tests.doc(bk, c, 'bill', sup, '2025-05-10', '{}', '7100:1:10000:standard'), cn = tests.doc(bk, c, 'sales_credit', cust, '2025-05-12', '{}', '4000:1:2000:standard'), sc = tests.doc(bk, c, 'supplier_credit', sup, '2025-05-12', '{}', '7100:1:2000:standard') $$;
create function pg_temp.alloc_of(i text) returns uuid language sql as $$ select id from public.allocations where i::uuid in (from_payment_id, from_document_id, to_document_id) order by created_at desc, allocated_on desc limit 1 $$;
create function pg_temp.src(j uuid) returns text language sql as $$ select source_type || ' ' || journal_date || ' ' || tests.entries(id) from public.journals where id = j $$;
select pg_temp.fresh();

-- Posting rules, customers.
update t set p = tests.pay(bk, c, 'sales', cust, '2025-05-25', 12000, tests.to_docs(i1 || '=12000')); select is(tests.pay_entries(p), '1200:12000 1100:-12000', 'customer payment, allocated: debit bank, credit trade debtors') from t;
select is(tests.left_on(c, i1), 0::bigint, 'the invoice is paid') from t;
update t set p = tests.pay(bk, c, 'sales', cust, '2025-05-25', 7000); select is(tests.pay_entries(p), '1200:7000 2110:-7000', 'customer payment, unallocated: credit customer advances') from t;
select is(tests.act(bk, format('select api.allocate(KEY, %L, ''payment'', %L, %L)', c, p, tests.to_docs(i2 || '=5000'))), 'ok', 'a bookkeeper can allocate it later') from t;
select is(pg_temp.src((select journal_id from public.allocations where id = pg_temp.alloc_of(p))), 'allocation 2025-05-25 2110:5000 1100:-5000', 'allocate a customer advance: debit customer advances, credit trade debtors') from t;
update t set q = tests.act(acc, format('select api.record_refund(KEY, %L, ''payment'', %L, %L, ''2025-05-26'', 2000, null)', c, p, tests.acc(c, '1200')));
select is(tests.pay_entries(q), '2110:2000 1200:-2000', 'refund a customer advance: debit customer advances, credit bank') from t;
select is(tests.left_on(c, p), 0::bigint, 'nothing is left of the payment') from t;
update t set q = tests.act(acc, format('select api.record_refund(KEY, %L, ''document'', %L, %L, ''2025-05-26'', 900, null)', c, cn, tests.acc(c, '1200')));
select is(tests.pay_entries(q), '1100:900 1200:-900', 'refund a customer credit note: debit trade debtors, credit bank') from t;
select pg_temp.fresh();
update t set q = tests.act(acc, format('select api.write_off(KEY, %L, %L, ''2025-06-30'', 4000, ''Gone bust'')', c, i1)); select is(tests.pay_entries(q), '8110:4000 1100:-4000', 'write-off: debit bad debts, credit trade debtors') from t;
select is((select count(*) from public.journal_lines l join public.payments x on x.journal_id = l.journal_id where x.id = q::uuid and vat_code is not null), 0::bigint, 'and VAT is left alone') from t;
select is(tests.left_on(c, i1), 8000::bigint, 'the rest is still owed') from t;
select is((select count(*) from public.journals where source_type = 'allocation' and company_id = c), 1::bigint, 'so far one transfer') from t;
select is(tests.act(bk, format('select api.allocate(KEY, %L, ''document'', %L, %L)', c, cn, tests.to_docs(i1 || '=2400'))), 'ok', 'a credit note can settle an invoice') from t;
select is((select count(*) from public.journals where source_type = 'allocation' and company_id = c), 1::bigint, 'which posts nothing, because both are in trade debtors') from t;
select is(array[tests.left_on(c, i1), tests.left_on(c, cn)], array[5600, 0]::bigint[], 'but both are used up') from t;

-- Suppliers mirror customers.
update t set p = tests.pay(bk, c, 'purchases', sup, '2025-05-25', 15000, tests.to_docs(b1 || '=12000')); select is(tests.pay_entries(p), '1200:-15000 2100:12000 1110:3000', 'supplier payment: debit trade creditors, and supplier prepayments for the rest') from t;
update t set q = tests.act(acc, format('select api.record_refund(KEY, %L, ''payment'', %L, %L, ''2025-05-26'', 1000, null)', c, p, tests.acc(c, '1200'))); select is(tests.pay_entries(q), '1110:-1000 1200:1000', 'supplier refunds a prepayment: debit bank, credit supplier prepayments') from t;
update t set q = tests.act(acc, format('select api.record_refund(KEY, %L, ''document'', %L, %L, ''2025-05-26'', 1000, null)', c, sc, tests.acc(c, '1200'))); select is(tests.pay_entries(q), '2100:-1000 1200:1000', 'supplier refunds a credit note: debit bank, credit trade creditors') from t;
update t set b1 = tests.doc(bk, c, 'bill', sup, '2025-06-10', '{}', '7100:1:1000:zero'); select is(tests.act(bk, format('select api.allocate(KEY, %L, ''payment'', %L, %L)', c, p, tests.to_docs(b1 || '=1000'))), 'ok', 'a prepayment can pay a later bill') from t;
select is(pg_temp.src((select journal_id from public.allocations where id = pg_temp.alloc_of(p))), 'allocation 2025-06-10 1110:-1000 2100:1000', 'on the day the bill exists: debit trade creditors, credit supplier prepayments') from t;
select is(tests.out_of_step(c), 0::bigint, 'the four control accounts agree with the documents on every date') from t;

-- Paying before the invoice date.
update t set i1 = tests.doc(bk, c, 'invoice', cust, '2025-07-10', '{}', '4000:1:3000:zero'); update t set p = tests.pay(bk, c, 'sales', cust, '2025-07-01', 3000, tests.to_docs(i1 || '=3000'));
select is(tests.pay_entries(p), '1200:3000 2110:-3000', 'money received before the invoice starts as an advance') from t;
select is(pg_temp.src((select journal_id from public.allocations where id = pg_temp.alloc_of(p))), 'allocation 2025-07-10 2110:3000 1100:-3000', 'and moves when the invoice is dated') from t;

-- Limits.
select pg_temp.fresh();
select is(tests.pay(bk, c, 'sales', cust, '2025-05-25', 100, tests.to_docs(i1 || '=101')), 'over_allocated', 'more than was paid cannot be allocated') from t;
select is(tests.pay(bk, c, 'sales', cust, '2025-05-25', 99999, tests.to_docs(i1 || '=12001')), 'over_allocated', 'or more than is owed') from t;
select is(tests.pay(bk, c, 'sales', cust, '2025-05-25', 99999, tests.to_docs(i1 || '=1', i1 || '=1')), 'invalid_input', 'or the same invoice twice') from t;
select is(tests.pay(bk, c, 'sales', cust, '2025-05-25', 99999, tests.to_docs(i1 || '=0')), 'invalid_input', 'or nothing') from t;
select is(tests.pay(bk, c, 'sales', cust, '2025-05-25', 99999, tests.to_docs(b1 || '=1')), 'not_found', 'or to a bill') from t;
select is(tests.pay(bk, c, 'sales', cust, '2025-05-25', 99999, tests.to_docs(cn || '=1')), 'not_found', 'or to a credit note') from t;
select is(tests.pay(bk, c, 'sales', tests.contact(bk, c, 'Other', true, false), '2025-05-25', 99999, tests.to_docs(i1 || '=1')), 'not_found', 'or to another customer''s invoice') from t;
select is(tests.pay(bk, c, 'sales', sup, '2025-05-25', 5), 'contact_not_found', 'a supplier does not pay us') from t;
select is(tests.pay(bk, c, 'sales', cust, '2025-05-25', 0), 'invalid_input', 'a payment cannot be nothing') from t;
select is(tests.act(bk, format('select api.record_payment(KEY, %L, ''sales'', %L, %L, ''2025-05-25'', 5, null, ''[]'')', c, cust, tests.acc(c, '7100'))), 'account_not_found', 'or go to an expense account') from t;
select is(tests.pay(ro, c, 'sales', cust, '2025-05-25', 5), 'not_allowed', 'a read-only user cannot record payments') from t;
select is(tests.act(bk, format('select api.write_off(KEY, %L, %L, ''2025-06-30'', 1, ''x'')', c, i1)), 'not_allowed', 'a bookkeeper cannot write off') from t;
select is(tests.act(acc, format('select api.write_off(KEY, %L, %L, ''2025-06-30'', 12001, ''x'')', c, i1)), 'over_allocated', 'more than is owed cannot be written off') from t;
select is(tests.act(acc, format('select api.write_off(KEY, %L, %L, ''2025-05-09'', 1, ''x'')', c, i1)), 'invalid_input', 'or before the invoice') from t;
select is(tests.act(acc, format('select api.write_off(KEY, %L, %L, ''2025-06-30'', 1, null)', c, i1)), 'invalid_input', 'or without a reason') from t;
select is(tests.act(bk, format('select api.record_refund(KEY, %L, ''document'', %L, %L, ''2025-05-26'', 1, null)', c, cn, tests.acc(c, '1200'))), 'not_allowed', 'a bookkeeper cannot refund') from t;
select is(tests.act(acc, format('select api.record_refund(KEY, %L, ''document'', %L, %L, ''2025-05-26'', 2401, null)', c, cn, tests.acc(c, '1200'))), 'over_allocated', 'nor can anyone refund more than the credit') from t;
select is(tests.act(acc, format('select api.record_refund(KEY, %L, ''document'', %L, %L, ''2025-05-26'', 1, null)', c, i1, tests.acc(c, '1200'))), 'not_found', 'or refund an invoice') from t;
select is(tests.act(acc, format('select api.void_document(KEY, %L, 2, ''2025-05-30'', ''x'')', (select to_document_id from public.allocations where company_id = c and removed_on is null and to_document_id is not null limit 1))), 'has_allocations', 'a paid invoice cannot be voided') from t;

-- Undoing.
update t set p = tests.pay(bk, c, 'sales', cust, '2025-05-25', 13000, tests.to_docs(i1 || '=12000'));
select is(tests.act(ro, format('select api.remove_allocation(KEY, %L, %L)', c, pg_temp.alloc_of(p))), 'not_allowed', 'a read-only user cannot remove an allocation') from t;
select is(tests.act(bk, format('select api.remove_allocation(KEY, %L, %L)', c, pg_temp.alloc_of(p))), 'ok', 'a bookkeeper can') from t;
select is(pg_temp.src((select removal_journal_id from public.allocations where id = pg_temp.alloc_of(p))), 'allocation 2025-05-25 1100:12000 2110:-12000', 'the money goes back to customer advances') from t;
select is(array[tests.left_on(c, i1), tests.left_on(c, p)], array[12000, 13000]::bigint[], 'and both are open again') from t;
select is(tests.act(bk, format('select api.remove_allocation(KEY, %L, %L)', c, pg_temp.alloc_of(p))), 'wrong_status', 'only once') from t;
select is(tests.act(bk, format('select api.allocate(KEY, %L, ''payment'', %L, %L)', c, p, tests.to_docs(i1 || '=1000', i2 || '=5000'))), 'ok', 'it can be allocated again') from t;
select is(tests.act(bk, format('select api.reverse_payment(KEY, %L, %L, ''2025-06-01'', ''Bounced'')', c, p)), 'not_allowed', 'a bookkeeper cannot reverse a payment') from t;
select is(tests.act(acc, format('select api.reverse_payment(KEY, %L, %L, ''2025-05-24'', ''Bounced'')', c, p)), 'invalid_input', 'it cannot bounce before it was paid') from t;
update t set q = tests.act(acc, format('select api.record_refund(KEY, %L, ''payment'', %L, %L, ''2025-05-26'', 7000, null)', c, p, tests.acc(c, '1200')));
select is(tests.act(acc, format('select api.reverse_payment(KEY, %L, %L, ''2025-06-01'', ''Bounced'')', c, p)), 'has_allocations', 'or while part of it is refunded') from t;
select is(tests.act(acc, format('select api.reverse_payment(KEY, %L, %L, ''2025-05-28'', ''Mistake'')', c, q)), 'ok', 'reversing the refund first') from t;
select is(tests.left_on(c, p), 7000::bigint, 'gives the money back to the payment') from t;
create temp table before as select tests.tb(ann, c, '2025-06-01', x) v, x from t, unnest(array['1100', '1200', '2110']) x;
select is(tests.act(acc, format('select api.reverse_payment(KEY, %L, %L, ''2025-06-01'', ''Bounced'')', c, p)), 'ok', 'an accountant can reverse a payment used in several ways') from t;
select is(array_agg(tests.tb(ann, c, '2025-06-01', x) - v order by x), array[6000, -13000, 7000]::bigint[], 'which undoes the bank, the debtors and the advance exactly') from before, t;
select is(array[tests.left_on(c, i1), tests.left_on(c, i2), tests.left_on(c, p)], array[12000, 5000, null]::bigint[], 'and the invoices are owed again') from t;
select is(array[tests.left_on(c, i2, '2025-05-31'), tests.left_on(c, i2, '2025-06-01')], array[0, 5000]::bigint[], 'from the day it bounced') from t;
select is(tests.act(acc, format('select api.reverse_payment(KEY, %L, %L, ''2025-06-01'', ''x'')', c, p)), 'already_reversed', 'only once') from t;
select is(tests.act(acc, format('select api.write_off(KEY, %L, %L, ''2025-06-30'', 12000, ''Gone'')', c, i1)) like '%-%-%', true, 'a full write-off') from t;
select is(tests.act(bk, format('select api.remove_allocation(KEY, %L, %L)', c, pg_temp.alloc_of(i1))), 'wrong_status', 'is not removed like a payment') from t;
select is(tests.act(acc, format('select api.reverse_payment(KEY, %L, %L, ''2025-07-01'', ''They paid'')', c, (select from_payment_id from public.allocations where id = pg_temp.alloc_of(i1)))), 'ok', 'but reversed') from t;
select is(tests.left_on(c, i1), 12000::bigint, 'and the invoice comes back') from t;
select is(tests.out_of_step(c), 0::bigint, 'still in step on every date') from t;
select throws_ok(format('update public.payments set amount = 1 where id = %L', p), 'P0001', 'A payment cannot be changed or deleted. Reverse it instead.', 'payments cannot be edited, even with full rights') from t;
select throws_ok(format('delete from public.payments where id = %L', p), 'P0001', null, 'or deleted') from t;
select throws_ok(format('update public.allocations set amount = 1 where company_id = %L', c), 'P0001', null, 'nor can allocations') from t;

-- Locked books: undoing today never touches a closed month.
select pg_temp.fresh(); update t set p = tests.pay(bk, c, 'sales', cust, '2025-05-25', 12000, tests.to_docs(i1 || '=12000'));
select is(tests.try(acc, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-05-01'', ''locked'', null)', c)), 'ok', 'May is locked') from t;
select is(tests.pay(bk, c, 'sales', cust, '2025-05-31', 5), 'period_locked', 'no payments in May') from t;
select is(tests.act(bk, format('select api.remove_allocation(KEY, %L, %L)', c, pg_temp.alloc_of(p))), 'ok', 'a May allocation can still be removed') from t;
select is((select removed_on::text from public.allocations where id = pg_temp.alloc_of(p)), '2025-06-01', 'from the first open day') from t;
select is(tests.act(bk, format('select api.allocate(KEY, %L, ''document'', %L, %L)', c, cn, tests.to_docs(i1 || '=100'))), 'ok', 'credit notes too') from t;
select is((select allocated_on::text from public.allocations where id = pg_temp.alloc_of(cn)), '2025-06-01', 'without changing May''s aged report') from t;
select is(tests.act(acc, format('select api.reverse_payment(KEY, %L, %L, ''2025-06-15'', ''x'')', c, p)), 'ok', 'and the payment reversed in June') from t;
select is(tests.out_of_step(c), 0::bigint, 'still in step on every date') from t;

-- Unpaid items from the old system.
create function pg_temp.opening(u uuid, ty text, k uuid, d text, ref text, amt bigint) returns text language sql as $$ select tests.act(u, format('select api.save_opening_item(KEY, %L, %L, %L, %L, null, %L, %s)', (select c from t), ty, k, d, ref, amt)) $$;
update t set c = tests.new_company(ann, 'Moved'); update t set cust = tests.contact(ann, c, 'Carter', true, false), sup = tests.contact(ann, c, 'Smith', false, true); select tests.join(ann, c, bk, 'bookkeeper') from t;
select is(pg_temp.opening(ann, 'invoice', cust, '2025-03-01', 'A1', 7000), 'no_opening', 'opening balances come first') from t;
select is(tests.act(ann, format('select api.save_journal_draft(KEY, %L, null, null, ''opening'', ''2025-03-31'', null, %L, true)', c, tests.lines(c, '1100:9000:0', '1110:500:0', '1200:10000:0', '2100:0:4000', '2110:0:1500', '3100:0:14000'))) like '%posted%', true, 'the old trial balance') from t;
select is(tests.val(ann, format('select string_agg(account || '' '' || expected || '' '' || difference, '', '') from api.opening_progress(%L)', c)), 'trade_debtors 9000 9000, supplier_prepayments 500 500, trade_creditors -4000 -4000, customer_advances -1500 -1500', 'everything is waiting') from t;
select is(pg_temp.opening(bk, 'invoice', cust, '2025-03-01', 'A1', 7000), 'not_allowed', 'a bookkeeper cannot enter opening items') from t;
select is(pg_temp.opening(ann, 'invoice', cust, '2025-04-01', 'A1', 7000), 'invalid_input', 'they are dated before the start') from t;
update t set i1 = pg_temp.opening(ann, 'invoice', cust, '2008-03-01', 'A1', 10000); select is(tests.doc_entries(i1), '1100:10000 3900:-10000', 'an old invoice of any age moves out of opening balances') from t;
select is((select posting_date || ' ' || number from public.documents where id = i1::uuid), '2025-03-31 OB-0001', 'on the opening date, without using an invoice number') from t;
select is(pg_temp.opening(ann, 'invoice', cust, '2025-03-01', 'a1', 5), 'duplicate_reference', 'once only') from t;
update t set cn = pg_temp.opening(ann, 'sales_credit', cust, '2025-03-01', 'C1', 1000), b1 = pg_temp.opening(ann, 'bill', sup, '2025-03-01', 'B1', 4000), p = pg_temp.opening(ann, 'customer_advance', cust, '2025-03-01', 'R1', 1500), q = pg_temp.opening(ann, 'supplier_prepayment', sup, '2025-03-01', 'P1', 500);
select is(array[tests.doc_entries(cn), tests.doc_entries(b1), tests.pay_entries(p), tests.pay_entries(q)], array['1100:-1000 3900:1000', '2100:-4000 3900:4000', '2110:-1500 3900:1500', '1110:500 3900:-500'], 'credit notes, bills and advances move the same way') from t;
select is(tests.val(ann, format('select sum(abs(difference)) from api.opening_progress(%L)', c)), '0', 'nothing is left to enter') from t;
select is(tests.tb(ann, c, '2025-03-31', '3900'), 0::bigint, 'and the opening balances account is empty') from t;
select is((select count(*) from public.journal_lines where company_id = c and vat_code is not null), 0::bigint, 'none of it reaches a VAT return') from t;
select is(tests.act(ann, format('select api.reverse_journal(KEY, %L, (select id from public.journals where company_id = %L and source_type = ''opening''), ''2025-03-31'', ''x'')', c, c)), 'opening_items_exist', 'the opening balances cannot be pulled out from under them') from t;
select is(tests.act(ann, format('select api.allocate(KEY, %L, ''payment'', %L, %L)', c, p, tests.to_docs(i1 || '=1500'))), 'ok', 'an old advance can pay an old invoice') from t;
select is(tests.pay(ann, c, 'sales', cust, '2025-04-05', 8500, tests.to_docs(i1 || '=8500')) like '%-%-%', true, 'and new money the rest') from t;
select is(tests.out_of_step(c), 0::bigint, 'in step on every date') from t;
select is(tests.act(ann, format('select api.void_document(KEY, %L, 1, ''2025-03-31'', ''Typed wrong'')', b1)), 'ok', 'a mistake can be voided') from t;
select is(pg_temp.opening(ann, 'bill', sup, '2025-03-01', 'B1', 3999) like '%-%-%', true, 'and entered again') from t;
select is(tests.val(ann, format('select difference from api.opening_progress(%L) where account = ''trade_creditors''', c)), '-1', 'the difference shows at once') from t;

-- Reports.
select is(tests.val(ann, format('select string_agg(concat_ws('' '', name, not_due, days_30, days_60, days_90, older, credits, total), '','') from api.aged_balances(%L, ''sales'', ''2025-03-31'')', c)), 'Carter 0 0 0 0 8500 1000 7500', 'aged debtors at the start') from t;
select is(tests.val(ann, format('select total from api.aged_balances(%L, ''sales'', ''2025-04-05'')', c)), '-1000', 'and after the payment, only the credit note is left') from t;
create temp table aged as select tests.doc(ann, c, 'bill', sup, d::date, jsonb_build_object('due_date', d), '7100:1:' || amt || ':zero') from t, (values ('2025-06-30', 1), ('2025-06-01', 10), ('2025-05-31', 100), ('2025-05-01', 1000), ('2025-04-02', 10000), ('2025-04-01', 100000)) v(d, amt);
select is(tests.val(ann, format('select concat_ws('' '', not_due, days_30, days_60, days_90, older) from api.aged_balances(%L, ''purchases'', ''2025-06-30'')', c)), '1 110 1000 110000 3999', 'each bill falls in the right column') from t;
select is(tests.val(ro, format('select count(*) from api.list_vat_codes(%L, null)', (select id from public.companies where name = 'Alpha'))), '5', 'a read-only user can use the lists') from t;
select is(tests.val(ann, format('select string_agg(state || '' '' || remaining, '', '' order by total) from api.list_documents(%L, ''bill'', ''void'')', c)), 'void 0', 'documents can be listed by state') from t;
select is(tests.val(ann, format('select count(*) from api.list_documents(%L, ''bill'', ''overdue'', %L, ''1,000.00'')', c, sup)), '1', 'and found by amount') from t;
select is(tests.val(ann, format('select owed || '' '' || overdue from api.list_contacts(%L, ''purchases'')', c)), '114610 115110', 'the supplier list shows what is owed, less the prepayment') from t;
select * from finish(); rollback;
