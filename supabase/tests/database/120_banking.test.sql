-- Bank statements: importing, matching, coding, transfers and reconciling.
begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('acc@a.test') acc, tests.new_user('bk@a.test') bk, tests.new_user('ro@a.test') ro, null::uuid c, null::uuid cust, null::uuid sup, null::text x, null::text y, null::text z;
update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, acc, 'accountant'), tests.join(ann, c, bk, 'bookkeeper'), tests.join(ann, c, ro, 'readonly') from t;
update t set cust = tests.contact(bk, c, 'Carter', true, false), sup = tests.contact(bk, c, 'Smith', false, true);
create function pg_temp.st(d text) returns text language sql as $$ select status::text from public.bank_lines where id = tests.bl((select c from t), d) $$;
create function pg_temp.undo(u uuid, m text) returns text language sql as $$ select tests.act(u, format('select api.undo_bank_match(KEY, %L, %L, ''Wrong'')', (select c from t), m)) $$;
create function pg_temp.pos(code text, d text) returns text language sql as $$ select tests.val((select ann from t), format('select concat_ws('' '', ledger, cleared, waiting, outstanding) from api.bank_position(%L, %L, %L)', (select c from t), tests.acc((select c from t), code), d)) $$;
create function pg_temp.fin(u uuid, code text, d text, b bigint) returns text language sql as $$ select tests.act(u, format('select api.finish_reconciliation(KEY, %L, %L, %L, %s)', (select c from t), tests.acc((select c from t), code), d, b)) $$;
create function pg_temp.jrn(p text) returns uuid language sql as $$ select journal_id from public.payments where id = p::uuid $$;

-- Importing.
select is(tests.bank(bk, c, '1200', '2025-05-01|OPENING SALE|10000|10000', '2025-05-02|RENT  MAY|-6000|4000', '2025-05-03|FEE|-50|3950')::jsonb - 'import_id', '{"added": 3, "skipped": 0, "duplicates": 0, "balances_follow": true}'::jsonb, 'a bookkeeper imports a statement') from t;
select is(tests.val(ann, format('select concat_ws('' '', line_count, first_date, last_date, opening_balance, closing_balance) from api.list_bank_imports(%L, %L)', c, tests.acc(c, '1200'))), '3 2025-05-01 2025-05-03 0 3950', 'with its dates and balances') from t;
select is((select string_agg(description || amount, ',' order by row_no) from public.bank_lines where company_id = c), 'OPENING SALE10000,RENT MAY-6000,FEE-50', 'lines keep their order and spare spaces go') from t;
select is(tests.bank(bk, c, '1200', '2025-05-01|OPENING SALE|10000|10000', '2025-05-02|RENT  MAY|-6000|4000', '2025-05-03|FEE|-50|3950'), 'already_imported', 'the same file is refused') from t;
select is(tests.bank(bk, c, '1230', '2025-05-01|OPENING SALE|10000|10000', '2025-05-02|RENT  MAY|-6000|4000', '2025-05-03|FEE|-50|3950') like '%"added": 3%', true, 'but fine in another account') from t;
select is(tests.bank(bk, c, '1200', '2025-05-05|NEW|700|4600', '2025-05-03|FEE|-50|3900', '2025-05-03|FEE|-50|3950')::jsonb - 'import_id', '{"added": 3, "skipped": 0, "duplicates": 1, "balances_follow": true}'::jsonb, 'newest first works too, and only the repeat that was there before is flagged') from t;
select is(tests.val(ann, format('select concat_ws('' '', opening_balance, closing_balance, gap) from api.list_bank_imports(%L, %L) where closing_balance = 4600', c, tests.acc(c, '1200'))), '4000 4600 f', 'an overlapping statement is not a gap') from t;
select tests.bank(bk, c, '1230', '2025-05-20|LATER|1|5000') from t; select is(tests.val(ann, format('select string_agg(coalesce(gap, false)::text, '' '' order by first_date) from api.list_bank_imports(%L, %L)', c, tests.acc(c, '1230'))), 'false true', 'but a later one that does not start where the last one ended is') from t;
select is(tests.bank(bk, c, '1200', '2025-05-06|A|100|100', '2025-05-07|B|100|999')::jsonb ->> 'balances_follow', 'false', 'balances that do not add up are flagged') from t;
select is(tests.bank(bk, c, '1200', '2025-05-08|CARD 4929 1234 5678 9012 SHOP|-1', '2025-05-08|REF 12345678 4929123456789012|-2') like '%"added": 2%', true, 'descriptions with card numbers') from t;
select is((select string_agg(description, ',' order by amount desc) from public.bank_lines where company_id = c and amount in (-1, -2)), 'CARD ****9012 SHOP,REF 12345678 ****9012', 'keep only the last four digits') from t;
select is(tests.bank(bk, c, '1200', r), 'invalid_input', why) from t, (values ('2025-02-30|X|5', 'a date must exist'), ('|X|5', 'and be there'), ('2099-01-01|X|5', 'and not be far ahead'), ('2025-05-01|X|1.5', 'an amount is whole pence'), ('2025-05-01|X|', 'and must be there')) v(r, why);
select is(tests.bank(bk, c, '1200', '2025-05-01|X|0'), 'nothing_to_import', 'a file with nothing in it') from t;
select is(tests.bank(bk, c, '7100', '2025-05-01|X|5'), 'account_not_found', 'only bank accounts have statements') from t;
select is(tests.bank(ro, c, '1200', '2025-05-01|X|5'), 'not_allowed', 'a read-only user cannot import') from t;
select throws_ok(format('update public.bank_lines set amount = 1 where company_id = %L', c), 'P0001', 'A bank line cannot be changed or deleted.', 'a bank line cannot be edited, even with full rights') from t;

