begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('acc@a.test') acc, tests.new_user('zed@a.test') zed, tests.new_user('bk@a.test') bk, null::uuid c;
update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, acc, 'accountant'), tests.join(ann, c, zed, 'accountant'), tests.join(ann, c, bk, 'bookkeeper') from t;
create function pg_temp.lim(u uuid, c uuid, l bigint) returns text language sql as $$ select tests.try(u, format('select api.set_journal_approval_limit(gen_random_uuid(), %L, %s, %L)', c, (select version from public.companies where id = c), l)) $$;
create function pg_temp.last(c uuid) returns public.journal_drafts language sql as $$ select d from public.journal_drafts d where company_id = c order by created_at desc, ctid desc limit 1 $$;
create function pg_temp.newest(c uuid, k text default 'manual') returns uuid language sql as $$ select id from public.journal_drafts where company_id = c and kind::text = k and status <> 'posted' $$;
create function pg_temp.act(u uuid, f text, d uuid, extra text default '', v int default null) returns text language sql as $$ select tests.try(u, format('select api.%I(gen_random_uuid(), %L, %s%s)', f, d, coalesce(v, (select version from public.journal_drafts where id = d)), extra)) $$;
create function pg_temp.edit(u uuid, c uuid, d uuid, sub boolean, variadic l text[]) returns text language sql as $$ select tests.try(u, format('select api.save_journal_draft(gen_random_uuid(), %L, %L, %s, ''manual'', ''2025-05-05'', ''Edited'', %L, %L)', c, d, (select version from public.journal_drafts where id = d), tests.lines(c, variadic l), sub)) $$;

