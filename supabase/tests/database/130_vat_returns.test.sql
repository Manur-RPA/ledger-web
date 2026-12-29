-- VAT returns and adjustments. Every expected figure was worked out by hand.
begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('acc@a.test') acc, tests.new_user('bk@a.test') bk, tests.new_user('ro@a.test') ro, null::uuid c, null::uuid cust, null::uuid sup, null::text i1, null::text b1, null::text x, null::text q1, null::text q2, null::text q3, null::text q4, null::text q5;
update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, acc, 'accountant'), tests.join(ann, c, bk, 'bookkeeper'), tests.join(ann, c, ro, 'readonly') from t;
update t set cust = tests.contact(bk, c, 'Carter', true, false), sup = tests.contact(bk, c, 'Smith', false, true);
create function pg_temp.mk(u uuid, a text, b text) returns text language sql as $$ select tests.act(u, format('select api.create_vat_return(KEY, %L, %L, %L)', (select c from t), a, b)) $$;
create function pg_temp.act(u uuid, f text, r text) returns text language sql as $$ select tests.act(u, format('select api.%s_vat_return(KEY, %L, %L, %s)', f, (select c from t), r, (select version from public.vat_returns where id = r::uuid))) $$;
create function pg_temp.fig(r text, k text) returns text language sql as $$ select tests.val((select ro from t), format('select api.vat_return_figures(%L, %L) ->> %L', (select c from t), r, k)) $$;
create function pg_temp.notes(r text, l text) returns text language sql as $$ select tests.val((select ann from t), format('select coalesce(string_agg(n ->> ''code'', '' '' order by n ->> ''code''), ''none'') from jsonb_array_elements(api.vat_return_figures(%L, %L) -> ''notes'') n where n ->> ''level'' = %L', (select c from t), r, l)) $$;
create function pg_temp.adj(u uuid, kind text, box int, amt bigint, d text, code text default null, doc text default null, per text default null, disc text default null, why text default 'Test') returns text language sql as $$ select tests.act(u, format('select api.add_vat_adjustment(KEY, %L, %L, %s, %s, %L, %L, %L, %L, %L, %L)', (select c from t), kind, box, amt, d, tests.acc((select c from t), code), doc, per, disc, why)) $$;
create function pg_temp.undo(u uuid, a text) returns text language sql as $$ select tests.act(u, format('select api.undo_vat_adjustment(KEY, %L, %L, ''Wrong'')', (select c from t), a)) $$;
create function pg_temp.adj_entries(a text) returns text language sql as $$ select tests.entries(journal_id) from public.vat_adjustments where id = a::uuid $$;
create function pg_temp.old(d text) returns text language sql as $$ select tests.val((select ro from t), format('select string_agg(concat_ws('':'', kind, unpaid, vat, due), '' '' order by kind) from api.vat_old_debts(%L, %L)', (select c from t), d)) $$;
create function pg_temp.void(d text, dt text) returns text language sql as $$ select tests.act((select ann from t), format('select api.void_document(KEY, %L, %s, %L, ''Wrong'')', d, (select version from public.documents where id = d::uuid), dt)) $$;

-- January to March 2025.
update t set i1 = tests.doc(bk, c, 'invoice', cust, '2025-01-10', '{"due_date": "2025-02-10"}', '4000:1:100000:standard'), b1 = tests.doc(bk, c, 'bill', sup, '2025-01-20', '{"due_date": "2025-02-20"}', '7100:1:50000:standard');
select tests.doc(bk, c, 'invoice', cust, '2025-02-10', '{}', '4010:1:10055:reduced'), tests.doc(bk, c, 'invoice', cust, '2025-03-10', '{}', '4000:1:5099:zero', '4000:1:7000:outside'), tests.doc(bk, c, 'sales_credit', cust, '2025-03-15', '{}', '4000:1:20000:standard'),
  tests.doc(bk, c, 'bill', sup, '2025-02-20', '{}', '5000:1:20000:zero'), tests.doc(bk, c, 'supplier_credit', sup, '2025-03-20', '{}', '7100:1:10000:standard') from t;
