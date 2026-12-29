-- The posting engine. Company years start on 1 April.
begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('acc@a.test') acc, tests.new_user('bk@a.test') bk, tests.new_user('ro@a.test') ro, null::uuid c;
update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, acc, 'accountant'), tests.join(ann, c, bk, 'bookkeeper'), tests.join(ann, c, ro, 'readonly') from t;
create function pg_temp.raw(u uuid, c uuid, l text, d text default '2025-05-05', nm text default 'x') returns text language sql as $$ select tests.try(u, format('select api.save_journal_draft(gen_random_uuid(), %L, null, null, ''manual'', %L, %L, %L, true)', c, d, nm, l)) $$;

-- Balanced or nothing.
select is(tests.post(acc, c, '2025-05-05', '7100:10000:0', '1200:0:10000'), 'posted', 'a balanced journal posts') from t;
select is(tests.post(acc, c, '2025-05-05', '7100:10000:0', '1200:0:9999'), 'journal_unbalanced', 'a penny out is refused') from t;
select is(tests.post(acc, c, '2025-05-05', '7100:10000:0'), 'journal_unbalanced', 'one line is refused') from t;
select is(pg_temp.raw(acc, c, '[]'), 'journal_unbalanced', 'no lines is refused') from t;
select is(pg_temp.raw(acc, c, x), 'invalid_input', 'refuses ' || x) from t, lateral (select tests.acc(c, '7100') a) a, lateral unnest(array['null', '{}', '[1]', '[{"account_id":"zzz","debit":1}]', '[{"debit":5}]', format('[{"account_id":"%s","debit":-5}]', a), format('[{"account_id":"%s","debit":1.5}]', a), format('[{"account_id":"%s","debit":5,"credit":5}]', a), format('[{"account_id":"%s","debit":"1e3"}]', a), format('[{"account_id":"%s","debit":100000000000}]', a)]) x;
select is(pg_temp.raw(acc, c, tests.lines(c, '7100:5:0', '1200:0:5', '7200:0:0')::text), 'invalid_input', 'a line with an account but no amount is refused') from t;
select is(pg_temp.raw(acc, c, tests.lines(c, '7100:5:0', '1200:0:5')::text, '2025-05-05', ' '), 'invalid_input', 'a description is required') from t;
select is(pg_temp.raw(acc, c, tests.lines(c, '7100:5:0', '1200:0:5')::text, d), 'invalid_input', 'date ' || d || ' is refused') from t, unnest(array['1999-12-31', '2099-01-01']) d;
select is(pg_temp.raw(acc, c, tests.lines(c, '7100:5:0', '1200:0:5')::text, '2025-02-30'), '22008', 'a date that does not exist is refused') from t;
select is((select count(*) from public.journals where company_id = c), 1::bigint, 'refused journals leave nothing behind') from t;
select is((select count(*) from public.journal_drafts where company_id = c), 1::bigint, 'not even a draft') from t;

-- Who can post, and where.
select is(tests.post(bk, c, '2025-05-05', '7100:5:0', '1200:0:5'), 'not_allowed', 'a bookkeeper cannot post journals') from t;
select is(tests.post(ro, c, '2025-05-05', '7100:5:0', '1200:0:5'), 'not_allowed', 'a read-only user cannot post journals') from t;
select is(tests.val(ro, format('select count(*) from api.trial_balance(%L, ''2025-12-31'')', c)), '2', 'but can read reports') from t;
select is(tests.post(acc, c, '2025-05-05', code || ':5:0', '1200:0:5'), 'account_controlled', code || ' is protected from manual journals') from t, unnest(array['1100', '2100', '2110', '1110', '3900']) code;
select is(tests.post(acc, c, '2025-05-05', '1999:5:0', '2200:0:5'), 'posted', 'suspense and VAT control accept journals') from t;

-- What was saved.
select results_eq($$select j.number, j.total, j.source_type::text, j.created_by = t.acc, j.posted_by = t.acc, p.start_date from public.journals j join t on j.company_id = t.c join public.accounting_periods p on p.id = j.period_id where j.number = 1$$, $$values (1::bigint, 10000::bigint, 'manual', true, true, date '2025-05-01')$$, 'the journal keeps its number, total, source, people and period');
select is((select array_agg(number order by number) from public.journals where company_id = c), array[1, 2]::bigint[], 'numbers have no gaps after refusals') from t;

