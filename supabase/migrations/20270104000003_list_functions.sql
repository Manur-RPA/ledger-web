-- ---------- payment terms and methods ----------
create function api.save_payment_term(p_key uuid, p_company uuid, p_term uuid, p_name text, p_days int, p_default boolean, p_active boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; t public.payment_terms; nm text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'save_payment_term', jsonb_build_array(p_company, p_term, p_name, p_days, p_default, p_active)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  nm := private.clean_text(p_name, 'Name', 40, true); if p_days is null or p_days not between 0 and 365 then perform private.fail('invalid_input', 'Enter the number of days, from 0 to 365.'); end if;
  if exists (select 1 from public.payment_terms where company_id = p_company and days = p_days and id is distinct from p_term) then perform private.fail('already_exists', format('There is already a term for %s days.', p_days)); end if;
  if p_term is not null then select * into t from public.payment_terms where company_id = p_company and id = p_term; if t.id is null then perform private.fail('not_found', 'Payment term not found.'); end if; end if;
  if not coalesce(p_active, true) and (t.is_default or p_default) then perform private.fail('invalid_input', 'Choose another default before you switch this term off.'); end if;
  if t.is_default and not coalesce(p_default, false) then perform private.fail('invalid_input', 'To change the default, open the term you want instead and make it the default.'); end if;
  if p_default then update public.payment_terms set is_default = false where company_id = p_company and is_default and id is distinct from p_term; end if;
  if p_term is null then insert into public.payment_terms (company_id, name, days, is_default) values (p_company, nm, p_days, coalesce(p_default, false)) returning * into t;
  else update public.payment_terms set name = nm, days = p_days, is_default = coalesce(p_default, false), is_active = coalesce(p_active, true) where id = t.id; end if;
  perform private.finish_request(p_key, to_jsonb(t.id)); return t.id;
end $$;
create function api.save_payment_method(p_key uuid, p_company uuid, p_method uuid, p_name text, p_active boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; i uuid; nm text;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'save_payment_method', jsonb_build_array(p_company, p_method, p_name, p_active)); if prior is not null then return (prior ->> 'response')::uuid; end if; nm := private.clean_text(p_name, 'Name', 40, true);
  if exists (select 1 from public.payment_methods where company_id = p_company and lower(name) = lower(nm) and id is distinct from p_method) then perform private.fail('already_exists', nm || ' is already on the list.'); end if;
  if p_method is null then insert into public.payment_methods (company_id, name) values (p_company, nm) returning id into i;
  else update public.payment_methods set name = nm, is_active = coalesce(p_active, true) where company_id = p_company and id = p_method returning id into i; if i is null then perform private.fail('not_found', 'Payment method not found.'); end if; end if;
  perform private.finish_request(p_key, to_jsonb(i)); return i;
end $$;
-- Only an owner, because customers send money to whatever this says.
create function api.set_payment_details(p_key uuid, p_company uuid, p_version int, p_details text) returns int
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; v int;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner');
  prior := private.begin_request(p_key, 'set_payment_details', jsonb_build_array(p_company, p_version, p_details)); if prior is not null then return (prior ->> 'response')::int; end if;
  update public.companies set payment_details = private.clean_text(p_details, 'Payment details', 500, false), version = version + 1, updated_at = now() where id = p_company and version = p_version returning version into v;
  if v is null then perform private.fail('changed_elsewhere', 'Someone else changed these settings. Reload the page to see the latest, then try again.'); end if; perform private.finish_request(p_key, to_jsonb(v)); return v;
end $$;

-- ---------- products and services ----------
create function private.item_account(p_company uuid, p jsonb, p_key text, p_side public.trade_side, p_vat text) returns uuid language plpgsql stable security definer set search_path = '' as $$
declare a public.accounts; i uuid := private.j_uuid(p, p_key);
begin
  if i is null then return null; end if; select * into a from public.accounts where company_id = p_company and id = i; if a.id is null then perform private.fail('account_not_found', 'Choose an account from the list.'); end if;
  if not private.usable_on(a, p_side) then perform private.fail('account_not_found', format('%s %s cannot be used for %s.', a.code, a.name, p_side)); end if;
  if a.type = 'liability' and p_vat <> 'outside' then perform private.fail('invalid_input', format('%s holds money for someone else, so choose "No VAT (outside scope)".', a.name)); end if; return i;
end $$;
create function private.item_vat(p_value text) returns text language plpgsql immutable set search_path = '' as $$
begin if nullif(p_value, '') is not null and p_value not in ('standard', 'reduced', 'zero', 'exempt', 'outside') then perform private.fail('invalid_input', 'Choose a VAT rate from the list.'); end if; return nullif(p_value, ''); end $$;
create function private.item_price(p jsonb, p_key text, p_label text) returns bigint language sql immutable set search_path = '' as $$ select case when nullif(btrim(coalesce(p ->> p_key, '')), '') is not null then private.j_int(p, p_key, p_label, 0, 99999999999, null) end $$;
create function api.save_item(p_key uuid, p_company uuid, p_item uuid, p_version int, p_details jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; n public.items; o public.items; reg boolean;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  prior := private.begin_request(p_key, 'save_item', jsonb_build_array(p_company, p_item, p_version, p_details)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if jsonb_typeof(p_details) is distinct from 'object' then perform private.fail('invalid_input', 'The details could not be read.'); end if; select vat_registered into reg from public.companies where id = p_company;
  n.name := private.clean_text(p_details ->> 'name', 'Name', 120, true); n.code := private.clean_text(p_details ->> 'code', 'Code', 40, false);
  n.sales_description := private.clean_text(p_details ->> 'sales_description', 'Sales description', 300, false); n.purchase_description := private.clean_text(p_details ->> 'purchase_description', 'Purchase description', 300, false);
  n.sales_price := private.item_price(p_details, 'sales_price', 'Price'); n.purchase_price := private.item_price(p_details, 'purchase_price', 'Cost');
  n.sales_vat := private.item_vat(p_details ->> 'sales_vat'); n.purchase_vat := private.item_vat(p_details ->> 'purchase_vat');
  if not reg and (n.sales_vat <> 'outside' or n.purchase_vat <> 'outside') then perform private.fail('not_vat_registered', 'This company is not VAT registered, so choose "No VAT (outside scope)".'); end if;
  n.sales_account_id := private.item_account(p_company, p_details, 'sales_account_id', 'sales', n.sales_vat); n.purchase_account_id := private.item_account(p_company, p_details, 'purchase_account_id', 'purchases', n.purchase_vat); n.is_active := coalesce(p_details ->> 'is_active', 'true') = 'true';
  if exists (select 1 from public.items where company_id = p_company and lower(name) = lower(n.name) and id is distinct from p_item) then perform private.fail('already_exists', n.name || ' is already on the list.'); end if;
  if p_item is null then
    insert into public.items (company_id, name, code, sales_description, sales_price, sales_account_id, sales_vat, purchase_description, purchase_price, purchase_account_id, purchase_vat)
      values (p_company, n.name, n.code, n.sales_description, n.sales_price, n.sales_account_id, n.sales_vat, n.purchase_description, n.purchase_price, n.purchase_account_id, n.purchase_vat) returning * into o;
  else
    select * into o from public.items where company_id = p_company and id = p_item; if o.id is null then perform private.fail('not_found', 'Product or service not found.'); end if; if o.version is distinct from p_version then perform private.fail('changed_elsewhere', 'Someone else changed this. Reload the page to see the latest.'); end if;
    update public.items set name = n.name, code = n.code, sales_description = n.sales_description, sales_price = n.sales_price, sales_account_id = n.sales_account_id, sales_vat = n.sales_vat, purchase_description = n.purchase_description, purchase_price = n.purchase_price, purchase_account_id = n.purchase_account_id, purchase_vat = n.purchase_vat, is_active = n.is_active, version = version + 1 where id = o.id;
  end if;
  perform private.finish_request(p_key, to_jsonb(o.id)); return o.id;
end $$;
create function api.list_items(p_company uuid, p_search text default null, p_all boolean default true, p_offset int default 0, p_limit int default 50)
returns table (id uuid, name text, code text, sales_description text, sales_price bigint, sales_account_id uuid, sales_account text, sales_vat text, purchase_description text, purchase_price bigint, purchase_account_id uuid, purchase_account text, purchase_vat text, is_active boolean)
language plpgsql stable security definer set search_path = '' as $$
declare q text := lower(nullif(btrim(coalesce(p_search, '')), ''));
begin
  perform private.require_user(); perform private.can_read(p_company);
  return query select i.id, i.name, i.code, i.sales_description, i.sales_price, i.sales_account_id, s.code || ' ' || s.name, i.sales_vat, i.purchase_description, i.purchase_price, i.purchase_account_id, b.code || ' ' || b.name, i.purchase_vat, i.is_active
    from public.items i left join public.accounts s on s.id = i.sales_account_id left join public.accounts b on b.id = i.purchase_account_id
    where i.company_id = p_company and (p_all or i.is_active) and (q is null or position(q in lower(concat_ws(' ', i.name, i.code, i.sales_description, s.name))) > 0) order by lower(i.name), i.id offset greatest(coalesce(p_offset, 0), 0) limit least(greatest(coalesce(p_limit, 50), 1), 2000);
end $$;

-- ---------- bringing lists in from another system ----------
create function private.account_paths(p_company uuid) returns table (id uuid, path text, type public.account_type) language sql stable security definer set search_path = '' as $$
  with recursive t as (select a.id, a.name p, a.type from public.accounts a where a.company_id = p_company and a.parent_id is null union all select a.id, t.p || ':' || a.name, a.type from public.accounts a join t on a.parent_id = t.id where a.company_id = p_company) select t.id, lower(t.p), t.type from t $$;
-- p_rows: [{path: 'Parent:Child', code, subtype, is_bank, system}]. With p_save false nothing is saved, and the answer shows what would happen.
-- A row that names a system account joins it, because the ledger must have only one of each. Nothing that exists is changed.
create function api.import_accounts(p_key uuid, p_company uuid, p_rows jsonb, p_save boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; x record; known jsonb; codes text[]; parts text[]; nm text; up text; pth text; t public.account_type; st public.account_subtype; sys public.accounts; pid uuid; pt text; code text; base text; i uuid; n int; out jsonb := '[]'; why text; made int := 0; r jsonb;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if p_save then prior := private.begin_request(p_key, 'import_accounts', jsonb_build_array(p_company, p_rows)); if prior is not null then return prior -> 'response'; end if; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) not between 1 and 2000 then perform private.fail('invalid_input', 'The file must have 1 to 2,000 accounts.'); end if;
  select coalesce(jsonb_object_agg(a.type::text || '|' || a.path, a.id), '{}') into known from private.account_paths(p_company) a; select array_agg(a.code) into codes from public.accounts a where a.company_id = p_company; perform set_config('app.seeding', 'on', true);
  for x in select v, o from jsonb_array_elements(p_rows) with ordinality y(v, o) order by array_length(string_to_array(v ->> 'path', ':'), 1), o loop
    parts := (select array_agg(btrim(private.mask_cards(p)) order by k) from unnest(string_to_array(coalesce(x.v ->> 'path', ''), ':')) with ordinality z(p, k)); nm := parts[array_length(parts, 1)]; why := null; i := gen_random_uuid(); code := null; pid := null;
    if coalesce(nm, '') = '' or length(nm) > 80 then out := out || jsonb_build_object('row', x.o, 'path', left(x.v ->> 'path', 200), 'result', 'problem', 'note', 'The name must be 1 to 80 characters.'); continue; end if;
    if coalesce(x.v ->> 'subtype', '') not in ('fixed_asset', 'current_asset', 'current_liability', 'long_term_liability', 'equity', 'income', 'other_income', 'cost_of_sales', 'operating_expense', 'other_expense') then out := out || jsonb_build_object('row', x.o, 'path', x.v ->> 'path', 'result', 'problem', 'note', 'The type is not known.'); continue; end if;
    st := (x.v ->> 'subtype')::public.account_subtype; t := private.account_type_of(st); pth := lower(array_to_string(parts, ':'));
    if known ? (t::text || '|' || pth) then out := out || jsonb_build_object('row', x.o, 'path', array_to_string(parts, ':'), 'result', 'exists', 'note', 'Already in the chart.'); continue; end if;
    if x.v ->> 'system' is not null then select * into sys from public.accounts where company_id = p_company and system_key = x.v ->> 'system' and type = t;
      if sys.id is not null then known := known || jsonb_build_object(t::text || '|' || pth, sys.id); out := out || jsonb_build_object('row', x.o, 'path', array_to_string(parts, ':'), 'result', 'joined', 'code', sys.code, 'note', format('Uses %s %s.', sys.code, sys.name)); continue; end if; end if;
    if array_length(parts, 1) > 1 then up := lower(array_to_string(parts[1:array_length(parts, 1) - 1], ':')); pid := (known ->> (t::text || '|' || up))::uuid; if pid is null then
      if known ? (t::text || '|' || lower(nm)) then out := out || jsonb_build_object('row', x.o, 'path', array_to_string(parts, ':'), 'result', 'exists', 'note', 'Already in the chart.'); continue; end if;
      why := 'Its parent was not found with the same type, so it has none.'; known := known || jsonb_build_object(t::text || '|' || lower(nm), i); end if; end if;
    code := btrim(coalesce(x.v ->> 'code', '')); if code !~ '^\d{3,8}$' or code = any (codes) then
      if code <> '' then why := concat_ws(' ', why, format('Code %s could not be used.', left(code, 20))); end if;
      base := case when (x.v ->> 'is_bank') = 'true' and st = 'current_asset' then '12' else case st when 'fixed_asset' then '01' when 'current_asset' then '13' when 'current_liability' then '23' when 'long_term_liability' then '26' when 'equity' then '33' when 'income' then '41' when 'other_income' then '49' when 'cost_of_sales' then '52' when 'operating_expense' then '76' else '92' end end;
      select base || lpad(g::text, 3, '0') into code from generate_series(1, 999) g where base || lpad(g::text, 3, '0') <> all (codes) order by g limit 1; if code is null then perform private.fail('invalid_input', 'There are too many accounts of one type to number.'); end if;
    end if;
    codes := codes || code; known := known || jsonb_build_object(t::text || '|' || pth, i); made := made + 1;
    if p_save then insert into public.accounts (id, company_id, code, name, subtype, parent_id, is_bank, tax_behaviour) values (i, p_company, code, nm, st, pid, coalesce(x.v ->> 'is_bank', '') = 'true' and st in ('current_asset', 'current_liability'),
      (case when st in ('income', 'other_income') then 'sales' when st in ('fixed_asset', 'cost_of_sales', 'operating_expense', 'other_expense') then 'purchases' else 'none' end)::public.tax_behaviour); end if;
    out := out || jsonb_strip_nulls(jsonb_build_object('row', x.o, 'path', array_to_string(parts, ':'), 'result', 'new', 'code', code, 'note', why));
  end loop;
  perform set_config('app.seeding', '', true); r := jsonb_build_object('added', made, 'rows', out);
  if p_save then
    insert into public.audit_log (actor_id, organisation_id, company_id, action, entity, entity_id, new_values, request_id) select auth.uid(), c.organisation_id, c.id, 'import_accounts', 'companies', c.id::text, jsonb_build_object('accounts', made), p_key from public.companies c where c.id = p_company;
    perform private.finish_request(p_key, r); end if; return r;
end $$;
-- p_rows: [{name, code, sales_description, purchase_description, sales_price, purchase_price, sales_account, purchase_account}]. Accounts are full names, such as 'Income:Fees'.
create function api.import_items(p_key uuid, p_company uuid, p_rows jsonb, p_vat text, p_save boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; x record; out jsonb := '[]'; r jsonb; made int := 0; names text[]; nm text; sa public.accounts; pa public.accounts; sv text; pv text; why text; reg boolean; paths jsonb;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant');
  if p_save then prior := private.begin_request(p_key, 'import_items', jsonb_build_array(p_company, p_rows, p_vat)); if prior is not null then return prior -> 'response'; end if; end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) not between 1 and 2000 then perform private.fail('invalid_input', 'The file must have 1 to 2,000 products or services.'); end if;
  select vat_registered into reg from public.companies where id = p_company; perform private.item_vat(p_vat); if not reg then p_vat := 'outside'; end if; select array_agg(lower(name)) into names from public.items where company_id = p_company; names := coalesce(names, '{}'); perform set_config('app.seeding', 'on', true);
  -- One name can exist under two types, so income and cost accounts are preferred over the rest.
  select coalesce(jsonb_object_agg(path, ids), '{}') into paths from (select path, jsonb_agg(id order by type in ('income', 'expense') desc, id) ids from private.account_paths(p_company) group by path) z;
  for x in select v, o from jsonb_array_elements(p_rows) with ordinality y(v, o) order by o loop
    nm := left(btrim(private.mask_cards(coalesce(x.v ->> 'name', ''))), 120); why := null; sa := null; pa := null;
    if nm = '' then out := out || jsonb_build_object('row', x.o, 'name', '', 'result', 'problem', 'note', 'The name is missing.'); continue; end if; if lower(nm) = any (names) then out := out || jsonb_build_object('row', x.o, 'name', nm, 'result', 'exists', 'note', 'Already on the list.'); continue; end if;
    select a.* into sa from jsonb_array_elements_text(paths -> lower(btrim(x.v ->> 'sales_account'))) with ordinality e(i, k) join public.accounts a on a.id = e.i::uuid where private.usable_on(a, 'sales') order by k limit 1;
    select a.* into pa from jsonb_array_elements_text(paths -> lower(btrim(x.v ->> 'purchase_account'))) with ordinality e(i, k) join public.accounts a on a.id = e.i::uuid where private.usable_on(a, 'purchases') order by k limit 1;
    if sa.id is null and coalesce(x.v ->> 'sales_account', '') <> '' then why := format('The account "%s" was not found.', left(x.v ->> 'sales_account', 100)); end if; if pa.id is null and coalesce(x.v ->> 'purchase_account', '') <> '' then why := concat_ws(' ', why, format('The account "%s" was not found.', left(x.v ->> 'purchase_account', 100))); end if;
    sv := case when sa.type = 'liability' then 'outside' else nullif(p_vat, '') end; pv := case when pa.type = 'liability' then 'outside' else nullif(p_vat, '') end; names := names || lower(nm); made := made + 1;
    if p_save then insert into public.items (company_id, name, code, sales_description, sales_price, sales_account_id, sales_vat, purchase_description, purchase_price, purchase_account_id, purchase_vat)
      values (p_company, nm, private.clean_text(left(x.v ->> 'code', 40), 'Code', 40, false), private.clean_text(left(x.v ->> 'sales_description', 300), 'Description', 300, false), private.item_price(x.v, 'sales_price', 'Price'), sa.id, sv, private.clean_text(left(x.v ->> 'purchase_description', 300), 'Description', 300, false), private.item_price(x.v, 'purchase_price', 'Cost'), pa.id, pv); end if;
    out := out || jsonb_strip_nulls(jsonb_build_object('row', x.o, 'name', nm, 'result', 'new', 'account', coalesce(sa.code || ' ' || sa.name, pa.code || ' ' || pa.name), 'note', why));
  end loop;
  perform set_config('app.seeding', '', true); r := jsonb_build_object('added', made, 'rows', out);
  if p_save then
    insert into public.audit_log (actor_id, organisation_id, company_id, action, entity, entity_id, new_values, request_id) select auth.uid(), c.organisation_id, c.id, 'import_items', 'companies', c.id::text, jsonb_build_object('items', made), p_key from public.companies c where c.id = p_company;
    perform private.finish_request(p_key, r); end if; return r;
end $$;

-- ---------- attachments ----------
create function private.has_record(p_company uuid, p_kind public.attachment_kind, p_record uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select case p_kind when 'document' then exists (select 1 from public.documents where company_id = p_company and id = p_record) when 'payment' then exists (select 1 from public.payments where company_id = p_company and id = p_record) when 'journal' then exists (select 1 from public.journals where company_id = p_company and id = p_record)
    when 'contact' then exists (select 1 from public.contacts where company_id = p_company and id = p_record) else exists (select 1 from public.vat_returns where company_id = p_company and id = p_record) end $$;
-- What the first bytes say the file is. A program renamed to .pdf is refused.
create function private.looks_like(p bytea, p_type text) returns boolean language plpgsql immutable set search_path = '' as $$
begin
  if p_type = 'application/pdf' then return position('%PDF-'::bytea in substring(p from 1 for 1024)) > 0; end if; if p_type = 'image/png' then return substring(p from 1 for 8) = '\x89504e470d0a1a0a'; end if; if p_type = 'image/jpeg' then return substring(p from 1 for 3) = '\xffd8ff'; end if;
  if p_type = 'image/webp' then return substring(p from 1 for 4) = 'RIFF'::bytea and substring(p from 9 for 4) = 'WEBP'::bytea; end if; if p_type like 'application/vnd.openxml%' then return substring(p from 1 for 4) = '\x504b0304'; end if;
  if p_type in ('text/csv', 'text/plain') then return position('\x00'::bytea in p) = 0 and substring(p from 1 for 2) <> 'MZ'::bytea; end if; return false;
end $$;
create function api.add_attachment(p_key uuid, p_company uuid, p_kind public.attachment_kind, p_record uuid, p_name text, p_type text, p_data text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; b bytea; h text; nm text; i uuid;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper');
  if length(p_data) > 14200000 then perform private.fail('file_refused', 'The file is larger than 10 MB.'); end if; begin b := decode(coalesce(p_data, ''), 'base64'); exception when others then perform private.fail('file_refused', 'The file could not be read.'); end; h := encode(sha256(b), 'hex');
  prior := private.begin_request(p_key, 'add_attachment', jsonb_build_array(p_company, p_kind, p_record, p_name, p_type, h)); if prior is not null then return (prior ->> 'response')::uuid; end if;
  if p_kind is null or not coalesce(private.has_record(p_company, p_kind, p_record), false) then perform private.fail('not_found', 'The record was not found.'); end if;
  nm := private.clean_text(regexp_replace(coalesce(p_name, ''), '^.*[/\\]', ''), 'The file name', 160, true); if length(b) = 0 then perform private.fail('file_refused', nm || ' is empty.'); end if; if length(b) > 10485760 then perform private.fail('file_refused', nm || ' is larger than 10 MB.'); end if;
  if coalesce(p_type, '') not in ('application/pdf', 'image/png', 'image/jpeg', 'image/webp', 'text/csv', 'text/plain', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document') or not private.looks_like(b, p_type) then perform private.fail('file_refused', nm || ' is not a file type you can attach. Use PDF, JPG, PNG, WebP, Excel, Word, CSV or text.'); end if;
  if exists (select 1 from public.attachments where company_id = p_company and kind = p_kind and record_id = p_record and sha256 = h and removed_at is null) then perform private.fail('already_exists', nm || ' is already attached.'); end if;
  if (select count(*) from public.attachments where company_id = p_company and kind = p_kind and record_id = p_record and removed_at is null) >= 20 then perform private.fail('limit_reached', 'A record can have up to 20 files.'); end if;
  insert into public.attachments (company_id, kind, record_id, file_name, content_type, size, sha256, uploaded_by) values (p_company, p_kind, p_record, nm, p_type, length(b), h, auth.uid()) returning id into i; insert into private.attachment_content values (i, b);
  perform private.finish_request(p_key, to_jsonb(i)); return i;
end $$;
-- The file is hidden, not destroyed, because it may be evidence for a posted entry.
create function api.remove_attachment(p_key uuid, p_company uuid, p_attachment uuid, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.attachments;
begin
  perform private.require_user(); perform private.lock_company(p_company, 'owner', 'accountant', 'bookkeeper'); if private.begin_request(p_key, 'remove_attachment', jsonb_build_array(p_company, p_attachment, p_reason)) is not null then return; end if;
  perform set_config('app.reason', private.clean_text(p_reason, 'A reason', 200, true), true); select * into a from public.attachments where company_id = p_company and id = p_attachment and removed_at is null; if a.id is null then perform private.fail('not_found', 'The file was not found.'); end if;
  if private.company_role(p_company) = 'bookkeeper' and a.uploaded_by <> auth.uid() then perform private.fail('not_allowed', 'Only an owner, an accountant or the person who added it can remove a file.'); end if;
  update public.attachments set removed_at = now(), removed_by = auth.uid() where id = a.id;
end $$;
create function api.read_attachment(p_company uuid, p_attachment uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  perform private.require_user(); perform private.can_read(p_company);
  select jsonb_build_object('name', a.file_name, 'type', a.content_type, 'data', encode(c.content, 'base64')) into r from public.attachments a join private.attachment_content c on c.attachment_id = a.id where a.company_id = p_company and a.id = p_attachment and a.removed_at is null;
  if r is null then perform private.fail('not_found', 'The file was not found.'); end if; return r;
end $$;

-- ---------- previous and next ----------
-- In the same order as the lists: newest first for documents, payments and journals, and by name for contacts and items.
create function api.neighbours(p_company uuid, p_kind text, p_record uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare p uuid; n uuid; d public.documents; y public.payments; j public.journals; nm text;
begin
  perform private.require_user(); perform private.can_read(p_company);
  if p_kind = 'document' then select * into d from public.documents where company_id = p_company and id = p_record;
    select id into p from public.documents where company_id = p_company and type = d.type and (doc_date, created_at, id) > (d.doc_date, d.created_at, d.id) order by doc_date, created_at, id limit 1;
    select id into n from public.documents where company_id = p_company and type = d.type and (doc_date, created_at, id) < (d.doc_date, d.created_at, d.id) order by doc_date desc, created_at desc, id desc limit 1;
  elsif p_kind = 'payment' then select * into y from public.payments where company_id = p_company and id = p_record;
    select id into p from public.payments where company_id = p_company and side = y.side and (payment_date, created_at, id) > (y.payment_date, y.created_at, y.id) order by payment_date, created_at, id limit 1;
    select id into n from public.payments where company_id = p_company and side = y.side and (payment_date, created_at, id) < (y.payment_date, y.created_at, y.id) order by payment_date desc, created_at desc, id desc limit 1;
  elsif p_kind = 'journal' then select * into j from public.journals where company_id = p_company and id = p_record;
    select id into p from public.journals where company_id = p_company and number > j.number order by number limit 1; select id into n from public.journals where company_id = p_company and number < j.number order by number desc limit 1;
  elsif p_kind in ('customer', 'supplier') then select lower(name) into nm from public.contacts where company_id = p_company and id = p_record;
    select id into p from public.contacts where company_id = p_company and (case p_kind when 'customer' then is_customer else is_supplier end) and (lower(name), id) < (nm, p_record) order by lower(name) desc, id desc limit 1;
    select id into n from public.contacts where company_id = p_company and (case p_kind when 'customer' then is_customer else is_supplier end) and (lower(name), id) > (nm, p_record) order by lower(name), id limit 1;
  elsif p_kind = 'item' then select lower(name) into nm from public.items where company_id = p_company and id = p_record;
    select id into p from public.items where company_id = p_company and (lower(name), id) < (nm, p_record) order by lower(name) desc, id desc limit 1; select id into n from public.items where company_id = p_company and (lower(name), id) > (nm, p_record) order by lower(name), id limit 1;
  else perform private.fail('invalid_input', 'This list has no order.'); end if;
  return jsonb_build_object('previous', p, 'next', n);
end $$;
-- What one contact owes by age, for the foot of a statement.
create function api.contact_ages(p_company uuid, p_contact uuid, p_side public.trade_side, p_date date) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb;
begin
  perform private.require_user(); perform private.can_read(p_company); if not exists (select 1 from public.contacts where company_id = p_company and id = p_contact) then perform private.fail('not_found', 'Contact not found.'); end if;
  select to_jsonb(a) - 'contact_id' - 'name' into r from api.aged_balances(p_company, p_side, p_date) a where a.contact_id = p_contact; return coalesce(r, '{"not_due": 0, "days_30": 0, "days_60": 0, "days_90": 0, "older": 0, "credits": 0, "total": 0}');
end $$;

-- ---------- permissions ----------
do $$ declare t text; begin foreach t in array array['payment_terms', 'payment_methods', 'items', 'attachments'] loop
  execute format('alter table public.%I enable row level security', t); execute format('create policy read_mine on public.%I for select to authenticated using (company_id in (select private.my_company_ids()))', t);
  execute format('revoke all on public.%I from public, anon, authenticated, service_role', t); execute format('grant select on public.%I to authenticated', t); end loop; end $$;
revoke all on private.attachment_content from public, anon, authenticated, service_role;
revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant execute on function private.has_two_step(), private.my_company_ids(), private.my_owned_company_ids(), private.my_organisation_ids(), private.my_colleague_ids() to authenticated;
revoke all on all functions in schema api from public, anon, service_role;
grant execute on all functions in schema api to authenticated;