select is(pg_temp.mk(bk, '2025-01-01', '2025-03-31'), 'not_allowed', 'a bookkeeper cannot start a VAT period') from t; select is(pg_temp.mk(ro, '2025-01-01', '2025-03-31'), 'not_allowed', 'or a read-only user') from t;
select is(pg_temp.mk(ann, a, b), 'invalid_input', why) from t, (values ('2025-03-31', '2025-01-01', 'a period ends after it starts'), ('2025-01-01', '2026-01-01', 'and lasts a year at most'), ('2010-01-01', '2010-03-31', 'and starts after the current rates began')) v(a, b, why);
update t set q1 = pg_temp.mk(ann, '2025-01-01', '2025-03-31');
select is(pg_temp.mk(ann, '2025-04-02', '2025-06-30'), 'invalid_input', 'the next period cannot skip a day') from t; select is(pg_temp.mk(ann, '2025-03-31', '2025-06-30'), 'invalid_input', 'or count one twice') from t;
update t set q2 = pg_temp.mk(acc, '2025-04-01', '2025-06-30');
select is(pg_temp.fig(q1, 'boxes'), '[16503, 0, 16503, 8000, 8503, 95100, 60000, 0, 0]', 'the nine boxes') from t;
select is(pg_temp.fig(q1, 'to_pay'), 'true', 'VAT to pay') from t; select is(pg_temp.fig(q1, 'outside_sales'), '7000', 'sales outside VAT are not in box 6') from t;
select is(pg_temp.notes(q1, 'block'), 'none', 'nothing stops it') from t; select is(pg_temp.notes(q1, 'check'), 'outside_sales', 'but those sales need a look') from t;
select is(tests.val(ro, format('select concat_ws('' '', sum(vat), count(*), max(total_rows)) from api.vat_return_entries(%L, %L, %s)', c, q1, b)), want, 'the entries behind box ' || b) from t, (values (1, '16503 3 3'), (4, '8000 2 2')) v(b, want);
select is(tests.val(ro, format('select concat_ws('' '', sum(net), count(*)) from api.vat_return_entries(%L, %L, %s)', c, q1, b)), want, 'the entries behind box ' || b) from t, (values (6, '95154 4'), (7, '60000 3'), (0, '7000 1')) v(b, want);
select is(tests.val(ro, format('select count(*) from api.vat_return_entries(%L, %L)', c, q1)), '8', 'and all of them') from t;

-- Preparing and approving.
select is(pg_temp.act(bk, f, q1), 'not_allowed', 'a bookkeeper cannot ' || f) from t, unnest(array['prepare', 'reopen', 'approve', 'delete']) f;
select is(pg_temp.act(ann, 'approve', q1), 'wrong_status', 'it must be prepared first') from t;
select is(pg_temp.act(ann, 'prepare', q2), 'earlier_return', 'returns go in order') from t;
select is(tests.act(ann, format('select api.prepare_vat_return(KEY, %L, %L, 9)', c, q1)), 'changed_elsewhere', 'an old copy of the page is refused') from t;
select is(pg_temp.act(acc, 'prepare', q1), 'ok', 'prepared') from t; select is(pg_temp.act(acc, 'prepare', q1), 'wrong_status', 'once') from t; select is(pg_temp.act(ann, 'delete', q1), 'wrong_status', 'and can no longer be deleted') from t;
select is((select concat_ws(' ', box1, box2, box3, box4, box5, box6, box7, box8, box9, entry_count) from public.vat_returns where id = q1::uuid), '16503 0 16503 8000 8503 95100 60000 0 0 8', 'its figures are kept') from t;
select is(pg_temp.act(acc, 'approve', q1), 'needs_other_person', 'the person who prepared it cannot approve it') from t;
update t set x = tests.doc(bk, c, 'invoice', cust, '2025-03-30', '{}', '4000:1:50:zero');
select is(pg_temp.fig(q1, 'unchanged'), 'false', 'a new invoice is noticed') from t; select is(pg_temp.act(ann, 'approve', q1), 'changed_since', 'and stops approval, even though no box changed') from t;
select is(pg_temp.void(x, '2025-03-30'), 'ok', 'taken out again') from t; select is(pg_temp.act(ann, 'approve', q1), 'changed_since', 'still a change') from t;
select is(pg_temp.act(ann, 'reopen', q1), 'ok', 'reopened') from t; select is((select concat_ws(' ', status, box1, prepared_by) from public.vat_returns where id = q1::uuid), 'open', 'its figures go') from t;
select is(pg_temp.act(acc, 'prepare', q1), 'ok', 'prepared again') from t; select is(pg_temp.act(ann, 'approve', q1), 'ok', 'approved by someone else') from t;
select is((select approved_by = ann and prepared_by = acc and status = 'approved' from public.vat_returns where id = q1::uuid), true, 'with both names') from t;
select is(pg_temp.act(ann, f, q1), 'wrong_status', 'too late to ' || f) from t, unnest(array['prepare', 'reopen', 'approve', 'delete']) f;
select throws_ok(format('update public.vat_returns set box1 = 1, box3 = 1, box5 = 7999 where id = %L', q1), 'P0001', 'An approved VAT return cannot be changed or deleted. Correct it in a later return.', 'even with full rights') from t;
select throws_ok(format('delete from public.vat_returns where id = %L', q1), 'P0001', 'An approved VAT return cannot be changed or deleted. Correct it in a later return.', 'or deleted') from t;

