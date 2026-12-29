create table public.audit_log (
  id bigint generated always as identity primary key,
  occurred_at timestamptz not null default clock_timestamp(),
  actor_id uuid,
  organisation_id uuid,
  company_id uuid,
  action text not null,
  entity text not null,
  entity_id text not null,
  old_values jsonb,
  new_values jsonb,
  reason text,
  request_id uuid
);
comment on table public.audit_log is 'Add-only history. Written by triggers, so no function can forget to record a change.';
create index audit_log_company on public.audit_log (company_id, id desc);
create index audit_log_organisation on public.audit_log (organisation_id, id desc) where company_id is null;

create function private.refuse_change() returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception using errcode = 'P0001', message = 'Audit records cannot be changed or deleted.', detail = 'audit_immutable';
end $$;
create trigger audit_log_immutable before update or delete or truncate on public.audit_log
  for each statement execute function private.refuse_change();

-- Records every insert, update and delete. Updates store only the fields that changed. Secrets are left out.
create function private.audit_row() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) - 'token_hash' end;
  n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) - 'token_hash' end;
  r jsonb := coalesce(n, o);
  v_company uuid := case when tg_table_name = 'companies' then (r ->> 'id')::uuid else (r ->> 'company_id')::uuid end;
  v_org uuid := case when tg_table_name = 'organisations' then (r ->> 'id')::uuid else (r ->> 'organisation_id')::uuid end;
begin
  if tg_op = 'UPDATE' then
    select jsonb_object_agg(k, o -> k), jsonb_object_agg(k, n -> k) into o, n
      from jsonb_object_keys(n) k where n -> k is distinct from o -> k and k not in ('updated_at', 'version');
    if n is null then return null; end if;
  end if;
  if v_org is null and v_company is not null then select c.organisation_id into v_org from public.companies c where c.id = v_company; end if;
  insert into public.audit_log (actor_id, organisation_id, company_id, action, entity, entity_id, old_values, new_values, reason, request_id)
  values (auth.uid(), v_org, v_company,
    coalesce(nullif(current_setting('app.action', true), ''), 'direct_' || lower(tg_op)), tg_table_name,
    coalesce(r ->> 'id', r ->> 'user_id'), o, n,
    nullif(current_setting('app.reason', true), ''), nullif(current_setting('app.request_id', true), '')::uuid);
  return null;
end $$;

create trigger audit after insert or update or delete on public.organisations for each row execute function private.audit_row();
create trigger audit after insert or update or delete on public.organisation_members for each row execute function private.audit_row();
create trigger audit after insert or update or delete on public.companies for each row execute function private.audit_row();
create trigger audit after insert or update or delete on public.company_members for each row execute function private.audit_row();
create trigger audit after insert or update or delete on public.invitations for each row execute function private.audit_row();
