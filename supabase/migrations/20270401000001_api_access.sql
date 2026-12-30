-- PHASE 9. Access for other software: test companies, licences, keys, limits and a request log.
-- Another program has no login. It sends a key to the ONE function in the schema "gate". That function checks the key, then acts as the
-- person who made the key, through the same api functions as the screens. It can never do more than that person, and it can't post anything.
create type public.company_environment as enum ('live', 'test');
create type public.api_permission as enum ('read', 'write_contacts', 'write_invoices', 'write_bills');

alter table public.companies add column environment public.company_environment not null default 'live';
comment on column public.companies.environment is 'A test company holds invented data. It never changes to live, or back.';
create function private.guard_environment() returns trigger language plpgsql security definer set search_path = '' as $$
begin if new.environment is distinct from old.environment then perform private.fail('not_allowed', 'A test company cannot become a live one.'); end if; return new; end $$;
create trigger guard_environment before update on public.companies for each row execute function private.guard_environment();
create function private.refuse_test_email() returns trigger language plpgsql security definer set search_path = '' as $$
begin if exists (select 1 from public.companies where id = new.company_id and environment = 'test') then perform private.fail('test_company', 'A test company does not send emails.'); end if; return new; end $$;
create trigger refuse_test_email before insert on public.email_log for each row execute function private.refuse_test_email();

create table public.api_licences (
  company_id uuid primary key references public.companies (id), id uuid not null unique default gen_random_uuid(),
  starts_on date not null, ends_on date not null check (ends_on >= starts_on),
  per_minute int not null check (per_minute between 1 and 1000), per_day int not null check (per_day between 1 and 1000000),
  note text check (length(note) <= 200), updated_at timestamptz not null default now()
);
comment on table public.api_licences is 'Who may use the live API, and how much. Only an administrator of the service changes it, with private.set_api_licence.';
create trigger audit after insert or update or delete on public.api_licences for each row execute function private.audit_row();

create table public.api_keys (
  id uuid primary key default gen_random_uuid(), company_id uuid not null references public.companies (id),
  name text not null check (length(name) between 1 and 60), hint text not null, token_hash bytea not null unique,
  permissions public.api_permission[] not null check (cardinality(permissions) > 0),
  created_by uuid not null references public.profiles (id), created_at timestamptz not null default now(), days int not null check (days between 1 and 365),
  expires_at timestamptz not null, replaced_by uuid, revoked_at timestamptz, revoked_by uuid references public.profiles (id),
  unique (company_id, id), foreign key (company_id, replaced_by) references public.api_keys (company_id, id)
);
comment on column public.api_keys.token_hash is 'SHA-256 of the key. The key itself is shown once and never stored.';
create index api_keys_company on public.api_keys (company_id, created_at desc);
create trigger audit after insert or update or delete on public.api_keys for each row execute function private.audit_row();

-- Counters and the log change with every request, so they stay out of the audit log.
create table private.api_key_use (key_id uuid primary key references public.api_keys (id), minute timestamptz not null, n int not null, last_used_at timestamptz not null);
create table private.api_days (company_id uuid not null references public.companies (id), day date not null, n int not null, primary key (company_id, day));
create table private.api_requests (
  id bigint generated always as identity primary key, company_id uuid not null references public.companies (id), key_id uuid not null,
  at timestamptz not null default clock_timestamp(), op text not null, status int not null, code text, record_id uuid, ms int not null, ref text,
  foreign key (company_id, key_id) references public.api_keys (company_id, id)
);
comment on table private.api_requests is 'What was asked and the outcome. Never the key, the address, the body or the answer. Kept for 90 days.';
create index api_requests_company on private.api_requests (company_id, id desc); create index api_requests_old on private.api_requests (company_id, at);
alter table public.api_licences enable row level security; alter table public.api_keys enable row level security; alter table private.api_key_use enable row level security; alter table private.api_days enable row level security; alter table private.api_requests enable row level security;
create policy read_mine on public.api_licences for select to authenticated using (company_id in (select private.my_company_ids()));
revoke all on public.api_licences, public.api_keys, private.api_key_use, private.api_days, private.api_requests from public, anon, authenticated, service_role;
grant select (company_id, starts_on, ends_on, per_minute, per_day) on public.api_licences to authenticated;

-- The activity log names the key as well as the person it acts for.
create function private.name_api_key() returns trigger language plpgsql security definer set search_path = '' as $$
declare k text := nullif(current_setting('app.api_key', true), '');
begin if k is not null then new.reason := concat_ws(' ', new.reason, 'Through the API key "' || k || '".'); end if; return new; end $$;
create trigger name_api_key before insert on public.audit_log for each row execute function private.name_api_key();

