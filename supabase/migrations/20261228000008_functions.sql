-- The actions a user can take. Each one checks the login and role itself, runs in one transaction and is safe to repeat.

create function api.update_profile(p_full_name text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_user();
  update public.profiles set full_name = private.clean_text(p_full_name, 'Your name', 120, true) where id = auth.uid();
end $$;

create function api.create_organisation(p_key uuid, p_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); prior jsonb; v uuid;
begin
  prior := private.begin_request(p_key, 'create_organisation', jsonb_build_object('name', p_name));
  if prior is not null then return (prior ->> 'response')::uuid; end if;
  perform 1 from public.profiles where id = u for update; -- one at a time per person, so the limit holds
  if (select count(*) from public.organisations where created_by = u) >= 5 then perform private.fail('limit_reached', 'You can create up to 5 organisations.'); end if;
  insert into public.organisations (name, created_by) values (private.clean_text(p_name, 'Organisation name', 120, true), u) returning id into v;
  insert into public.organisation_members (organisation_id, user_id, role) values (v, u, 'owner');
  perform private.finish_request(p_key, to_jsonb(v));
  return v;
end $$;

create function private.clean_vat_number(p_registered boolean, p_value text) returns text
language plpgsql immutable set search_path = '' as $$
declare v text := upper(regexp_replace(coalesce(p_value, ''), '\s', '', 'g'));
begin
  if not p_registered then return null; end if;
  if v !~ '^(GB)?(\d{9}|\d{12})$' then perform private.fail('invalid_input', 'Enter a UK VAT number: 9 or 12 digits, with or without GB.'); end if;
  return 'GB' || regexp_replace(v, '^GB', '');
end $$;

create function private.check_company(p_vat_features text[], p_month int, p_day int) returns void
language plpgsql immutable set search_path = '' as $$
begin
  if p_month not between 1 and 12 or p_day not between 1 and 28 or p_month is null or p_day is null then perform private.fail('invalid_input', 'Choose when the financial year starts.'); end if;
  if not coalesce(p_vat_features, '{}') <@ array['cash_accounting', 'flat_rate', 'other_scheme', 'reverse_charge', 'imports', 'ni_eu_goods', 'exempt_sales'] then perform private.fail('invalid_input', 'Choose VAT options from the list.'); end if;
end $$;

create function api.create_company(p_key uuid, p_organisation uuid, p_name text, p_address text, p_email text, p_vat_registered boolean, p_vat_number text, p_vat_features text[], p_year_start_month int, p_year_start_day int) returns uuid
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); prior jsonb; v uuid; reg boolean := coalesce(p_vat_registered, false);
begin
  if not exists (select 1 from public.organisation_members where organisation_id = p_organisation and user_id = u and role = 'owner') then perform private.fail('not_allowed', 'Only an owner of the organisation can add a company.'); end if;
  prior := private.begin_request(p_key, 'create_company', jsonb_build_array(p_organisation, p_name, p_address, p_email, reg, p_vat_number, p_vat_features, p_year_start_month, p_year_start_day));
  if prior is not null then return (prior ->> 'response')::uuid; end if;
  perform private.check_company(p_vat_features, p_year_start_month, p_year_start_day);
  insert into public.companies (organisation_id, name, address, email, vat_registered, vat_number, vat_features, year_start_month, year_start_day)
  values (p_organisation, private.clean_text(p_name, 'Company name', 120, true), private.clean_text(p_address, 'Address', 500, false), private.clean_email(p_email, 'Company email', false),
    reg, private.clean_vat_number(reg, p_vat_number), case when reg then coalesce(p_vat_features, '{}') else '{}' end, p_year_start_month, p_year_start_day) returning id into v;
  insert into public.company_members (company_id, user_id, role) values (v, u, 'owner');
  perform private.finish_request(p_key, to_jsonb(v));
  return v;
end $$;