set constraints all immediate; set constraints all deferred;
-- Posted entries never change, even for the database owner.
select throws_ok(q, 'P0001', null, q) from unnest(array['update public.journals set description = ''x''', 'delete from public.journals', 'update public.journal_lines set debit = 1', 'delete from public.journal_lines', 'truncate public.journals cascade', 'truncate public.journal_lines']) q;
-- The database itself refuses a bad journal, whatever code writes it.
create function pg_temp.sneak(l text) returns text language plpgsql as $$
declare d text; j uuid := gen_random_uuid(); c uuid := (select t.c from t); p public.accounting_periods := private.ensure_period((select t.c from t), '2025-05-05'); u uuid := (select ann from t);
begin
  begin insert into public.journals (id, company_id, number, journal_date, period_id, source_type, source_id, description, total, created_by, posted_by, request_key) values (j, c, 999, '2025-05-05', p.id, 'manual', j, 'x', 5, u, u, j);
    execute replace(replace(l, ':j', quote_literal(j)), ':c', quote_literal(c)); set constraints all immediate; return 'accepted';
  exception when others then get stacked diagnostics d = pg_exception_detail; return coalesce(nullif(d, ''), sqlstate); end;
end $$;
select is(pg_temp.sneak('select 1'), 'journal_unbalanced', 'the database refuses a journal with no lines');
select is(pg_temp.sneak('insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit) values (:c, :j, 1, ''2025-05-05'', (select tests.acc(:c, ''7100'')), 5, 0), (:c, :j, 2, ''2025-05-05'', (select tests.acc(:c, ''1200'')), 0, 4)'), 'journal_unbalanced', 'the database refuses an unbalanced journal');
select ok(pg_temp.sneak('insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit) values (:c, :j, 1, ''2025-05-05'', (select tests.acc(:c, ''7100'')), 5, 5)') not in ('accepted'), 'the database refuses a line with both a debit and a credit');
select ok(pg_temp.sneak('insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit) values (:c, :j, 1, ''2025-05-05'', (select tests.acc(:c, ''7100'')), -5, 0)') not in ('accepted'), 'the database refuses a negative amount');
select ok(pg_temp.sneak('insert into public.journal_lines (company_id, journal_id, line_no, journal_date, account_id, debit, credit) values (:c, :j, 1, ''2025-06-05'', (select tests.acc(:c, ''7100'')), 5, 0)') not in ('accepted'), 'the database refuses a line dated differently from its journal');

-- Reversal.
create function pg_temp.rev(u uuid, c uuid, n int, d text, why text default 'Wrong amount') returns text language sql as $$ select tests.try(u, format('select api.reverse_journal(gen_random_uuid(), %L, %L, %L, %L)', c, (select id from public.journals where company_id = c and number = n), d, why)) $$;
select is(pg_temp.rev(bk, c, 1, '2025-05-05'), 'not_allowed', 'a bookkeeper cannot reverse') from t;
select is(pg_temp.rev(acc, c, 1, '2025-05-04'), 'invalid_input', 'a reversal cannot come before the original') from t;
select is(pg_temp.rev(acc, c, 1, '2025-05-05', ''), 'invalid_input', 'a reason is required') from t;
select is(pg_temp.rev(acc, c, 1, '2025-06-10'), 'ok', 'a journal can be reversed') from t;
select results_eq($$select a.code, l.debit, l.credit from public.journal_lines l join public.journals j on j.id = l.journal_id join public.accounts a on a.id = l.account_id join t on t.c = l.company_id where j.number = 3 order by l.line_no$$, $$values ('7100'::text, 0::bigint, 10000::bigint), ('1200', 10000, 0)$$, 'the reversal is the exact opposite');
select is((select reverses_id from public.journals where company_id = c and number = 3), (select id from public.journals where company_id = c and number = 1), 'and links to the original') from t;
select is(array[tests.tb(ro, c, '2025-05-31', '7100'), tests.tb(ro, c, '2025-06-10', '7100')], array[10000, 0]::bigint[], 'earlier reports keep the original; later ones net to zero') from t;
select is(pg_temp.rev(acc, c, 1, '2025-06-10'), 'already_reversed', 'only once') from t;
select is(pg_temp.rev(acc, c, 3, '2025-06-10'), 'cannot_reverse', 'a reversal cannot be reversed') from t;

-- Repeated requests post once.
create temp table k as select gen_random_uuid() k; create temp table before as select count(*) n from public.journals;
select is(tests.val(acc, q), tests.val(acc, q), 'the same request gives the same journal') from t, k, lateral (select format('select api.save_journal_draft(%L, %L, null, null, ''manual'', ''2025-05-06'', ''Once'', %L, true)', k, c, tests.lines(c, '7100:5:0', '1200:0:5')) q) x;
select is((select count(*) from public.journals), n + 1, 'and posts one journal') from before;

-- Audit.
select results_eq($$select action, new_values ->> 'description', actor_id from public.audit_log where entity = 'journals' order by id desc limit 1$$, $$select 'save_journal_draft', 'Once', acc from t$$, 'posting is recorded');
select is(tests.val(ann, format('select subject from api.list_audit_events(%L, null, 50) where entity = ''journals'' limit 1', c)), 'Journal 4: Once', 'and readable') from t;
select * from finish(); rollback;
