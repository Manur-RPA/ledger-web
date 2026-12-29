create table public.invitations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  email text not null check (email = lower(email)),
  role public.company_role not null,
  token_hash bytea not null unique,
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  accepted_at timestamptz,
  accepted_by uuid references public.profiles (id),
  revoked_at timestamptz,
  check ((accepted_at is null) = (accepted_by is null)),
  check (accepted_at is null or revoked_at is null)
);
comment on column public.invitations.token_hash is 'SHA-256 of the token. The token itself is shown once and never stored.';
create unique index one_open_invitation on public.invitations (company_id, email) where accepted_at is null and revoked_at is null;
