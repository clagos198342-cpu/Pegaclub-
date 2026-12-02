-- Static security-contract smoke tests for the initial schema.
-- Run only against a disposable Supabase test database after applying migrations.
begin;
select plan(34);

select ok((select relrowsecurity from pg_class where oid = 'public.profiles'::regclass), 'profiles has RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.organizations'::regclass), 'organizations has RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.organization_members'::regclass), 'organization_members has RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.jobs'::regclass), 'jobs has RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.applications'::regclass), 'applications has RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.consent_records'::regclass), 'consent_records has RLS enabled');
select ok((select relrowsecurity from pg_class where oid = 'public.audit_events'::regclass), 'audit_events has RLS enabled');

select ok(not has_table_privilege('anon', 'public.profiles', 'select'), 'anon cannot read profiles');
select ok(not has_table_privilege('anon', 'public.organizations', 'select'), 'anon cannot read organizations');
select ok(not has_table_privilege('anon', 'public.organization_members', 'select'), 'anon cannot read organization_members');
select ok(not has_table_privilege('anon', 'public.jobs', 'select'), 'anon cannot query jobs table directly');
select ok(has_function_privilege('anon', 'public.list_public_jobs()', 'execute'), 'anon can call the narrow public listings RPC');
select ok(not has_table_privilege('authenticated', 'public.applications', 'insert'), 'clients cannot insert applications directly');
select ok(has_function_privilege('authenticated', 'public.submit_application(uuid, boolean)', 'execute'), 'authenticated users can submit through explicit-consent RPC');
select ok(not has_function_privilege('anon', 'public.submit_application(uuid, boolean)', 'execute'), 'anonymous users cannot submit applications');
select ok(not has_table_privilege('anon', 'public.applications', 'select'), 'anon cannot read applications');
select ok(not has_table_privilege('anon', 'public.consent_records', 'select'), 'anon cannot read consent records');
select ok(not has_table_privilege('anon', 'public.audit_events', 'select'), 'anon cannot read audit events');

select ok(not has_table_privilege('authenticated', 'public.applications', 'update'), 'clients cannot directly change application status');
select ok(not has_table_privilege('authenticated', 'public.consent_records', 'insert'), 'clients cannot forge consent records directly');
select ok(has_function_privilege('authenticated', 'public.update_application_status(uuid, text)', 'execute'), 'authenticated recruiters can use the audited application status RPC');
select ok(not has_function_privilege('anon', 'public.update_application_status(uuid, text)', 'execute'), 'anonymous users cannot change application status');
select ok(not has_column_privilege('authenticated', 'public.jobs', 'status', 'UPDATE'), 'clients cannot directly publish or change job status');
select ok(not has_column_privilege('authenticated', 'public.jobs', 'published_at', 'UPDATE'), 'clients cannot forge publication timestamp');

select ok(has_function_privilege('authenticated', 'public.create_organization(text, text)', 'execute'), 'authenticated users can create an organization through the controlled RPC');
select ok(not has_function_privilege('anon', 'public.create_organization(text, text)', 'execute'), 'anonymous users cannot create organizations');
select ok(has_function_privilege('authenticated', 'public.withdraw_application(uuid)', 'execute'), 'authenticated users can call the withdrawal RPC');
select ok(not has_function_privilege('anon', 'public.withdraw_application(uuid)', 'execute'), 'anonymous users cannot withdraw applications');

select ok(has_function_privilege('authenticated', 'public.get_application_candidate_profile(uuid)', 'execute'), 'authenticated recruiters can call the scoped candidate profile RPC');
select ok(not has_function_privilege('anon', 'public.get_application_candidate_profile(uuid)', 'execute'), 'anonymous users cannot call the candidate profile RPC');

select ok(has_function_privilege('authenticated', 'public.request_organization_verification(uuid)', 'execute'), 'authenticated users can request organization verification through the controlled RPC');
select ok(not has_function_privilege('anon', 'public.request_organization_verification(uuid)', 'execute'), 'anonymous users cannot request organization verification');
select ok(has_function_privilege('authenticated', 'public.submit_job_for_review(uuid)', 'execute'), 'authenticated users can submit vacancies for review through the controlled RPC');
select ok(not has_function_privilege('anon', 'public.submit_job_for_review(uuid)', 'execute'), 'anonymous users cannot submit vacancies for review');

select * from finish();
rollback;
