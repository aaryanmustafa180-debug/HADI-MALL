-- Sale-price support: order totals are always calculated on the server.
alter table public.products add column if not exists sale_price numeric(12,2);
alter table public.products drop constraint if exists products_sale_price_valid;
alter table public.products add constraint products_sale_price_valid check (sale_price is null or (sale_price > 0 and sale_price < price));

-- MALL OF HADI feature migration: customer email OTP, Pakistan address, manual delivery fee approval, homepage banner.
-- Run this file in Supabase SQL Editor after the existing COD setup.
-- Never place secret/service-role keys in the website.

alter table public.mall_orders
  add column if not exists customer_user_id uuid references auth.users(id) on delete set null,
  add column if not exists customer_email text,
  add column if not exists city text,
  add column if not exists province text,
  add column if not exists delivery_charge numeric(12,2) not null default 0 check (delivery_charge >= 0),
  add column if not exists delivery_charge_status text not null default 'not_set'
    check (delivery_charge_status in ('not_set','awaiting_customer','approved','rejected'));

-- Customer can view only their own orders; admin policies remain in place.
drop policy if exists "Customers can view own mall orders" on public.mall_orders;
create policy "Customers can view own mall orders"
on public.mall_orders for select to authenticated
using (customer_user_id = auth.uid());

drop policy if exists "Customers can view own mall order items" on public.mall_order_items;
create policy "Customers can view own mall order items"
on public.mall_order_items for select to authenticated
using (
  exists (
    select 1 from public.mall_orders o
    where o.id = mall_order_items.order_id
      and o.customer_user_id = auth.uid()
  )
);

-- Remove the older guest-order RPC so orders must be attached to a verified signed-in account.
revoke all on function public.place_hadi_order(text,text,text,text,jsonb) from public, anon, authenticated;
drop function if exists public.place_hadi_order(text,text,text,text,jsonb);

create or replace function public.place_hadi_order(
  p_customer_name text,
  p_phone text,
  p_address text,
  p_notes text,
  p_items jsonb,
  p_customer_email text,
  p_city text,
  p_province text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item jsonb;
  v_product_id bigint;
  v_quantity integer;
  v_name text;
  v_price numeric(12,2);
  v_stock integer;
  v_total numeric(12,2) := 0;
  v_order_id bigint;
  v_order_number text;
  v_tracking_token text;
begin
  if auth.uid() is null then
    raise exception 'Please verify your email and sign in before placing an order.';
  end if;
  if lower(trim(coalesce(p_customer_email,''))) <> lower(coalesce(auth.jwt()->>'email','')) then
    raise exception 'Customer email must match your signed-in verified email.';
  end if;
  if length(trim(coalesce(p_customer_name,''))) < 2 or length(p_customer_name) > 100 then
    raise exception 'Please enter a valid customer name.';
  end if;
  if length(trim(coalesce(p_phone,''))) < 7 or length(p_phone) > 30 then
    raise exception 'Please enter a valid phone number.';
  end if;
  if length(trim(coalesce(p_address,''))) < 8 or length(p_address) > 500 then
    raise exception 'Please enter a complete delivery address.';
  end if;
  if length(trim(coalesce(p_city,''))) < 2 or length(p_city) > 100 then
    raise exception 'Please enter a valid city.';
  end if;
  if length(trim(coalesce(p_province,''))) < 2 or length(p_province) > 100 then
    raise exception 'Please select a province or territory.';
  end if;
  if length(coalesce(p_notes,'')) > 500 then
    raise exception 'Order notes are too long.';
  end if;
  if jsonb_typeof(p_items) is distinct from 'array'
     or jsonb_array_length(p_items) < 1
     or jsonb_array_length(p_items) > 30 then
    raise exception 'Your cart is empty or contains too many different products.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_items) as entry(value)
    group by entry.value->>'product_id' having count(*) > 1
  ) then
    raise exception 'A product appears more than once in the cart. Please refresh your cart.';
  end if;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item->>'product_id')::bigint;
    v_quantity := (v_item->>'quantity')::integer;
    if v_quantity < 1 or v_quantity > 20 then raise exception 'Invalid product quantity.'; end if;
    select p.name, coalesce(p.sale_price,p.price), p.stock into v_name, v_price, v_stock
      from public.products p where p.id = v_product_id for update;
    if not found then raise exception 'A product in your cart is no longer available.'; end if;
    if coalesce(v_stock,0) < v_quantity then raise exception 'Not enough stock for %.', v_name; end if;
    v_total := v_total + (v_price * v_quantity);
  end loop;

  v_order_number := 'HM-' || upper(substr(replace(extensions.gen_random_uuid()::text,'-',''),1,10));
  v_tracking_token := encode(extensions.gen_random_bytes(32),'hex');

  insert into public.mall_orders (
    order_number, tracking_token_hash, customer_name, phone, address, notes,
    total, payment_method, status, customer_user_id, customer_email, city, province
  ) values (
    v_order_number,
    encode(extensions.digest(v_tracking_token,'sha256'),'hex'),
    trim(p_customer_name), trim(p_phone), trim(p_address),
    nullif(trim(coalesce(p_notes,'')),''), v_total, 'COD', 'received',
    auth.uid(), lower(trim(p_customer_email)), trim(p_city), trim(p_province)
  ) returning id into v_order_id;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item->>'product_id')::bigint;
    v_quantity := (v_item->>'quantity')::integer;
    select p.name, coalesce(p.sale_price,p.price) into v_name, v_price from public.products p where p.id = v_product_id;
    insert into public.mall_order_items(order_id, product_id, product_name, unit_price, quantity)
    values (v_order_id, v_product_id, v_name, v_price, v_quantity);
    update public.products set stock = stock - v_quantity where id = v_product_id;
  end loop;

  return jsonb_build_object(
    'order_id', v_order_id,
    'order_number', v_order_number,
    'tracking_token', v_tracking_token,
    'subtotal', v_total,
    'total', v_total,
    'delivery_charge', 0,
    'delivery_charge_status', 'not_set',
    'payment_method', 'COD',
    'status', 'received'
  );