/* ---------- licences: run by an administrator of the service in the SQL editor ---------- */
create function private.set_api_licence(p_company uuid, p_ends_on date, p_per_minute int default 120, p_per_day int default 10000, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.companies where id = p_company and environment = 'live') then perform private.fail('not_found', 'No live company has that id.'); end if;
  perform set_config('app.action', 'set_api_licence', true);
  insert into public.api_licences (company_id, starts_on, ends_on, per_minute, per_day, note) values (p_company, private.uk_today(), p_ends_on, p_per_minute, p_per_day, p_note)
    on conflict (company_id) do update set ends_on = excluded.ends_on, per_minute = excluded.per_minute, per_day = excluded.per_day, note = excluded.note, updated_at = now();
end $$;
create function private.end_api_licence(p_company uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('app.action', 'end_api_licence', true);
  update public.api_licences set starts_on = least(starts_on, private.uk_today() - 1), ends_on = private.uk_today() - 1, updated_at = now() where company_id = p_company; if not found then perform private.fail('not_found', 'This company has no licence.'); end if;
end $$;
create function private.has_licence(p_company uuid) returns boolean language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.api_licences where company_id = p_company and private.uk_today() between starts_on and ends_on) $$;

/* ---------- keys: owners only ---------- */
create function private.make_api_key(p_company uuid, p_name text, p_permissions public.api_permission[], p_days int) returns jsonb language plpgsql security definer set search_path = '' as $$
declare env public.company_environment; t text; v uuid; x timestamptz := now() + make_interval(days => p_days); h text;
begin
  select environment into env from public.companies where id = p_company;
  if env = 'live' and not private.has_licence(p_company) then perform private.fail('licence_needed', 'Live keys need an API licence. You can build and test with a test company first.'); end if;
  if (select count(*) from public.api_keys where company_id = p_company and revoked_at is null and expires_at > now()) >= 10 then perform private.fail('limit_reached', 'A company can have up to 10 working keys. Stop one you no longer need.'); end if;
  t := 'lk_' || env || '_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''); h := left(t, 12) || '…' || right(t, 4);
  insert into public.api_keys (company_id, name, hint, token_hash, permissions, created_by, days, expires_at) values (p_company, p_name, h, sha256(convert_to(t, 'UTF8')), p_permissions, auth.uid(), p_days, x) returning id into v;
  return jsonb_build_object('id', v, 'hint', h, 'expires_at', x, 'token', t);
end $$;
create function api.create_api_key(p_key uuid, p_company uuid, p_name text, p_permissions public.api_permission[], p_days int) returns jsonb language plpgsql security definer set search_path = '' as $$
declare prior jsonb; n text; r jsonb; ps public.api_permission[];
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner');
  prior := private.begin_request(p_key, 'create_api_key', jsonb_build_array(p_company, p_name, p_permissions, p_days)); if prior is not null then return prior -> 'response'; end if; -- without the key itself, which is never stored
  n := private.clean_text(p_name, 'Name', 60, true); ps := array(select distinct x from unnest(p_permissions) x where x is not null order by x);
  if cardinality(ps) = 0 then perform private.fail('invalid_input', 'Choose at least one thing the key may do.'); end if;
  if p_days is null or p_days not in (30, 90, 180, 365) then perform private.fail('invalid_input', 'Choose how long the key works.'); end if;
  if exists (select 1 from public.api_keys where company_id = p_company and lower(name) = lower(n) and revoked_at is null and expires_at > now()) then perform private.fail('already_exists', 'A working key already has that name.'); end if;
  r := private.make_api_key(p_company, n, ps, p_days); perform private.finish_request(p_key, r - 'token'); return r;
