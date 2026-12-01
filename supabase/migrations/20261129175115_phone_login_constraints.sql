-- Task A: enforce unique, valid Bangladesh E.164 mobile numbers (+8801[3-9]XXXXXXXX)
-- when employees.phone is set. Allows NULL so the existing manager row (M001)
-- remains untouched until a phone number is added to their login.

create unique index if not exists employees_phone_unique_idx
  on public.employees (phone)
  where phone is not null;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conrelid = 'public.employees'::regclass
      and conname = 'employees_phone_bd_format_check'
  ) then
    alter table public.employees
      add constraint employees_phone_bd_format_check
      check (phone is null or phone ~ '^\+8801[3-9][0-9]{8}$');
  end if;
end $$;