-- p_version is the version the user was looking at. If someone else saved first, nothing is overwritten.
create function api.update_company(p_key uuid, p_company uuid, p_version int, p_name text, p_address text, p_email text, p_vat_registered boolean, p_vat_number text, p_vat_features text[], p_year_start_month int, p_year_start_day int, p_separate_approver boolean) returns int
language plpgsql security definer set search_path = '' as $$
declare prior jsonb; v int; reg boolean := coalesce(p_vat_registered, false);
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner');
  perform 1 from public.companies where id = p_company for update; perform private.require_role(p_company, 'owner');
  prior := private.begin_request(p_key, 'update_company', jsonb_build_array(p_company, p_version, p_name, p_address, p_email, reg, p_vat_number, p_vat_features, p_year_start_month, p_year_start_day, p_separate_approver));
  if prior is not null then return (prior ->> 'response')::int; end if;
  perform private.check_company(p_vat_features, p_year_start_month, p_year_start_day);
  update public.companies set name = private.clean_text(p_name, 'Company name', 120, true), address = private.clean_text(p_address, 'Address', 500, false), email = private.clean_email(p_email, 'Company email', false),
    vat_registered = reg, vat_number = private.clean_vat_number(reg, p_vat_number), vat_features = case when reg then coalesce(p_vat_features, '{}') else '{}' end,
    year_start_month = p_year_start_month, year_start_day = p_year_start_day, separate_approver = coalesce(p_separate_approver, true), version = version + 1, updated_at = now()
   where id = p_company and version = p_version returning version into v;
  if v is null then perform private.fail('changed_elsewhere', 'Someone else changed these settings. Reload the page to see the latest, then try again.'); end if;
  perform private.finish_request(p_key, to_jsonb(v));
  return v;
end $$;

-- Returns the token once. Inviting the same address again replaces its earlier open invitation.
create function api.invite_member(p_key uuid, p_company uuid, p_email text, p_role public.company_role) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); prior jsonb; e text := private.clean_email(p_email, 'Email', true); t text; v uuid; x timestamptz := now() + interval '7 days';
begin
  perform private.require_role(p_company, 'owner');
  perform 1 from public.companies where id = p_company for update; perform private.require_role(p_company, 'owner');
  prior := private.begin_request(p_key, 'invite_member', jsonb_build_array(p_company, e, p_role));
  if prior is not null then return prior -> 'response'; end if; -- without the token, which is never stored
  if p_role is null then perform private.fail('invalid_input', 'Choose a role.'); end if;
  if exists (select 1 from public.company_members m join public.profiles p on p.id = m.user_id where m.company_id = p_company and p.email = e) then perform private.fail('already_member', 'This person already has access.'); end if;
  if (select count(*) from public.invitations where company_id = p_company and created_at > now() - interval '1 day') >= 50 then perform private.fail('limit_reached', 'This company has sent 50 invitations today. Try again tomorrow.'); end if;
  update public.invitations set revoked_at = now() where company_id = p_company and email = e and accepted_at is null and revoked_at is null;
  t := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  insert into public.invitations (company_id, email, role, token_hash, created_by, expires_at) values (p_company, e, p_role, sha256(convert_to(t, 'UTF8')), u, x) returning id into v;
  perform private.finish_request(p_key, jsonb_build_object('id', v, 'expires_at', x));
  return jsonb_build_object('id', v, 'expires_at', x, 'token', t);
end $$;