end $$;
-- A new key with the same settings. The old one keeps working for a day, so nothing stops while you swap them.
create function api.replace_api_key(p_key uuid, p_company uuid, p_id uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare prior jsonb; k public.api_keys; r jsonb;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner');
  prior := private.begin_request(p_key, 'replace_api_key', jsonb_build_array(p_company, p_id)); if prior is not null then return prior -> 'response'; end if;
  select * into k from public.api_keys where company_id = p_company and id = p_id for update; if k.id is null then perform private.fail('not_found', 'Key not found.'); end if;
  if k.revoked_at is not null or k.expires_at <= now() or k.replaced_by is not null then perform private.fail('wrong_status', 'This key has already stopped or been replaced.'); end if;
  r := private.make_api_key(p_company, k.name, k.permissions, k.days); update public.api_keys set replaced_by = (r ->> 'id')::uuid, expires_at = least(expires_at, now() + interval '1 day') where id = k.id;
  perform private.finish_request(p_key, r - 'token'); return r;
end $$;
create function api.stop_api_key(p_key uuid, p_company uuid, p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner'); if private.begin_request(p_key, 'stop_api_key', jsonb_build_array(p_company, p_id)) is not null then return; end if;
  update public.api_keys set revoked_at = now(), revoked_by = auth.uid() where company_id = p_company and id = p_id and revoked_at is null; if not found then perform private.fail('not_found', 'Key not found.'); end if;
end $$;
create function api.list_api_keys(p_company uuid) returns table (id uuid, name text, hint text, permissions text[], created_by_name text, created_at timestamptz, expires_at timestamptz, last_used_at timestamptz, state text) language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner');
  return query select k.id, k.name, k.hint, k.permissions::text[], coalesce(p.full_name, p.email), k.created_at, k.expires_at, u.last_used_at,
      case when k.revoked_at is not null then 'stopped' when k.expires_at <= now() then 'expired' when m.user_id is null then 'maker_left' when k.replaced_by is not null then 'replaced' else 'working' end
    from public.api_keys k join public.profiles p on p.id = k.created_by left join private.api_key_use u on u.key_id = k.id left join public.company_members m on m.company_id = k.company_id and m.user_id = k.created_by
    where k.company_id = p_company order by (k.revoked_at is null and k.expires_at > now()) desc, k.created_at desc limit 100;
end $$;
create function api.list_api_requests(p_company uuid, p_failed boolean default false, p_before bigint default null, p_limit int default 50) returns table (id bigint, at timestamptz, key_name text, op text, status int, code text, record_id uuid, ms int, ref text) language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner');
  return query select r.id, r.at, k.name, r.op, r.status, r.code, r.record_id, r.ms, r.ref from private.api_requests r join public.api_keys k on k.id = r.key_id
    where r.company_id = p_company and (not coalesce(p_failed, false) or r.status >= 400) and (p_before is null or r.id < p_before) order by r.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

/* ---------- a test company: the same books, rules and VAT, with invented data ---------- */
create function api.create_test_company(p_key uuid, p_company uuid) returns uuid language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); prior jsonb; c public.companies; v uuid; n text; income uuid; rate text;
begin
  perform private.lock_company(p_company, 'owner'); select * into c from public.companies where id = p_company;
  prior := private.begin_request(p_key, 'create_test_company', jsonb_build_array(p_company)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if c.environment = 'test' then perform private.fail('not_allowed', 'This is already a test company.'); end if;
  if not exists (select 1 from public.organisation_members where organisation_id = c.organisation_id and user_id = u and role = 'owner') then perform private.fail('not_allowed', 'Only an owner of the organisation can add a test company.'); end if;
  perform 1 from public.organisations where id = c.organisation_id for update;
  if (select count(*) from public.companies where organisation_id = c.organisation_id and environment = 'test') >= 3 then perform private.fail('limit_reached', 'Your organisation already has 3 test companies.'); end if;
  n := left(c.name, 113) || ' (test)'; rate := case when c.vat_registered then 'standard' else 'outside' end;
  insert into public.companies (organisation_id, name, vat_registered, vat_number, vat_features, year_start_month, year_start_day, environment) values (c.organisation_id, n, c.vat_registered, case when c.vat_registered then 'GB999999999' end, '{}', c.year_start_month, c.year_start_day, 'test') returning id into v;
  insert into public.company_members (company_id, user_id, role) values (v, u, 'owner');
  insert into public.contacts (company_id, name, is_customer, is_supplier, email, terms_days) values (v, 'Harbour Cafe', true, false, 'accounts@harbour.example', 14), (v, 'Northgate Dental', true, false, 'office@northgate.example', 30), (v, 'Paper and Print Supplies', false, true, 'billing@paper.example', 30), (v, 'City Cleaning', false, true, 'hello@cleaning.example', 7);
  select id into income from public.accounts where company_id = v and code = '4000';
  insert into public.items (company_id, name, sales_description, sales_price, sales_account_id, sales_vat) values (v, 'Consulting', 'Consulting, per hour', 8000, income, rate), (v, 'Monthly support', 'Monthly support plan', 25000, income, rate);
  perform private.finish_request(p_key, to_jsonb(v)); return v;
end $$;

/* ---------- what the API shows ---------- */
create function private.api_money(p bigint) returns text language sql immutable set search_path = '' as $$ select (p / 100.0)::numeric(16, 2)::text $$;
-- "1250.5" becomes 125050. Exact: it never passes through a rounded number.
create function private.api_pence(p jsonb, p_key text, p_label text, p_default bigint) returns bigint language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p ->> p_key, '')), '');
begin
  if v is null then if p_default is null then perform private.fail('invalid_input', p_label || ' is required.'); end if; return p_default; end if;
  if v !~ '^-?\d{1,9}(\.\d{1,2})?$' then perform private.fail('invalid_input', p_label || ' must be pounds and pence, such as 1250.00.'); end if; return (v::numeric * 100)::bigint;