-- Nothing gets into an approved return.
select is(tests.doc(bk, c, 'invoice', cust, '2025-03-31', '{}', '4000:1:100:standard'), 'vat_period_closed', 'no late invoice') from t;
select is(tests.doc(bk, c, 'bill', sup, '2025-03-31', '{}', '7100:1:100:zero'), 'vat_period_closed', 'no late bill') from t;
select is(tests.doc(bk, c, 'bill', sup, '2025-03-31', '{}', '7100:1:100:outside'), 'vat_period_closed', 'not even one outside VAT, so the person sees it is late') from t;
select is(tests.doc(bk, c, 'bill', sup, '2025-03-31', '{"tax_point": "2025-04-01"}', '7100:1:10000:standard') ~ '^[0-9a-f-]{36}$', true, 'but a late bill can be reclaimed in the next period') from t;
select is(pg_temp.fig(q2, 'boxes'), '[0, 0, 0, 2000, 2000, 0, 10000, 0, 0]', 'where it counts') from t; select is(pg_temp.fig(q2, 'to_pay'), 'false', 'as VAT to reclaim') from t;
select is(tests.post(ann, c, '2025-03-31', '7100:500:0', '1200:0:500'), 'posted', 'a journal without VAT is still fine') from t;
select tests.bank(bk, c, '1200', '2025-03-31|LATE CARD|-1200', '2025-04-30|STATIONERY|-600') from t;
select is(tests.code(bk, c, tests.bl(c, 'LATE CARD'), '7100:1200:standard'), 'vat_period_closed', 'no late bank entry with VAT') from t; select is(tests.code(bk, c, tests.bl(c, 'LATE CARD'), '7100:1200:') ~ '^[0-9a-f-]{36}$', true, 'only without') from t; select is(pg_temp.act(acc, 'prepare', q1), 'wrong_status', 'the return is untouched') from t; select is(pg_temp.fig(q1, 'unchanged'), 'true', 'and still matches its entries') from t;
select is(tests.try(ann, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-03-01'', ''locked'', null)', c)), 'ok', 'the month can be locked') from t;
select is(tests.try(ann, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-03-01'', ''open'', ''x'')', c)), 'vat_period_closed', 'but not unlocked again') from t;
select is(tests.try(ann, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-04-01'', ''locked'', null)', c)), 'ok', 'a later month') from t; select is(tests.try(ann, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-04-01'', ''open'', ''x'')', c)), 'ok', 'can be') from t;

