-- MALL OF HADI: allow customers to cancel their own pending order within 24 hours.
-- Run this SQL in Supabase SQL Editor after the existing MALL OF HADI setup.
-- The database checks ownership, status, and time; browser checks are only for display.
create or replace function public.cancel_hadi_order_within_24h(p_order_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.mall_orders%rowtype;
  v_restored integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Please sign in to cancel an order.';
  end if;

  select * into v_order
  from public.mall_orders
  where id = p_order_id
    and customer_user_id = auth.uid()
  for update;

  if not found then
    raise exception 'Order not found for this account.';
  end if;

  if v_order.status <> 'received' then
    raise exception 'Only pending orders can be cancelled.';
  end if;

  if now() > v_order.created_at + interval '24 hours' then
    raise exception 'The 24-hour cancellation period has ended.';
  end if;

  -- Restore stock inside the same transaction as cancellation.
  update public.products p
  set stock = coalesce(p.stock, 0) + items.qty
  from (
    select product_id, sum(quantity)::integer as qty
    from public.mall_order_items
    where order_id = p_order_id and product_id is not null
    group by product_id
  ) as items
  where p.id = items.product_id;

  get diagnostics v_restored = row_count;

  update public.mall_orders
  set status = 'cancelled'
  where id = p_order_id;

  return jsonb_build_object(
    'order_number', v_order.order_number,
    'status', 'cancelled',
    'stock_products_restored', v_restored
  );
end;
$$;

revoke all on function public.cancel_hadi_order_within_24h(bigint) from public, anon;
grant execute on function public.cancel_hadi_order_within_24h(bigint) to authenticated;
