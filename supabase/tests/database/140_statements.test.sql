-- Profit and loss, balance sheet, statements, unused credits, exports and the checks of the books. Expected figures worked out by hand.
begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('bk@a.test') bk, tests.new_user('ro@a.test') ro, null::uuid c, null::uuid k, null::uuid s, null::text x, null::text y;
update t set c = tests.new_company(ann, 'Alpha'); select tests.join(ann, c, bk, 'bookkeeper'), tests.join(ann, c, ro, 'readonly') from t; update t set k = tests.contact(ann, c, 'Carter', true, false), s = tests.contact(ann, c, 'Smith', false, true);
create function pg_temp.pl(f text, d text, path text, f2 text default null, d2 text default null) returns text language sql as $$ select tests.val(ro, format('select api.profit_and_loss(%L, %L, %L, %L, %L) #>> %L', c, f, d, f2, d2, path)) from t $$;
create function pg_temp.bs(d text, path text, d2 text default null) returns text language sql as $$ select tests.val(ro, format('select api.balance_sheet(%L, %L, %L) #>> %L', c, d, d2, path)) from t $$;
create function pg_temp.st(who uuid, side text, f text, d text) returns text language sql as $$ select tests.val(ro, format('select string_agg(concat_ws('':'', charge, payment, balance), '' '' order by row_no) from api.contact_statement(%L, %L, %L, %L, %L)', c, who, side, f, d)) from t $$;

-- Year to 31 March 2025: capital 50,000, sales 10,000, materials 3,000, rent 2,000, interest received 100, a van for 8,000 and a loan of 20,000.
select tests.post(ann, c, '2024-06-01', '1200:50000:0', '3000:0:50000'), tests.post(ann, c, '2024-07-01', '1200:10000:0', '4000:0:10000'), tests.post(ann, c, '2024-07-02', '5000:3000:0', '1200:0:3000'), tests.post(ann, c, '2024-07-03', '7100:2000:0', '1200:0:2000'),
  tests.post(ann, c, '2024-07-04', '1200:100:0', '4910:0:100'), tests.post(ann, c, '2024-07-05', '0030:8000:0', '1200:0:8000'), tests.post(ann, c, '2025-03-31', '1200:20000:0', '2300:0:20000') from t;
-- The next year: sales 4,000, a cost refund of 500 and drawings through the bank.
select tests.post(ann, c, '2025-04-01', '1200:4000:0', '4000:0:4000'), tests.post(ann, c, '2025-05-01', '1200:500:0', '5000:0:500') from t;
select is(pg_temp.pl('2024-04-01', '2025-03-31', p), w, 'last year: ' || p) from (values ('{income,total}', '10000'), ('{cost_of_sales,total}', '3000'), ('{headline,now,gross}', '7000'), ('{other_income,total}', '100'), ('{operating_expense,total}', '2000'), ('{other_expense,total}', '0'), ('{headline,now,profit}', '5100'), ('{income,rows,0,code}', '4000')) v(p, w);
select is(pg_temp.pl('2025-04-01', '2025-05-31', p, '2024-04-01', '2025-03-31'), w, 'this year beside last: ' || p) from (values ('{income,total}', '4000'), ('{income,compare}', '10000'), ('{cost_of_sales,total}', '-500'), ('{headline,now,gross}', '4500'), ('{headline,now,profit}', '4500'), ('{headline,before,profit}', '5100'), ('{operating_expense,rows,0,compare}', '2000'), ('{operating_expense,rows,0,amount}', '0')) v(p, w);
select is(pg_temp.pl('2024-07-02', '2024-07-03', '{headline,now,profit}'), '-5000', 'both end dates count, and a loss is negative');
select is(tests.try(ro, format('select api.profit_and_loss(%L, ''2025-04-02'', ''2025-04-01'')', c)), 'invalid_input', 'dates the wrong way round') from t; select is(tests.try(ro, format('select api.profit_and_loss(%L, ''2025-04-01'', ''2025-04-02'', ''2024-04-01'', null)', c)), 'invalid_input', 'or half a comparison') from t;
select is(pg_temp.bs('2025-03-31', p), w, 'at the year end: ' || p) from (values ('{fixed_asset,total}', '8000'), ('{current_asset,total}', '67100'), ('{current_liability,total}', '0'), ('{long_term_liability,total}', '20000'), ('{headline,now,net_current}', '67100'), ('{headline,now,net_assets}', '55100'), ('{equity,total}', '55100'), ('{equity,rows,1,name}', 'Profit for the year so far'), ('{equity,rows,1,amount}', '5100'), ('{headline,now,balanced}', 'true')) v(p, w);
select is(pg_temp.bs('2025-04-01', p, '2025-03-31'), w, 'the next day: ' || p) from (values ('{equity,rows,1,code}', '3100'), ('{equity,rows,1,amount}', '5100'), ('{equity,rows,1,compare}', '0'), ('{equity,rows,2,amount}', '4000'), ('{equity,rows,2,compare}', '5100'), ('{headline,now,net_assets}', '59100'), ('{headline,before,net_assets}', '55100'), ('{headline,now,balanced}', 'true'), ('{headline,before,balanced}', 'true')) v(p, w);
select is(pg_temp.bs('2020-01-01', '{headline,now,balanced}'), 'true', 'an empty balance sheet balances');

