-- MALL OF HADI: protect admin-only customer notes and new-customer notifications.
-- Run once after supabase-passwordless-customer-profiles.sql.

create or replace function public.guard_hadi_customer_admin_fields()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if not public.is_admin() then
    if tg_op = 'INSERT' then
      new.admin_notes := '';
      new.is_new := true;
    else
      if new.admin_notes is distinct from old.admin_notes then
        raise exception 'Only an admin can change customer notes.';
      end if;
      if new.is_new is distinct from old.is_new then
        raise exception 'Only an admin can change customer notification status.';
      end if;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists guard_hadi_customer_admin_fields on public.mall_customers;
create trigger guard_hadi_customer_admin_fields
before insert or update on public.mall_customers
for each row execute function public.guard_hadi_customer_admin_fields();

revoke all on function public.guard_hadi_customer_admin_fields() from public, anon, authenticated;
