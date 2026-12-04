-- Change employee meal edit cutoff from 13:00 (1:00 PM) to 11:00 (11:00 AM) Asia/Dhaka.
-- Also makes set_my_meal() read employee_cutoff from settings (defaulting to 11:00).

update public.settings
set value = '11:00'
where key = 'employee_cutoff';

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
  emp    int;
  today  date := (now() at time zone 'Asia/Dhaka')::date;
  now_t  time := (now() at time zone 'Asia/Dhaka')::time;
  cutoff time := coalesce(
    (select value::time from public.settings where key = 'employee_cutoff'),
    time '11:00'
  );
  n      int;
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
    and (meal_date > today or (meal_date = today and now_t < cutoff));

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