create function api.revoke_invitation(p_key uuid, p_invitation uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.invitations;
begin
  perform private.require_user();
  select * into i from public.invitations where id = p_invitation;
  if i.id is null or private.company_role(i.company_id) is null then perform private.fail('not_found', 'Invitation not found.'); end if;
  perform private.require_role(i.company_id, 'owner');
  if private.begin_request(p_key, 'revoke_invitation', to_jsonb(p_invitation)) is not null then return; end if;
  update public.invitations set revoked_at = now() where id = p_invitation and accepted_at is null and revoked_at is null;
  if not found then perform private.fail('invitation_closed', 'This invitation is no longer open.'); end if;
end $$;

create function api.accept_invitation(p_key uuid, p_token text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare u uuid := private.require_user(); prior jsonb; i public.invitations; e text; h bytea := sha256(convert_to(coalesce(p_token, ''), 'UTF8')); o uuid;
begin
  prior := private.begin_request(p_key, 'accept_invitation', to_jsonb(encode(h, 'hex')));
  if prior is not null then return (prior ->> 'response')::uuid; end if;
  select * into i from public.invitations where token_hash = h;
  if i.id is null then perform private.fail('invitation_invalid', 'This invitation link is not valid. Ask for a new one.'); end if;
  select c.organisation_id into o from public.companies c where c.id = i.company_id for update; -- same lock order as the other member actions
  select * into i from public.invitations where id = i.id for update;
  select lower(a.email) into e from auth.users a where a.id = u and a.email_confirmed_at is not null;
  if e is distinct from i.email then perform private.fail('invitation_wrong_email', 'This invitation was sent to a different email address. Sign in with that address.'); end if;
  if i.accepted_at is not null then perform private.fail('invitation_used', 'This invitation has already been used.'); end if;
  if i.revoked_at is not null then perform private.fail('invitation_revoked', 'This invitation was cancelled or replaced. Ask for a new one.'); end if;
  if i.expires_at <= now() then perform private.fail('invitation_expired', 'This invitation has expired. Ask for a new one.'); end if;
  if exists (select 1 from public.company_members where company_id = i.company_id and user_id = u) then perform private.fail('already_member', 'You already have access to this company.'); end if;
  update public.invitations set accepted_at = now(), accepted_by = u where id = i.id;
  insert into public.organisation_members (organisation_id, user_id, role) values (o, u, 'member') on conflict do nothing;
  insert into public.company_members (company_id, user_id, role) values (i.company_id, u, i.role);
  perform private.finish_request(p_key, to_jsonb(i.company_id));
  return i.company_id;
end $$;

-- Locks the company first, so two owners acting at the same moment are handled one after the other.
create function private.lock_member(p_company uuid, p_user uuid, p_new_role public.company_role) returns public.company_role
language plpgsql security definer set search_path = '' as $$
declare r public.company_role;
begin
  perform private.require_role(p_company, 'owner');
  perform 1 from public.companies where id = p_company for update;
  perform private.require_role(p_company, 'owner'); -- again, because it may have changed while waiting
  select role into r from public.company_members where company_id = p_company and user_id = p_user;
  if r is null then perform private.fail('not_found', 'This person does not have access to the company.'); end if;
  if r = 'owner' and p_new_role is distinct from 'owner' and (select count(*) from public.company_members where company_id = p_company and role = 'owner') = 1 then
    perform private.fail('last_owner', 'A company must keep at least one owner. Make someone else an owner first.');
  end if;
  return r;
end $$;

create function api.change_member_role(p_key uuid, p_company uuid, p_user uuid, p_role public.company_role) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_user();
  if p_role is null then perform private.fail('invalid_input', 'Choose a role.'); end if;
  perform private.require_role(p_company, 'owner');
  if private.begin_request(p_key, 'change_member_role', jsonb_build_array(p_company, p_user, p_role)) is not null then return; end if;
  perform private.lock_member(p_company, p_user, p_role);
  update public.company_members set role = p_role where company_id = p_company and user_id = p_user;
end $$;

create function api.remove_member(p_key uuid, p_company uuid, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare o uuid;
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner');
  if private.begin_request(p_key, 'remove_member', jsonb_build_array(p_company, p_user)) is not null then return; end if;
  perform private.lock_member(p_company, p_user, null);
  delete from public.company_members where company_id = p_company and user_id = p_user;
  select organisation_id into o from public.companies where id = p_company;
  delete from public.organisation_members m where m.organisation_id = o and m.user_id = p_user and m.role = 'member'
    and not exists (select 1 from public.company_members cm join public.companies c on c.id = cm.company_id where c.organisation_id = o and cm.user_id = p_user);
end $$;

-- Newest first. Pass the last id you have as p_before to get the next page.
create function api.list_audit_events(p_company uuid, p_before bigint default null, p_limit int default 50)
returns table (id bigint, occurred_at timestamptz, actor_id uuid, actor_name text, action text, entity text, entity_id text, subject text, old_values jsonb, new_values jsonb, reason text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_user(); perform private.require_role(p_company, 'owner', 'accountant');
  return query
    select a.id, a.occurred_at, a.actor_id, coalesce(p.full_name, p.email, 'System'), a.action, a.entity, a.entity_id,
      case a.entity when 'company_members' then coalesce(s.full_name, s.email) when 'invitations' then coalesce(a.new_values ->> 'email', i.email) end, a.old_values, a.new_values, a.reason
    from public.audit_log a left join public.profiles p on p.id = a.actor_id
      left join public.profiles s on a.entity = 'company_members' and s.id::text = a.entity_id
      left join public.invitations i on a.entity = 'invitations' and i.id::text = a.entity_id
    where a.company_id = p_company and (p_before is null or a.id < p_before)
    order by a.id desc limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

revoke all on all functions in schema private from public, anon, service_role;
revoke all on all functions in schema api from public, anon, service_role;
grant execute on all functions in schema api to authenticated;