-- The limit.
select is(pg_temp.lim(acc, c, 0), 'not_allowed', 'only an owner sets the limit') from t;
select is(pg_temp.lim(ann, c, -1), 'invalid_input', 'it cannot be negative') from t;
select is(pg_temp.lim(ann, c, 10000), 'ok', 'an owner sets it to £100') from t;
select is(tests.post(acc, c, '2025-05-05', '7100:9999:0', '1200:0:9999'), 'posted', '£99.99 posts straight away') from t;
select is(tests.post(acc, c, '2025-05-05', '7100:10000:0', '1200:0:10000'), 'submitted', '£100.00 waits for approval') from t;
select is(tests.tb(ann, c, '2025-12-31', '7100'), 9999::bigint, 'and is not in the reports yet') from t;
select is(tests.post(acc, c, '2025-05-05', '7100:10001:0', '1200:0:10000'), 'journal_unbalanced', 'a bad journal cannot be sent for approval') from t;
-- Who decides.
select is(pg_temp.act(acc, 'approve_journal_draft', pg_temp.newest(c)), 'needs_other_person', 'the preparer cannot approve it') from t;
select is(pg_temp.act(bk, 'approve_journal_draft', pg_temp.newest(c)), 'not_allowed', 'a bookkeeper cannot approve') from t;
select is(pg_temp.act(zed, 'reject_journal_draft', pg_temp.newest(c), ', '' '''), 'invalid_input', 'a rejection needs a reason') from t;
select is(pg_temp.edit(acc, c, pg_temp.newest(c), false, '7100:1:0', '1200:0:1'), 'wrong_status', 'it cannot be edited while waiting') from t;
select is(pg_temp.act(zed, 'reject_journal_draft', pg_temp.newest(c), ', ''Wrong account'''), 'ok', 'another accountant rejects it') from t;
select is(pg_temp.act(zed, 'approve_journal_draft', pg_temp.newest(c)), 'wrong_status', 'a rejected journal cannot be approved') from t;
-- Zed edits and sends it, so Zed is now a preparer too.
select is(pg_temp.edit(zed, c, pg_temp.newest(c), true, '7200:20000:0', '1200:0:20000'), 'ok', 'it can be corrected and sent again') from t;
select is(pg_temp.act(u, 'approve_journal_draft', pg_temp.newest(c)), 'needs_other_person', 'nobody who worked on it can approve it') from t, unnest(array[acc, zed]) u;
select is(pg_temp.act(ann, 'approve_journal_draft', pg_temp.newest(c), '', 1), 'changed_elsewhere', 'the approver must have seen the latest version') from t;
create temp table d as select pg_temp.newest(c) id from t;
select is(pg_temp.act(ann, 'approve_journal_draft', d.id), 'ok', 'a third person approves it') from t, d;
select results_eq($$select j.created_by, j.posted_by from public.journals j join public.journal_drafts x on x.journal_id = j.id join d on d.id = x.id$$, $$select acc, ann from t$$, 'the journal keeps both people');
select is(pg_temp.act(ann, 'approve_journal_draft', d.id), 'wrong_status', 'it posts once') from t, d;
select is(pg_temp.edit(acc, c, d.id, false, '7100:1:0', '1200:0:1'), 'wrong_status', 'a posted draft cannot be edited') from t, d;
select is(pg_temp.act(acc, 'delete_journal_draft', d.id), 'wrong_status', 'or deleted') from t, d;
select is(tests.val(bk, format('select string_agg(actor_name || '':'' || coalesce(status, ''edited'') || coalesce('' '' || reason, ''''), '', '' order by id) from api.list_draft_history(%L)', d.id)), 'acc:draft, acc:submitted, zed:rejected Wrong account, zed:draft, zed:submitted, ann:posted', 'the history shows every step') from t, d;
-- Approval never skips a rule.
select is(tests.post(acc, c, '2025-06-05', '7100:50000:0', '1200:0:50000'), 'submitted', 'waiting') from t;
select is(tests.try(zed, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-06-01'', ''locked'', null)', c)), 'approvals_waiting', 'a period cannot be locked while journals wait') from t;
select is(tests.try(zed, format('select api.update_account(gen_random_uuid(), %L, %L, ''7100'', ''Rent'', ''operating_expense'', null, ''none'', false)', c, tests.acc(c, '7100'))), 'account_in_use', 'an account cannot be switched off while a journal needs it') from t;
update public.accounting_periods set status = 'locked' where company_id = (select c from t) and start_date = '2025-06-01'; insert into public.accounting_periods (company_id, start_date, end_date, status) select c, '2025-06-01', '2025-06-30', 'locked' from t on conflict (company_id, start_date) do update set status = 'locked';
select is(pg_temp.act(ann, 'approve_journal_draft', pg_temp.newest(c)), 'period_locked', 'approval checks the period again') from t;
update public.accounting_periods set status = 'open' where company_id = (select c from t);
select is(pg_temp.act(zed, 'withdraw_journal_draft', pg_temp.newest(c)), 'not_allowed', 'someone else cannot take it back') from t;
select is(pg_temp.act(acc, 'withdraw_journal_draft', pg_temp.newest(c)), 'ok', 'the preparer can') from t;
select is(pg_temp.act(acc, 'delete_journal_draft', pg_temp.newest(c)), 'ok', 'and can delete the draft') from t;
-- A large reversal needs approval too, so it can't be used to get round the limit.
select is(tests.try(acc, format('select api.reverse_journal(gen_random_uuid(), %L, %L, ''2025-07-01'', ''Error'')', c, (select journal_id from public.journal_drafts where id = d.id))), w, 'reversal request ' || n) from t, d, (values (1, 'ok'), (2, 'already_reversed')) v(n, w);
select is(tests.tb(ann, c, '2025-12-31', '7200'), 20000::bigint, 'nothing reverses before approval') from t;
select is(pg_temp.act(acc, 'approve_journal_draft', pg_temp.newest(c, 'reversal')), 'needs_other_person', 'the person who asked cannot approve') from t;
select is(pg_temp.act(zed, 'approve_journal_draft', pg_temp.newest(c, 'reversal')), 'ok', 'another person can') from t;
select is(tests.tb(ann, c, '2025-12-31', '7200'), 0::bigint, 'then it reverses') from t;
-- One-person companies.
select is(tests.try(ann, format('select api.update_company(gen_random_uuid(), %L, %s, ''Alpha'', null, null, false, null, ''{}'', 4, 1, false)', c, (select version from public.companies where id = c))), 'ok', 'an owner can allow self-approval') from t;
select is(tests.post(ann, c, '2025-08-05', '7100:50000:0', '1200:0:50000'), 'submitted', 'a large journal still waits') from t;
select is(pg_temp.act(ann, 'approve_journal_draft', pg_temp.newest(c)), 'ok', 'but the same person can approve it') from t;

-- Opening balances, in a new company.
update t set c = tests.new_company(ann, 'Beta');
create function pg_temp.open(u uuid, c uuid, d text, sub boolean, variadic l text[]) returns text language sql as $$ select tests.try(u, format('select api.save_journal_draft(gen_random_uuid(), %L, null, null, ''opening'', %L, null, %L, %L)', c, d, tests.lines(c, variadic l), sub)) $$;
select is(pg_temp.open(ann, c, '2025-03-31', true, '1200:50000:0', '1100:12000:0', '2100:0:7000', '3000:0:100', '3100:0:54899'), 'journal_unbalanced', 'opening balances must balance') from t;
select is(pg_temp.open(ann, c, '2025-03-31', true, '1200:50000:0', '3900:0:50000'), 'account_controlled', 'the opening account cannot be used to force them') from t;
select is(pg_temp.open(ann, c, '2025-03-31', true, '1200:50000:0', '1100:12000:0', '2100:0:7000', '3000:0:100', '3100:0:54900'), 'ok', 'balanced opening balances post') from t;
select results_eq($$select tests.tb(ann, c, '2025-03-31', x) from t, unnest(array['1200', '1100', '2100', '3000', '3100', '3900']) x$$, $$values (50000::bigint), (0), (0), (-100), (-54900), (5000)$$, 'customers and suppliers wait in the opening balances account');
select results_eq($$select trade_debtors, trade_creditors from public.opening_balances, t where company_id = c$$, $$values (12000::bigint, -7000::bigint)$$, 'and their totals are kept for checking');
select is(pg_temp.open(ann, c, '2025-03-31', true, '1200:5:0', '3000:0:5'), 'already_posted', 'they cannot be entered twice') from t;
select is(tests.post(ann, c, d::date, '7100:5:0', '1200:0:5'), w, 'a journal dated ' || d) from t, (values ('2025-03-31', 'before_opening'), ('2025-04-01', 'posted')) v(d, w);
create function pg_temp.undo(u uuid, c uuid, d text) returns text language sql as $$ select tests.try(u, format('select api.reverse_journal(gen_random_uuid(), %L, %L, %L, ''Redo'')', c, (select id from public.journals where company_id = c and source_type = 'opening' and reverses_id is null order by number desc limit 1), d)) $$;
select is(pg_temp.undo(ann, c, '2025-04-30'), 'invalid_input', 'opening balances reverse on their own date only') from t;
select is(pg_temp.undo(ann, c, '2025-03-31'), 'ok', 'they can be reversed') from t;
select is(pg_temp.open(ann, c, '2025-03-31', true, '1200:60000:0', '3100:0:60000'), 'ok', 'and entered again') from t;
select is(array[tests.tb(ann, c, '2025-03-31', '1200'), tests.tb(ann, c, '2025-03-31', '3900')], array[60000, 0]::bigint[], 'with no trace left in the balances') from t;
select is(pg_temp.undo(ann, c, '2025-03-31'), 'ok', 'reversed again') from t;
select is(pg_temp.open(ann, c, '2025-04-30', true, '1200:60000:0', '3100:0:60000'), 'entries_before_opening', 'they cannot be dated after existing entries') from t;
select is(pg_temp.open(ann, c, '2025-03-31', false, '1200:60000:0'), 'ok', 'an unfinished set can be saved as a draft') from t;
select is(pg_temp.open(ann, c, '2025-03-31', false, '1200:60000:0'), 'changed_elsewhere', 'but only one at a time') from t;
select * from finish(); rollback;
