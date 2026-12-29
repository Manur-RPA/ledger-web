-- Drafts and approval. A draft holds what a person typed. Posting it creates a journal; the draft then can't change.
create type public.draft_kind as enum ('manual', 'opening', 'reversal');
create type public.draft_status as enum ('draft', 'submitted', 'rejected', 'posted');

alter table public.companies add column journal_approval_limit bigint check (journal_approval_limit between 0 and 99999999999);
comment on column public.companies.journal_approval_limit is 'Journals of this amount or more, in pence, need approval. 0 means every journal. Null means none.';

create table public.journal_drafts (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies (id),
  kind public.draft_kind not null default 'manual',
  status public.draft_status not null default 'draft',
  journal_date date not null,
  description text not null check (length(description) between 1 and 300),
  lines jsonb not null,
  total bigint not null default 0,
  reverses_id uuid,
  journal_id uuid,
  created_by uuid not null references public.profiles (id),
  updated_by uuid not null references public.profiles (id),
  submitted_by uuid references public.profiles (id),
  submitted_at timestamptz,
  decided_by uuid references public.profiles (id),
  decided_at timestamptz,
  decision_reason text check (length(decision_reason) <= 500),
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (company_id, id),
  foreign key (company_id, reverses_id) references public.journals (company_id, id),
  foreign key (company_id, journal_id) references public.journals (company_id, id),
  check ((kind = 'reversal') = (reverses_id is not null)), check ((status = 'posted') = (journal_id is not null)), check (status <> 'rejected' or decision_reason is not null)
);
create index journal_drafts_open on public.journal_drafts (company_id, status, journal_date) where status <> 'posted';
create unique index one_open_opening on public.journal_drafts (company_id) where kind = 'opening' and status <> 'posted';
create unique index one_open_reversal on public.journal_drafts (company_id, reverses_id) where kind = 'reversal' and status = 'submitted';
create trigger audit after insert or update or delete on public.journal_drafts for each row execute function private.audit_row();

create function private.post_draft(d public.journal_drafts, p_key uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
begin
  if d.kind = 'reversal' then return private.reverse_journal(d.company_id, d.reverses_id, d.journal_date, d.description, d.created_by, p_key); end if;
  if d.kind = 'opening' then return private.post_opening(d.company_id, d.journal_date, d.id, d.lines, d.created_by, p_key); end if;
  return private.post_journal(d.company_id, d.journal_date, 'manual', d.id, d.description, d.lines, d.created_by, p_key);
end $$;

-- Posts straight away, or sends for approval if the amount reaches the company's limit. Everything is checked first either way.
create function private.submit_draft(p_draft uuid, p_key uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare d public.journal_drafts; lim bigint; j uuid;
begin
  select * into d from public.journal_drafts where id = p_draft for update;
  select journal_approval_limit into lim from public.companies where id = d.company_id;
  if d.total >= lim then
    perform private.check_date(d.company_id, d.journal_date, case d.kind when 'opening' then 'opening' else 'manual' end::public.journal_source, d.kind = 'reversal');
    if d.kind = 'reversal' then perform private.check_reversal(d.company_id, d.reverses_id, d.journal_date); else perform private.check_lines(d.company_id, d.lines, d.kind::text::public.journal_source, false); end if;
    update public.journal_drafts set status = 'submitted', submitted_by = auth.uid(), submitted_at = now(), decided_by = null, decided_at = null, decision_reason = null, version = version + 1, updated_at = now() where id = d.id;
    return jsonb_build_object('status', 'submitted', 'draft_id', d.id);
  end if;
  j := private.post_draft(d, p_key);
  update public.journal_drafts set status = 'posted', journal_id = j, submitted_by = auth.uid(), submitted_at = now(), decided_by = null, decided_at = null, decision_reason = null, version = version + 1, updated_at = now() where id = d.id;
  return jsonb_build_object('status', 'posted', 'draft_id', d.id, 'journal_id', j);
end $$;

-- Finds a draft for an owner or accountant, locks the company, and checks that nobody changed the draft since they saw it.
create function private.take_draft(p_draft uuid, p_version int, variadic p_status public.draft_status[]) returns public.journal_drafts
language plpgsql security definer set search_path = '' as $$
declare d public.journal_drafts; c uuid;
begin
  select company_id into c from public.journal_drafts where id = p_draft;
  if c is null or private.company_role(c) is null then perform private.fail('not_found', 'Journal not found.'); end if;
  perform private.lock_company(c, 'owner', 'accountant');
  select * into d from public.journal_drafts where id = p_draft for update;
  if d.id is null then perform private.fail('not_found', 'Journal not found.'); end if;
  if d.version is distinct from p_version then perform private.fail('changed_elsewhere', 'Someone else changed this journal. Reload the page to see the latest.'); end if;
  if not d.status = any (p_status) then perform private.fail('wrong_status', case d.status when 'submitted' then 'This journal is waiting for approval.' when 'posted' then 'This journal is already posted.' when 'rejected' then 'This journal was rejected.' else 'This journal has not been sent for approval.' end); end if;
  return d;
end $$;
