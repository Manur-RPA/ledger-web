begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('bob@b.test') bob, null::uuid ca, null::uuid cb;
update t set ca = tests.new_company(ann, 'Alpha'), cb = tests.new_company(bob, 'Beta');
select tests.val(ann, format('select api.invite_member(gen_random_uuid(), %L, ''x@a.test'', ''readonly'')', ca)) from t;

-- Ann has a ledger, a draft and a locked period to steal.
create temp table led as select (tests.val(ann, format('select api.save_journal_draft(gen_random_uuid(), %L, null, null, ''manual'', ''2025-05-05'', ''Secret'', %L, true)', ca, tests.lines(ca, '7100:500:0', '1200:0:500')))::jsonb ->> 'journal_id')::uuid j,
  (tests.val(ann, format('select api.save_journal_draft(gen_random_uuid(), %L, null, null, ''manual'', ''2025-05-05'', ''Secret draft'', %L, false)', ca, tests.lines(ca, '7100:500:0', '1200:0:500')))::jsonb ->> 'draft_id')::uuid d, tests.acc(ca, '7100') a from t;
select is(tests.try(ann, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-04-01'', ''locked'', null)', ca)), 'ok', 'set up') from t;
select is(tests.try(ann, format('select api.save_journal_draft(gen_random_uuid(), %L, null, null, ''opening'', ''2025-04-30'', null, %L, false)', ca, tests.lines(ca, '1200:500:0', '3000:0:500'))), 'ok', 'set up') from t;

-- And a customer, an invoice, a draft bill, a payment and its allocation. The bill waits so every step can be attacked.
create temp table trade as select tests.contact(ann, ca, 'Secret customer', true, true) c from t;
alter table trade add inv text, add draft text, add pay text, add alloc uuid;
update trade set inv = tests.doc(ann, ca, 'invoice', c, '2025-06-05', '{}', '4000:1:10000:standard'), draft = tests.doc(ann, ca, 'bill', c, '2025-06-05', '{"submit": false}', '7100:1:10000:standard') from t;
update trade set pay = tests.pay(ann, ca, 'sales', c, '2025-06-06', 5000, tests.to_docs(inv || '=5000')) from t; update trade set alloc = (select id from public.allocations);

-- And a bank statement: one matched line, one waiting, an item brought forward and a finished reconciliation.
create temp table bank as select tests.bank(ann, ca, '1200', '2025-06-06|IN|5000', '2025-06-20|OUT|-100') imp, null::text m, null::text i, null::text rec, null::uuid l, null::uuid l1 from t;
update bank set imp = (select id from public.bank_imports), l = tests.bl(ca, 'OUT'), l1 = tests.bl(ca, 'IN'), m = tests.match(ann, ca, '1200', array[tests.bl(ca, 'IN')], (select journal_id from public.payments where id = trade.pay::uuid)) from t, trade;
insert into public.bank_opening_items (company_id, account_id, item_date, description, amount, created_by) select ca, tests.acc(ca, '1200'), '2025-01-01', 'Secret cheque', 1, ann from t;
insert into public.bank_reconciliations (company_id, account_id, number, statement_date, statement_balance, ledger_balance, outstanding, items, completed_by) select ca, tests.acc(ca, '1200'), 1, '2025-01-01', 0, 0, 0, '[]', ann from t;

-- And a VAT return and an adjustment.
create temp table vat as select tests.act(ann, format('select api.create_vat_return(KEY, %L, ''2025-04-01'', ''2025-06-30'')', ca)) r, tests.act(ann, format('select api.add_vat_adjustment(KEY, %L, ''other'', 1, 500, ''2025-06-05'', %L, null, null, null, ''Secret'')', ca, tests.acc(ca, '7100'))) a from t;

-- And a product, a file, a term and a method.
create temp table lists as select tests.act(ann, format('select api.save_item(KEY, %L, null, null, ''{"name": "Secret item"}'')', ca)) i, tests.act(ann, format('select api.add_attachment(KEY, %L, ''contact'', %L, ''s.txt'', ''text/plain'', ''c2VjcmV0'')', ca, trade.c)) f, (select id from public.payment_terms where company_id = ca and days = 7) pt, (select id from public.payment_methods where company_id = ca and name = 'Cash') pm from t, trade;
-- And a quote, two repeating entries and a bank rule.
create temp table seven as select tests.act(ann, format('select api.save_quote(KEY, %L, null, null, %L, true)', ca, jsonb_build_object('contact_id', trade.c, 'doc_date', '2025-06-05', 'lines', jsonb_build_array(jsonb_build_object('description', 'Secret', 'quantity', '1', 'unit_price', 100, 'account_id', tests.acc(ca, '4000'), 'vat_code', 'zero'))))) q,
  tests.act(ann, format('select api.save_repeat(KEY, %L, null, null, ''journal'', ''Secret rent'', %L, %L)', ca, jsonb_build_object('description', 'Secret', 'lines', tests.lines(ca, '7100:500:0', '1200:0:500')), jsonb_build_object('every', 1, 'unit', 'month', 'next_date', current_date + 5))) r,
  tests.act(ann, format('select api.save_bank_rule(KEY, %L, null, null, %L)', ca, jsonb_build_object('name', 'Secret rule', 'direction', 'out', 'match_how', 'contains', 'match_text', 'nothing', 'account_id', tests.acc(ca, '7100')))) b from t, trade;

-- Reading: Bob owns his own company and must see nothing of Ann's, table by table.
select is(tests.val(ann, format('select count(*) from public.companies where id = %L', ca)), '1', 'Ann sees her own company') from t;
select is(tests.val(ann, 'select count(*) from public.companies'), '1', 'Ann sees only her own company') from t;
select is(tests.val(bob, format('select count(*) from public.companies where id = %L', ca)), '0', 'Bob cannot see companies') from t;
select is(tests.val(bob, format('select count(*) from public.company_members where company_id = %L', ca)), '0', 'Bob cannot see company members') from t;
select is(tests.val(ann, format('select count(id) from public.invitations where company_id = %L', ca)), '1', 'Ann sees her invitation') from t;
select is(tests.val(bob, format('select count(id) from public.invitations where company_id = %L', ca)), '0', 'Bob cannot see invitations') from t;
select is(tests.val(bob, 'select count(*) from public.organisations'), '1', 'Bob sees only his own organisation') from t;
select is(tests.val(bob, format('select count(*) from public.organisation_members where user_id = %L', ann)), '0', 'Bob cannot see organisation members') from t;
select is(tests.val(bob, format('select count(*) from public.profiles where id = %L', ann)), '0', 'Bob cannot see profiles of strangers') from t;
select is(tests.try(bob, 'select * from public.audit_log'), '42501', 'nobody reads the audit table directly') from t;
select is(tests.try(bob, 'select token_hash from public.invitations'), '42501', 'token hashes stay hidden') from t;

select is(tests.val(bob, format('select count(*) from public.%I where company_id = %L', x, ca)), '0', 'Bob cannot see ' || x) from t, unnest(array['accounts', 'accounting_periods', 'journals', 'journal_lines', 'journal_drafts', 'opening_balances', 'contacts', 'documents', 'payments', 'allocations', 'bank_imports', 'bank_lines', 'bank_matches', 'bank_match_lines', 'bank_match_entries', 'bank_opening_items', 'bank_reconciliations', 'vat_returns', 'vat_adjustments', 'items', 'attachments', 'payment_terms', 'payment_methods']) x;
select isnt(tests.val(ann, format('select count(*) from public.%I where company_id = %L', x, ca)), '0', 'though Ann has ' || x) from t, unnest(array['accounts', 'accounting_periods', 'journals', 'journal_lines', 'journal_drafts', 'contacts', 'documents', 'payments', 'allocations', 'bank_imports', 'bank_lines', 'bank_matches', 'bank_match_lines', 'bank_match_entries', 'bank_opening_items', 'bank_reconciliations', 'vat_returns', 'vat_adjustments', 'items', 'attachments', 'payment_terms', 'payment_methods']) x;
select is(tests.val(ann, format('select count(*) from public.%I', x), 'aal1'), '0', 'a password alone reads nothing from ' || x) from t, unnest(array['accounts', 'accounting_periods', 'journals', 'journal_lines', 'journal_drafts', 'contacts', 'documents', 'payments', 'allocations', 'bank_imports', 'bank_lines', 'bank_matches', 'bank_match_lines', 'bank_match_entries', 'bank_opening_items', 'bank_reconciliations', 'vat_returns', 'vat_adjustments', 'items', 'attachments', 'payment_terms', 'payment_methods']) x;

-- Writing directly is refused for every table, even to an owner of the company.
select is(tests.try(ann, format('insert into public.%I default values', r)), '42501', 'no direct insert into ' || r) from t, (select relname r from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r') x;
select is(tests.try(ann, format('delete from public.%I', r)), '42501', 'no direct delete from ' || r) from t, (select relname r from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r') x;
select is(tests.try(ann, format('update public.%I set %I = %I', c.relname, a.attname, a.attname)), '42501', 'no direct update of ' || c.relname) from t, pg_class c join pg_attribute a on a.attrelid = c.oid and a.attnum = 2 where c.relnamespace = 'public'::regnamespace and c.relkind = 'r';

-- Every action aimed at Ann's company or organisation fails for Bob. A new function must be added here or the last check fails.
create temp table attack (fn text, sql text, want text);
insert into attack select v.* from t, led, trade, bank, vat, lists, seven, (select id from public.organisations where name = 'Alpha Org') o, (select id from public.invitations) i, lateral (values
  ('create_company', format('select api.create_company(gen_random_uuid(), %L, ''x'', null, null, false, null, ''{}'', 4, 1)', o.id), 'not_allowed'),
  ('update_company', format('select api.update_company(gen_random_uuid(), %L, 1, ''x'', null, null, false, null, ''{}'', 4, 1, true)', ca), 'not_found'),
  ('invite_member', format('select api.invite_member(gen_random_uuid(), %L, ''b@b.test'', ''owner'')', ca), 'not_found'),
  ('revoke_invitation', format('select api.revoke_invitation(gen_random_uuid(), %L)', i.id), 'not_found'),
  ('change_member_role', format('select api.change_member_role(gen_random_uuid(), %L, %L, ''owner'')', ca, bob), 'not_found'),
  ('remove_member', format('select api.remove_member(gen_random_uuid(), %L, %L)', ca, ann), 'not_found'),
  ('list_audit_events', format('select * from api.list_audit_events(%L)', ca), 'not_found'),
  ('create_account', format('select api.create_account(gen_random_uuid(), %L, ''7999'', ''x'', ''operating_expense'', null, false, ''none'')', ca), 'not_found'),
  ('update_account', format('select api.update_account(gen_random_uuid(), %L, %L, ''7100'', ''x'', ''operating_expense'', null, ''none'', true)', ca, led.a), 'not_found'),
  ('delete_account', format('select api.delete_account(gen_random_uuid(), %L, %L)', ca, led.a), 'not_found'),
  ('set_period_status', format('select api.set_period_status(gen_random_uuid(), %L, ''2025-04-01'', ''open'', ''x'')', ca), 'not_found'),
  ('list_periods', format('select * from api.list_periods(%L, ''2025-05-05'')', ca), 'not_found'),
  ('save_journal_draft', format('select api.save_journal_draft(gen_random_uuid(), %L, null, null, ''manual'', ''2025-06-05'', ''x'', %L, true)', ca, tests.lines(ca, '7100:500:0', '1200:0:500')), 'not_found'),
  ('approve_journal_draft', format('select api.approve_journal_draft(gen_random_uuid(), %L, 1)', led.d), 'not_found'),
  ('reject_journal_draft', format('select api.reject_journal_draft(gen_random_uuid(), %L, 1, ''x'')', led.d), 'not_found'),
  ('withdraw_journal_draft', format('select api.withdraw_journal_draft(gen_random_uuid(), %L, 1)', led.d), 'not_found'),
  ('delete_journal_draft', format('select api.delete_journal_draft(gen_random_uuid(), %L, 1)', led.d), 'not_found'),
  ('reverse_journal', format('select api.reverse_journal(gen_random_uuid(), %L, %L, ''2025-05-05'', ''x'')', ca, led.j), 'not_found'),
  ('set_journal_approval_limit', format('select api.set_journal_approval_limit(gen_random_uuid(), %L, 1, 0)', ca), 'not_found'),
  ('trial_balance', format('select * from api.trial_balance(%L, ''2025-12-31'')', ca), 'not_found'),
  ('general_ledger', format('select * from api.general_ledger(%L, ''2025-01-01'', ''2025-12-31'')', ca), 'not_found'),
  ('account_ledger', format('select * from api.account_ledger(%L, %L, ''2025-01-01'', ''2025-12-31'')', ca, led.a), 'not_found'),
  ('list_journals', format('select * from api.list_journals(%L)', ca), 'not_found'),
  ('list_draft_history', format('select * from api.list_draft_history(%L)', led.d), 'not_found'),
  ('save_contact', format('select api.save_contact(gen_random_uuid(), %L, %L, 1, ''{"name": "x", "is_customer": true}'')', ca, trade.c), 'not_found'),
  ('delete_contact', format('select api.delete_contact(gen_random_uuid(), %L, %L)', ca, trade.c), 'not_found'),
  ('preview_document', format('select api.preview_document(%L, ''invoice'', %L)', ca, jsonb_build_object('contact_id', trade.c, 'doc_date', '2025-06-05', 'lines', jsonb_build_array(jsonb_build_object('description', 'x', 'quantity', '1', 'unit_price', 100, 'account_id', tests.acc(ca, '4000'), 'vat_code', 'standard')))), 'not_found'),
  ('save_document', format('select api.save_document(gen_random_uuid(), %L, null, null, ''invoice'', %L, true)', ca, jsonb_build_object('contact_id', trade.c, 'doc_date', '2025-06-05', 'lines', jsonb_build_array(jsonb_build_object('description', 'x', 'quantity', '1', 'unit_price', 100, 'account_id', tests.acc(ca, '4000'), 'vat_code', 'standard')))), 'not_found'),
  ('approve_document', format('select api.approve_document(gen_random_uuid(), %L, 1)', trade.draft), 'not_found'),
  ('reject_document', format('select api.reject_document(gen_random_uuid(), %L, 1, ''x'')', trade.draft), 'not_found'),
  ('withdraw_document', format('select api.withdraw_document(gen_random_uuid(), %L, 1)', trade.draft), 'not_found'),
  ('delete_document', format('select api.delete_document(gen_random_uuid(), %L, 1)', trade.draft), 'not_found'),
  ('void_document', format('select api.void_document(gen_random_uuid(), %L, 2, ''2025-06-05'', ''x'')', trade.inv), 'not_found'),
  ('set_document_approval_limit', format('select api.set_document_approval_limit(gen_random_uuid(), %L, 1, 0)', ca), 'not_found'),
  ('record_payment', format('select api.record_payment(gen_random_uuid(), %L, ''sales'', %L, %L, ''2025-06-06'', 5, null, ''[]'')', ca, trade.c, tests.acc(ca, '1200')), 'not_found'),
  ('allocate', format('select api.allocate(gen_random_uuid(), %L, ''payment'', %L, %L)', ca, trade.pay, tests.to_docs(trade.inv || '=5')), 'not_found'),
  ('remove_allocation', format('select api.remove_allocation(gen_random_uuid(), %L, %L)', ca, trade.alloc), 'not_found'),
  ('record_refund', format('select api.record_refund(gen_random_uuid(), %L, ''payment'', %L, %L, ''2025-06-06'', 5, null)', ca, trade.pay, tests.acc(ca, '1200')), 'not_found'),
  ('write_off', format('select api.write_off(gen_random_uuid(), %L, %L, ''2025-06-06'', 5, ''x'')', ca, trade.inv), 'not_found'),
  ('reverse_payment', format('select api.reverse_payment(gen_random_uuid(), %L, %L, ''2025-06-06'', ''x'')', ca, trade.pay), 'not_found'),
  ('save_opening_item', format('select api.save_opening_item(gen_random_uuid(), %L, ''invoice'', %L, ''2025-01-01'', null, ''x'', 5)', ca, trade.c), 'not_found'),
  ('list_vat_codes', format('select * from api.list_vat_codes(%L, ''2025-06-05'')', ca), 'not_found'),
  ('list_contacts', format('select * from api.list_contacts(%L, ''sales'')', ca), 'not_found'),
  ('list_documents', format('select * from api.list_documents(%L)', ca), 'not_found'),
  ('list_payments', format('select * from api.list_payments(%L)', ca), 'not_found'),
  ('list_open_items', format('select * from api.list_open_items(%L, %L)', ca, trade.c), 'not_found'),
  ('list_allocations', format('select * from api.list_allocations(%L, %L)', ca, trade.inv), 'not_found'),
  ('aged_balances', format('select * from api.aged_balances(%L, ''sales'', ''2025-12-31'')', ca), 'not_found'),
  ('control_check', format('select * from api.control_check(%L, ''2025-12-31'')', ca), 'not_found'),
  ('opening_progress', format('select * from api.opening_progress(%L)', ca), 'not_found'),
  ('list_document_history', format('select * from api.list_document_history(%L)', trade.inv), 'not_found'),
  ('set_bank_details', format('select api.set_bank_details(gen_random_uuid(), %L, %L, ''1234'')', ca, tests.acc(ca, '1200')), 'not_found'),
  ('save_bank_opening_item', format('select api.save_bank_opening_item(gen_random_uuid(), %L, %L, ''2025-01-01'', ''x'', 5)', ca, tests.acc(ca, '1200')), 'not_found'),
  ('delete_bank_opening_item', format('select api.delete_bank_opening_item(gen_random_uuid(), %L, %L)', ca, gen_random_uuid()), 'not_found'),
  ('import_bank_statement', format('select api.import_bank_statement(gen_random_uuid(), %L, %L, ''x'', %L, ''[{"date": "2025-06-06", "amount": 5}]'')', ca, tests.acc(ca, '1200'), repeat('a', 64)), 'not_found'),
  ('remove_bank_import', format('select api.remove_bank_import(gen_random_uuid(), %L, %L, ''x'')', ca, bank.imp), 'not_found'),
  ('match_bank_lines', format('select api.match_bank_lines(gen_random_uuid(), %L, %L, %L, ''[]'')', ca, tests.acc(ca, '1200'), array[bank.l]), 'not_found'),
  ('pay_from_bank', format('select api.pay_from_bank(gen_random_uuid(), %L, %L, %L, ''[]'')', ca, bank.l, trade.c), 'not_found'),
  ('code_bank_line', format('select api.code_bank_line(gen_random_uuid(), %L, %L, ''[]'')', ca, bank.l), 'not_found'),
  ('record_transfer', format('select api.record_transfer(gen_random_uuid(), %L, %L, %L, ''2025-06-06'', 5, null)', ca, tests.acc(ca, '1200'), tests.acc(ca, '1230')), 'not_found'),
  ('transfer_from_bank', format('select api.transfer_from_bank(gen_random_uuid(), %L, %L, %L)', ca, bank.l, tests.acc(ca, '1230')), 'not_found'),
  ('undo_bank_match', format('select api.undo_bank_match(gen_random_uuid(), %L, %L, ''x'')', ca, bank.m), 'not_found'),
  ('exclude_bank_lines', format('select api.exclude_bank_lines(gen_random_uuid(), %L, %L, %L, ''x'')', ca, tests.acc(ca, '1200'), array[bank.l]), 'not_found'),
  ('restore_bank_line', format('select api.restore_bank_line(gen_random_uuid(), %L, %L)', ca, bank.l), 'not_found'),
  ('finish_reconciliation', format('select api.finish_reconciliation(gen_random_uuid(), %L, %L, ''2025-06-10'', 5000)', ca, tests.acc(ca, '1200')), 'not_found'),
  ('undo_reconciliation', format('select api.undo_reconciliation(gen_random_uuid(), %L, %L, ''x'')', ca, gen_random_uuid()), 'not_found'),
  ('list_bank_accounts', format('select * from api.list_bank_accounts(%L)', ca), 'not_found'),
  ('list_bank_lines', format('select * from api.list_bank_lines(%L, %L)', ca, tests.acc(ca, '1200')), 'not_found'),
  ('list_bank_entries', format('select * from api.list_bank_entries(%L, %L)', ca, bank.l), 'not_found'),
  ('last_bank_coding', format('select * from api.last_bank_coding(%L, %L)', ca, bank.l), 'not_found'),
  ('list_bank_match', format('select * from api.list_bank_match(%L, %L)', ca, bank.l1), 'not_found'),
  ('bank_position', format('select * from api.bank_position(%L, %L, ''2025-06-10'')', ca, tests.acc(ca, '1200')), 'not_found'),
  ('bank_outstanding', format('select * from api.bank_outstanding(%L, %L, ''2025-06-10'')', ca, tests.acc(ca, '1200')), 'not_found'),
  ('list_bank_imports', format('select * from api.list_bank_imports(%L, %L)', ca, tests.acc(ca, '1200')), 'not_found'),
  ('save_payment_term', format('select api.save_payment_term(gen_random_uuid(), %L, %L, ''x'', 9, false, true)', ca, lists.pt), 'not_found'),
  ('save_payment_method', format('select api.save_payment_method(gen_random_uuid(), %L, %L, ''x'', true)', ca, lists.pm), 'not_found'),
  ('set_payment_details', format('select api.set_payment_details(gen_random_uuid(), %L, 1, ''Pay Bob'')', ca), 'not_found'),
  ('save_item', format('select api.save_item(gen_random_uuid(), %L, %L, 1, ''{"name": "x"}'')', ca, lists.i), 'not_found'),
  ('list_items', format('select * from api.list_items(%L)', ca), 'not_found'),
  ('import_accounts', format('select api.import_accounts(gen_random_uuid(), %L, ''[{"path": "x", "subtype": "income"}]'', false)', ca), 'not_found'),
  ('import_items', format('select api.import_items(gen_random_uuid(), %L, ''[{"name": "x"}]'', null, false)', ca), 'not_found'),
  ('add_attachment', format('select api.add_attachment(gen_random_uuid(), %L, ''contact'', %L, ''x.txt'', ''text/plain'', ''eA=='')', ca, trade.c), 'not_found'),
  ('remove_attachment', format('select api.remove_attachment(gen_random_uuid(), %L, %L, ''x'')', ca, lists.f), 'not_found'),
  ('read_attachment', format('select api.read_attachment(%L, %L)', ca, lists.f), 'not_found'),
  ('neighbours', format('select api.neighbours(%L, ''contact'', %L)', ca, trade.c), 'not_found'),
  ('contact_ages', format('select api.contact_ages(%L, %L, ''sales'', ''2025-06-30'')', ca, trade.c), 'not_found'),
  ('create_vat_return', format('select api.create_vat_return(gen_random_uuid(), %L, ''2025-07-01'', ''2025-09-30'')', ca), 'not_found'),
  ('delete_vat_return', format('select api.delete_vat_return(gen_random_uuid(), %L, %L, 1)', ca, vat.r), 'not_found'),
  ('prepare_vat_return', format('select api.prepare_vat_return(gen_random_uuid(), %L, %L, 1)', ca, vat.r), 'not_found'),
  ('reopen_vat_return', format('select api.reopen_vat_return(gen_random_uuid(), %L, %L, 1)', ca, vat.r), 'not_found'),
  ('approve_vat_return', format('select api.approve_vat_return(gen_random_uuid(), %L, %L, 1)', ca, vat.r), 'not_found'),
  ('record_vat_filing', format('select api.record_vat_filing(gen_random_uuid(), %L, %L, 1, ''2025-07-10'', ''x'')', ca, vat.r), 'not_found'),
  ('add_vat_adjustment', format('select api.add_vat_adjustment(gen_random_uuid(), %L, ''other'', 1, 500, ''2025-06-05'', %L, null, null, null, ''x'')', ca, tests.acc(ca, '7100')), 'not_found'),
  ('undo_vat_adjustment', format('select api.undo_vat_adjustment(gen_random_uuid(), %L, %L, ''x'')', ca, vat.a), 'not_found'),
  ('vat_return_figures', format('select api.vat_return_figures(%L, %L)', ca, vat.r), 'not_found'),
  ('vat_return_entries', format('select * from api.vat_return_entries(%L, %L)', ca, vat.r), 'not_found'),
  ('vat_old_debts', format('select * from api.vat_old_debts(%L, ''2025-06-30'')', ca), 'not_found'),
  ('vat_account', format('select * from api.vat_account(%L)', ca), 'not_found'),
  ('profit_and_loss', format('select api.profit_and_loss(%L, ''2025-04-01'', ''2025-06-30'')', ca), 'not_found'),
  ('balance_sheet', format('select api.balance_sheet(%L, ''2025-06-30'')', ca), 'not_found'),
  ('contact_statement', format('select * from api.contact_statement(%L, %L, ''sales'', ''2025-04-01'', ''2025-06-30'')', ca, trade.c), 'not_found'),
  ('unused_credits', format('select * from api.unused_credits(%L, ''2025-06-30'')', ca), 'not_found'),
  ('export_lines', format('select * from api.export_lines(%L, ''2025-04-01'', ''2025-06-30'')', ca), 'not_found'),
  ('check_books', format('select * from api.check_books(%L)', ca), 'not_found'),
  ('save_quote', format('select api.save_quote(gen_random_uuid(), %L, null, null, ''{}'', false)', ca), 'not_found'),
  ('set_quote_status', format('select api.set_quote_status(gen_random_uuid(), %L, 2, ''accepted'')', seven.q), 'not_found'),
  ('quote_to_invoice', format('select api.quote_to_invoice(gen_random_uuid(), %L, 2, ''2025-06-06'')', seven.q), 'not_found'),
  ('delete_quote', format('select api.delete_quote(gen_random_uuid(), %L, 2)', seven.q), 'not_found'),
  ('list_quotes', format('select * from api.list_quotes(%L)', ca), 'not_found'),
  ('list_quote_history', format('select * from api.list_quote_history(%L)', seven.q), 'not_found'),
  ('save_repeat', format('select api.save_repeat(gen_random_uuid(), %L, null, null, ''invoice'', ''x'', ''{}'', ''{}'')', ca), 'not_found'),
  ('run_repeats', format('select api.run_repeats(gen_random_uuid(), %L)', ca), 'not_found'),
  ('skip_repeat', format('select api.skip_repeat(gen_random_uuid(), %L, %L, 1)', ca, seven.r), 'not_found'),
  ('set_repeat_status', format('select api.set_repeat_status(gen_random_uuid(), %L, %L, 1, ''paused'')', ca, seven.r), 'not_found'),
  ('delete_repeat', format('select api.delete_repeat(gen_random_uuid(), %L, %L, 1)', ca, seven.r), 'not_found'),
  ('list_repeats', format('select * from api.list_repeats(%L)', ca), 'not_found'),
  ('repeats_due', format('select api.repeats_due(%L)', ca), 'not_found'),
  ('save_bank_rule', format('select api.save_bank_rule(gen_random_uuid(), %L, null, null, ''{}'')', ca), 'not_found'),
  ('move_bank_rule', format('select api.move_bank_rule(gen_random_uuid(), %L, %L, true)', ca, seven.b), 'not_found'),
  ('delete_bank_rule', format('select api.delete_bank_rule(gen_random_uuid(), %L, %L)', ca, seven.b), 'not_found'),
  ('list_bank_rules', format('select * from api.list_bank_rules(%L)', ca), 'not_found'),
  ('preview_bank_rules', format('select * from api.preview_bank_rules(%L, %L)', ca, tests.acc(ca, '1200')), 'not_found'),
  ('apply_bank_rules', format('select api.apply_bank_rules(gen_random_uuid(), %L, %L, false)', ca, tests.acc(ca, '1200')), 'not_found'),
  ('create_api_key', format('select api.create_api_key(gen_random_uuid(), %L, ''x'', ''{read}'', 90)', ca), 'not_found'),
  ('replace_api_key', format('select api.replace_api_key(gen_random_uuid(), %L, %L)', ca, gen_random_uuid()), 'not_found'),
  ('stop_api_key', format('select api.stop_api_key(gen_random_uuid(), %L, %L)', ca, gen_random_uuid()), 'not_found'),
  ('list_api_keys', format('select * from api.list_api_keys(%L)', ca), 'not_found'),
  ('list_api_requests', format('select * from api.list_api_requests(%L)', ca), 'not_found'),
  ('create_test_company', format('select api.create_test_company(gen_random_uuid(), %L)', ca), 'not_found'),
  ('import_contacts', format('select api.import_contacts(gen_random_uuid(), %L, ''sales'', ''[{"name": "x"}]'', true)', ca), 'not_found'),
  ('import_opening_items', format('select api.import_opening_items(gen_random_uuid(), %L, ''sales'', ''[{}]'', true)', ca), 'not_found'),
  ('import_opening_balances', format('select api.import_opening_balances(gen_random_uuid(), %L, ''2025-03-31'', ''[{}]'', true)', ca), 'not_found'),
  ('staff_set_licence', format('select api.staff_set_licence(gen_random_uuid(), %L, current_date, 1, 1, null)', ca), 'not_found'),
  ('staff_end_licence', format('select api.staff_end_licence(gen_random_uuid(), %L)', ca), 'not_found'),
  ('staff_companies', 'select * from api.staff_companies()', 'not_found'),
  ('start_email', format('select api.start_email(gen_random_uuid(), %L, ''invoice'', %L, ''x@y.test'')', ca, trade.inv), 'not_found'),
  ('finish_email', format('select api.finish_email(gen_random_uuid(), %L, %L, true, ''x'', null)', ca, gen_random_uuid()), 'not_found'),
  ('list_emails', format('select * from api.list_emails(%L, %L)', ca, trade.inv), 'not_found'),
  ('home_trends', format('select api.home_trends(%L)', ca), 'not_found'),
  ('home', format('select api.home(%L)', ca), 'not_found'),
  ('accept_invitation', 'select api.accept_invitation(gen_random_uuid(), ''guess'')', 'invitation_invalid')) v;
select is(tests.try(bob, sql), want, 'another customer cannot use ' || fn) from t, attack;
select is(tests.try(ann, sql, 'aal1'), 'two_step_required', 'a password alone cannot use ' || fn) from t, attack;
select is(tests.try(null, sql, 'aal2', 'anon'), '42501', 'a visitor cannot use ' || fn) from attack;
select is(tests.try(null, sql), 'not_signed_in', 'a token without a user cannot use ' || fn) from attack;
select is_empty($$select proname::text from pg_proc where pronamespace = 'api'::regnamespace and proname not in ('create_organisation', 'update_profile', 'make_recovery_codes', 'recovery_codes_left', 'use_recovery_code') except select fn from attack$$, 'every action is covered above');
select is(tests.try(ann, 'select api.create_organisation(gen_random_uuid(), ''x'')', 'aal1'), 'two_step_required', 'a password alone cannot create an organisation') from t;
select is(tests.try(ann, 'select api.update_profile(''x'')', 'aal1'), 'two_step_required', 'a password alone cannot change a profile') from t;

-- A password without the second step reads nothing.
select is(tests.val(ann, format('select count(*) from public.%I', x), 'aal1'), '0', 'a password alone reads nothing from ' || x) from t, unnest(array['companies', 'company_members', 'organisations', 'organisation_members']) x;
select is(tests.val(ann, 'select count(id) from public.invitations', 'aal1'), '0', 'a password alone reads no invitations') from t;
select is(tests.val(ann, 'select count(*) from public.companies', 'AAL2 '), '0', 'a malformed two-step claim does not count') from t;
-- Bob can't reach Ann's records by naming them inside his own company either.
select is(tests.try(bob, format('select api.save_journal_draft(gen_random_uuid(), %L, null, null, ''manual'', ''2025-06-05'', ''x'', %L, true)', cb, tests.lines(ca, '7100:500:0', '1200:0:500'))), 'account_not_found', 'accounts of another company cannot be posted to') from t;
select is(tests.try(bob, format('select api.reverse_journal(gen_random_uuid(), %L, %L, ''2025-06-05'', ''x'')', cb, j)), 'not_found', 'a journal of another company cannot be reversed') from t, led;
select is(tests.try(bob, format('select api.update_account(gen_random_uuid(), %L, %L, ''7100'', ''x'', ''operating_expense'', null, ''none'', true)', cb, a)), 'not_found', 'an account of another company cannot be changed') from t, led;
select is(tests.try(bob, format('select api.create_account(gen_random_uuid(), %L, ''7999'', ''x'', ''operating_expense'', %L, false, ''none'')', cb, a)), 'account_not_found', 'an account cannot sit under one from another company') from t, led;
select is(tests.try(bob, format('select * from api.account_ledger(%L, %L, ''2025-01-01'', ''2025-12-31'')', cb, a)), 'not_found', 'an account of another company cannot be viewed') from t, led;
select is(tests.try(bob, format('select api.save_journal_draft(gen_random_uuid(), %L, %L, 1, ''manual'', ''2025-06-05'', ''x'', ''[]'', false)', cb, d)), 'not_found', 'a draft of another company cannot be changed') from t, led;
-- Naming Ann's records inside Bob's own company.
create temp table own as select tests.contact(bob, cb, 'Own', true, true) c, null::text inv, null::text pay from t; update own set inv = tests.doc(bob, cb, 'invoice', c, '2025-06-05', '{}', '4000:1:10000:standard') from t; update own set pay = tests.pay(bob, cb, 'sales', c, '2025-06-06', 5000) from t;
select is(tests.doc(bob, cb, 'invoice', trade.c, '2025-06-05', '{}', '4000:1:10000:standard'), 'contact_not_found', 'a contact of another company cannot be invoiced') from t, trade;
select is(tests.act(bob, format('select api.save_document(KEY, %L, null, null, ''invoice'', %L, true)', cb, jsonb_build_object('contact_id', own.c, 'doc_date', '2025-06-05', 'lines', jsonb_build_array(jsonb_build_object('description', 'x', 'quantity', '1', 'unit_price', 100, 'account_id', tests.acc(ca, '4000'), 'vat_code', 'standard'))))), 'account_not_found', 'an account of another company cannot be used') from t, own;
select is(tests.act(bob, format('select api.save_document(KEY, %L, %L, 1, ''bill'', ''{}'', true)', cb, trade.draft)), 'not_found', 'a draft of another company cannot be saved') from t, trade;
select is(tests.pay(bob, cb, 'sales', trade.c, '2025-06-06', 5), 'contact_not_found', 'or paid by') from t, trade;
select is(tests.pay(bob, cb, 'sales', own.c, '2025-06-06', 5, tests.to_docs(trade.inv || '=5')), 'not_found', 'or its invoice settled') from t, trade, own;
select is(tests.act(bob, format('select api.record_payment(KEY, %L, ''sales'', %L, %L, ''2025-06-06'', 5, null, ''[]'')', cb, own.c, tests.acc(ca, '1200'))), 'account_not_found', 'or its bank account used') from t, own;
select is(tests.act(bob, format('select api.allocate(KEY, %L, ''payment'', %L, %L)', cb, own.pay, tests.to_docs(trade.inv || '=5'))), 'not_found', 'money cannot be allocated to it') from t, trade, own;
select is(tests.act(bob, format('select api.allocate(KEY, %L, ''payment'', %L, %L)', cb, trade.pay, tests.to_docs(own.inv || '=5'))), 'not_found', 'or from it') from t, trade, own;
select is(tests.act(bob, format('select api.remove_allocation(KEY, %L, %L)', cb, trade.alloc)), 'not_found', 'its allocations cannot be removed') from t, trade;
select is(tests.act(bob, format('select api.reverse_payment(KEY, %L, %L, ''2025-06-06'', ''x'')', cb, trade.pay)), 'not_found', 'its payments cannot be reversed') from t, trade;
select is(tests.act(bob, format('select api.write_off(KEY, %L, %L, ''2025-06-06'', 5, ''x'')', cb, trade.inv)), 'not_found', 'its invoices cannot be written off') from t, trade;
select is(tests.val(bob, format('select count(*) from api.list_allocations(%L, %L)', cb, trade.inv)), '0', 'its allocations cannot be listed') from t, trade;
select is(tests.val(bob, format('select count(*) from api.list_open_items(%L, %L)', cb, trade.c)), '0', 'its open items cannot be listed') from t, trade;
create temp table mine as select tests.bank(bob, cb, '1200', '2025-06-06|MINE|5000') r from t;
select is(tests.act(bob, format('select api.import_bank_statement(KEY, %L, %L, ''x'', %L, ''[{"date": "2025-06-06", "amount": 5}]'')', cb, tests.acc(ca, '1200'), repeat('b', 64))), 'account_not_found', 'a statement cannot go into another company''s account') from t;
select is(tests.match(bob, cb, '1200', array[bank.l], (select journal_id from public.payments where company_id = cb limit 1)), 'not_found', 'another company''s bank line cannot be matched') from t, bank;
select is(tests.match(bob, cb, '1200', array[tests.bl(cb, 'MINE')], (select journal_id from public.payments where id = trade.pay::uuid)), 'not_found', 'or its entry') from t, trade;
select is(tests.code(bob, cb, bank.l, '7100:100:'), 'not_found', 'or its line coded') from t, bank;
select is(tests.act(bob, format('select api.pay_from_bank(KEY, %L, %L, %L, ''[]'')', cb, tests.bl(cb, 'MINE'), trade.c)), 'contact_not_found', 'or its customer paid from a line') from t, trade;
select is(tests.act(bob, format('select api.transfer_from_bank(KEY, %L, %L, %L)', cb, tests.bl(cb, 'MINE'), tests.acc(ca, '1230'))), 'account_not_found', 'or money moved to its bank account') from t;
select is(tests.act(bob, format('select api.undo_bank_match(KEY, %L, %L, ''x'')', cb, bank.m)), 'not_found', 'or its match undone') from t, bank;
select is(tests.act(bob, format('select api.exclude_bank_lines(KEY, %L, %L, %L, ''x'')', cb, tests.acc(cb, '1200'), array[bank.l])), 'not_found', 'or its line hidden') from t, bank;
select is(tests.act(bob, format('select api.remove_bank_import(KEY, %L, %L, ''x'')', cb, bank.imp)), 'not_found', 'or its statement removed') from t, bank;
select is(tests.val(bob, format('select count(*) from api.list_bank_match(%L, %L)', cb, bank.l1)), '0', 'or its match read') from t, bank;
select is(tests.try(bob, format('select * from api.list_bank_entries(%L, %L)', cb, bank.l)), 'not_found', 'or its entries listed') from t, bank;
select is(tests.act(bob, format('select api.%s(KEY, %L, %L, 1)', f, cb, vat.r)), 'not_found', 'another company''s VAT return is out of reach of ' || f) from t, vat, unnest(array['prepare_vat_return', 'reopen_vat_return', 'approve_vat_return', 'delete_vat_return']) f;
select is(tests.act(bob, format('select api.record_vat_filing(KEY, %L, %L, 1, ''2025-07-10'', ''x'')', cb, vat.r)), 'not_found', 'or of a filing') from t, vat;
select is(tests.act(bob, format('select api.undo_vat_adjustment(KEY, %L, %L, ''x'')', cb, vat.a)), 'not_found', 'or its adjustment undone') from t, vat;
select is(tests.act(bob, format('select api.add_vat_adjustment(KEY, %L, ''other'', 1, 500, ''2025-06-05'', %L, null, null, null, ''x'')', cb, tests.acc(ca, '7100'))), 'account_not_found', 'or its account adjusted') from t;
select is(tests.act(bob, format('select api.add_vat_adjustment(KEY, %L, ''bad_debt_relief'', 4, 500, ''2025-06-05'', %L, %L, null, null, ''x'')', cb, tests.acc(cb, '8110'), trade.inv)), 'not_allowed_yet', 'or its invoice claimed on') from t, trade;
select is(tests.try(bob, format('select api.vat_return_figures(%L, %L)', cb, vat.r)), 'not_found', 'or its figures read') from t, vat; select is(tests.try(bob, format('select * from api.vat_return_entries(%L, %L)', cb, vat.r)), 'not_found', 'or its entries') from t, vat;
select is(tests.try(bob, format('select * from api.contact_statement(%L, %L, ''sales'', ''2025-04-01'', ''2025-06-30'')', cb, trade.c)), 'not_found', 'or its customer''s statement') from t, trade;
select is(tests.try(bob, format('select api.read_attachment(%L, %L)', cb, lists.f)), 'not_found', 'another company''s file cannot be read') from t, lists; select is(tests.act(bob, format('select api.remove_attachment(KEY, %L, %L, ''x'')', cb, lists.f)), 'not_found', 'or removed') from t, lists;
select is(tests.act(bob, format('select api.add_attachment(KEY, %L, %L, %L, ''x.txt'', ''text/plain'', ''eA=='')', cb, z.k, z.rec)), 'not_found', 'or added to its ' || z.k) from t, trade, vat, led, lateral (values ('contact', trade.c::text), ('document', trade.inv), ('payment', trade.pay), ('journal', led.j::text), ('vat_return', vat.r)) z(k, rec);
select is(tests.act(bob, format('select api.save_item(KEY, %L, %L, 1, ''{"name": "x"}'')', cb, lists.i)), 'not_found', 'or its product changed') from t, lists; select is(tests.act(bob, format('select api.save_item(KEY, %L, null, null, %L)', cb, jsonb_build_object('name', 'x', 'sales_account_id', tests.acc(ca, '4000')))), 'account_not_found', 'or its account used') from t;
select is(tests.try(bob, format('select api.preview_document(%L, ''expense'', %L)', cb, jsonb_build_object('doc_date', '2025-06-01', 'bank_account_id', tests.acc(cb, '1200'), 'lines', jsonb_build_array(jsonb_build_object('item_id', lists.i, 'description', 'x', 'quantity', '1', 'unit_price', 100, 'account_id', tests.acc(cb, '7100'), 'vat_code', 'zero'))))), 'not_found', 'or its product put on a line') from t, lists;
select is(tests.act(bob, format('select api.save_payment_term(KEY, %L, %L, ''x'', 9, false, true)', cb, lists.pt)), 'not_found', 'or its terms') from t, lists; select is(tests.act(bob, format('select api.save_payment_method(KEY, %L, %L, ''x'', true)', cb, lists.pm)), 'not_found', 'or its methods') from t, lists;
select is(tests.val(bob, format('select api.neighbours(%L, ''document'', %L)', cb, trade.inv)), '{"next": null, "previous": null}', 'and nothing shows beside its invoice') from t, trade; select is(tests.try(bob, 'select * from private.attachment_content'), '42501', 'nobody reads files from the table') from t;
create function pg_temp.bobs(sql text, variadic a text[]) returns text language sql as $$ select tests.act((select bob from t), format(sql, variadic a)) $$;
select is(pg_temp.bobs('select api.save_quote(KEY, %L, %L, 2, ''{}'', false)', cb::text, seven.q), 'not_found', 'another company''s quote cannot be changed') from t, seven;
select is(pg_temp.bobs('select api.save_quote(KEY, %L, null, null, %L, false)', cb::text, jsonb_build_object('contact_id', trade.c, 'doc_date', '2025-06-05')::text), 'contact_not_found', 'or its customer quoted') from t, trade;
select is(pg_temp.bobs('select api.' || z.f, cb::text, seven.r), 'not_found', 'or its repeating entry reached: ' || z.f) from t, seven, unnest(array['run_repeats(KEY, %L, %L)', 'skip_repeat(KEY, %L, %L, 1)', 'set_repeat_status(KEY, %L, %L, 1, ''paused'')', 'delete_repeat(KEY, %L, %L, 1)']) z(f);
select is(pg_temp.bobs('select api.save_repeat(KEY, %L, null, null, ''journal'', ''x'', %L, %L)', cb::text, jsonb_build_object('description', 'x', 'lines', tests.lines(ca, '7100:500:0', '1200:0:500'))::text, jsonb_build_object('every', 1, 'unit', 'month', 'next_date', current_date)::text), 'account_not_found', 'or its accounts repeated') from t;
select is(pg_temp.bobs('select api.' || z.f, cb::text, seven.b), 'not_found', 'or its rule reached: ' || z.f) from t, seven, unnest(array['move_bank_rule(KEY, %L, %L, true)', 'delete_bank_rule(KEY, %L, %L)', 'save_bank_rule(KEY, %L, %L, 1, ''{}'')']) z(f);
select is(pg_temp.bobs('select api.save_bank_rule(KEY, %L, null, null, %L)', cb::text, (jsonb_build_object('name', 'x', 'direction', 'out', 'match_how', 'contains', 'match_text', 'nothing', 'account_id', tests.acc(cb, '7100')) || m)::text), 'account_not_found', 'or its accounts used in one') from t, lateral (values (jsonb_build_object('account_id', tests.acc(ca, '7100'))), (jsonb_build_object('bank_id', tests.acc(ca, '1200')))) v(m);
select is(pg_temp.bobs('select api.apply_bank_rules(KEY, %L, %L, false)', cb::text, tests.acc(ca, '1200')::text), 'account_not_found', 'or its bank account coded') from t; select is(tests.val(bob, format('select count(*) from public.%I where company_id = %L', x, ca)), '0', 'or its ' || x || ' read') from t, unnest(array['quotes', 'repeats', 'repeat_runs', 'bank_rules']) x;
select is(pg_temp.bobs('select api.start_email(KEY, %L, %L, %L, ''x@y.test'')', cb::text, z.k, z.r), 'not_found', 'another company''s ' || z.k || ' cannot be emailed') from t, trade, seven, lateral (values ('invoice', trade.inv), ('reminder', trade.inv), ('quote', seven.q)) z(k, r);
select is((select count(*) from public.journals where company_id = ca), 4::bigint, 'Ann''s ledger is unchanged') from t;
select is((select name from public.companies where id = ca), 'Alpha', 'Ann''s company is unchanged after all attacks') from t;
select is((select count(*) from public.company_members where company_id = ca), 1::bigint, 'and has one member') from t;
select * from finish(); rollback;