-- Removing a statement, and hiding a line.
update t set x = (tests.bank(bk, c, '1200', '2025-05-09|OOPS|5')::jsonb ->> 'import_id');
select is(tests.act(bk, format('select api.remove_bank_import(KEY, %L, %L, ''Wrong account'')', c, x)), 'ok', 'a statement put in the wrong account can be removed') from t;
select is(tests.bank(bk, c, '1200', '2025-05-09|OOPS|5') like '%"duplicates": 0%', true, 'and imported again') from t;
select is(tests.act(bk, format('select api.exclude_bank_lines(KEY, %L, %L, %L, '' '')', c, tests.acc(c, '1200'), array[tests.bl(c, 'OOPS')])), 'invalid_input', 'excluding needs a reason') from t;
select is(tests.act(bk, format('select api.exclude_bank_lines(KEY, %L, %L, %L, ''Duplicate'')', c, tests.acc(c, '1200'), array[tests.bl(c, 'OOPS')])), 'ok', 'a line can be excluded') from t;
select is(tests.code(bk, c, tests.bl(c, 'OOPS'), '7100:5:'), 'wrong_status', 'then nothing else can be done with it') from t;
select is(tests.act(bk, format('select api.restore_bank_line(KEY, %L, %L)', c, tests.bl(c, 'OOPS'))), 'ok', 'until it is put back') from t;

-- Posting rules for a bank line.
select tests.bank(bk, c, '1200', '2025-06-01|TRAIN|-1200', '2025-06-01|LAPTOP|-60000', '2025-06-01|INTEREST|75', '2025-06-01|CASH SALE|1200', '2025-06-01|SHOP REFUND|240', '2025-06-01|WE REFUND|-120', '2025-06-01|HMRC|-3000', '2025-06-01|WHO IN|900', '2025-06-01|WHO OUT|-800', '2025-06-01|MIXED|-1700', '2025-06-01|TO PETTY|-2000', '2025-06-01|OWNER|5000') from t;
create temp table v(line text, splits text[], want text, vat text, why text); insert into v values
  ('TRAIN', array['7400:1200:standard'], '1200:-1200 7400:1000 2200:200', 'purchases 1000 200', 'an expense: debit expense and VAT, credit bank'), ('LAPTOP', array['0030:60000:standard'], '1200:-60000 0030:50000 2200:10000', 'purchases 50000 10000', 'or an asset'),
  ('INTEREST', array['4900:75:exempt'], '1200:75 4900:-75', 'sales 75 0', 'income: debit bank, credit income'), ('CASH SALE', array['4000:1200:standard'], '1200:1200 4000:-1000 2200:-200', 'sales 1000 200', 'with VAT when it is due'),
  ('SHOP REFUND', array['7500:240:standard'], '1200:240 7500:-200 2200:-40', 'purchases -200 -40', 'a refund of a cost takes VAT back off purchases'), ('WE REFUND', array['4000:120:standard'], '1200:-120 4000:100 2200:20', 'sales -100 -20', 'a refund of a sale takes it off sales'),
  ('HMRC', array['2200:3000:'], '1200:-3000 2200:3000', null, 'VAT paid to HMRC: debit VAT control, credit bank'), ('WHO IN', array['1999:900:'], '1200:900 1999:-900', null, 'unidentified money in: debit bank, credit suspense'), ('WHO OUT', array['1999:800:'], '1200:-800 1999:800', null, 'unidentified money out: debit suspense, credit bank'),
  ('MIXED', array['7400:1200:standard', '7500:500:zero'], '1200:-1700 7400:1000 2200:200 7500:500', 'purchases 1000 200 purchases 500 0', 'one line can be split'), ('OWNER', array['3000:5000:'], '1200:5000 3000:-5000', null, 'money from the owner');
