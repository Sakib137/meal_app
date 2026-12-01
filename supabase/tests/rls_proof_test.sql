-- Non-destructive RLS & Task B logic proof test.
-- Runs inside a transaction and ALWAYS rolls back at the end, leaving zero test data.
-- Raises an exception immediately if any security or business rule fails.

begin;

do $$
declare
  v_mgr_uid   uuid;
  v_emp_uid   uuid;
  v_mgr_id    int;
  v_emp_id    int;
  v_today     date := (now() at time zone 'Asia/Dhaka')::date;
  v_cnt       int;
  v_failed    boolean;
  v_status    text;
  v_rate      numeric;
  v_locked    boolean;
  v_action    text;
  v_new_val   text;
begin
  -- Find an existing manager and regular employee from live data.
  select id, auth_user_id into v_mgr_id, v_mgr_uid
  from public.employees where role = 'manager' and active and auth_user_id is not null limit 1;

  select id, auth_user_id into v_emp_id, v_emp_uid
  from public.employees where role = 'employee' and active and auth_user_id is not null limit 1;

  if v_mgr_id is null or v_emp_id is null then
    raise exception 'Need at least 1 active manager and 1 active employee with auth_user_id to run proof test';
  end if;

  -- Seed temporary rows on isolated dates (will be rolled back).
  insert into public.holidays (holiday_date, note)
  values (v_today - 39, '__test_holiday__')
  on conflict (holiday_date) do nothing;

  insert into public.meal_records (employee_id, meal_date, status, locked)
  values
    (v_mgr_id, v_today - 40, 'taken', false),
    (v_emp_id, v_today - 40, 'taken', false),
    (v_emp_id, v_today - 39, 'taken', false),
    (v_emp_id, v_today + 60, 'taken', false),
    (v_emp_id, v_today + 61, 'taken', false)
  on conflict (employee_id, meal_date) do nothing;

  insert into public.payments (employee_id, for_month, amount, method, recorded_by, note)
  values
    (v_mgr_id, date_trunc('month', v_today)::date, 2500, 'cash', v_mgr_id, '__test__'),
    (v_emp_id, date_trunc('month', v_today)::date, 2500, 'cash', v_mgr_id, '__test__');

  ------------------------------------------------------------------------------
  -- TEST 1: lock_today() locks ALL past unlocked rows (meal_date <= today)
  --         and marks holidays as 'holiday' with rate 0.
  ------------------------------------------------------------------------------
  perform public.lock_today();

  select status, rate_applied, locked into v_status, v_rate, v_locked
  from public.meal_records where employee_id = v_emp_id and meal_date = v_today - 40;
  if not v_locked or v_status <> 'taken' or v_rate <> 100 then
    raise exception 'FAIL lock_today past taken row: status=%, rate=%, locked=%', v_status, v_rate, v_locked;
  end if;

  select status, rate_applied, locked into v_status, v_rate, v_locked
  from public.meal_records where employee_id = v_emp_id and meal_date = v_today - 39;
  if not v_locked or v_status <> 'holiday' or v_rate <> 0 then
    raise exception 'FAIL lock_today past holiday row: status=%, rate=%, locked=%', v_status, v_rate, v_locked;
  end if;

  ------------------------------------------------------------------------------
  -- TEST 2: anon sees 0 rows everywhere and cannot execute RPCs.
  ------------------------------------------------------------------------------
  set local role anon;
  perform set_config('request.jwt.claims', '{}', true);

  select count(*) into v_cnt from public.employees;
  if v_cnt <> 0 then raise exception 'FAIL anon read employees: %', v_cnt; end if;

  select count(*) into v_cnt from public.settings;
  if v_cnt <> 0 then raise exception 'FAIL anon read settings: %', v_cnt; end if;

  select count(*) into v_cnt from public.holidays;
  if v_cnt <> 0 then raise exception 'FAIL anon read holidays: %', v_cnt; end if;

  select count(*) into v_cnt from public.departments;
  if v_cnt <> 0 then raise exception 'FAIL anon read departments: %', v_cnt; end if;

  select count(*) into v_cnt from public.employee_balance;
  if v_cnt <> 0 then raise exception 'FAIL anon read employee_balance: %', v_cnt; end if;

  v_failed := false;
  begin
    perform public.set_my_meal(v_today + 60, v_today + 60, 'skipped', null);
  exception when insufficient_privilege then
    v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL anon was able to execute set_my_meal'; end if;

  reset role;

  ------------------------------------------------------------------------------
  -- TEST 3: authenticated regular employee RLS isolation & write blocks.
  ------------------------------------------------------------------------------
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_emp_uid::text, 'role', 'authenticated')::text, true);

  -- Sees ONLY own employee row, own meals, own payments, own balance.
  select count(*) into v_cnt from public.employees where id <> v_emp_id;
  if v_cnt <> 0 then raise exception 'FAIL employee saw other employees: %', v_cnt; end if;

  select count(*) into v_cnt from public.meal_records where employee_id <> v_emp_id;
  if v_cnt <> 0 then raise exception 'FAIL employee saw other meal_records: %', v_cnt; end if;

  select count(*) into v_cnt from public.payments where employee_id <> v_emp_id;
  if v_cnt <> 0 then raise exception 'FAIL employee saw other payments: %', v_cnt; end if;

  select count(*) into v_cnt from public.employee_balance where employee_id <> v_emp_id;
  if v_cnt <> 0 then raise exception 'FAIL employee saw other balances: %', v_cnt; end if;

  select count(*) into v_cnt from public.audit_log;
  if v_cnt <> 0 then raise exception 'FAIL employee saw audit_log: %', v_cnt; end if;

  -- CAN read settings and holidays.
  select count(*) into v_cnt from public.settings;
  if v_cnt = 0 then raise exception 'FAIL employee could not read settings'; end if;

  select count(*) into v_cnt from public.holidays;
  if v_cnt = 0 then raise exception 'FAIL employee could not read holidays'; end if;

  -- CANNOT escalate own role / active / auth_user_id (0 rows updated).
  update public.employees set role = 'manager', active = false where id = v_emp_id;
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then raise exception 'FAIL employee updated own employees row!'; end if;

  -- CANNOT write settings, holidays, payments, or meal_records directly.
  v_failed := false;
  begin
    insert into public.holidays (holiday_date, note) values (v_today + 99, 'hack');
  exception when insufficient_privilege then
    v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL employee inserted holiday!'; end if;

  update public.settings set value = '1' where key = 'per_meal_rate';
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then raise exception 'FAIL employee updated settings!'; end if;

  v_failed := false;
  begin
    insert into public.payments (employee_id, for_month, amount) values (v_emp_id, v_today, 99999);
  exception when insufficient_privilege then
    v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL employee inserted payment!'; end if;

  -- CANNOT call manager_set_meal.
  v_failed := false;
  begin
    perform public.manager_set_meal(v_emp_id, v_today + 60, 'skipped', 'self hack');
  exception when raise_exception then
    v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL employee called manager_set_meal!'; end if;

  -- set_my_meal rejects > 120 day range.
  v_failed := false;
  begin
    perform public.set_my_meal(v_today + 1, v_today + 125, 'skipped', 'too long');
  exception when raise_exception then
    v_failed := true;
  end;
  if not v_failed then raise exception 'FAIL set_my_meal allowed > 120 days!'; end if;

  -- set_my_meal succeeds on valid future range and writes clean action = 'employee_set'.
  select public.set_my_meal(v_today + 60, v_today + 61, 'skipped', 'leave test') into v_cnt;
  if v_cnt <> 2 then raise exception 'FAIL set_my_meal updated % rows (expected 2)', v_cnt; end if;

  reset role;

  select action, new_value into v_action, v_new_val
  from public.audit_log
  where employee_id = v_emp_id and reason = 'leave test'
  order by id desc limit 1;
  if v_action <> 'employee_set' then
    raise exception 'FAIL audit action expected employee_set, got %', v_action;
  end if;

  ------------------------------------------------------------------------------
  -- TEST 4: authenticated manager CAN read all employees, meals, payments, audit.
  ------------------------------------------------------------------------------
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', v_mgr_uid::text, 'role', 'authenticated')::text, true);

  select count(*) into v_cnt from public.employees;
  if v_cnt < 2 then raise exception 'FAIL manager saw only % employees', v_cnt; end if;

  select count(*) into v_cnt from public.audit_log where reason = 'leave test';
  if v_cnt < 1 then raise exception 'FAIL manager could not read audit_log'; end if;

  reset role;

  ------------------------------------------------------------------------------
  -- TEST 5: Deactivating an employee deletes future unlocked meals, keeps locked.
  ------------------------------------------------------------------------------
  update public.employees set active = false, left_on = v_today where id = v_emp_id;

  select count(*) into v_cnt
  from public.meal_records
  where employee_id = v_emp_id and meal_date > v_today and not locked;
  if v_cnt <> 0 then
    raise exception 'FAIL deactivate left % future unlocked meals', v_cnt;
  end if;

  select count(*) into v_cnt
  from public.meal_records
  where employee_id = v_emp_id and meal_date = v_today - 40 and locked;
  if v_cnt <> 1 then
    raise exception 'FAIL deactivate touched locked historical meal!';
  end if;
end $$;

rollback;
