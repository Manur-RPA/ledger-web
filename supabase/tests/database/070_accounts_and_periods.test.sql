begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('acc@a.test') acc, tests.new_user('bk@a.test') bk, null::uuid c;
update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, acc, 'accountant'), tests.join(ann, c, bk, 'bookkeeper') from t;
create function pg_temp.add(u uuid, c uuid, code text, nm text, sub text, par uuid default null, bank boolean default false) returns text language sql as $$ select tests.try(u, format('select api.create_account(gen_random_uuid(), %L, %L, %L, %L, %L, %L, ''none'')', c, code, nm, sub, par, bank)) $$;
create function pg_temp.upd(u uuid, c uuid, code text, new_code text, nm text, sub text, par uuid default null, act boolean default true, tax text default 'none') returns text language sql as $$ select tests.try(u, format('select api.update_account(gen_random_uuid(), %L, %L, %L, %L, %L, %L, %L, %L)', c, tests.acc(c, code), new_code, nm, sub, par, tax, act)) $$;
create function pg_temp.del(u uuid, c uuid, code text) returns text language sql as $$ select tests.try(u, format('select api.delete_account(gen_random_uuid(), %L, %L)', c, tests.acc(c, code))) $$;

-- Starter chart.
select is((select count(*) from public.accounts where company_id = c and system_key is not null), 9::bigint, 'all system accounts exist') from t;
select is((select count(*) from public.audit_log where company_id = c and entity = 'accounts'), 0::bigint, 'the starter chart does not flood the activity log') from t;
select is((select count(*) from public.audit_log where company_id = c and action = 'add_starter_accounts'), 1::bigint, 'it is recorded once') from t;
-- Adding.
select is(pg_temp.add(acc, c, '7150', 'Cleaning', 'operating_expense'), 'ok', 'an accountant can add an account') from t;
select is(pg_temp.add(bk, c, '7151', 'x', 'operating_expense'), 'not_allowed', 'a bookkeeper cannot') from t;
select is(pg_temp.add(acc, c, code, nm, sub, null, bank), want, format('add %s "%s" %s', code, nm, sub)) from t, (values ('7150', 'Again', 'operating_expense', false, 'duplicate_code'), ('12', 'x', 'equity', false, 'invalid_input'), ('12a4', 'x', 'equity', false, 'invalid_input'), ('7152', '', 'equity', false, 'invalid_input'), ('1201', 'Savings', 'current_asset', true, 'ok'), ('7153', 'x', 'income', true, 'invalid_input'), ('7154', 'x', 'magic', false, '22P02')) v(code, nm, sub, bank, want);
-- Parents.
select is(pg_temp.add(acc, c, '7101', 'Rent: office', 'operating_expense', tests.acc(c, '7100')), 'ok', 'an account can sit under another') from t;
select is(pg_temp.add(acc, c, '7102', 'x', 'operating_expense', tests.acc(c, '4000')), 'invalid_input', 'but only of the same type') from t;
select is(pg_temp.upd(acc, c, '7100', '7100', 'Rent', 'operating_expense', tests.acc(c, '7101')), 'invalid_input', 'and never in a circle') from t;
select is(pg_temp.del(acc, c, '7100'), 'account_in_use', 'a parent cannot be deleted') from t;
-- Using, switching off, deleting.
select is(tests.post(acc, c, '2025-05-05', '7150:500:0', '1200:0:500'), 'posted', 'the new account can be used') from t;
select is(pg_temp.del(acc, c, '7150'), 'account_in_use', 'an account with entries cannot be deleted') from t;
select is(pg_temp.upd(acc, c, '7150', '7150', 'Cleaning', 'cost_of_sales'), 'account_in_use', 'or change type') from t;
select is(pg_temp.upd(acc, c, '7150', '7155', 'Cleaning and waste', 'operating_expense'), 'ok', 'but can be renamed and renumbered') from t;
select is(pg_temp.upd(acc, c, '1200', '1200', 'Current account', 'current_asset', null, false), 'account_in_use', 'a balance must be zero before switching off') from t;
select is(pg_temp.upd(acc, c, '7155', '7155', 'Cleaning', 'operating_expense', null, false), 'ok', 'an expense account can be switched off') from t;
select is(tests.post(acc, c, '2025-05-05', '7155:500:0', '1200:0:500'), 'account_inactive', 'and then refuses journals') from t;
select is(tests.try(acc, format('select api.reverse_journal(gen_random_uuid(), %L, %L, ''2025-05-05'', ''x'')', c, (select id from public.journals where company_id = c))), 'ok', 'but its old journals can still be reversed') from t;
select is(pg_temp.del(acc, c, '1201'), 'ok', 'an unused account can be deleted') from t;
select is(tests.val(ann, format('select subject || ''|'' || action from api.list_audit_events(%L, null, 1)', c)), '1201 Savings|delete_account', 'and the record keeps its name') from t;
-- System accounts.
select is(pg_temp.upd(acc, c, '1100', '1105', 'Customers', 'current_asset'), 'ok', 'a system account can be renamed') from t;
select is(pg_temp.upd(acc, c, '1105', '1105', 'Customers', 'current_asset', null, false), 'account_controlled', 'but not switched off') from t;
select is(pg_temp.del(acc, c, '1105'), 'account_controlled', 'or deleted') from t;
select is(pg_temp.upd(acc, c, '3100', '3100', 'Retained', 'current_asset'), 'account_in_use', 'or given another type') from t;