alter table v add m text; update v set m = tests.code(bk, c, tests.bl(c, line), variadic splits) from t;
select is(tests.match_entries(m), want, why) from v; select is((select string_agg(concat_ws(' ', vat_side, vat_net, vat_amount), ' ' order by line_no) from public.journal_lines l join public.bank_match_entries e on e.journal_id = l.journal_id where e.match_id = v.m::uuid and vat_code is not null), vat, why || ' (VAT)') from v;
update t set x = tests.act(bk, format('select api.transfer_from_bank(KEY, %L, %L, %L)', c, tests.bl(c, 'TO PETTY'), tests.acc(c, '1230'))); select is(tests.match_entries(x), '1230:2000 1200:-2000', 'a transfer: debit the receiving bank, credit the paying bank') from t;
select is(pg_temp.st('TRAIN') || pg_temp.st('TO PETTY'), 'matchedmatched', 'the lines are dealt with') from t;
select is(tests.val(ro, format('select string_agg(concat_ws('' '', part, amount), '','') from api.list_bank_match(%L, %L)', c, tests.bl(c, 'MIXED'))), 'line -1700,journal -1700', 'and anyone can see what they were matched to') from t;

-- Refusals.
select tests.bank(bk, c, '1200', '2025-06-02|TRY|-1000', '2025-06-02|TRY IN|1000') from t;
select is(tests.code(bk, c, tests.bl(c, 'TRY'), variadic s), want, why) from t, (values (array['7100:999:'], 'amounts_differ', 'every penny must go somewhere'), (array['1230:1000:'], 'account_not_found', 'another bank account is a transfer'), (array['1100:1000:'], 'account_controlled', 'trade debtors need a customer'), (array['2110:1000:'], 'account_controlled', 'so do advances'), (array['3900:1000:'], 'account_controlled', 'opening balances are closed'),
  (array['8110:1000:'], 'account_controlled', 'bad debts need a write-off'), (array['2200:1000:standard'], 'invalid_input', 'VAT control has no VAT'), (array['3000:1000:standard'], 'invalid_input', 'nor does capital'), (array['7100:1000:magic'], 'invalid_input', 'the VAT rate must exist'), (array['7100:-1000:'], 'invalid_input', 'amounts are positive')) q(s, want, why);
select is(tests.code(ro, c, tests.bl(c, 'TRY'), '7100:1000:'), 'not_allowed', 'a read-only user cannot code') from t;
select is(tests.act(bk, format('select api.transfer_from_bank(KEY, %L, %L, %L)', c, tests.bl(c, 'TRY'), tests.acc(c, '1200'))), 'invalid_input', 'a transfer needs two accounts') from t;
select is(pg_temp.st('TRY'), 'review', 'a refused line stays for review') from t;

-- Approval limits can't be avoided through the bank page.
select tests.try(ann, format('select api.set_document_approval_limit(gen_random_uuid(), %L, (select version from public.companies where id = %L), 1000)', c, c)) from t; select tests.try(ann, format('select api.set_journal_approval_limit(gen_random_uuid(), %L, (select version from public.companies where id = %L), 800)', c, c)) from t;
select is(tests.code(acc, c, tests.bl(c, 'TRY'), '7100:600:', '7200:400:'), 'needs_approval', 'a large cost, even when split') from t; select is(tests.code(acc, c, tests.bl(c, 'TRY'), '7100:200:', '3000:800:'), 'needs_approval', 'or a large balance sheet entry') from t;
select is(tests.code(acc, c, tests.bl(c, 'TRY'), '1999:1000:') like '%-%-%', true, 'but it can always wait in suspense') from t;
select tests.try(ann, format('select api.set_document_approval_limit(gen_random_uuid(), %L, (select version from public.companies where id = %L), null)', c, c)) from t; select tests.try(ann, format('select api.set_journal_approval_limit(gen_random_uuid(), %L, (select version from public.companies where id = %L), null)', c, c)) from t;