-- Cancelling something from an approved return corrects it in the next one, and counts towards HMRC's limit.
update t set x = (select id::text from public.documents where company_id = c and type = 'invoice' and doc_date = '2025-02-10');
select is(pg_temp.void(x, '2025-03-31'), 'period_locked', 'not in the old period') from t; select is(pg_temp.void(x, '2025-05-10'), 'ok', 'only later') from t;
select is(pg_temp.fig(q2, 'boxes'), '[-503, 0, -503, 2000, 2503, -10000, 10000, 0, 0]', 'box 1 can be negative; box 5 never is') from t; select is(pg_temp.fig(q2, 'corrected'), '-503', 'counted as a correction') from t; select is(pg_temp.notes(q2, 'check'), 'bank_lines corrections', 'and pointed out') from t;
select is(tests.val(ann, format('select concat_ws('' '', box1, box4) from public.vat_returns where id = %L', q1)), '16503 8000', 'the approved return stays the same') from t;

-- What stops a return.
update t set x = tests.doc(bk, c, 'invoice', cust, '2025-06-01', '{}', '4000:1:1000:exempt'); select is(pg_temp.notes(q2, 'block'), 'exempt_sales', 'exempt sales') from t; select is(pg_temp.act(ann, 'prepare', q2), 'exempt_sales', 'stop a return') from t;
select is(pg_temp.void(x, '2025-06-01'), 'ok', 'once cancelled') from t; select is(pg_temp.notes(q2, 'block'), 'none', 'they no longer do') from t;
select tests.val(ann, format('select api.set_document_approval_limit(gen_random_uuid(), %L, %s, 0)', c, (select version from public.companies where id = c))) from t;
update t set x = tests.doc(bk, c, 'bill', sup, '2025-06-02', '{}', '7100:1:1000:zero'); select is(pg_temp.notes(q2, 'block'), 'approvals_waiting', 'a bill waiting for approval does') from t;
select is(tests.act(ann, format('select api.reject_document(KEY, %L, 2, ''No'')', x)), 'ok', 'sent back') from t; select is(pg_temp.notes(q2, 'block') || ' ' || pg_temp.notes(q2, 'check'), 'none bank_lines corrections drafts', 'it is only a reminder') from t;
select is(tests.post(ann, c, '2025-06-03', '1999:700:0', '1200:0:700'), 'posted', 'money in suspense') from t; select is(pg_temp.notes(q2, 'check'), 'bank_lines corrections drafts suspense', 'is a reminder too') from t;

-- Correcting errors, and HMRC's limit.
select is(private.error_limit(b), w::bigint, 'the limit when box 6 is ' || b) from (values (0, 1000000), (-500, 1000000), (100000000, 1000000), (200000000, 2000000), (2000000000, 5000000)) v(b, w);
select is(pg_temp.adj(bk, 'other', 1, 5, '2025-06-30', '7100'), 'not_allowed', 'a bookkeeper cannot adjust VAT') from t;
select is(pg_temp.adj(ann, k, b, a, d, ac, null, p, f, r), w, why) from t, (values
  ('error', 1, 500, '2025-06-30', '7100', null, '2025-06-20', 'x', 'invalid_input', 'an error needs its period'), ('error', 1, 500, '2025-06-30', '7100', 'Q1', null, 'x', 'invalid_input', 'and the date it was found'), ('error', 1, 500, '2025-06-30', '7100', 'Q1', '2099-01-01', 'x', 'invalid_input', 'which is not in the future'),
  ('error', 1, 500, '2025-06-30', '7100', 'Q1', '2025-06-20', ' ', 'invalid_input', 'and why it happened'), ('error', 1, 0, '2025-06-30', '7100', 'Q1', '2025-06-20', 'x', 'invalid_input', 'and an amount'), ('error', 6, 500, '2025-06-30', '7100', 'Q1', '2025-06-20', 'x', 'invalid_input', 'an error changes VAT, so box 1 or 4'), ('other', 3, 500, '2025-06-30', '7100', null, null, 'x', 'invalid_input', 'totals cannot be adjusted'),
  ('value', 1, 500, '2025-06-30', null, null, null, 'x', 'invalid_input', 'a value adjustment changes box 6 or 7'), ('value', 6, 500, '2025-06-30', '7100', null, null, 'x', 'invalid_input', 'and posts nothing'), ('other', 1, 500, '2025-06-30', null, null, null, 'x', 'account_not_found', 'VAT needs another account'), ('other', 1, 500, '2025-06-30', '1100', null, null, 'x', 'account_controlled', 'but not customers'), ('other', 1, 500, '2025-06-30', '1200', null, null, 'x', 'account_controlled', 'or a bank'), ('other', 1, 500, '2025-06-30', '2200', null, null, 'x', 'account_controlled', 'or VAT itself'),
  ('other', 1, 500, '2025-03-31', '7100', null, null, 'x', 'vat_period_closed', 'an approved period is closed')) v(k, b, a, d, ac, p, f, r, w, why);