end $$;
create function private.api_percent(p jsonb, p_key text, p_label text) returns bigint language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p ->> p_key, '')), '');
begin if v is null then return 0; end if; if v !~ '^\d{1,3}(\.\d{1,2})?$' or v::numeric > 100 then perform private.fail('invalid_input', p_label || ' must be from 0 to 100.'); end if; return (v::numeric * 100)::bigint; end $$;
create function private.api_contact(c public.contacts) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('id', c.id, 'name', c.name, 'is_customer', c.is_customer, 'is_supplier', c.is_supplier, 'email', c.email, 'phone', c.phone, 'address', c.address, 'vat_number', c.vat_number, 'payment_terms_days', c.terms_days, 'is_active', c.is_active, 'created_at', c.created_at, 'updated_at', c.updated_at) $$;
create function private.api_state(d public.documents, p_left bigint) returns text language sql stable set search_path = '' as $$
  select case when d.status <> 'approved' then d.status::text when p_left = 0 then 'paid' when d.due_date < private.uk_today() then 'overdue' when p_left < d.total then 'part_paid' else 'unpaid' end $$;
create function private.api_document(d public.documents, p_left bigint, p_lines boolean) returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', d.id, 'number', d.number, 'status', private.api_state(d, p_left), 'contact', jsonb_build_object('id', d.contact_id, 'name', (select name from public.contacts where company_id = d.company_id and id = d.contact_id)), 'date', d.doc_date, 'due_date', d.due_date, 'reference', d.reference,
      'net', private.api_money(d.net), 'vat', private.api_money(d.vat), 'total', private.api_money(d.total), 'left_to_pay', case when d.status = 'approved' then private.api_money(p_left) end, 'created_at', d.created_at, 'updated_at', d.updated_at)
    || case when p_lines then jsonb_build_object('notes', d.notes, 'prices_include_vat', d.includes_vat, 'lines', (select coalesce(jsonb_agg(jsonb_build_object('description', l ->> 'description', 'quantity', l ->> 'quantity', 'unit_price', private.api_money((l ->> 'unit_price')::bigint), 'discount_percent', ((l ->> 'discount_bp')::int / 100.0)::numeric(5, 2)::text,
      'account_code', (select code from public.accounts where company_id = d.company_id and id = (l ->> 'account_id')::uuid), 'vat_code', l ->> 'vat_code', 'net', private.api_money((l ->> 'net')::bigint), 'vat', private.api_money((l ->> 'vat')::bigint)) order by o), '[]') from jsonb_array_elements(d.lines) with ordinality x(l, o))) else '{}'::jsonb end $$;
create function private.api_one_document(p_company uuid, p_type public.document_type, p_id uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare d public.documents;
begin
  select * into d from public.documents where company_id = p_company and id = p_id and type = p_type; if d.id is null then perform private.fail('not_found', case p_type when 'invoice' then 'Invoice' else 'Bill' end || ' not found.'); end if;
  return private.api_document(d, coalesce((select o.remaining from private.open_items(p_company, 'infinity') o where o.kind = 'document' and o.id = d.id), 0), true)
    || jsonb_build_object('files', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'name', a.file_name, 'type', a.content_type, 'size', a.size) order by a.uploaded_at), '[]') from public.attachments a where a.company_id = p_company and a.kind = 'document' and a.record_id = d.id and a.removed_at is null));