-- Customers and suppliers.
select tests.bank(bk, c, '1200', '2025-06-10|CARTER INV|12000', '2025-06-10|SMITH BILL|-7000', '2025-06-10|CARTER EXTRA|100') from t;
update t set x = tests.doc(bk, c, 'invoice', cust, '2025-06-05', '{}', '4000:1:10000:standard'), y = tests.doc(bk, c, 'bill', sup, '2025-06-05', '{}', '7100:1:6000:zero');
select is(tests.val(ann, format('select suggest_kind || '' '' || suggest_text from api.list_bank_lines(%L, %L, ''review'', ''CARTER INV'')', c, tests.acc(c, '1200'))), 'document INV-0001 Carter', 'the one unpaid invoice for that amount is suggested') from t;
update t set z = tests.act(bk, format('select api.pay_from_bank(KEY, %L, %L, %L, %L)', c, tests.bl(c, 'CARTER INV'), cust, tests.to_docs(x || '=12000'))); select is(tests.match_entries(z), '1200:12000 1100:-12000', 'money in from a customer') from t; select is(tests.left_on(c, x), 0::bigint, 'pays the invoice') from t;
update t set z = tests.act(bk, format('select api.pay_from_bank(KEY, %L, %L, %L, %L)', c, tests.bl(c, 'SMITH BILL'), sup, tests.to_docs(y || '=6000'))); select is(tests.match_entries(z), '1200:-7000 2100:6000 1110:1000', 'money out to a supplier pays the bill and keeps the rest as a prepayment') from t;
select is(tests.act(bk, format('select api.pay_from_bank(KEY, %L, %L, %L, %L)', c, tests.bl(c, 'CARTER EXTRA'), cust, tests.to_docs(x || '=100'))), 'over_allocated', 'a paid invoice cannot be paid again') from t;
select is(tests.act(bk, format('select api.pay_from_bank(KEY, %L, %L, %L, ''[]'')', c, tests.bl(c, 'CARTER EXTRA'), sup)), 'contact_not_found', 'money in comes from customers') from t;

-- Matching to what is already in the books.
update t set x = tests.pay(bk, c, 'sales', cust, '2025-06-12', 300), y = tests.pay(bk, c, 'sales', cust, '2025-06-12', 200), z = tests.pay(bk, c, 'purchases', sup, '2025-06-12', 900);
select tests.bank(bk, c, '1200', '2025-06-13|BANKED TOGETHER|500', '2025-06-14|PART ONE|-400', '2025-06-15|PART TWO|-500', '2025-06-16|ODD|500') from t;
select is(tests.match(bk, c, '1200', array[tests.bl(c, 'BANKED TOGETHER')], pg_temp.jrn(x)), 'amounts_differ', 'the amounts must agree') from t;
update t set x = tests.match(bk, c, '1200', array[tests.bl(c, 'BANKED TOGETHER')], pg_temp.jrn(x), pg_temp.jrn(y)); select is(x like '%-%-%', true, 'one line can match several entries') from t;
select is(tests.match(bk, c, '1200', array[tests.bl(c, 'PART ONE'), tests.bl(c, 'PART TWO')], pg_temp.jrn(z)) like '%-%-%', true, 'and several lines one entry') from t;
select is(tests.match(bk, c, '1200', array[tests.bl(c, 'ODD')], pg_temp.jrn(y)), 'not_found', 'an entry is used once') from t;
select is(tests.match(bk, c, '1200', array[tests.bl(c, 'ODD'), tests.bl(c, 'ODD')], pg_temp.jrn(y)), 'invalid_input', 'a line is listed once') from t;
select is(tests.match(bk, c, '1230', array[tests.bl(c, 'ODD')], pg_temp.jrn(y)), 'not_found', 'and belongs to its own account') from t;
select is((select count(*) from public.journals where company_id = c and source_type = 'bank' and journal_date >= '2025-06-12'), 0::bigint, 'matching posts nothing') from t;
select is(tests.act(acc, format('select api.reverse_payment(KEY, %L, %L, ''2025-06-12'', ''x'')', c, z)), 'bank_matched', 'a matched payment cannot be made to vanish') from t;
select is(tests.act(acc, format('select api.reverse_payment(KEY, %L, %L, ''2025-06-18'', ''Bounced'')', c, z)), 'ok', 'but it can bounce later') from t;
select tests.bank(bk, c, '1200', '2025-06-18|BOUNCED|900') from t;
select is(tests.val(ann, format('select suggest_kind || '' '' || suggest_text from api.list_bank_lines(%L, %L, ''review'', ''BOUNCED'')', c, tests.acc(c, '1200'))) like 'journal Reversal of journal%', true, 'and the bounce is suggested for its own bank line') from t;
select is(tests.match(bk, c, '1200', array[tests.bl(c, 'BOUNCED')], (select reversal_journal_id from public.payments where id = z::uuid)) like '%-%-%', true, 'which it matches') from t;
update t set y = tests.doc(bk, c, 'expense', null, '2025-06-20', jsonb_build_object('bank_account_id', tests.acc(c, '1200')), '7400:1:640:zero'); select tests.bank(bk, c, '1200', '2025-06-21|TAXI|-640') from t;
select is(tests.match(bk, c, '1200', array[tests.bl(c, 'TAXI')], (select journal_id from public.documents where id = y::uuid)) like '%-%-%', true, 'an expense matches its bank line') from t;
select is(tests.act(acc, format('select api.void_document(KEY, %L, 2, ''2025-06-30'', ''x'')', y)), 'bank_matched', 'and cannot be voided while it does') from t;