update t set x = pg_temp.adj(ann, 'error', 1, 1000504, '2025-06-30', '7100', null, 'Jan to Mar 2025', '2025-06-20', 'Sale missed');
select is(pg_temp.adj_entries(x), '2200:-1000504 7100:1000504', 'VAT missed is owed to HMRC') from t; select is(pg_temp.fig(q2, 'corrected'), '1000001', 'with the cancelled invoice') from t; select is(pg_temp.notes(q2, 'block'), 'error_limit', 'a penny over £10,000 is too much for a return') from t;
select is(pg_temp.adj(ann, 'reported', 1, -1000504, '2025-06-30', null, null, 'Jan to Mar 2025', '2025-06-20', 'Told HMRC separately') ~ '^[0-9a-f-]{36}$', true, 'once reported separately') from t;
select is(pg_temp.notes(q2, 'block') || ' ' || pg_temp.fig(q2, 'boxes'), 'none [-503, 0, -503, 2000, 2503, -10000, 10000, 0, 0]', 'it is taken out of the return') from t;
select is(pg_temp.undo(bk, x), 'not_allowed', 'a bookkeeper cannot undo it') from t; select is(pg_temp.undo(ann, x), 'ok', 'undone') from t; select is(pg_temp.undo(ann, x), 'wrong_status', 'once') from t;
select is((select tests.entries(undo_journal_id) from public.vat_adjustments where id = x::uuid), '2200:1000504 7100:-1000504', 'with a reversal') from t; select is(pg_temp.undo(ann, (select id::text from public.vat_adjustments where kind = 'reported')), 'ok', 'and the other') from t;
update t set x = pg_temp.adj(ann, 'error', 1, 1000503, '2025-06-30', '7100', null, 'Q1', '2025-06-20'); select is(pg_temp.notes(q2, 'block'), 'none', 'exactly £10,000 is allowed') from t; select pg_temp.undo(ann, x) from t;
update t set x = pg_temp.adj(ann, 'error', 4, 3000, '2025-06-30', '7100', null, 'Q1', '2025-06-20', 'Bill missed'); select is(pg_temp.adj_entries(x), '2200:3000 7100:-3000', 'VAT not reclaimed is owed to us') from t; select is(pg_temp.fig(q2, 'corrected'), '-3503', 'and counts the other way') from t;
select throws_ok(format('update public.vat_adjustments set amount = 1 where id = %L', x), 'P0001', 'A VAT adjustment cannot be changed or deleted. Undo it instead.', 'an adjustment cannot be edited') from t;
select is(tests.act(ann, format('select api.reverse_journal(KEY, %L, %L, ''2025-06-30'', ''x'')', c, (select journal_id from public.vat_adjustments where id = x::uuid))) , 'cannot_reverse', 'or its journal reversed on its own') from t;
select is(pg_temp.adj(ann, 'value', 6, 7000, '2025-06-30') ~ '^[0-9a-f-]{36}$', true, 'services sold abroad can be added to box 6') from t;
select is(pg_temp.fig(q2, 'boxes'), '[-503, 0, -503, 5000, 5503, -3000, 10000, 0, 0]', 'the whole return') from t;
select is(tests.val(ro, format('select concat_ws('' '', sum(net), sum(vat), count(*)) from api.vat_return_entries(%L, %L) where vat_name = ''Adjustment''', c, q2)), '7000 3000 2', 'adjustments are listed with the entries') from t;
select is(pg_temp.act(ann, 'prepare', q2), 'ok', 'prepared') from t;
select is(pg_temp.adj(ann, 'other', 1, 5, '2025-06-30', '7100'), 'wrong_status', 'no adjustment to a prepared return') from t; select is(pg_temp.undo(ann, x), 'wrong_status', 'or undoing one') from t;
select is(pg_temp.act(acc, 'approve', q2), 'ok', 'approved') from t; select is(pg_temp.undo(ann, x), 'vat_period_closed', 'then it stays') from t;

