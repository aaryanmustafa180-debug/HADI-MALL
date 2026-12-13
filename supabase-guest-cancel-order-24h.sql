-- MALL OF HADI: secure guest order cancellation within 24 hours.
-- Run once in Supabase SQL Editor AFTER supabase-guest-checkout.sql.
-- Guest customers must prove possession of both their order number and private tracking code.
create or replace function public.cancel_hadi_guest_order_within_24h(
  p_order_number text,
  p_tracking_token text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.mall_orders%rowtype;
  v_restored integer := 0;
begin
  if length(trim(coalesce(p_order_number,''))) < 5
     or length(coalesce(p_tracking_token,'')) < 32 then
    raise exception 'Enter your order number and private tracking code.';
  end if;

  select * into v_order
  from public.mall_orders o
  where o.order_number = upper(trim(p_order_number))
    and o.tracking_token_hash = encode(extensions.digest(p_tracking_token,'sha256'),'hex')
  for update;

  if not found then
    raise exception 'Order not found. Check both codes.';
  end if;

  if v_order.status <> 'received' then
    raise exception 'Only orders that have not yet been processed can be cancelled.';
  end if;

  if now() > v_order.created_at + interval '24 hours' then
    raise exception 'The 24-hour cancellation period has ended.';
  end if;

  update public.products p
  set stock = coalesce(p.stock,0) + items.qty
  from (
    select product_id, sum(quantity)::integer as qty
    from public.mall_order_items
    where order_id = v_order.id and product_id is not null
    group by product_id
  ) as items
  where p.id = items.product_id;

  get diagnostics v_restored = row_count;

  update public.mall_orders
  set status = 'cancelled'
  where id = v_order.id;

  return jsonb_build_object(
    'order_number',v_order.order_number,
    'status','cancelled',
    'stock_products_restored',v_restored
  );
end;
$$;

revoke all on function public.cancel_hadi_guest_order_within_24h(text,text) from public;
grant execute on function public.cancel_hadi_guest_order_within_24h(text,text) to anon, authenticated;