-- The other side of a transfer.
select tests.bank(bk, c, '1230', '2025-06-02|FROM CURRENT|2000') from t;
select is(tests.val(ann, format('select suggest_kind from api.list_bank_lines(%L, %L, ''review'', ''FROM CURRENT'')', c, tests.acc(c, '1230'))), 'journal', 'the transfer is suggested in the other account') from t;
update t set y = tests.match(bk, c, '1230', array[tests.bl(c, 'FROM CURRENT')], (select id from public.journals where company_id = c and source_type = 'transfer')); select is(y like '%-%-%', true, 'so it is recorded once and matched twice') from t;
select is(pg_temp.undo(bk, (select id::text from public.bank_matches where company_id = c and kind = 'transfer')), 'bank_matched', 'the first side cannot be undone while the second is matched') from t;
select is(pg_temp.undo(bk, y), 'ok', 'undoing the second') from t; select is(pg_temp.undo(bk, (select id::text from public.bank_matches where company_id = c and kind = 'transfer')), 'ok', 'then the first') from t;
select is(tests.tb(ann, c, '2025-06-30', '1230'), 0::bigint, 'takes the transfer out of the books') from t;

-- Undoing.
select is(pg_temp.undo(ro, x), 'not_allowed', 'a read-only user cannot undo') from t;
select is(tests.act(bk, format('select api.undo_bank_match(KEY, %L, %L, null)', c, x)), 'invalid_input', 'undoing needs a reason') from t;
select is(pg_temp.undo(bk, x), 'ok', 'undoing a plain match') from t; select is(pg_temp.st('BANKED TOGETHER'), 'review', 'puts the line back') from t;
select is((select count(*) from public.payments where company_id = c and amount in (300, 200) and reversed_on is null), 2::bigint, 'and leaves the payments alone') from t; select is(pg_temp.undo(bk, x), 'wrong_status', 'once') from t;
select is(pg_temp.undo(bk, m), 'ok', 'undoing a coded line') from v, t where line = 'MIXED';
select is((select string_agg(tests.entries(j.id), '') from public.journals j where j.reverses_id = (select created_journal_id from public.bank_matches where id = m::uuid)), '1200:1700 7400:-1000 2200:-200 7500:-500', 'reverses what it posted') from v where line = 'MIXED';
update t set z = (select id::text from public.bank_matches b where company_id = c and kind = 'payment' and amount = 12000); select is(pg_temp.undo(bk, z), 'ok', 'undoing a customer payment') from t;
select is(tests.left_on(c, (select id::text from public.documents where company_id = c and number = 'INV-0001')), 12000::bigint, 'makes the invoice unpaid again') from t; select is(tests.out_of_step(c), 0::bigint, 'and the control accounts still agree') from t;
select is(tests.act(acc, format('select api.reverse_journal(KEY, %L, (select created_journal_id from public.bank_matches where id = %L), ''2025-07-01'', ''x'')', c, (select m from v where line = 'TRAIN'))), 'cannot_reverse', 'a coded line is undone from the bank page only') from t;

