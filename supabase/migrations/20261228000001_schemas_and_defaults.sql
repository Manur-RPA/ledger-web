-- Schemas, default permissions and shared types.
-- public:  business tables. Signed-in users may read them, limited by row-level security. Nobody writes to them directly.
-- api:     one function for each action. Signed-in users only.
-- private: permission checks and shared helpers. Never exposed through the API.
create schema if not exists api;
create schema if not exists private;

revoke all on schema api, private from public, anon, authenticated;
grant usage on schema api, private to authenticated;

-- Supabase gives new objects in public wide permissions. Start every new object with none instead.
alter default privileges in schema public revoke all on tables from anon, authenticated, service_role;
alter default privileges in schema public revoke all on sequences from anon, authenticated, service_role;
alter default privileges in schema public revoke all on functions from anon, authenticated, service_role;
alter default privileges revoke execute on functions from public;

create type public.organisation_role as enum ('owner', 'member');
create type public.company_role as enum ('owner', 'accountant', 'bookkeeper', 'readonly');

-- The one way to refuse an action. DETAIL carries a stable code for the server; the message is safe to show to users.
create function private.fail(p_code text, p_message text) returns void
language plpgsql set search_path = '' as $$
begin
  raise exception using errcode = 'P0001', message = p_message, detail = p_code;
end $$;

-- Trimmed text with a length limit. Empty text becomes null.
create function private.clean_text(p_value text, p_label text, p_max int, p_required boolean) returns text
language plpgsql immutable set search_path = '' as $$
declare v text := nullif(btrim(regexp_replace(coalesce(p_value, ''), '[\x01-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g')), '');
begin
  if v is null and p_required then perform private.fail('invalid_input', p_label || ' is required.'); end if;
  if length(v) > p_max then perform private.fail('invalid_input', p_label || ' is too long (maximum ' || p_max || ' characters).'); end if;
  return v;
end $$;

create function private.clean_email(p_value text, p_label text, p_required boolean) returns text
language plpgsql immutable set search_path = '' as $$
declare v text := lower(private.clean_text(p_value, p_label, 254, p_required));
begin
  if v is not null and v !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then perform private.fail('invalid_input', p_label || ' is not a valid email address.'); end if;
  return v;
end $$;
