-- MALL OF HADI: secure guest COD checkout (no customer account or email verification)
-- Run this entire file ONCE in Supabase SQL Editor.
-- Existing products, orders, tracking hashes, and admin access are preserved.
-- Guest orders are not linked to an auth user; customers receive a private tracking token.

alter table public.mall_orders
  alter column customer_user_id drop not null;

alter table public.mall_orders
  add column if not exists customer_email text,
  add column if not exists city text,
  add column if not exists province text,
  add column if not exists postal_code text;

create or replace function public.place_hadi_order(
  p_customer_name text,
  p_phone text,
  p_address text,
  p_notes text,
  p_items jsonb,
  p_customer_email text,
  p_city text,
  p_province text,
  p_postal_code text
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
  if length(trim(coalesce(p_customer_name,''))) < 2 or length(p_customer_name) > 100 then
    raise exception 'Please enter a valid customer name.';
  end if;
  if length(trim(coalesce(p_customer_email,''))) < 5 or length(p_customer_email) > 254
     or p_customer_email !~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$' then
    raise exception 'Please enter a valid email address.';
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
  if length(trim(coalesce(p_postal_code,''))) < 3 or length(p_postal_code) > 20 then
    raise exception 'Please enter a valid postal code.';
  end if;
  if length(coalesce(p_notes,'')) > 500 then
    raise exception 'Order notes are too long.';
  end if;
  if jsonb_typeof(p_items) is distinct from 'array'
     or jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 30 then
    raise exception 'Your cart is empty or contains too many different products.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_items) as entry(value)
    group by entry.value->>'product_id' having count(*) > 1
  ) then
    raise exception 'A product appears more than once in the cart. Please refresh your cart.';
  end if;

  for v_item in select value from jsonb_array_elements(p_items) loop
    if coalesce(v_item->>'product_id','') !~ '^[0-9]+$'
       or coalesce(v_item->>'quantity','') !~ '^[0-9]+$' then
      raise exception 'Invalid product or quantity.';
    end if;
    v_product_id := (v_item->>'product_id')::bigint;
    v_quantity := (v_item->>'quantity')::integer;
    if v_quantity < 1 or v_quantity > 20 then
      raise exception 'Invalid product quantity.';
    end if;
    select p.name, coalesce(p.sale_price,p.price), p.stock
      into v_name, v_price, v_stock
      from public.products p where p.id = v_product_id for update;
    if not found then
      raise exception 'A product in your cart is no longer available.';
    end if;
    if coalesce(v_stock,0) < v_quantity then
      raise exception 'Not enough stock for %.', v_name;
    end if;
    v_total := v_total + (v_price * v_quantity);
  end loop;

  v_order_number := 'HM-' || upper(substr(replace(extensions.gen_random_uuid()::text,'-',''),1,10));
  v_tracking_token := encode(extensions.gen_random_bytes(32),'hex');

  insert into public.mall_orders (
    order_number, tracking_token_hash, customer_name, phone, address, notes,
    total, payment_method, status, customer_user_id, customer_email,
    city, province, postal_code
  ) values (
    v_order_number,
    encode(extensions.digest(v_tracking_token,'sha256'),'hex'),
    trim(p_customer_name), trim(p_phone), trim(p_address),
    nullif(trim(coalesce(p_notes,'')),''),
    v_total, 'COD', 'received', null, lower(trim(p_customer_email)),
    trim(p_city), trim(p_province), trim(p_postal_code)
  ) returning id into v_order_id;

  for v_item in select value from jsonb_array_elements(p_items) loop
    v_product_id := (v_item->>'product_id')::bigint;
    v_quantity := (v_item->>'quantity')::integer;
    select p.name, coalesce(p.sale_price,p.price)
      into v_name, v_price from public.products p where p.id = v_product_id;
    insert into public.mall_order_items(order_id, product_id, product_name, unit_price, quantity)
      values (v_order_id, v_product_id, v_name, v_price, v_quantity);
    update public.products set stock = stock - v_quantity where id = v_product_id;
  end loop;

  return jsonb_build_object(
    'order_id',v_order_id,
    'order_number',v_order_number,
    'tracking_token',v_tracking_token,
    'subtotal',v_total,
    'total',v_total,
    'delivery_charge',0,
    'delivery_charge_status','not_set',
    'payment_method','COD',
    'status','received'
  );
end;
$$;

revoke all on function public.place_hadi_order(text,text,text,text,jsonb,text,text,text,text)
  from public, anon, authenticated;
grant execute on function public.place_hadi_order(text,text,text,text,jsonb,text,text,text,text)
  to anon, authenticated;

-- Do not grant anon SELECT/UPDATE access to orders. Guest customers use the
-- order number + private tracking token through the existing tracking RPC.
