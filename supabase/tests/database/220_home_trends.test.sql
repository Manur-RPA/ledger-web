-- The charts on the first page must agree with the reports, to the penny.
begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('ro@a.test') ro, null::uuid c, private.uk_today() d, date_trunc('month', private.uk_today())::date m; update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, ro, 'readonly') from t;
create function pg_temp.g(u uuid) returns jsonb language sql as $$ select tests.val(u, format('select api.home_trends(%L)', c))::jsonb from t $$;
select is(jsonb_array_length(pg_temp.g(ro) -> 'months') || '/' || jsonb_array_length(pg_temp.g(ro) -> 'bank'), '6/13', 'an empty company has six quiet months and thirteen weeks') from t; select is(pg_temp.g(ro) ->> 'change', '0', 'and no change') from t;
select tests.post(ann, c, x.d, variadic x.l) from t, lateral (values (d, array['1200:120000:0', '4000:0:120000']), (d, array['7100:20000:0', '1200:0:20000']), (m - 1, array['1200:50000:0', '4910:0:50000']), ((m - interval '5 months')::date, array['5000:700:0', '1200:0:700']), ((m - interval '5 months')::date - 1, array['1200:999:0', '4000:0:999']), (d + 1, array['1200:77:0', '4000:0:77'])) x(d, l);
select is((select sum((x ->> 'income')::bigint) - sum((x ->> 'costs')::bigint) from jsonb_array_elements(pg_temp.g(ann) -> 'months') x), (tests.val(ann, format('select api.profit_and_loss(%L, %L, %L) #>> ''{headline,now,profit}''', c, (m - interval '5 months')::date, d)))::numeric, 'income less costs is the profit and loss for the same six months') from t;
select is(pg_temp.g(ann) #> '{months,5}', jsonb_build_object('month', m, 'income', 120000 + case when m - 1 >= m then 50000 else 0 end, 'costs', 20000), 'this month') from t; select is(pg_temp.g(ann) #>> '{months,0,costs}', '700', 'the first month counts from its first day') from t; select is((select sum((x ->> 'income')::bigint) from jsonb_array_elements(pg_temp.g(ann) -> 'months') x), 170000::numeric, 'nothing older, and nothing dated tomorrow') from t;
select is((pg_temp.g(ann) #>> '{bank,12,balance}')::bigint, (select sum(ledger) from (select tests.val(ann, format('select sum(ledger) from api.list_bank_accounts(%L) where is_active', c))::bigint ledger from t) z)::bigint, 'the last point is the bank balance shown beside it') from t;
select is((pg_temp.g(ann) ->> 'change')::bigint, (pg_temp.g(ann) #>> '{bank,12,balance}')::bigint - (pg_temp.g(ann) #>> '{bank,0,balance}')::bigint, 'and the change is last less first') from t;
-- Another company's money, and a closed bank account, stay out of it.
create temp table was as select pg_temp.g(ann) j from t; create temp table o as select tests.new_user('bea@b.test') bea, null::uuid c; update o set c = tests.new_company(bea, 'Beta');
select tests.post(o.bea, o.c, t.d, '1200:990000:0', '4000:0:990000') from o, t; select tests.post(o.bea, o.c, t.d, '5000:3300:0', '1200:0:3300') from o, t;
select is(pg_temp.g(ann), was.j, 'another company''s sales, costs and bank change nothing here') from t, was;
select tests.post(ann, c, d, '1230:4400:0', '1200:0:4400') from t; select is(pg_temp.g(ann) #>> '{bank,12,balance}', was.j #>> '{bank,12,balance}', 'moving money between two banks changes nothing') from t, was;
update public.accounts set is_active = false where code = '1230' and company_id = (select c from t);
select is((pg_temp.g(ann) #>> '{bank,12,balance}')::bigint, (was.j #>> '{bank,12,balance}')::bigint - 4400, 'a closed bank account is left out, as on the Banking page') from t, was;
select * from finish(); rollback;