end;
$$;

revoke all on function public.place_hadi_order(text,text,text,text,jsonb,text,text,text) from public;
grant execute on function public.place_hadi_order(text,text,text,text,jsonb,text,text,text) to authenticated;

create or replace function public.set_hadi_delivery_charge(p_order_id bigint, p_charge numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Admin access required.'; end if;
  if p_charge is null or p_charge < 0 or p_charge > 100000 then
    raise exception 'Enter a valid delivery charge.';
  end if;
  update public.mall_orders
     set delivery_charge = p_charge,
         delivery_charge_status = 'awaiting_customer'
   where id = p_order_id and status <> 'cancelled';
  if not found then raise exception 'Order not found or cancelled.'; end if;
end;
$$;
revoke all on function public.set_hadi_delivery_charge(bigint,numeric) from public, anon;
grant execute on function public.set_hadi_delivery_charge(bigint,numeric) to authenticated;

create or replace function public.approve_hadi_delivery_charge(p_order_id bigint, p_approved boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare v_order public.mall_orders%rowtype;
begin
  if auth.uid() is null then raise exception 'Please sign in first.'; end if;
  select * into v_order from public.mall_orders
   where id = p_order_id and customer_user_id = auth.uid()
   for update;
  if not found then raise exception 'Order not found.'; end if;
  if v_order.delivery_charge_status <> 'awaiting_customer' then
    raise exception 'There is no delivery charge waiting for approval.';
  end if;
  update public.mall_orders
     set delivery_charge_status = case when p_approved then 'approved' else 'rejected' end
   where id = p_order_id;
  return jsonb_build_object(
    'order_number', v_order.order_number,
    'approved', p_approved,
    'subtotal', v_order.total,
    'delivery_charge', v_order.delivery_charge,
    'grand_total', v_order.total + v_order.delivery_charge
  );
end;
$$;
revoke all on function public.approve_hadi_delivery_charge(bigint,boolean) from public, anon;
grant execute on function public.approve_hadi_delivery_charge(bigint,boolean) to authenticated;

create table if not exists public.mall_settings (
  setting_key text primary key,
  setting_value text,
  updated_at timestamptz not null default now()
);
alter table public.mall_settings enable row level security;
drop policy if exists "Public can view homepage banner setting" on public.mall_settings;
create policy "Public can view homepage banner setting"
on public.mall_settings for select to anon, authenticated
using (setting_key = 'home_sale_banner_url');
drop policy if exists "Admins can update homepage banner setting" on public.mall_settings;
create policy "Admins can update homepage banner setting"
on public.mall_settings for update to authenticated
using (public.is_admin() and setting_key = 'home_sale_banner_url')
with check (public.is_admin() and setting_key = 'home_sale_banner_url');
insert into public.mall_settings(setting_key, setting_value)
values ('home_sale_banner_url', null)
on conflict (setting_key) do nothing;

-- Customer orders are visible only to their owner; order items follow the same rule.