-- Six months unpaid: relief on written-off invoices, and VAT to repay on bills.
select tests.pay(bk, c, 'purchases', sup, '2025-04-05', 12000, tests.to_docs(d.id || '=12000')) from t, public.documents d where d.company_id = c and d.tax_point = '2025-04-01';
update t set x = tests.act(ann, format('select api.write_off(KEY, %L, %L, ''2025-07-01'', 60000, ''Gone'')', c, i1));
select is(pg_temp.old('2025-08-09'), null, 'nothing before six months') from t; select is(pg_temp.old('2025-08-10'), 'bad_debt_relief:60000:10000:10000', 'relief six months after the due date, for the part written off') from t;
select is(pg_temp.old('2025-08-20'), 'bad_debt_relief:60000:10000:10000 unpaid_bill:60000:10000:10000', 'and the bill ten days later') from t;
select tests.pay(bk, c, 'purchases', sup, '2025-08-01', 30000, tests.to_docs(b1 || '=30000')) from t; select is(pg_temp.old('2025-08-20'), 'bad_debt_relief:60000:10000:10000 unpaid_bill:30000:5000:5000', 'only for the part unpaid') from t;
update t set q3 = pg_temp.mk(ann, '2025-07-01', '2025-09-30'); select is(pg_temp.notes(q3, 'check'), 'suspense unpaid_bills', 'the return points it out') from t;
select is(pg_temp.adj(ann, k, 4, a, d, ac, case k when 'unpaid_bill' then b1 else i1 end), w, why) from t, (values
  ('bad_debt_relief', 10000, '2025-08-09', '8110', 'not_allowed_yet', 'relief a day early'), ('bad_debt_relief', 10001, '2025-09-30', '8110', 'invalid_input', 'a penny too much'), ('bad_debt_relief', -1, '2025-09-30', '8110', 'invalid_input', 'or giving back what was not claimed'),
  ('unpaid_bill', 5000, '2025-09-30', '7100', 'invalid_input', 'a repayment has a minus'), ('unpaid_bill', -5001, '2025-09-30', '7100', 'invalid_input', 'and is not more than was reclaimed')) v(k, a, d, ac, w, why);
select is(pg_temp.adj(ann, 'bad_debt_relief', 4, 5, '2025-09-30', '8110', b1), 'not_allowed_yet', 'a bill gets no relief') from t; select is(pg_temp.adj(ann, 'bad_debt_relief', 4, 5, '2025-09-30', '8110'), 'not_allowed_yet', 'nor does nothing at all') from t; select is(pg_temp.adj(ann, 'other', 4, 5, '2025-09-30', '8110', b1), 'invalid_input', 'other adjustments have no document') from t;
select is(pg_temp.adj_entries(pg_temp.adj(ann, 'bad_debt_relief', 4, 10000, '2025-09-30', '8110', i1)), '2200:10000 8110:-10000', 'relief reduces the bad debt') from t; select is(pg_temp.adj(ann, 'bad_debt_relief', 4, 1, '2025-09-30', '8110', i1), 'invalid_input', 'and cannot be claimed twice') from t;
select is(pg_temp.adj_entries(pg_temp.adj(ann, 'unpaid_bill', 4, -5000, '2025-09-30', '7100', b1)), '2200:-5000 7100:5000', 'VAT repaid is a cost') from t;
select is(pg_temp.old('2025-09-30'), null, 'nothing left to do') from t;
select tests.pay(bk, c, 'purchases', sup, '2025-10-01', 30000, tests.to_docs(b1 || '=30000')) from t; select is(tests.act(ann, format('select api.reverse_payment(KEY, %L, %L, ''2025-10-01'', ''Paid after all'')', c, x)), 'ok', 'the write-off is undone') from t;
select is(pg_temp.old('2025-10-01'), 'bad_debt_relief:0:0:-10000 unpaid_bill:0:0:-5000', 'both go back') from t; select is(pg_temp.fig(q3, 'boxes'), '[0, 0, 0, 5000, 5000, 0, 0, 0, 0]', 'in the next return, not this one') from t;

