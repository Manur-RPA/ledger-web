begin; set local search_path = extensions, public; select no_plan();
create temp table t as select tests.new_user('ann@a.test') ann, tests.new_user('acc@a.test') acc, tests.new_user('bk@a.test') bk, tests.new_user('ro@a.test') ro, null::uuid c, null::uuid c2;
update t set c = tests.new_company(ann, 'Alpha');
select tests.join(ann, c, acc, 'accountant'), tests.join(ann, c, bk, 'bookkeeper'), tests.join(ann, c, ro, 'readonly') from t;

-- Only an owner manages the company.
create temp table act as select v.* from t, lateral (values
  ('change settings', format('select api.update_company(gen_random_uuid(), %L, 1, ''Alpha'', null, null, true, ''123456789'', ''{}'', 4, 1, true)', c)),
  ('invite', format('select api.invite_member(gen_random_uuid(), %L, ''n@a.test'', ''owner'')', c)),
  ('raise the accountant to owner', format('select api.change_member_role(gen_random_uuid(), %L, %L, ''owner'')', c, acc)),
  ('raise the bookkeeper to owner', format('select api.change_member_role(gen_random_uuid(), %L, %L, ''owner'')', c, bk)),
  ('raise the read-only user to owner', format('select api.change_member_role(gen_random_uuid(), %L, %L, ''owner'')', c, ro)),
  ('remove the owner', format('select api.remove_member(gen_random_uuid(), %L, %L)', c, ann))) v(what, sql);
select is(tests.try(u, sql), 'not_allowed', format('%s cannot %s', n, what)) from t, act, lateral (values ('accountant', acc), ('bookkeeper', bk), ('read-only user', ro)) r(n, u);
select is(tests.try(u, format('select * from api.list_audit_events(%L)', c)), want, n || ' reading the activity log') from t, lateral (values ('owner', ann, 'ok'), ('accountant', acc, 'ok'), ('bookkeeper', bk, 'not_allowed'), ('read-only user', ro, 'not_allowed')) r(n, u, want);
select is(tests.val(ro, 'select count(*) from public.company_members'), '4', 'a read-only user can see who has access') from t;
select is(tests.val(ro, 'select count(id) from public.invitations'), '0', 'only owners see invitations') from t;
select is(tests.val(ro, format('select email from public.profiles where id = %L', ann)), 'ann@a.test', 'colleagues can see each other') from t;
select is(tests.try(acc, format('select api.create_company(gen_random_uuid(), (select organisation_id from public.organisation_members), ''New'', null, null, false, null, ''{}'', 4, 1)')), 'not_allowed', 'an invited person cannot add companies to the organisation') from t;

-- A company always keeps an owner.
select is(tests.try(ann, format('select api.change_member_role(gen_random_uuid(), %L, %L, ''readonly'')', c, ann)), 'last_owner', 'the last owner cannot step down') from t;
select is(tests.try(ann, format('select api.remove_member(gen_random_uuid(), %L, %L)', c, ann)), 'last_owner', 'the last owner cannot leave') from t;
select is(tests.try(ann, format('select api.change_member_role(gen_random_uuid(), %L, %L, null)', c, bk)), 'invalid_input', 'a role is required') from t;
select is(tests.try(ann, format('select api.change_member_role(gen_random_uuid(), %L, %L, ''admin'')', c, bk)), '22P02', 'unknown roles are refused') from t;
select is(tests.try(ann, format('select api.change_member_role(gen_random_uuid(), %L, %L, ''owner'')', c, acc)), 'ok', 'an owner can appoint another') from t;
select is(tests.try(ann, format('select api.change_member_role(gen_random_uuid(), %L, %L, ''readonly'')', c, ann)), 'ok', 'and can then step down') from t;
select is(tests.try(ann, format('select api.invite_member(gen_random_uuid(), %L, ''z@a.test'', ''owner'')', c)), 'not_allowed', 'losing a role takes effect at once') from t;

-- Removing someone takes effect with the token they already hold.
select is(tests.try(acc, format('select api.remove_member(gen_random_uuid(), %L, %L)', c, bk)), 'ok', 'an owner can remove someone') from t;
select is(tests.val(bk, 'select count(*) from public.companies'), '0', 'a removed person sees nothing') from t;
select is(tests.val(bk, 'select count(*) from public.organisations'), '0', 'and leaves the organisation') from t;
select is(tests.try(acc, format('select api.remove_member(gen_random_uuid(), %L, %L)', c, bk)), 'not_found', 'removing them again fails') from t;
select * from finish(); rollback;