-- Reconciling, in a company that moved from another system. The books said 1,000.00; the bank said 1,050.00, because a 50.00 cheque was not cashed yet.
update t set c = tests.new_company(ann, 'Moved'); select tests.join(ann, c, bk, 'bookkeeper') from t;
select is(tests.act(ann, format('select api.save_bank_opening_item(KEY, %L, %L, ''2025-03-20'', ''Cheque 101'', -5000)', c, tests.acc(c, '1200'))), 'no_opening', 'opening balances come first') from t;
select tests.act(ann, format('select api.save_journal_draft(KEY, %L, null, null, ''opening'', ''2025-03-31'', null, %L, true)', c, tests.lines(c, '1200:100000:0', '3100:0:100000'))) from t;
select is(tests.act(bk, format('select api.save_bank_opening_item(KEY, %L, %L, ''2025-03-20'', ''Cheque 101'', -5000)', c, tests.acc(c, '1200'))), 'not_allowed', 'a bookkeeper cannot change where the account started') from t;
update t set x = tests.act(ann, format('select api.save_bank_opening_item(KEY, %L, %L, ''2025-03-20'', ''Cheque 101'', -5000)', c, tests.acc(c, '1200')));
select is(pg_temp.pos('1200', '2025-03-31'), '100000 105000 0 -5000', 'the statement starts at 1,050.00 and the cheque explains why') from t;
select is(tests.bank(bk, c, '1200', '2025-03-30|OLD|1|105000', '2025-04-02|CHQ 101|-5000|100000', '2025-04-10|SALE|2500|102500')::jsonb - 'import_id', '{"added": 2, "skipped": 1, "duplicates": 0, "balances_follow": true}'::jsonb, 'lines from before the opening balances are left out') from t;
select is(tests.match(bk, c, '1200', array[tests.bl(c, 'CHQ 101')], x::uuid) like '%-%-%', true, 'the old cheque matches its line') from t;
select is(tests.act(ann, format('select api.delete_bank_opening_item(KEY, %L, %L)', c, x)), 'bank_matched', 'and then stays on record') from t;
select is(pg_temp.fin(ann, '1200', '2025-04-30', 102500), 'lines_waiting', 'nothing can be left for review') from t; select is(tests.code(bk, c, tests.bl(c, 'SALE'), '4000:2500:zero') like '%-%-%', true, 'the sale is coded') from t;
update t set cust = tests.contact(ann, c, 'Carter', true, true), y = null; update t set y = tests.pay(ann, c, 'purchases', cust, '2025-04-29', 700); update t set z = tests.pay(ann, c, 'sales', cust, '2025-05-02', 60);
select is(pg_temp.pos('1200', '2025-04-30'), '101800 102500 0 -700', 'a payment not on the statement yet is outstanding') from t;
select is(pg_temp.fin(ann, '1200', '2025-04-30', 102501), 'not_reconciled', 'a penny out is refused') from t; select is(pg_temp.fin(bk, '1200', '2025-04-30', 102500), 'not_allowed', 'a bookkeeper cannot finish') from t;
select is(pg_temp.fin(ann, '1200', '2099-01-01', 102500), 'invalid_input', 'nor can anyone reconcile the future') from t; select is(pg_temp.fin(ann, '1200', '2025-03-31', 105000), 'invalid_input', 'or the opening date') from t;
update t set x = pg_temp.fin(ann, '1200', '2025-04-30', 102500); select is(x like '%-%-%', true, 'an exact statement reconciles') from t;
select results_eq(format('select number, ledger_balance, outstanding, items -> 0 ->> ''amount'', jsonb_array_length(items) from public.bank_reconciliations where id = %L', x), $$values (1, 101800::bigint, -700::bigint, '-700', 1)$$, 'and keeps the figures and the outstanding list') from t;
select is(pg_temp.undo(ann, (select b.id::text from public.bank_matches b join public.bank_match_lines l on l.match_id = b.id where l.line_id = tests.bl(c, 'SALE'))), 'bank_reconciled', 'a reconciled line cannot be undone') from t;
select is(tests.act(ann, format('select api.remove_bank_import(KEY, %L, (select id from public.bank_imports where company_id = %L), ''x'')', c, c)), 'bank_matched', 'its statement cannot be removed') from t;
select is(tests.bank(bk, c, '1200', '2025-04-15|LATE|1'), 'nothing_to_import', 'and nothing can be added behind it') from t;
select is(tests.act(ann, format('select api.reverse_journal(KEY, %L, (select id from public.journals where company_id = %L and source_type = ''opening''), ''2025-03-31'', ''x'')', c, c)), 'bank_reconciled', 'the opening balances are fixed too') from t;
select is(tests.act(ann, format('select api.save_bank_opening_item(KEY, %L, %L, ''2025-03-20'', ''x'', 5)', c, tests.acc(c, '1200'))), 'bank_reconciled', 'and so is where it started') from t;
select throws_ok(format('update public.bank_reconciliations set statement_balance = 1 where id = %L', x), 'P0001', 'A finished reconciliation cannot be changed or deleted. Undo it instead.', 'a reconciliation cannot be edited, even with full rights') from t;

