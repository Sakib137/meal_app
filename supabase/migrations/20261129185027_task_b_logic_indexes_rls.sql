-- Task B (+ Task C holiday trigger): close database logic gaps, add indexes,
-- and harden RLS policies & function privileges.
-- Non-destructive to existing data: touches no existing rows.

begin;

-- 1. Lock ALL past unlocked rows (meal_date <= today in Asia/Dhaka), checking
--    holidays per row's meal_date so missed cron runs are caught automatically.
create or replace function public.lock_today()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  today date := (now() at time zone 'Asia/Dhaka')::date;
  rate  numeric := (select value::numeric from public.settings where key = 'per_meal_rate');
begin
  update public.meal_records mr
  set status = case
                 when exists (
                   select 1 from public.holidays h where h.holiday_date = mr.meal_date
                 ) then 'holiday'
                 else mr.status
               end,
      rate_applied = case
                       when mr.status = 'taken'
                        and not exists (
                          select 1 from public.holidays h where h.holiday_date = mr.meal_date
                        ) then rate
                       else 0
                     end,
      locked = true
  where mr.meal_date <= today
    and not mr.locked;
end;
$$;

revoke execute on function public.lock_today() from public, anon, authenticated;
grant execute on function public.lock_today() to service_role;

-- 2. When an employee is deactivated or left_on is set, remove their future
--    UNLOCKED meal rows so they are not charged later (locked rows stay intact).
create or replace function public.cleanup_future_meals_on_leave()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  today  date := (now() at time zone 'Asia/Dhaka')::date;
  cutoff date;
begin
  if (not new.active) or (new.left_on is not null) then
    cutoff := coalesce(new.left_on, today);
    delete from public.meal_records
    where employee_id = new.id
      and not locked
      and meal_date > cutoff;
  end if;
  return new;
end;
$$;

revoke execute on function public.cleanup_future_meals_on_leave() from public, anon, authenticated;

drop trigger if exists trg_cleanup_future_meals_on_leave on public.employees;
create trigger trg_cleanup_future_meals_on_leave
  after update of active, left_on on public.employees
  for each row
  when ((not new.active) or (new.left_on is not null))
  execute function public.cleanup_future_meals_on_leave();

-- 3. When a holiday is added for a date that already has unlocked meal rows,
--    mark those rows 'holiday' with rate_applied = 0 (unlocked days only).
create or replace function public.apply_holiday_to_meals()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.meal_records
  set status       = 'holiday',
      rate_applied = 0,
      comment      = coalesce(new.note, 'Holiday'),
      changed_at   = now()
  where meal_date = new.holiday_date
    and not locked;
  return new;
end;
$$;

revoke execute on function public.apply_holiday_to_meals() from public, anon, authenticated;

drop trigger if exists trg_apply_holiday_to_meals on public.holidays;
create trigger trg_apply_holiday_to_meals
  after insert on public.holidays
  for each row
  execute function public.apply_holiday_to_meals();

-- 4. Clean up set_my_meal():
--    - Enforce max 120-day range with a clear error.
--    - Never let employees overwrite 'holiday' rows.
--    - Write a clean audit entry (action = 'employee_set') only when rows changed.
create or replace function public.set_my_meal(
  p_from date,
  p_to date,
  p_status text,
  p_comment text default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  emp   int;
  today date := (now() at time zone 'Asia/Dhaka')::date;
  now_t time := (now() at time zone 'Asia/Dhaka')::time;
  n     int;
begin
  select id into emp
  from public.employees
  where auth_user_id = (select auth.uid()) and active;

  if emp is null then
    raise exception 'not an active employee';
  end if;
  if p_status not in ('taken', 'skipped') then
    raise exception 'invalid status';
  end if;
  if p_to < p_from then
    raise exception 'end date before start date';
  end if;
  if (p_to - p_from) > 120 then
    raise exception 'date range cannot exceed 120 days';
  end if;

  update public.meal_records
  set status     = p_status,
      comment    = p_comment,
      changed_by = emp,
      changed_at = now()
  where employee_id = emp
    and meal_date between p_from and p_to
    and not locked
    and status <> 'holiday'
    and (meal_date > today or (meal_date = today and now_t < time '13:00'));

  get diagnostics n = row_count;

  if n > 0 then
    insert into public.audit_log (employee_id, meal_date, action, new_value, reason, done_by)
    values (
      emp,
      p_from,
      'employee_set',
      case
        when p_from = p_to then p_status
        else format('%s (%s to %s, %s days)', p_status, p_from, p_to, n)
      end,
      p_comment,
      emp
    );
  end if;

  return n;
end;
$$;

-- 5. Optimize is_manager() with initplan-friendly (select auth.uid()).
create or replace function public.is_manager()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.employees
    where auth_user_id = (select auth.uid())
      and role = 'manager'
      and active
  );
$$;

-- 6. Lock down SECURITY DEFINER RPC privileges (block anon from executing them).
revoke execute on function public.is_manager() from public, anon;
grant execute on function public.is_manager() to authenticated, service_role;

revoke execute on function public.set_my_meal(date, date, text, text) from public, anon;
grant execute on function public.set_my_meal(date, date, text, text) to authenticated, service_role;

revoke execute on function public.manager_set_meal(integer, date, text, text) from public, anon;
grant execute on function public.manager_set_meal(integer, date, text, text) to authenticated, service_role;

