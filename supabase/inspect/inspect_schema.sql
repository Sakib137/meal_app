-- READ-ONLY schema snapshot. Changes nothing.
-- Paste into Supabase Dashboard -> SQL Editor -> Run, then copy the single
-- JSON cell it returns. Contains no row data except the settings table.
select jsonb_pretty(jsonb_build_object(
  'columns', (
    select jsonb_agg(jsonb_build_object(
      'table', c.table_name, 'column', c.column_name, 'type', c.data_type,
      'nullable', c.is_nullable, 'default', c.column_default)
      order by c.table_name, c.ordinal_position)
    from information_schema.columns c
    where c.table_schema = 'public'),
  'constraints', (
    select jsonb_agg(jsonb_build_object(
      'table', conrelid::regclass::text, 'name', conname,
      'def', pg_get_constraintdef(oid)) order by conrelid::regclass::text, conname)
    from pg_constraint
    where connamespace = 'public'::regnamespace),
  'indexes', (
    select jsonb_agg(jsonb_build_object('table', tablename, 'def', indexdef)
      order by tablename, indexname)
    from pg_indexes where schemaname = 'public'),
  'rls_enabled', (
    select jsonb_agg(jsonb_build_object('table', relname, 'rls', relrowsecurity,
      'force', relforcerowsecurity) order by relname)
    from pg_class
    where relnamespace = 'public'::regnamespace and relkind in ('r', 'p')),
  'policies', (
    select jsonb_agg(jsonb_build_object(
      'table', tablename, 'name', policyname, 'cmd', cmd, 'roles', roles,
      'using', qual, 'check', with_check) order by tablename, policyname)
    from pg_policies where schemaname = 'public'),
  'table_grants', (
    select jsonb_agg(jsonb_build_object('table', table_name, 'grantee', grantee,
      'privilege', privilege_type) order by table_name, grantee, privilege_type)
    from information_schema.role_table_grants
    where table_schema = 'public' and grantee in ('anon', 'authenticated', 'public')),
  'functions', (
    select jsonb_agg(jsonb_build_object(
      'name', p.proname,
      'args', pg_get_function_identity_arguments(p.oid),
      'security_definer', p.prosecdef,
      'config', p.proconfig,
      'acl', p.proacl::text,
      'definition', pg_get_functiondef(p.oid)) order by p.proname)
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'),
  'triggers', (
    select jsonb_agg(jsonb_build_object('table', tgrelid::regclass::text,
      'name', tgname, 'def', pg_get_triggerdef(oid)))
    from pg_trigger
    where not tgisinternal
      and tgrelid in (select oid from pg_class where relnamespace = 'public'::regnamespace)),
  'views', (
    select jsonb_agg(jsonb_build_object('name', c.relname,
      'options', c.reloptions, 'definition', pg_get_viewdef(c.oid, true)))
    from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'v'),
  'cron_jobs', (
    select jsonb_agg(jsonb_build_object('name', jobname, 'schedule', schedule,
      'command', command, 'active', active))
    from cron.job),
  'settings_rows', (select jsonb_agg(to_jsonb(s)) from public.settings s),
  'row_counts', jsonb_build_object(
    'employees', (select count(*) from public.employees),
    'meal_records', (select count(*) from public.meal_records),
    'payments', (select count(*) from public.payments),
    'departments', (select count(*) from public.departments),
    'holidays', (select count(*) from public.holidays),
    'audit_log', (select count(*) from public.audit_log)),
  'auth_users_with_phone', (select count(*) from auth.users where phone is not null)
)) as snapshot;
