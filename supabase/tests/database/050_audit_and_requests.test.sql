begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('bk@a.test') bk, null::uuid c;
update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, bk, 'bookkeeper') from t;
create function pg_temp.upd(u uuid, c uuid, k uuid, ver int, nm text, vat text default '123456789', feat text default '{}', m int default 4, d int default 1, reg boolean default true) returns text language sql as $$
  select tests.try(u, format('select api.update_company(%L, %L, %s, %L, null, null, %L, %L, %L, %s, %s, true)', k, c, ver, nm, reg, vat, feat, m, d)) $$;

-- Audit: who, what, old and new.
select is(pg_temp.upd(ann, c, gen_random_uuid(), 1, 'Alpha Two'), 'ok', 'settings change') from t;
select results_eq($$select a.actor_id, a.action, a.old_values, a.new_values from public.audit_log a, t where a.company_id = t.c order by a.id desc limit 1$$, $$select ann, 'update_company', '{"name": "Alpha"}'::jsonb, '{"name": "Alpha Two"}'::jsonb from t$$, 'records the person, action, old and new values, and nothing that did not change');
select is(tests.try(ann, format('select api.change_member_role(gen_random_uuid(), %L, %L, ''readonly'')', c, bk)), 'ok', 'role change') from t;
select is(tests.val(ann, format('select actor_name || ''|'' || action || ''|'' || subject || ''|'' || (old_values ->> ''role'') || ''|'' || (new_values ->> ''role'') from api.list_audit_events(%L, null, 1)', c)), 'ann|change_member_role|bk|bookkeeper|readonly', 'a role change is readable in the list') from t;
select is(tests.val(ann, format('select count(*) from api.list_audit_events(%L, (select min(id) + 1 from api.list_audit_events(%L, null, 200)), 200)', c, c)), '1', 'pages follow on from each other') from t;
select isnt((select request_id from public.audit_log order by id desc limit 1), null, 'each record links to its request');
select is(tests.try(ann, format('select api.change_member_role(gen_random_uuid(), %L, %L, ''readonly'')', c, ann)), 'last_owner', 'a refused action') from t;
select is((select count(*) from public.audit_log where action = 'change_member_role'), 1::bigint, 'leaves no record, because nothing changed');
select throws_ok('update public.audit_log set action = ''x''', 'P0001', null, 'even the database owner cannot edit the log');
select throws_ok('delete from public.audit_log', 'P0001', null, 'or delete from it');
select throws_ok('truncate public.audit_log', 'P0001', null, 'or empty it');
select set_config('app.action', '', true); -- in real use every request is its own transaction
update public.companies set address = 'changed by hand' from t where id = t.c;
select is((select action from public.audit_log order by id desc limit 1), 'direct_update', 'a change made outside the app is recorded too') from t;

-- Repeated requests.
create temp table k as select gen_random_uuid() a, gen_random_uuid() b, gen_random_uuid() d;
select is(tests.val(ann, format('select api.create_organisation(%L, ''Once'')', a)), tests.val(ann, format('select api.create_organisation(%L, ''Once'')', a)), 'the same request returns the same result') from t, k;
select is((select count(*) from public.organisations where name = 'Once'), 1::bigint, 'and creates one record');
select is(tests.try(ann, format('select api.create_organisation(%L, ''Other'')', a)), 'request_reused', 'a reference cannot be used for different details') from t, k;
select is(tests.try(bk, format('select api.create_organisation(%L, ''Mine'')', a)), 'ok', 'two people can never clash') from t, k;
select is(tests.try(ann, 'select api.create_organisation(null, ''x'')'), 'invalid_input', 'a reference is required') from t;
select is(tests.try(ann, format('select api.create_organisation(%L, '' '')', b)), 'invalid_input', 'a refused request') from t, k;
select is(tests.try(ann, format('select api.create_organisation(%L, ''Fixed'')', b)), 'ok', 'can be corrected and sent again') from t, k;
select is(tests.val(ann, format('select api.invite_member(%L, %L, ''p@a.test'', ''readonly'') ? ''token''', d, c)), 'true', 'an invitation shows its link once') from t, k;
select is(tests.val(ann, format('select api.invite_member(%L, %L, ''p@a.test'', ''readonly'') ? ''token''', d, c)), 'false', 'and never again') from t, k;
select is(tests.try(ann, 'select api.create_organisation(gen_random_uuid(), ''n'')'), w, 'organisation limit: attempt ' || n) from t, (values (4, 'ok'), (5, 'ok'), (6, 'limit_reached')) x(n, w);

-- Settings rules.
create temp table v as select version from public.companies, t where id = t.c;
select is(pg_temp.upd(ann, c, gen_random_uuid(), version - 1, 'Late'), 'changed_elsewhere', 'an out-of-date form cannot overwrite newer settings') from t, v;
select is(pg_temp.upd(ann, c, gen_random_uuid(), version, n), 'invalid_input', 'name "' || left(coalesce(n, 'null'), 10) || '" is refused') from t, v, unnest(array['', '   ', null, repeat('x', 121)]) n;
select is(pg_temp.upd(ann, c, gen_random_uuid(), version, 'A', x), 'invalid_input', 'VAT number "' || x || '" is refused') from t, v, unnest(array['', '12345678', 'FR123456789', '1234567890']) x;
select is(pg_temp.upd(ann, c, gen_random_uuid(), version, 'A', '123456789', '{magic}'), 'invalid_input', 'unknown VAT options are refused') from t, v;
select is(pg_temp.upd(ann, c, gen_random_uuid(), version, 'A', '123456789', '{}', 13, 1), 'invalid_input', 'month 13 is refused') from t, v;
select is(pg_temp.upd(ann, c, gen_random_uuid(), version, 'A', 'gb 123 456 789', '{flat_rate}', 4, 6), 'ok', 'spaces and lower case are tidied') from t, v;
select results_eq($$select vat_number, vat_features, year_start_day::int from public.companies, t where id = c$$, $$values ('GB123456789', '{flat_rate}'::text[], 6)$$, 'and saved in one form');
select is(pg_temp.upd(ann, c, gen_random_uuid(), version + 1, 'A', '123456789', '{flat_rate}', 4, 1, false), 'ok', 'VAT registration can be switched off') from t, v;
select results_eq($$select vat_number, vat_features from public.companies, t where id = c$$, $$values (null::text, '{}'::text[])$$, 'which clears the VAT details');
select * from finish(); rollback;