-- The next statement: the payment clears, and one entry is dated after its bank line.
select tests.bank(bk, c, '1200', '2025-05-01|PAY OUT|-700|101800', '2025-05-01|EARLY|60|101860') from t;
select is(tests.match(bk, c, '1200', array[tests.bl(c, 'PAY OUT')], pg_temp.jrn(y)) like '%-%-%', true, 'the outstanding payment clears') from t; select is(tests.match(bk, c, '1200', array[tests.bl(c, 'EARLY')], pg_temp.jrn(z)) like '%-%-%', true, 'and a receipt that is dated a day late in the books') from t;
select is(pg_temp.pos('1200', '2025-05-01'), '101800 101860 0 -60', 'on 1 May the bank is ahead of the books') from t;
select is(tests.val(ann, format('select string_agg(kind || '' '' || amount, '','') from api.bank_outstanding(%L, %L, ''2025-05-01'')', c, tests.acc(c, '1200'))), 'timing -60', 'and the timing difference is listed') from t;
select is(pg_temp.fin(ann, '1200', '2025-05-01', 101860) like '%-%-%', true, 'so it reconciles') from t; select is(pg_temp.pos('1200', '2025-05-31'), '101860 101860 0 0', 'and a day later nothing is outstanding') from t;
select is(tests.act(ann, format('select api.undo_reconciliation(KEY, %L, %L, ''x'')', c, x)), 'wrong_status', 'the older reconciliation cannot be undone first') from t;
select is(tests.act(ann, format('select api.undo_reconciliation(KEY, %L, (select id from public.bank_reconciliations where company_id = %L and number = 2), ''Missed one'')', c, c)), 'ok', 'the latest can, with a reason') from t;
select is((select count(*) from public.bank_reconciliations where company_id = c), 2::bigint, 'and it stays in the history') from t; select is(pg_temp.fin(ann, '1200', '2025-05-01', 101860) like '%-%-%', true, 'the same date can be reconciled again') from t;

-- An entry posted into a reconciled month shows up instead of hiding.
select tests.pay(ann, c, 'sales', cust, '2025-04-20', 1) from t; select is(pg_temp.pos('1200', '2025-05-31'), '101861 101860 0 1', 'a late entry becomes outstanding') from t;
-- A payment made and cancelled before the bank saw it isn't outstanding.
update t set y = tests.pay(ann, c, 'sales', cust, '2025-05-10', 33); select is(tests.act(ann, format('select api.reverse_payment(KEY, %L, %L, ''2025-05-20'', ''Mistake'')', c, y)), 'ok', 'a payment is cancelled') from t;
select is(tests.val(ann, format('select string_agg(amount::text, '','') from api.bank_outstanding(%L, %L, ''2025-05-31'')', c, tests.acc(c, '1200'))), '1', 'the pair is left out once both exist') from t; select is(tests.val(ann, format('select string_agg(amount::text, '','') from api.bank_outstanding(%L, %L, ''2025-05-15'')', c, tests.acc(c, '1200'))), '1,33', 'but was outstanding in between') from t;
-- Coding remembers the last time.
select tests.bank(bk, c, '1200', '2025-06-01|CARD 1111 COSTA 01JUN|-300', '2025-06-08|CARD 1111 COSTA 08JUN|-420') from t; select tests.code(bk, c, tests.bl(c, 'CARD 1111 COSTA 01JUN'), '7400:300:standard') from t;
select is(tests.val(ann, format('select a.code || '' '' || x.vat_code from api.last_bank_coding(%L, %L) x join public.accounts a on a.id = x.account_id', c, tests.bl(c, 'CARD 1111 COSTA 08JUN'))), '7400 standard', 'the last account for the same words is offered') from t;
select is(tests.act(ann, format('select api.set_bank_details(KEY, %L, %L, ''12345678'')', c, tests.acc(c, '1200'))), 'invalid_input', 'a full account number is refused') from t; select is(tests.act(ann, format('select api.set_bank_details(KEY, %L, %L, ''5678'')', c, tests.acc(c, '1200'))), 'ok', 'the last four digits are enough') from t;
select is(tests.try(ann, format('select api.delete_account(gen_random_uuid(), %L, %L)', c, tests.acc(c, '1200'))), 'account_in_use', 'a bank account with statements cannot be deleted') from t;

