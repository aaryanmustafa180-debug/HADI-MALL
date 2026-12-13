-- MALL OF HADI: passwordless customer profiles and admin customer directory
-- Run once in Supabase SQL Editor AFTER the existing MALL OF HADI order/features scripts.
-- Customer identity is still verified by Supabase email magic-link/OTP; never use email alone as proof of identity.

create table if not exists public.mall_customers (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null check (char_length(trim(full_name)) between 2 and 100),
  email text not null,
  phone text not null check (char_length(trim(phone)) between 7 and 30),
  address text not null check (char_length(trim(address)) between 8 and 500),
  city text not null check (char_length(trim(city)) between 2 and 100),
  province text not null check (char_length(trim(province)) between 2 and 100),
  postal_code text not null check (char_length(trim(postal_code)) between 3 and 20),
  admin_notes text not null default '',
  is_new boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint mall_customers_email_nonempty check (length(trim(email)) > 3)
);

create unique index if not exists mall_customers_email_lower_unique
  on public.mall_customers (lower(email));

alter table public.mall_customers enable row level security;

drop policy if exists "Customers read own profile" on public.mall_customers;
create policy "Customers read own profile"
  on public.mall_customers for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "Customers create own profile" on public.mall_customers;
create policy "Customers create own profile"
  on public.mall_customers for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and lower(email) = lower(coalesce(auth.jwt()->>'email',''))
  );

drop policy if exists "Customers update own profile" on public.mall_customers;
create policy "Customers update own profile"
  on public.mall_customers for update to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and lower(email) = lower(coalesce(auth.jwt()->>'email',''))
  );

drop policy if exists "Admins view all customer profiles" on public.mall_customers;
create policy "Admins view all customer profiles"
  on public.mall_customers for select to authenticated
  using (public.is_admin());

drop policy if exists "Admins update customer notes and status" on public.mall_customers;
create policy "Admins update customer notes and status"
  on public.mall_customers for update to authenticated
  using (public.is_admin())
  with check (public.is_admin());

revoke all on public.mall_customers from anon, public;
grant select, insert, update on public.mall_customers to authenticated;

-- Postal code is stored with both the customer's main profile and each order/address.
alter table public.mall_orders
  add column if not exists postal_code text;

alter table public.customer_addresses
  add column if not exists postal_code text;

-- Only admins can acknowledge a newly registered customer. This keeps the
-- customer-side profile from clearing its own admin notification.
create or replace function public.acknowledge_hadi_customer(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'Admin access required.';
  end if;
  update public.mall_customers
     set is_new = false, updated_at = now()
   where user_id = p_user_id;
end;
$$;

revoke all on function public.acknowledge_hadi_customer(uuid) from public, anon;
grant execute on function public.acknowledge_hadi_customer(uuid) to authenticated;

-- Admin-only customer list/count is protected by mall_customers RLS.
-- Existing orders remain linked by mall_orders.customer_user_id; this migration
-- does not delete or rewrite any products, orders, or customer accounts.
