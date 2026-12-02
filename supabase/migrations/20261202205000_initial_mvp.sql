-- PEGACLUB MVP foundation
-- Schema only: do not apply until a Supabase project is approved and provisioned.
-- All privileged organization creation and audit writes must go through trusted server code.

create schema if not exists private;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  headline text,
  summary text,
  region text,
  commune text,
  visibility text not null default 'private'
    check (visibility in ('private', 'recruiters', 'public')),
  status text not null default 'active'
    check (status in ('active', 'suspended', 'deletion_pending')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  legal_name text not null,
  display_name text not null,
  rut_ciphertext text,
  verification_status text not null default 'unverified'
    check (verification_status in ('unverified', 'pending', 'verified', 'rejected', 'suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.organization_members (
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner', 'admin', 'recruiter', 'viewer')),
  status text not null default 'active' check (status in ('invited', 'active', 'suspended', 'removed')),
  created_at timestamptz not null default now(),
  primary key (organization_id, user_id)
);

create table public.jobs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  created_by uuid not null references auth.users(id) on delete restrict,
  title text not null,
  description text not null,
  region text,
  commune text,
  work_mode text not null check (work_mode in ('onsite', 'hybrid', 'remote', 'to_be_defined')),
  employment_type text,
  salary_min numeric(14,2),
  salary_max numeric(14,2),
  salary_currency char(3) not null default 'CLP',
  status text not null default 'draft'
    check (status in ('draft', 'pending_review', 'published', 'paused', 'closed', 'rejected')),
  published_at timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (salary_min is null or salary_min >= 0),
  check (salary_max is null or salary_max >= 0),
  check (salary_min is null or salary_max is null or salary_max >= salary_min)
);

create table public.applications (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs(id) on delete restrict,
  candidate_user_id uuid not null references auth.users(id) on delete restrict,
  status text not null default 'submitted'
    check (status in ('submitted', 'in_review', 'interview', 'offer', 'hired', 'rejected', 'withdrawn')),
  candidate_consent_at timestamptz not null,
  consent_policy_version text not null default 'application-sharing-v1'
    check (consent_policy_version = 'application-sharing-v1'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (job_id, candidate_user_id)
);

create table public.consent_records (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  purpose text not null,
  policy_version text not null,
  granted boolean not null,
  recorded_at timestamptz not null default now(),
  withdrawn_at timestamptz
);

create table public.audit_events (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid references auth.users(id) on delete set null,
  action text not null,
  resource_type text not null,
  resource_id uuid,
  metadata_minimized jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index organization_members_user_idx on public.organization_members(user_id, status);
create index jobs_public_listing_idx on public.jobs(status, published_at desc, expires_at);
create index jobs_org_idx on public.jobs(organization_id, status);
create index applications_candidate_idx on public.applications(candidate_user_id, created_at desc);
create index applications_job_idx on public.applications(job_id, status);
create index consent_records_user_idx on public.consent_records(user_id, recorded_at desc);
create index audit_events_resource_idx on public.audit_events(resource_type, resource_id, created_at desc);

-- SECURITY DEFINER helpers are isolated in a non-exposed schema and pin search_path.
create or replace function private.has_org_role(target_org_id uuid, allowed_roles text[])
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.organization_members m
    where m.organization_id = target_org_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
      and m.role = any(allowed_roles)
  );
$$;

create or replace function private.is_org_verified(target_org_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.organizations o
    where o.id = target_org_id
      and o.verification_status = 'verified'
  );
$$;

revoke all on function private.has_org_role(uuid, text[]) from public, anon;
revoke all on function private.is_org_verified(uuid) from public, anon;
grant usage on schema private to authenticated;
grant execute on function private.has_org_role(uuid, text[]) to authenticated;
grant execute on function private.is_org_verified(uuid) to authenticated;


-- Public listings are exposed only through a narrow RPC. The base jobs and
-- organizations tables remain unavailable to anon, preventing broad row access.
create or replace function public.list_public_jobs()
returns table (
  job_id uuid,
  title text,
  description text,
  region text,
  commune text,
  work_mode text,
  employment_type text,
  salary_min numeric,
  salary_max numeric,
  salary_currency char(3),
  published_at timestamptz,
  organization_name text
)
language sql
stable
security definer
set search_path = ''
as $$
  select j.id, j.title, j.description, j.region, j.commune, j.work_mode,
         j.employment_type, j.salary_min, j.salary_max, j.salary_currency,
         j.published_at, o.display_name
  from public.jobs j
  join public.organizations o on o.id = j.organization_id
  where j.status = 'published'
    and o.verification_status = 'verified'
    and (j.expires_at is null or j.expires_at > now())
  order by j.published_at desc nulls last, j.created_at desc
  limit 100;
$$;

revoke all on function public.list_public_jobs() from public;
grant execute on function public.list_public_jobs() to anon, authenticated;


-- The only candidate-facing application creation path records affirmative consent.
create or replace function public.submit_application(target_job_id uuid, consent_confirmed boolean)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := (select auth.uid());
  new_application_id uuid;
begin
  if current_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;

  if consent_confirmed is distinct from true then
    raise exception 'explicit application consent is required' using errcode = '22023';
  end if;

  if not exists (
    select 1
    from public.jobs j
    join public.organizations o on o.id = j.organization_id
    where j.id = target_job_id
      and j.status = 'published'
      and o.verification_status = 'verified'
      and (j.expires_at is null or j.expires_at > now())
  ) then
    raise exception 'job is not available for applications' using errcode = '22023';
  end if;

  insert into public.applications (job_id, candidate_user_id, candidate_consent_at, consent_policy_version)
  values (target_job_id, current_user_id, now(), 'application-sharing-v1')
  returning id into new_application_id;

  return new_application_id;
end;
$$;

revoke all on function public.submit_application(uuid, boolean) from public, anon;
grant execute on function public.submit_application(uuid, boolean) to authenticated;


-- Recruiters can see only the minimal profile of a person who applied
-- to a vacancy belonging to their organization. An application is created
-- only through submit_application(), which requires affirmative consent.
create or replace function public.get_application_candidate_profile(target_application_id uuid)
returns table (
  display_name text,
  headline text,
  summary text,
  region text,
  commune text,
  applied_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.display_name, p.headline, p.summary, p.region, p.commune, a.created_at
  from public.applications a
  join public.jobs j on j.id = a.job_id
  join public.profiles p on p.id = a.candidate_user_id
  where a.id = target_application_id
    and a.status <> 'withdrawn'
    and (select auth.uid()) is not null
    and private.has_org_role(j.organization_id, array['owner','admin','recruiter']);
$$;

revoke all on function public.get_application_candidate_profile(uuid) from public, anon;
grant execute on function public.get_application_candidate_profile(uuid) to authenticated;

-- A user creates an unverified organization and becomes its first owner atomically.
create or replace function public.create_organization(legal_name_input text, display_name_input text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := (select auth.uid());
  new_organization_id uuid;
begin
  if current_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  if nullif(btrim(legal_name_input), '') is null
     or nullif(btrim(display_name_input), '') is null
     or length(btrim(legal_name_input)) > 200
     or length(btrim(display_name_input)) > 120 then
    raise exception 'valid organization names are required' using errcode = '22023';
  end if;

  insert into public.organizations (legal_name, display_name)
  values (btrim(legal_name_input), btrim(display_name_input))
  returning id into new_organization_id;

  insert into public.organization_members (organization_id, user_id, role, status)
  values (new_organization_id, current_user_id, 'owner', 'active');

  insert into public.audit_events (actor_user_id, action, resource_type, resource_id)
  values (current_user_id, 'organization.created', 'organization', new_organization_id);

  return new_organization_id;
end;
$$;

revoke all on function public.create_organization(text, text) from public, anon;
grant execute on function public.create_organization(text, text) to authenticated;

-- Organization owners/admins can request verification; approval remains a trusted admin action.
create or replace function public.request_organization_verification(target_organization_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  affected_rows integer;
  current_user_id uuid := (select auth.uid());
begin
  if current_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  update public.organizations
  set verification_status = 'pending', updated_at = now()
  where id = target_organization_id
    and verification_status in ('unverified', 'rejected')
    and private.has_org_role(id, array['owner','admin']);
  get diagnostics affected_rows = row_count;
  if affected_rows = 1 then
    insert into public.audit_events (actor_user_id, action, resource_type, resource_id)
    values (current_user_id, 'organization.verification_requested', 'organization', target_organization_id);
    return true;
  end if;
  return false;
end;
$$;

revoke all on function public.request_organization_verification(uuid) from public, anon;
grant execute on function public.request_organization_verification(uuid) to authenticated;

-- Recruiters can submit draft vacancies for review, but cannot publish them.
create or replace function public.submit_job_for_review(target_job_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  affected_rows integer;
  current_user_id uuid := (select auth.uid());
begin
  if current_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  update public.jobs j
  set status = 'pending_review', updated_at = now()
  where j.id = target_job_id
    and j.status = 'draft'
    and j.created_by = current_user_id
    and private.has_org_role(j.organization_id, array['owner','admin','recruiter']);
  get diagnostics affected_rows = row_count;
  if affected_rows = 1 then
    insert into public.audit_events (actor_user_id, action, resource_type, resource_id)
    values (current_user_id, 'job.submitted_for_review', 'job', target_job_id);
    return true;
  end if;
  return false;
end;
$$;

revoke all on function public.submit_job_for_review(uuid) from public, anon;
grant execute on function public.submit_job_for_review(uuid) to authenticated;

-- A candidate may withdraw only their own application while it is still active.
create or replace function public.withdraw_application(target_application_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := (select auth.uid());
  affected_rows integer;
begin
  if current_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;

  update public.applications
  set status = 'withdrawn', updated_at = now()
  where id = target_application_id
    and candidate_user_id = current_user_id
    and status in ('submitted', 'in_review', 'interview');

  get diagnostics affected_rows = row_count;
  if affected_rows = 1 then
    insert into public.audit_events (actor_user_id, action, resource_type, resource_id)
    values (current_user_id, 'application.withdrawn', 'application', target_application_id);
    return true;
  end if;
  return false;
end;
$$;

revoke all on function public.withdraw_application(uuid) from public, anon;
grant execute on function public.withdraw_application(uuid) to authenticated;


-- Recruiters may advance applications only through an audited, constrained state machine.
create or replace function public.update_application_status(target_application_id uuid, new_status text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := (select auth.uid());
  affected_rows integer;
begin
  if current_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;

  if new_status not in ('in_review', 'interview', 'offer', 'hired', 'rejected') then
    raise exception 'invalid application status' using errcode = '22023';
  end if;

  update public.applications a
  set status = new_status, updated_at = now()
  from public.jobs j
  where a.id = target_application_id
    and j.id = a.job_id
    and a.status <> 'withdrawn'
    and (
      (a.status = 'submitted' and new_status in ('in_review', 'interview', 'rejected'))
      or (a.status = 'in_review' and new_status in ('interview', 'offer', 'rejected'))
      or (a.status = 'interview' and new_status in ('offer', 'rejected'))
      or (a.status = 'offer' and new_status in ('hired', 'rejected'))
    )
    and private.has_org_role(j.organization_id, array['owner','admin','recruiter']);

  get diagnostics affected_rows = row_count;
  if affected_rows = 1 then
    insert into public.audit_events (actor_user_id, action, resource_type, resource_id, metadata_minimized)
    values (current_user_id, 'application.status_changed', 'application', target_application_id,
            jsonb_build_object('new_status', new_status));
    return true;
  end if;
  return false;
end;
$$;

revoke all on function public.update_application_status(uuid, text) from public, anon;
grant execute on function public.update_application_status(uuid, text) to authenticated;

-- No implicit public access. Grants and policies are explicit.
revoke all on public.profiles, public.organizations, public.organization_members,
  public.jobs, public.applications, public.consent_records, public.audit_events
from anon, authenticated;

grant select on public.profiles to authenticated;
grant insert (id, display_name, headline, summary, region, commune, visibility) on public.profiles to authenticated;
grant update (display_name, headline, summary, region, commune, visibility) on public.profiles to authenticated;
grant select on public.organizations to authenticated;
grant select on public.organization_members to authenticated;
grant select, delete on public.jobs to authenticated;
grant insert (organization_id, created_by, title, description, region, commune, work_mode, employment_type, salary_min, salary_max, salary_currency, expires_at) on public.jobs to authenticated;
grant update (title, description, region, commune, work_mode, employment_type, salary_min, salary_max, salary_currency, expires_at) on public.jobs to authenticated;
grant select on public.applications to authenticated;
-- Applications are created only through submit_application(), which requires explicit consent.
-- Status changes use the audited update_application_status() RPC. No direct client writes.
grant select on public.consent_records to authenticated;
-- Consent records are server-controlled; clients cannot forge policy versions or timestamps.
-- audit_events intentionally has no client grants; trusted server only.

alter table public.profiles enable row level security;
alter table public.organizations enable row level security;
alter table public.organization_members enable row level security;
alter table public.jobs enable row level security;
alter table public.applications enable row level security;
alter table public.consent_records enable row level security;
alter table public.audit_events enable row level security;

create policy profiles_read_self on public.profiles
  for select to authenticated using ((select auth.uid()) = id);
create policy profiles_insert_self on public.profiles
  for insert to authenticated with check ((select auth.uid()) = id);
create policy profiles_update_self on public.profiles
  for update to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

create policy organizations_read_member on public.organizations
  for select to authenticated
  using (private.has_org_role(id, array['owner','admin','recruiter','viewer']));

create policy organization_members_read_self_or_admin on public.organization_members
  for select to authenticated
  using (
    user_id = (select auth.uid())
    or private.has_org_role(organization_id, array['owner','admin'])
  );

create policy jobs_read_published_or_member on public.jobs
  for select to authenticated
  using (
    (
      status = 'published'
      and (expires_at is null or expires_at > now())
      and private.is_org_verified(organization_id)
    )
    or private.has_org_role(organization_id, array['owner','admin','recruiter','viewer'])
  );

create policy jobs_insert_recruiter on public.jobs
  for insert to authenticated
  with check (
    created_by = (select auth.uid())
    and private.has_org_role(organization_id, array['owner','admin','recruiter'])
  );

create policy jobs_update_recruiter on public.jobs
  for update to authenticated
  using (private.has_org_role(organization_id, array['owner','admin','recruiter']))
  with check (private.has_org_role(organization_id, array['owner','admin','recruiter']));

create policy jobs_delete_admin on public.jobs
  for delete to authenticated
  using (private.has_org_role(organization_id, array['owner','admin']));

create policy applications_read_candidate_or_org on public.applications
  for select to authenticated
  using (
    candidate_user_id = (select auth.uid())
    or exists (
      select 1 from public.jobs j
      where j.id = job_id
        and private.has_org_role(j.organization_id, array['owner','admin','recruiter'])
    )
  );

-- Application status transitions are intentionally not exposed as direct client updates.
create policy consent_read_self on public.consent_records
  for select to authenticated using (user_id = (select auth.uid()));

-- No client-facing policy for audit_events: writes/reads are server-controlled.