-- Locked books.
select is(tests.try(ann, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-06-01'', ''locked'', null)', c)), 'ok', 'June is locked') from t; select is(tests.code(bk, c, tests.bl(c, 'CARD 1111 COSTA 08JUN'), '7400:420:'), 'period_locked', 'a June line cannot be coded') from t;
select is(pg_temp.undo(bk, (select b.id::text from public.bank_matches b join public.bank_match_lines l on l.match_id = b.id where l.line_id = tests.bl(c, 'CARD 1111 COSTA 01JUN'))), 'ok', 'a June match can still be undone') from t;
select is((select max(journal_date)::text from public.journals where company_id = c and source_type = 'bank' and reverses_id is not null), '2025-07-01', 'with the correction in the first open day') from t;
-- Safeguards that sit behind the ones above.
select throws_ok(format('update public.bank_matches set amount = 1 where company_id = %L and undone_at is null', c), 'P0001', 'A bank match cannot be changed or deleted. Undo it instead.', 'a match cannot be edited, even with full rights') from t;
select throws_ok(format('delete from public.%I where company_id = %L', tab, c), 'P0001', 'A bank match cannot be changed or deleted. Undo it instead.', 'nor can ' || tab || ' lose rows') from t, unnest(array['bank_matches', 'bank_match_lines', 'bank_match_entries']) tab;
update t set c = tests.new_company(ann, 'Pairs'); update t set cust = tests.contact(ann, c, 'Carter', true, true); update t set x = tests.pay(ann, c, 'sales', cust, '2025-05-01', 40), y = tests.pay(ann, c, 'sales', cust, '2025-05-02', 60);
select tests.bank(ann, c, '1200', '2025-05-03|S1|30', '2025-05-03|S2|70', '2025-05-03|TWIN|40', '2025-05-04|MOVE|-500') from t;
select is(tests.match(ann, c, '1200', array[tests.bl(c, 'S1'), tests.bl(c, 'S2')], pg_temp.jrn(x), pg_temp.jrn(y)), 'invalid_input', 'several lines cannot match several entries, even when the totals agree') from t;
create function pg_temp.hint(d text) returns text language sql as $$ select coalesce(tests.val((select ann from t), format('select coalesce(suggest_kind, ''none'') from api.list_bank_lines(%L, %L, null, %L)', (select c from t), tests.acc((select c from t), '1200'), d)), 'none') $$;
select is(pg_temp.hint('TWIN'), 'journal', 'one free entry for the amount is suggested'); select tests.pay(ann, c, 'sales', cust, '2025-05-02', 40) from t; select is(pg_temp.hint('TWIN'), 'none', 'two are not, because it would be a guess');
select tests.doc(ann, c, 'invoice', cust, '2025-05-01', '{}', '4000:1:70:zero') from t; select is(pg_temp.hint('S2'), 'document', 'the same goes for an unpaid invoice'); select tests.doc(ann, c, 'invoice', cust, '2025-05-01', '{}', '4000:1:70:zero') from t; select is(pg_temp.hint('S2'), 'none', 'and for two');
update t set z = tests.act(ann, format('select api.transfer_from_bank(KEY, %L, %L, %L)', c, tests.bl(c, 'MOVE'), tests.acc(c, '1230'))); select tests.bank(ann, c, '1230', '2025-05-05|ARRIVED|500') from t; select tests.match(ann, c, '1230', array[tests.bl(c, 'ARRIVED')], (select created_journal_id from public.bank_matches where id = z::uuid)) from t;
select is(tests.try(ann, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-05-01'', ''locked'', null)', c)), 'ok', 'May is locked') from t; select is(pg_temp.undo(ann, z), 'bank_matched', 'a transfer still cannot be pulled out from under the other account') from t;
select * from finish(); rollback;