-- Approving alone, when the company allows it, and recording the filing.
update public.companies set separate_approver = false where id = (select c from t);
select is(tests.act(ann, format('select api.record_vat_filing(KEY, %L, %L, 1, ''2025-10-20'', ''R1'')', c, q3)), 'wrong_status', 'not filed before approval') from t;
select is(pg_temp.act(ann, 'prepare', q3), 'ok', 'prepared') from t; select is(pg_temp.act(ann, 'approve', q3), 'ok', 'and approved by one person') from t;
create function pg_temp.file(u uuid, d text, r text) returns text language sql as $$ select tests.act(u, format('select api.record_vat_filing(KEY, %L, %L, %s, %L, %L)', c, q3, (select version from public.vat_returns where id = q3::uuid), d, r)) from t $$;
select is(pg_temp.file(bk, '2025-10-20', 'R1'), 'not_allowed', 'a bookkeeper cannot record a filing') from t; select is(pg_temp.file(ann, '2025-09-30', 'R1'), 'invalid_input', 'not before the period ends') from t; select is(pg_temp.file(ann, '2099-01-01', 'R1'), 'invalid_input', 'or in the future') from t; select is(pg_temp.file(ann, '2025-10-20', ' '), 'invalid_input', 'or without a reference') from t;
select is(pg_temp.file(ann, '2025-10-20', 'R1'), 'ok', 'recorded') from t; select is(pg_temp.file(ann, '2025-10-21', 'R2'), 'wrong_status', 'once') from t;
update t set q4 = pg_temp.mk(ann, '2025-10-01', '2025-12-31'); select is(pg_temp.adj_entries(pg_temp.adj(ann, 'unpaid_bill', 4, 5000, '2025-10-31', '7100', b1)), '2200:5000 7100:-5000', 'VAT reclaimed again once the bill is paid') from t;
select is(pg_temp.act(ann, 'delete', q4), 'ok', 'an open period can be deleted') from t;

-- The VAT account adds up.
select tests.bank(bk, c, '1200', '2025-05-07|HMRC VAT|-8503') from t; select is(tests.code(bk, c, tests.bl(c, 'HMRC VAT'), '2200:8503:') ~ '^[0-9a-f-]{36}$', true, 'HMRC is paid') from t;
select is(tests.val(ro, format('select string_agg(part || '':'' || amount, '' '' order by part, amount desc) from api.vat_account(%L)', c)), 'ledger:-15503 open:-5000 other:-8503 return:8503 return:-5000 return:-5503', 'every part of the VAT account') from t;
select is(tests.val(ann, format('select string_agg(distinct subject, '','' order by subject) from api.list_audit_events(%L, null, 200) where entity = ''vat_returns'' and subject like ''%%/03/%%''', c)), '01/01/2025 to 31/03/2025', 'the activity page names the return') from t;
select is(tests.out_of_step(c), 0::bigint, 'documents and ledger agree throughout') from t;
select is(tests.val(ro, format('select coalesce(string_agg(name, '', ''), ''all'') from api.check_books(%L) where not passed', c)), 'all', 'every check of the books passes') from t; select is(tests.val(ro, format('select count(*) from api.check_books(%L)', c))::int >= 10, true, 'and there are ten or more') from t;