end $$;
-- The place to carry on from: the last row's time and id. Rows come oldest change first, so a sync never misses one.
create function private.api_mark(p_at timestamptz, p_id uuid) returns text language sql stable set search_path = '' as $$ select translate(encode(convert_to(to_char(p_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') || p_id, 'UTF8'), 'base64'), E'\n', '') $$;
create function private.api_from_mark(p text, out at timestamptz, out id uuid) language plpgsql stable set search_path = '' as $$
declare t text;
begin
  if p is null then at := '-infinity'; id := '00000000-0000-0000-0000-000000000000'; return; end if;
  begin t := convert_from(decode(p, 'base64'), 'UTF8'); at := left(t, 27)::timestamptz; id := substr(t, 28)::uuid; exception when others then at := null; end; if at is null or id is null then perform private.fail('invalid_input', 'cursor is not valid. Use next_cursor from the answer before.'); end if;
end $$;
create function private.api_time(p jsonb, p_key text) returns timestamptz language plpgsql stable set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p ->> p_key, '')), ''); t timestamptz;
begin if v is null then return '-infinity'; end if; begin if v !~ '^\d{4}-\d\d-\d\d(T\d\d:\d\d(:\d\d(\.\d{1,6})?)?(Z|[+-]\d\d:\d\d))?$' then raise exception 'bad'; end if; t := v::timestamptz; exception when others then perform private.fail('invalid_input', p_key || ' must be a time such as 2027-01-31T09:00:00Z.'); end; return t; end $$;

/* ---------- what the API can do. Reads are direct. Every change goes through the same function as the screens. ---------- */
create function private.api_lines(p_company uuid, p_side public.trade_side, p jsonb) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare x jsonb; i public.items; a public.accounts; n int := 0; r jsonb := '[]'; at text; item uuid;
begin
  if jsonb_typeof(p) is distinct from 'array' or jsonb_array_length(p) = 0 then perform private.fail('invalid_input', 'Add at least one line.'); end if; if jsonb_array_length(p) > 100 then perform private.fail('invalid_input', 'A document can have up to 100 lines.'); end if;
  for x in select value from jsonb_array_elements(p) loop
    n := n + 1; at := format('Line %s: ', n); if jsonb_typeof(x) <> 'object' then perform private.fail('invalid_input', at || 'send an object.'); end if; i := null; a := null; item := private.j_uuid(x, 'item_id');
    if item is not null then select * into i from public.items where company_id = p_company and id = item; if i.id is null then perform private.fail('not_found', at || 'the product or service was not found.'); end if; if not i.is_active then perform private.fail('invalid_input', at || i.name || ' is switched off.'); end if; end if;
    if nullif(x ->> 'account_code', '') is not null then select * into a from public.accounts where company_id = p_company and code = x ->> 'account_code'; else select * into a from public.accounts where company_id = p_company and id = case p_side when 'sales' then i.sales_account_id else i.purchase_account_id end; end if;
    if a.id is null then perform private.fail('account_not_found', at || case when nullif(x ->> 'account_code', '') is null then 'account_code is required.' else 'no account has that code.' end); end if;
    r := r || jsonb_build_object('description', coalesce(nullif(x ->> 'description', ''), case p_side when 'sales' then i.sales_description else i.purchase_description end, i.name), 'quantity', coalesce(nullif(x ->> 'quantity', ''), '1'), 'unit_price', private.api_pence(x, 'unit_price', at || 'unit_price', case p_side when 'sales' then i.sales_price else i.purchase_price end),
      'discount_bp', private.api_percent(x, 'discount_percent', at || 'discount_percent'), 'account_id', a.id, 'vat_code', coalesce(nullif(x ->> 'vat_code', ''), case p_side when 'sales' then i.sales_vat else i.purchase_vat end), 'item_id', i.id);
  end loop; return r;
end $$;
create function private.api_run(p_company uuid, p_op text, p_id uuid, p jsonb, p_key uuid) returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.trade_side := case when p_op like 'invoices.%' then 'sales' else 'purchases' end; t public.document_type := case when p_op like 'invoices.%' then 'invoice' else 'bill' end; lim int; m record; r jsonb; v uuid; since timestamptz; q text; d_from date; d_to date; who uuid; st text;
begin
  perform private.can_read(p_company); if jsonb_typeof(p) is distinct from 'object' then perform private.fail('invalid_input', 'Send a JSON object.'); end if;
  if p_op like '%.list' then
    lim := private.j_int(p, 'limit', 'limit', 1, 100, 50); m := private.api_from_mark(nullif(p ->> 'cursor', '')); since := private.api_time(p, 'updated_since'); q := lower(nullif(btrim(coalesce(p ->> 'search', '')), ''));
  end if;
  case p_op
  when 'company.get' then select jsonb_build_object('id', c.id, 'name', c.name, 'environment', c.environment, 'currency', 'GBP', 'vat_registered', c.vat_registered, 'vat_number', c.vat_number, 'financial_year_starts', format('%s-%s', lpad(c.year_start_month::text, 2, '0'), lpad(c.year_start_day::text, 2, '0'))) into r from public.companies c where c.id = p_company; return r;
  when 'accounts.list' then select jsonb_build_object('data', coalesce(jsonb_agg(jsonb_build_object('code', a.code, 'name', a.name, 'type', a.type, 'use_on_invoices', a.is_active and private.usable_on(a, 'sales'), 'use_on_bills', a.is_active and private.usable_on(a, 'purchases'), 'is_active', a.is_active) order by a.code), '[]')) into r from public.accounts a where a.company_id = p_company; return r;
  when 'vat_codes.list' then select jsonb_build_object('data', jsonb_agg(jsonb_build_object('code', c.code, 'name', c.name, 'rate_percent', (c.rate_bp / 100.0)::numeric(5, 2)::text) order by c.sort)) into r from private.vat_codes c where private.uk_today() between c.valid_from and coalesce(c.valid_to, 'infinity'); return r;
  when 'items.list' then
    select jsonb_agg(jsonb_build_object('id', x.id, 'name', x.name, 'code', x.code, 'sales_price', private.api_money(x.sales_price), 'purchase_price', private.api_money(x.purchase_price), 'sales_vat_code', x.sales_vat, 'purchase_vat_code', x.purchase_vat, 'is_active', x.is_active, 'mark', private.api_mark(x.created_at, x.id)) order by x.created_at, x.id) into r
      from (select * from public.items i where i.company_id = p_company and (i.created_at, i.id) > (m.at, m.id) and (q is null or position(q in lower(concat_ws(' ', i.name, i.code))) > 0) order by i.created_at, i.id limit lim + 1) x;
  when 'contacts.list' then
    st := nullif(p ->> 'type', ''); if st is not null and st not in ('customer', 'supplier') then perform private.fail('invalid_input', 'type must be customer or supplier.'); end if;
    select jsonb_agg(private.api_contact(x) || jsonb_build_object('mark', private.api_mark(x.updated_at, x.id)) order by x.updated_at, x.id) into r
      from (select * from public.contacts c where c.company_id = p_company and (c.updated_at, c.id) > (m.at, m.id) and c.updated_at >= since and (st is null or case st when 'customer' then c.is_customer else c.is_supplier end) and (q is null or position(q in lower(concat_ws(' ', c.name, c.email))) > 0) order by c.updated_at, c.id limit lim + 1) x;
  when 'invoices.list', 'bills.list' then
    st := nullif(p ->> 'status', ''); if st is not null and st not in ('draft', 'submitted', 'rejected', 'void', 'unpaid', 'part_paid', 'overdue', 'paid') then perform private.fail('invalid_input', 'status is not one of the choices.'); end if;
    who := private.j_uuid(p, 'contact_id'); d_from := private.j_date(p, 'date_from', 'date_from', '2000-01-01'); d_to := private.j_date(p, 'date_to', 'date_to', current_date + 730);
    with o as materialized (select id, remaining from private.open_items(p_company, 'infinity') where kind = 'document'),
      x as (select d, d.updated_at u, d.id i, coalesce(o.remaining, 0) l from public.documents d left join o on o.id = d.id where d.company_id = p_company and d.type = t and (d.updated_at, d.id) > (m.at, m.id) and d.updated_at >= since and (who is null or d.contact_id = who) and d.doc_date between d_from and d_to and (st is null or private.api_state(d, coalesce(o.remaining, 0)) = st) order by d.updated_at, d.id limit lim + 1)
    select jsonb_agg(private.api_document(x.d, x.l, false) || jsonb_build_object('mark', private.api_mark(x.u, x.i)) order by x.u, x.i) into r from x;
  when 'contacts.get' then select private.api_contact(c) into r from public.contacts c where c.company_id = p_company and c.id = p_id; if r is null then perform private.fail('not_found', 'Contact not found.'); end if; return r;
  when 'invoices.get', 'bills.get' then return private.api_one_document(p_company, t, p_id);
  when 'contacts.create' then
    v := api.save_contact(p_key, p_company, null, null, jsonb_build_object('name', p ->> 'name', 'is_customer', coalesce(p ->> 'is_customer', 'false'), 'is_supplier', coalesce(p ->> 'is_supplier', 'false'), 'email', p ->> 'email', 'phone', p ->> 'phone', 'address', p ->> 'address', 'vat_number', p ->> 'vat_number', 'terms_days', p ->> 'payment_terms_days'));
    return private.api_run(p_company, 'contacts.get', v, '{}', null);
  when 'invoices.create', 'bills.create' then
    -- Always a draft: the last two values are "don't submit" and "don't go over a credit limit".
    v := (api.save_document(p_key, p_company, null, null, t, jsonb_build_object('contact_id', p ->> 'contact_id', 'doc_date', p ->> 'date', 'due_date', p ->> 'due_date', 'reference', p ->> 'reference', 'notes', p ->> 'notes', 'includes_vat', coalesce(p ->> 'prices_include_vat', 'false'),
      'vat_adjustment', case when s = 'purchases' then private.api_pence(p, 'vat_adjustment', 'vat_adjustment', 0) else 0 end, 'lines', private.api_lines(p_company, s, p -> 'lines')), false, false) ->> 'document_id')::uuid;
    return private.api_one_document(p_company, t, v);
  when 'invoices.attach', 'bills.attach' then
    perform private.api_one_document(p_company, t, p_id); v := api.add_attachment(p_key, p_company, 'document', p_id, p ->> 'file_name', p ->> 'content_type', p ->> 'content');
    select jsonb_build_object('id', a.id, 'name', a.file_name, 'type', a.content_type, 'size', a.size) into r from public.attachments a where a.company_id = p_company and a.id = v; return r;
  else perform private.fail('not_found', 'There is nothing at this address.');
  end case;
  r := coalesce(r, '[]'); if jsonb_array_length(r) > lim then return jsonb_build_object('data', (select jsonb_agg(e - 'mark' order by o) from jsonb_array_elements(r) with ordinality y(e, o) where o <= lim), 'next_cursor', r -> (lim - 1) ->> 'mark'); end if;
  return jsonb_build_object('data', (select coalesce(jsonb_agg(e - 'mark' order by o), '[]') from jsonb_array_elements(r) with ordinality y(e, o)), 'next_cursor', null);
end $$;

/* ---------- the gate: the only function a visitor without a login can call ---------- */
create schema gate; revoke all on schema gate from public; grant usage on schema gate to anon;
create function gate.request(p_token text, p_op text, p_id uuid default null, p_input jsonb default '{}', p_idempotency text default null, p_ref text default null) returns jsonb language plpgsql security definer set search_path = '' as $$
declare t0 timestamptz := clock_timestamp(); mine timestamptz := date_trunc('minute', clock_timestamp()); k public.api_keys; c public.companies; l public.api_licences; r public.company_role; per_minute int := 60; per_day int := 1000; used int; today int; need public.api_permission;
  st int := 200; body jsonb; code text; msg text; sqls text; rid uuid; before text := current_setting('request.jwt.claims', true);
begin
  -- One answer for a key that is wrong in any way, unless the caller has shown that they hold a real one.
  if coalesce(p_token, '') !~ '^lk_(live|test)_[0-9a-f]{64}$' then return private.api_no(401, 'key_not_valid', 'The key is missing or not right.'); end if;
  select * into k from public.api_keys where token_hash = sha256(convert_to(p_token, 'UTF8')); if k.id is null then return private.api_no(401, 'key_not_valid', 'The key is missing or not right.'); end if;
  if k.revoked_at is not null then return private.api_no(401, 'key_stopped', 'This key has been stopped. Make a new one.'); end if;
  if k.expires_at <= now() then return private.api_no(401, 'key_expired', 'This key has expired. Make a new one.'); end if;
  select * into c from public.companies where id = k.company_id;
  -- From here on, act as the person who made the key. If they have left the company, the key has nobody to act for.
  perform set_config('request.jwt.claims', jsonb_build_object('sub', k.created_by, 'role', 'authenticated', 'aal', 'aal2')::text, true), set_config('app.api_key', k.name || ' (' || k.hint || ')', true);
  r := private.company_role(c.id);
  if r is null then st := 401; code := 'key_maker_left'; msg := 'The person who made this key no longer has access to the company. Make a new one.'; end if;
  if st = 200 and c.environment = 'live' then select * into l from public.api_licences x where x.company_id = c.id and private.uk_today() between x.starts_on and x.ends_on; if l.company_id is null then st := 403; code := 'licence_needed'; msg := 'This company has no API licence today.'; else per_minute := l.per_minute; per_day := l.per_day; end if; end if;
  -- Counted here as well as on the web server, so nobody gets round it by calling the database directly. Every request counts, refused ones too.
  insert into private.api_key_use as u values (k.id, mine, 1, clock_timestamp()) on conflict (key_id) do update set n = case when u.minute = excluded.minute then u.n + 1 else 1 end, minute = excluded.minute, last_used_at = excluded.last_used_at returning u.n into used;
  if used > per_minute then
    if used = per_minute + 1 then insert into private.api_requests (company_id, key_id, op, status, code, ms, ref) values (c.id, k.id, coalesce(left(p_op, 40), ''), 429, 'too_many_requests', 0, left(p_ref, 20)); end if; -- once a minute, so a flood can't fill the log
    perform set_config('request.jwt.claims', coalesce(before, ''), true), set_config('app.api_key', '', true);
    return private.api_no(429, 'too_many_requests', 'Too many requests this minute. Wait, then try again.') || jsonb_build_object('limit', per_minute, 'remaining', 0, 'wait', greatest(1, 60 - extract(second from clock_timestamp())::int));
  end if;
  if st = 200 then
    insert into private.api_days as u values (c.id, private.uk_today(), 1) on conflict (company_id, day) do update set n = u.n + 1 returning u.n into today;
    if today > per_day then st := 429; code := 'daily_limit'; msg := 'This company has used all its requests for today. The count starts again at midnight, UK time.'; end if;
  end if;
  if st = 200 then
    need := case when p_op in ('company.get', 'accounts.list', 'vat_codes.list', 'items.list', 'contacts.list', 'contacts.get', 'invoices.list', 'invoices.get', 'bills.list', 'bills.get') then 'read' when p_op = 'contacts.create' then 'write_contacts' when p_op in ('invoices.create', 'invoices.attach') then 'write_invoices' when p_op in ('bills.create', 'bills.attach') then 'write_bills' end;
    if need is null then st := 404; code := 'not_found'; msg := 'There is nothing at this address.';
    elsif not need = any (k.permissions) then st := 403; code := 'permission_needed'; msg := 'This key may not do that. It needs the permission "' || need || '".';
    elsif need <> 'read' and coalesce(p_idempotency, '') !~ '^[\x21-\x7e]{8,200}$' then st := 400; code := 'idempotency_key_needed'; msg := 'Send an Idempotency-Key header of 8 to 200 letters, digits or symbols. Use the same one when you try again.'; end if;
  end if;
  if st = 200 then
    begin
      body := private.api_run(c.id, p_op, p_id, coalesce(p_input, '{}'), case when need <> 'read' then md5(k.id::text || p_idempotency)::uuid end); if need <> 'read' then st := 201; end if; rid := coalesce(p_id, (case when need <> 'read' then body ->> 'id' end)::uuid);
    exception when raise_exception then get stacked diagnostics code = pg_exception_detail, msg = message_text; body := null;
        if code = 'request_reused' then msg := 'This Idempotency-Key was already used with different details.'; elsif msg like 'Reload the page%' then msg := 'An id is not valid.'; end if;
        st := case when code = 'not_found' then 404 when code = 'not_allowed' then 403 when code in ('request_reused', 'already_exists', 'changed_elsewhere') then 409 else 422 end;
      when others then get stacked diagnostics sqls = returned_sqlstate; body := null; st := 500; code := 'server_error'; msg := 'Something went wrong and nothing was saved. Try again with the same Idempotency-Key.';
    end;
  end if;
  insert into private.api_requests (company_id, key_id, op, status, code, record_id, ms, ref) values (c.id, k.id, coalesce(left(p_op, 40), ''), st, coalesce(sqls, code), rid, extract(milliseconds from clock_timestamp() - t0)::int, left(p_ref, 20));
  delete from private.api_requests where id in (select id from private.api_requests where company_id = c.id and at < now() - interval '90 days' limit 100);
  perform set_config('request.jwt.claims', coalesce(before, ''), true), set_config('app.api_key', '', true);
  if st >= 400 then return private.api_no(st, code, msg) || jsonb_build_object('limit', per_minute, 'remaining', per_minute - used) || case when sqls is null then '{}'::jsonb else jsonb_build_object('sqlstate', sqls) end; end if;
  return jsonb_build_object('status', st, 'body', body, 'limit', per_minute, 'remaining', per_minute - used, 'company', c.id);
end $$;
create function private.api_no(p_status int, p_code text, p_message text) returns jsonb language sql immutable set search_path = '' as $$ select jsonb_build_object('status', p_status, 'code', p_code, 'message', p_message) $$;

revoke all on all functions in schema gate from public, anon, authenticated, service_role; grant execute on function gate.request(text, text, uuid, jsonb, text, text) to anon;
revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant execute on function private.has_two_step(), private.my_company_ids(), private.my_owned_company_ids(), private.my_organisation_ids(), private.my_colleague_ids() to authenticated;
revoke all on all functions in schema api from public, anon, service_role; grant execute on all functions in schema api to authenticated;
