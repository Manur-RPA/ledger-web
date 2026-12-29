create table public.profiles (
  id uuid primary key references auth.users (id) on delete restrict,
  email text not null,
  full_name text check (length(full_name) between 1 and 120),
  created_at timestamptz not null default now()
);
comment on table public.profiles is 'One row per login. Kept in step with auth.users.';

-- Every new login gets a profile. Later email changes follow.
create function private.sync_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, email, full_name)
  values (new.id, lower(new.email), nullif(left(btrim(coalesce(new.raw_user_meta_data ->> 'full_name', '')), 120), ''))
  on conflict (id) do update set email = excluded.email;
  return new;
end $$;
create trigger sync_profile after insert or update of email on auth.users
  for each row when (new.email is not null) execute function private.sync_profile();

create table public.organisations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(name) between 1 and 120),
  created_by uuid not null references public.profiles (id),
  created_at timestamptz not null default now()
);
comment on table public.organisations is 'The paying customer: an accounting firm or a business.';

create table public.organisation_members (
  organisation_id uuid not null references public.organisations (id),
  user_id uuid not null references public.profiles (id),
  role public.organisation_role not null,
  created_at timestamptz not null default now(),
  primary key (organisation_id, user_id)
);
create index organisation_members_user on public.organisation_members (user_id);