revoke execute on function public.rls_auto_enable() from public, anon, authenticated;

-- 7. Covering FK & query indexes (meal_records(meal_date),
--    meal_records(employee_id, meal_date), and payments(employee_id, for_month)
--    already exist).
create index if not exists meal_records_unlocked_date_idx
  on public.meal_records (meal_date)
  where not locked;

create index if not exists meal_records_changed_by_idx
  on public.meal_records (changed_by);

create index if not exists payments_recorded_by_idx
  on public.payments (recorded_by);

create index if not exists payments_paid_on_idx
  on public.payments (paid_on desc);

create index if not exists audit_log_done_at_idx
  on public.audit_log (done_at desc);

create index if not exists audit_log_employee_done_at_idx
  on public.audit_log (employee_id, done_at desc);

create index if not exists audit_log_done_by_idx
  on public.audit_log (done_by);

-- 8. Harden RLS policies:
--    - Scope every policy strictly TO authenticated (blocks anon on all tables & views).
--    - Split SELECT vs INSERT/UPDATE/DELETE to remove overlapping permissive policies.
--    - Wrap auth.uid() in (select auth.uid()) to fix RLS initplan warnings.
--    - Employees can NEVER update their own role, active, phone, or auth_user_id.

-- employees
drop policy if exists emp_read on public.employees;
drop policy if exists emp_manage on public.employees;
drop policy if exists emp_select on public.employees;
drop policy if exists emp_insert on public.employees;
drop policy if exists emp_update on public.employees;
drop policy if exists emp_delete on public.employees;

create policy emp_select on public.employees
  for select to authenticated
  using (auth_user_id = (select auth.uid()) or public.is_manager());

create policy emp_insert on public.employees
  for insert to authenticated
  with check (public.is_manager());

create policy emp_update on public.employees
  for update to authenticated
  using (public.is_manager())
  with check (public.is_manager());

create policy emp_delete on public.employees
  for delete to authenticated
  using (public.is_manager());

-- departments
drop policy if exists dept_read on public.departments;
drop policy if exists dept_manage on public.departments;
drop policy if exists dept_select on public.departments;
drop policy if exists dept_insert on public.departments;
drop policy if exists dept_update on public.departments;
drop policy if exists dept_delete on public.departments;

create policy dept_select on public.departments
  for select to authenticated
  using (true);

create policy dept_insert on public.departments
  for insert to authenticated
  with check (public.is_manager());

create policy dept_update on public.departments
  for update to authenticated
  using (public.is_manager())
  with check (public.is_manager());

create policy dept_delete on public.departments
  for delete to authenticated
  using (public.is_manager());

-- holidays
drop policy if exists holidays_read on public.holidays;
drop policy if exists holidays_manage on public.holidays;
drop policy if exists holidays_select on public.holidays;
drop policy if exists holidays_insert on public.holidays;
drop policy if exists holidays_update on public.holidays;
drop policy if exists holidays_delete on public.holidays;

create policy holidays_select on public.holidays
  for select to authenticated
  using (true);

create policy holidays_insert on public.holidays
  for insert to authenticated
  with check (public.is_manager());

create policy holidays_update on public.holidays
  for update to authenticated
  using (public.is_manager())
  with check (public.is_manager());

create policy holidays_delete on public.holidays
  for delete to authenticated
  using (public.is_manager());

-- settings
drop policy if exists settings_read on public.settings;
drop policy if exists settings_manage on public.settings;
drop policy if exists settings_select on public.settings;
drop policy if exists settings_insert on public.settings;
drop policy if exists settings_update on public.settings;
drop policy if exists settings_delete on public.settings;

create policy settings_select on public.settings
  for select to authenticated
  using (true);

create policy settings_insert on public.settings
  for insert to authenticated
  with check (public.is_manager());

create policy settings_update on public.settings
  for update to authenticated
  using (public.is_manager())
  with check (public.is_manager());

create policy settings_delete on public.settings
  for delete to authenticated
  using (public.is_manager());

-- meal_records (read only; all writes go through set_my_meal / manager_set_meal / cron)
drop policy if exists meals_read on public.meal_records;
drop policy if exists meals_select on public.meal_records;

create policy meals_select on public.meal_records
  for select to authenticated
  using (
    employee_id = (
      select e.id from public.employees e where e.auth_user_id = (select auth.uid())
    )
    or public.is_manager()
  );

-- payments (read own or manager; insert manager only; immutable ledger)
drop policy if exists pay_read on public.payments;
drop policy if exists pay_select on public.payments;
drop policy if exists pay_insert on public.payments;

create policy pay_select on public.payments
  for select to authenticated
  using (
    employee_id = (
      select e.id from public.employees e where e.auth_user_id = (select auth.uid())
    )
    or public.is_manager()
  );

create policy pay_insert on public.payments
  for insert to authenticated
  with check (public.is_manager());

-- audit_log (manager read only; append-only via security-definer functions / service_role)
drop policy if exists audit_read on public.audit_log;
drop policy if exists audit_select on public.audit_log;

create policy audit_select on public.audit_log
  for select to authenticated
  using (public.is_manager());

-- Record migration in Supabase migration history so CLI & MCP stay in sync.
insert into supabase_migrations.schema_migrations (version, name)
values ('20261129185027', 'task_b_logic_indexes_rls')
on conflict (version) do nothing;

commit;