-- Periods. Today is after 2025, so 2025 periods have ended.
create function pg_temp.per(u uuid, c uuid, s text, st text, why text default null) returns text language sql as $$ select tests.try(u, format('select api.set_period_status(gen_random_uuid(), %L, %L, %L, %L)', c, s, st, why)) $$;
create function pg_temp.st(c uuid, u uuid, s date) returns text language sql as $$ select tests.val(u, format('select status from api.list_periods(%L, %L) where start_date = %L', c, s, s)) $$;
select is(tests.val(bk, format('select count(*) || '' '' || min(start_date) || '' '' || max(end_date) from api.list_periods(%L, ''2025-12-25'')', c)), '12 2025-04-01 2026-03-31', 'a year has twelve periods') from t;
select is(pg_temp.per(bk, c, '2025-05-01', 'locked'), 'not_allowed', 'a bookkeeper cannot lock') from t;
select is(pg_temp.per(acc, c, '2025-05-02', 'locked'), 'invalid_input', 'only real periods can be locked') from t;
select is(pg_temp.per(acc, c, private.period_start(c, current_date)::text, 'locked'), 'period_not_ended', 'the current period cannot be locked') from t;
select is(pg_temp.per(acc, c, '2025-07-01', 'review'), 'ok', 'a period can go to review') from t;
select is(pg_temp.per(acc, c, '2025-06-01', 'locked'), 'ok', 'a period can be locked') from t;
select is(tests.post(ann, c, d::date, '7100:5:0', '1200:0:5'), want, 'posting on ' || d) from t, (values ('2025-06-30', 'period_locked'), ('2025-06-01', 'period_locked'), ('2024-01-15', 'period_locked'), ('2025-07-01', 'posted')) v(d, want);
select is(array[pg_temp.st(c, ann, '2025-04-01'), pg_temp.st(c, ann, '2025-05-01'), pg_temp.st(c, ann, '2025-06-01'), pg_temp.st(c, ann, '2025-07-01'), pg_temp.st(c, ann, '2024-04-01')], array['locked', 'locked', 'locked', 'review', 'locked'], 'locking also locks everything earlier') from t;
select is(tests.try(acc, format('select api.reverse_journal(gen_random_uuid(), %L, %L, %L, ''x'')', c, (select id from public.journals where company_id = c and number = 3), d)), want, 'reversal dated ' || d) from t, (values ('2025-06-30', 'period_locked'), ('2025-07-01', 'ok')) v(d, want);
select is(pg_temp.per(acc, c, '2025-05-01', 'open', 'x'), 'wrong_status', 'later periods must be unlocked first') from t;
select is(pg_temp.per(acc, c, '2025-06-01', 'open'), 'invalid_input', 'unlocking needs a reason') from t;
select is(pg_temp.per(acc, c, '2025-06-01', 'open', 'Late invoice'), 'ok', 'an accountant can unlock with a reason') from t;
select is(array[pg_temp.st(c, ann, '2025-04-01'), pg_temp.st(c, ann, '2025-05-01'), pg_temp.st(c, ann, '2025-06-01')], array['locked', 'locked', 'open'], 'only that period opens') from t;
select is(tests.post(ann, c, '2025-05-31', '7100:5:0', '1200:0:5'), 'period_locked', 'the one before stays locked') from t;
select results_eq($$select action, reason, old_values, new_values from public.audit_log where entity = 'accounting_periods' order by id desc limit 1$$, $$values ('set_period_status'::text, 'Late invoice'::text, '{"status": "locked"}'::jsonb, '{"status": "open"}'::jsonb)$$, 'and the reason is kept');
-- Year start.
create function pg_temp.year(u uuid, c uuid, m int, d int) returns text language sql as $$ select tests.try(u, format('select api.update_company(gen_random_uuid(), %L, %s, ''N'', null, null, false, null, ''{}'', %s, %s, true)', c, (select version from public.companies where id = c), m, d)) $$;
select is(pg_temp.year(ann, c, 1, 1), 'has_entries', 'the year start cannot change once entries exist') from t;
select is(pg_temp.year(ann, c, 4, 1), 'ok', 'other settings still can') from t;
update t set c = tests.new_company(ann, 'Sixth'); select is(pg_temp.year(ann, c, 4, 6), 'ok', 'a new company can move its year start') from t;
select is(tests.val(ann, format('select min(start_date) || '' '' || min(end_date) || '' '' || max(end_date) from api.list_periods(%L, ''2026-04-05'')', c)), '2025-04-06 2025-05-05 2026-04-05', 'periods follow a year that starts on 6 April') from t;
select is(tests.post(ann, c, '2025-05-05', '7100:5:0', '1200:0:5'), 'posted', 'posting') from t;
select is((select start_date from public.accounting_periods where company_id = c), '2025-04-06'::date, 'uses the right period') from t;
-- Rules that Phase 3 will lean on, called directly because bookkeepers can't post journals and every manual journal keeps its draft.
create function pg_temp.act_as(u uuid) returns void language sql as $$ select set_config('request.jwt.claims', jsonb_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
update t set c = tests.new_company(ann, 'Seventh'); select tests.join(ann, c, bk, 'bookkeeper'), tests.join(ann, c, acc, 'accountant') from t;
select is(tests.try(acc, format('select api.set_period_status(gen_random_uuid(), %L, ''2025-05-01'', ''review'', null)', c)), 'ok', 'a period can go into review') from t;
select pg_temp.act_as(bk) from t;
select throws_ok(format('select private.check_date(%L, ''2025-05-05'', ''manual'', false)', c), 'P0001', 'This period is being reviewed, so only an owner or accountant can post to it.', 'a bookkeeper cannot post to a period in review') from t;
select lives_ok(format('select private.check_date(%L, ''2025-06-05'', ''manual'', false)', c), 'but can post to an open one') from t;
select pg_temp.act_as(acc) from t;
select lives_ok(format('select private.check_date(%L, ''2025-05-05'', ''manual'', false)', c), 'an accountant can post to a period in review') from t;
select lives_ok(format('select private.post_journal(%L, ''2025-06-05'', ''manual'', gen_random_uuid(), ''No draft'', %L, %L, gen_random_uuid())', c, tests.lines(c, '7100:5:0', '1200:0:5'), acc), 'a posting that has no draft') from t;
select is(pg_temp.del(acc, c, '7100'), 'account_in_use', 'still stops its account being deleted') from t;
select * from finish(); rollback;