-- Today, unsupported schemes and companies outside VAT.
create temp table b as select tests.new_company(ann, 'Beta') c, null::uuid k, null::text r from t; update b set k = tests.contact(ann, b.c, 'K', true, true) from t;
select tests.doc(ann, b.c, 'invoice', b.k, private.uk_today() - 40, '{}', '4000:1:1000:standard') from t, b;
update b set r = tests.act(ann, format('select api.create_vat_return(KEY, %L, %L, %L)', b.c, private.uk_today() - 10, private.uk_today())) from t;
select is(tests.act(ann, format('select api.prepare_vat_return(KEY, %L, %L, 1)', b.c, b.r)), 'period_not_ended', 'a period is not over until its last day is') from t, b;
select is(tests.val(ann, format('select string_agg(n ->> ''code'', '' '') from jsonb_array_elements(api.vat_return_figures(%L, %L) -> ''notes'') n', b.c, b.r)), 'period_not_ended before_first', 'VAT before the first return is pointed out') from t, b;
select tests.doc(ann, b.c, 'bill', b.k, private.uk_today() - 300, jsonb_build_object('due_date', private.uk_today() - 300), '7100:1:1000:standard') from t, b; select is(tests.val(ann, format('select count(*) from api.vat_old_debts(%L, null)', b.c)), '0', 'an old unpaid bill waits until its VAT is on an approved return') from t, b;
select tests.act(ann, format('select api.delete_vat_return(KEY, %L, %L, 1)', b.c, b.r)) from t, b; update b set r = tests.act(ann, format('select api.create_vat_return(KEY, %L, %L, %L)', b.c, private.uk_today() - 10, private.uk_today() - 1)) from t;
update public.companies set vat_features = '{flat_rate}' where id = (select c from b); select is(tests.act(ann, format('select api.prepare_vat_return(KEY, %L, %L, 1)', b.c, b.r)), 'unsupported', 'a scheme this app cannot calculate') from t, b;
update public.companies set vat_features = '{}' where id = (select c from b); select is(tests.act(ann, format('select api.prepare_vat_return(KEY, %L, %L, 1)', b.c, b.r)), 'ok', 'without it, yesterday is over') from t, b;
create temp table g as select tests.val(ann, format('select api.create_company(gen_random_uuid(), %L, ''Gamma'', null, null, false, null, ''{}'', 4, 1)', (select id from public.organisations where name = 'Alpha Org')))::uuid c from t;
select is(tests.act(ann, format('select api.create_vat_return(KEY, %L, ''2025-01-01'', ''2025-03-31'')', g.c)), 'not_vat_registered', 'no returns without registration') from t, g; select is(tests.act(ann, format('select api.add_vat_adjustment(KEY, %L, ''other'', 1, 5, ''2025-01-01'', %L, null, null, null, ''x'')', g.c, tests.acc(g.c, '7100'))), 'not_vat_registered', 'or adjustments') from t, g;
-- Relief runs out four years and six months after the debt was due.
create temp table e as select tests.new_company(ann, 'Delta') c, null::uuid k, null::text r, null::text i from t; update public.companies set separate_approver = false where id = (select c from e); update e set k = tests.contact(ann, e.c, 'K', true, false) from t;
update e set i = tests.doc(ann, e.c, 'invoice', e.k, '2020-01-01', '{"due_date": "2020-01-01"}', '4000:1:10000:standard'), r = tests.act(ann, format('select api.create_vat_return(KEY, %L, ''2020-01-01'', ''2020-03-31'')', e.c)) from t;
select tests.act(ann, format('select api.prepare_vat_return(KEY, %L, %L, 1)', e.c, e.r)) from t, e; select tests.act(ann, format('select api.approve_vat_return(KEY, %L, %L, 2)', e.c, e.r)) from t, e; select tests.act(ann, format('select api.write_off(KEY, %L, %L, ''2020-07-01'', 12000, ''Gone'')', e.c, e.i)) from t, e;
create function pg_temp.late(d text) returns text language sql as $$ select tests.act(ann, format('select api.add_vat_adjustment(KEY, %L, ''bad_debt_relief'', 4, 2000, %L, %L, %L, null, null, ''x'')', e.c, d, tests.acc(e.c, '8110'), e.i)) from t, e $$;
select is(pg_temp.late('2024-07-02'), 'not_allowed_yet', 'a day too late'); select is(pg_temp.late('2024-07-01') ~ '^[0-9a-f-]{36}$', true, 'the last day');
select * from finish(); rollback;