-- A customer: invoice, part payment with some left over, credit note, and a cancelled invoice.
update t set x = tests.doc(ann, c, 'invoice', k, '2025-06-01', '{}', '4000:1:10000:standard'); select tests.doc(ann, c, 'sales_credit', k, '2025-06-10', '{}', '4000:1:1000:standard') from t;
update t set y = tests.pay(ann, c, 'sales', k, '2025-06-15', 13000, tests.to_docs(x || '=5000'));
select is(pg_temp.st(k, 'sales', '2025-06-01', '2025-06-30'), '0:0:0 12000:0:12000 0:1200:10800 0:13000:-2200', 'charges, credits and payments with a running balance') from t;
select tests.act(ann, format('select api.allocate(KEY, %L, ''payment'', %L, %L)', c, y, tests.to_docs(x || '=2000'))) from t; select is(pg_temp.st(k, 'sales', '2025-06-10', '2025-06-30'), '0:0:12000 0:1200:10800 0:13000:-2200', 'using an advance changes nothing owed; the first line carries the balance forward') from t;
select is(tests.val(ro, format('select string_agg(concat_ws('':'', type, total, remaining), '' '' order by item_date) from api.unused_credits(%L, ''2025-06-30'')', c)), 'sales_credit:1200:1200 payment:13000:6000', 'credits not used yet') from t;
select is(tests.val(ro, format('select count(*) from api.unused_credits(%L, ''2025-06-12'')', c)), '1', 'as at an earlier date') from t;
update t set x = tests.doc(ann, c, 'invoice', k, '2025-07-01', '{}', '4000:1:100:zero'); select tests.act(ann, format('select api.void_document(KEY, %L, 2, ''2025-07-02'', ''Wrong'')', x)) from t; select is(pg_temp.st(k, 'sales', '2025-07-01', '2025-07-31'), '0:0:-2200 100:0:-2100 0:100:-2200', 'a cancelled invoice shows both ways') from t;
select tests.doc(ann, c, 'bill', s, '2025-06-01', '{"reference": "S-9"}', '7100:1:3000:standard'), tests.pay(ann, c, 'purchases', s, '2025-06-20', 600) from t; select is(pg_temp.st(s, 'purchases', '2025-06-01', '2025-06-30'), '0:0:0 3600:0:3600 0:600:3000', 'a supplier, the same way') from t;
select is(tests.val(ro, format('select reference from api.contact_statement(%L, %L, ''purchases'', ''2025-06-01'', ''2025-06-02'') where row_no = 1', c, s)), 'S-9', 'with their reference') from t;

-- A full copy of the books, and the checks.
select is(tests.try(u, format('select * from api.export_lines(%L, ''2024-01-01'', ''2026-12-31'')', c)), 'not_allowed', 'only owners and accountants export everything') from t, unnest(array[bk, ro]) u;
select is(tests.val(ann, format('select concat_ws('' '', sum(debit) - sum(credit), count(*)) from api.export_lines(%L, ''2024-01-01'', ''2026-12-31'')', c)), '0 ' || (select count(*) from public.journal_lines where company_id = c), 'every line, and it balances') from t;
select is(tests.val(ann, format('select concat_ws('' '', count(distinct journal_number), min(journal_number)) from api.export_lines(%L, ''2024-01-01'', ''2026-12-31'', 2, 3)', c)), '3 3', 'in parts, never splitting a journal') from t;
select is(tests.val(ro, format('select coalesce(string_agg(name, '', ''), ''all'') from api.check_books(%L) where not passed', c)), 'all', 'every check passes') from t;
alter table public.documents disable trigger user; update public.documents set total = total + 1, net = net + 1 where company_id = (select c from t) and type = 'bill';
select is(tests.val(ro, format('select coalesce(string_agg(name, '', ''), ''all'') from api.check_books(%L) where not passed', c)) like '%agrees with its documents%', true, 'and a damaged document is found') from t;
select * from finish(); rollback;
