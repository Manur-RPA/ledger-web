-- Permission checks. Each one needs a completed two-step login (aal2) and reads membership from the tables,
-- never from the token, so removing someone takes effect at once.
create function private.has_two_step() returns boolean
language sql stable set search_path = '' as $$ select auth.uid() is not null and coalesce(auth.jwt() ->> 'aal', '') = 'aal2' $$;

create function private.company_role(p_company uuid) returns public.company_role
language sql stable security definer set search_path = '' as $$
  select m.role from public.company_members m where m.company_id = p_company and m.user_id = auth.uid() and private.has_two_step();
$$;

create function private.my_company_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select m.company_id from public.company_members m where m.user_id = auth.uid() and private.has_two_step();
$$;

create function private.my_owned_company_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select m.company_id from public.company_members m where m.user_id = auth.uid() and m.role = 'owner' and private.has_two_step();
$$;

create function private.my_organisation_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select m.organisation_id from public.organisation_members m where m.user_id = auth.uid() and private.has_two_step();
$$;

create function private.my_colleague_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select o.user_id from public.company_members me join public.company_members o using (company_id)
   where me.user_id = auth.uid() and private.has_two_step();
$$;

-- For functions: stop unless signed in with two steps.
create function private.require_user() returns uuid
language plpgsql stable set search_path = '' as $$
begin
  if auth.uid() is null then perform private.fail('not_signed_in', 'Sign in to continue.'); end if;
  if not private.has_two_step() then perform private.fail('two_step_required', 'Complete two-step verification to continue.'); end if;
  return auth.uid();
end $$;

-- For functions: stop unless the user has one of these roles in the company.
-- A company the user can't see gives the same answer as one that doesn't exist.
create function private.require_role(p_company uuid, variadic p_roles public.company_role[]) returns public.company_role
language plpgsql stable set search_path = '' as $$
declare r public.company_role := private.company_role(p_company);
begin
  if r is null then perform private.fail('not_found', 'Company not found.'); end if;
  if not r = any (p_roles) then perform private.fail('not_allowed', 'Your role does not allow this.'); end if;
  return r;
end $$;

alter table public.profiles enable row level security;
alter table public.organisations enable row level security;
alter table public.organisation_members enable row level security;
alter table public.companies enable row level security;
alter table public.company_members enable row level security;
alter table public.invitations enable row level security;
alter table public.audit_log enable row level security;
alter table private.idempotency_records enable row level security;

create policy read_own_and_colleagues on public.profiles for select to authenticated
  using (id = (select auth.uid()) or id in (select private.my_colleague_ids()));
create policy read_mine on public.organisations for select to authenticated using (id in (select private.my_organisation_ids()));
create policy read_mine on public.organisation_members for select to authenticated
  using (user_id = (select auth.uid()) and organisation_id in (select private.my_organisation_ids()));
create policy read_mine on public.companies for select to authenticated using (id in (select private.my_company_ids()));
create policy read_mine on public.company_members for select to authenticated using (company_id in (select private.my_company_ids()));
create policy owners_read on public.invitations for select to authenticated using (company_id in (select private.my_owned_company_ids()));
-- audit_log and idempotency_records have no policy on purpose: only functions read them.

revoke all on all tables in schema public from public, anon, authenticated, service_role;
revoke all on all tables in schema private from public, anon, authenticated, service_role;
revoke all on all functions in schema private from public, anon, authenticated, service_role;
grant select on public.profiles, public.organisations, public.organisation_members, public.companies, public.company_members to authenticated;
grant select (id, company_id, email, role, created_by, created_at, expires_at, accepted_at, accepted_by, revoked_at) on public.invitations to authenticated;
-- Row-level security runs these as the signed-in user. The private schema is not exposed through the API.
grant execute on function private.has_two_step(), private.my_company_ids(), private.my_owned_company_ids(), private.my_organisation_ids(), private.my_colleague_ids() to authenticated;
