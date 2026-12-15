-- HADI MALL Supplier Files + Batch Stock V1
-- Safe migration: preserves products, purchases, sales, returns and current stock.
-- Existing on-hand stock is placed in an "Existing Stock" batch; historical supplier
-- purchases remain visible as history and are not counted twice.

create table if not exists public.pos_purchase_batches (
  id bigserial primary key,
  purchase_id bigint references public.pos_purchases(id) on delete set null,
  product_id bigint not null references public.products(id) on delete restrict,
  supplier_name text not null,
  purchase_date date not null default current_date,
  quantity_received integer not null default 0 check (quantity_received >= 0),
  quantity_remaining integer not null default 0 check (quantity_remaining >= 0),
  quantity_returned integer not null default 0 check (quantity_returned >= 0),
  unit_cost numeric(12,2) not null default 0 check (unit_cost >= 0),
  created_at timestamptz not null default now()
);

create index if not exists pos_purchase_batches_product_fifo_idx
  on public.pos_purchase_batches(product_id, purchase_date, id);
create index if not exists pos_purchase_batches_supplier_idx
  on public.pos_purchase_batches(lower(supplier_name));

create table if not exists public.pos_sale_batch_allocations (
  id bigserial primary key,
  sale_item_id bigint not null references public.pos_sale_items(id) on delete cascade,
  batch_id bigint not null references public.pos_purchase_batches(id) on delete restrict,
  quantity integer not null check (quantity > 0),
  unit_cost numeric(12,2) not null default 0 check (unit_cost >= 0),
  created_at timestamptz not null default now(),
  unique (sale_item_id, batch_id)
);

create table if not exists public.pos_return_batch_allocations (
  id bigserial primary key,
  return_item_id bigint not null references public.pos_sale_return_items(id) on delete cascade,
  batch_id bigint not null references public.pos_purchase_batches(id) on delete restrict,
  quantity integer not null check (quantity > 0),
  created_at timestamptz not null default now()
);

alter table public.pos_purchase_batches enable row level security;
alter table public.pos_sale_batch_allocations enable row level security;
alter table public.pos_return_batch_allocations enable row level security;

drop policy if exists "Admin manage purchase batches" on public.pos_purchase_batches;
create policy "Admin manage purchase batches" on public.pos_purchase_batches
  for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "Admin manage sale batch allocations" on public.pos_sale_batch_allocations;
create policy "Admin manage sale batch allocations" on public.pos_sale_batch_allocations
  for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "Admin manage return batch allocations" on public.pos_return_batch_allocations;
create policy "Admin manage return batch allocations" on public.pos_return_batch_allocations
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- One-time opening balance: current product stock is preserved exactly.
insert into public.pos_purchase_batches
  (product_id, supplier_name, purchase_date, quantity_received, quantity_remaining, unit_cost)
select p.id, 'Existing Stock', current_date, greatest(coalesce(p.stock,0),0),
       greatest(coalesce(p.stock,0),0), greatest(coalesce(p.purchase_cost,0),0)
from public.products p
where coalesce(p.stock,0) > 0
  and not exists (
    select 1 from public.pos_purchase_batches b
    where b.product_id = p.id
  );

-- Replace the old 7-argument overload so the current website's 8 named arguments
-- always resolve to one exact function.
drop function if exists public.record_pos_purchase(text,text,numeric,date,text,bigint,integer);
drop function if exists public.record_pos_purchase(text,text,numeric,date,text,bigint,integer,numeric);

create function public.record_pos_purchase(
 p_supplier_name text,
 p_items_description text,
 p_amount_paid numeric,
 p_purchase_date date,
 p_notes text,
 p_product_id bigint,
 p_quantity integer,
 p_delivery_charges numeric
) returns bigint
language plpgsql security definer set search_path=public as $$
declare
 v_purchase_id bigint;
 v_total numeric(12,2);
 v_old_stock integer;
 v_old_cost numeric(12,2);
 v_batch_unit_cost numeric(12,2);
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin permission required'; end if;
 if coalesce(trim(p_supplier_name),'')='' then raise exception 'Supplier name is required'; end if;
 if coalesce(trim(p_items_description),'')='' then raise exception 'Item details are required'; end if;
 if coalesce(p_amount_paid,0)<0 or coalesce(p_delivery_charges,0)<0 or coalesce(p_quantity,0)<0 then
   raise exception 'Invalid amount, delivery charges or quantity';
 end if;
 v_total := coalesce(p_amount_paid,0)+coalesce(p_delivery_charges,0);
 if coalesce(p_quantity,0)>0 and p_product_id is null then
   raise exception 'Select a product for stock received';
 end if;

 if p_product_id is not null and coalesce(p_quantity,0)>0 then
   select coalesce(stock,0),purchase_cost into v_old_stock,v_old_cost
   from public.products where id=p_product_id for update;
   if not found then raise exception 'Product not found'; end if;
   v_batch_unit_cost := round(v_total / p_quantity, 2);
   update public.products
      set stock=coalesce(stock,0)+p_quantity,
          purchase_cost=case when coalesce(v_old_stock,0)+p_quantity>0
            then case when coalesce(v_old_stock,0)=0 or v_old_cost is null then v_batch_unit_cost
              else round(((v_old_cost*v_old_stock)+v_total)/(v_old_stock+p_quantity),2) end
            else v_batch_unit_cost end
    where id=p_product_id;
 end if;

 insert into public.pos_purchases
   (supplier_name,items_description,amount_paid,purchase_date,notes,product_id,quantity,created_by,product_amount,delivery_charges)
 values
   (trim(p_supplier_name),trim(p_items_description),v_total,coalesce(p_purchase_date,current_date),
    nullif(trim(coalesce(p_notes,'')),''),p_product_id,coalesce(p_quantity,0),auth.uid(),
    coalesce(p_amount_paid,0),coalesce(p_delivery_charges,0))
 returning id into v_purchase_id;

 if p_product_id is not null and coalesce(p_quantity,0)>0 then
   insert into public.pos_purchase_batches
     (purchase_id,product_id,supplier_name,purchase_date,quantity_received,quantity_remaining,unit_cost)
   values
     (v_purchase_id,p_product_id,trim(p_supplier_name),coalesce(p_purchase_date,current_date),
      p_quantity,p_quantity,v_batch_unit_cost);
 end if;

 if v_total>0 then
   insert into public.pos_ledger(entry_type,title,amount,entry_date,notes,created_by)
   values('out','Supplier: '||trim(p_supplier_name),v_total,coalesce(p_purchase_date,current_date),
     'Product amount: '||coalesce(p_amount_paid,0)||'; Delivery: '||coalesce(p_delivery_charges,0)||
     '; Purchase: '||trim(p_items_description),auth.uid());
 end if;
 return v_purchase_id;
end; $$;

revoke all on function public.record_pos_purchase(text,text,numeric,date,text,bigint,integer,numeric) from public;
grant execute on function public.record_pos_purchase(text,text,numeric,date,text,bigint,integer,numeric) to authenticated;

create or replace function public.complete_pos_sale(
 p_items jsonb,
 p_customer_name text,
 p_customer_phone text default null,
 p_payment_method text default 'cash'
) returns table(sale_id bigint,total numeric)
language plpgsql security definer set search_path=public as $$
declare
 v_sale_id bigint;
 v_total numeric(12,2):=0;
 v_item jsonb;
 v_product public.products%rowtype;
 v_qty integer;
 v_price numeric(12,2);
 v_method text;
 v_sale_item_id bigint;
 v_remaining integer;
 v_take integer;
 v_cost_total numeric(12,2);
 v_allocated integer;
 v_batch record;
 v_batch_sum integer;
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin permission required'; end if;
 if coalesce(trim(p_customer_name),'')='' then raise exception 'Customer name is required'; end if;
 if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items)=0 then raise exception 'Bill is empty'; end if;
 v_method:=coalesce(nullif(trim(p_payment_method),''),'cash');
 if v_method not in ('cash','bank_transfer') then raise exception 'Invalid payment method'; end if;

 insert into public.pos_sales(total,created_by,customer_name,customer_phone,payment_method)
 values(0,auth.uid(),trim(p_customer_name),nullif(trim(p_customer_phone),''),v_method)
 returning id into v_sale_id;

 for v_item in select value from jsonb_array_elements(p_items) loop
   v_qty:=(v_item->>'quantity')::integer;
   if v_qty < 1 then raise exception 'Invalid quantity'; end if;
   select * into v_product from public.products
    where id=(v_item->>'product_id')::bigint for update;
   if not found then raise exception 'Product not found'; end if;
   if coalesce(v_product.stock,0)<v_qty then
     raise exception 'Insufficient stock for %',v_product.name;
   end if;

   -- Reconcile any manually-added/legacy stock before allocating this sale.
   select coalesce(sum(quantity_remaining),0)::integer into v_batch_sum
   from public.pos_purchase_batches where product_id=v_product.id;
   if v_batch_sum < coalesce(v_product.stock,0) then
     insert into public.pos_purchase_batches
       (product_id,supplier_name,purchase_date,quantity_received,quantity_remaining,unit_cost)
     values
       (v_product.id,'Existing / Manual Stock',current_date,
        v_product.stock-v_batch_sum,v_product.stock-v_batch_sum,coalesce(v_product.purchase_cost,0));
   end if;

   v_price:=case when coalesce(v_product.sale_price,0)>0 and v_product.sale_price<v_product.price
                 then v_product.sale_price else v_product.price end;
   insert into public.pos_sale_items
     (sale_id,product_id,product_name,unit_price,quantity,line_total)
   values(v_sale_id,v_product.id,v_product.name,v_price,v_qty,v_price*v_qty)
   returning id into v_sale_item_id;

   v_remaining:=v_qty;
   v_cost_total:=0;
   v_allocated:=0;
   for v_batch in
     select id,quantity_remaining,unit_cost
     from public.pos_purchase_batches
     where product_id=v_product.id and quantity_remaining>0
     order by purchase_date,id
     for update
   loop
     exit when v_remaining=0;
     v_take:=least(v_remaining,v_batch.quantity_remaining);
     update public.pos_purchase_batches
       set quantity_remaining=quantity_remaining-v_take
       where id=v_batch.id;
     insert into public.pos_sale_batch_allocations(sale_item_id,batch_id,quantity,unit_cost)
       values(v_sale_item_id,v_batch.id,v_take,v_batch.unit_cost);
     v_remaining:=v_remaining-v_take;
     v_allocated:=v_allocated+v_take;
     v_cost_total:=v_cost_total+(v_take*v_batch.unit_cost);
   end loop;
   if v_remaining>0 then raise exception 'Supplier batch stock mismatch for %',v_product.name; end if;

   update public.pos_sale_items
      set purchase_cost_at_sale=case when v_allocated>0 then round(v_cost_total/v_allocated,2) else 0 end
    where id=v_sale_item_id;

   update public.products set stock=coalesce(stock,0)-v_qty where id=v_product.id;
   v_total:=v_total+(v_price*v_qty);
 end loop;

 update public.pos_sales set total=v_total where id=v_sale_id;
 insert into public.pos_ledger(entry_type,title,amount,entry_date,notes,created_by,payment_method)
 values('in','POS Sale #'||v_sale_id||' - '||trim(p_customer_name),v_total,current_date,
   case when v_method='bank_transfer' then 'Automatic POS sale received by bank transfer'
        else 'Automatic POS sale received in cash' end,auth.uid(),v_method);
 return query select v_sale_id,v_total;
end; $$;

create or replace function public.process_pos_return(
 p_sale_id bigint,
 p_items jsonb,
 p_reason text default null
) returns table(return_id bigint,refund_total numeric)
language plpgsql security definer set search_path=public as $$
declare
 v_return_id bigint;
 v_total numeric(12,2):=0;
 v_item jsonb;
 v_sale_item public.pos_sale_items%rowtype;
 v_return_item_id bigint;
 v_qty integer;
 v_already_returned integer;
 v_remaining integer;
 v_take integer;
 v_batch record;
 v_alloc record;
 v_batch_id bigint;
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin permission required'; end if;
 if not exists(select 1 from public.pos_sales where id=p_sale_id) then raise exception 'Bill not found'; end if;
 if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items)=0 then raise exception 'Select at least one item'; end if;

 insert into public.pos_sale_returns(sale_id,reason,created_by)
 values(p_sale_id,nullif(trim(coalesce(p_reason,'')),''),auth.uid())
 returning id into v_return_id;

 for v_item in select value from jsonb_array_elements(p_items) loop
   v_qty:=(v_item->>'quantity')::integer;
   if v_qty < 1 then raise exception 'Return quantity must be at least 1'; end if;
   select * into v_sale_item from public.pos_sale_items
    where id=(v_item->>'sale_item_id')::bigint and sale_id=p_sale_id for update;
   if not found then raise exception 'Bill item not found'; end if;

   select coalesce(sum(quantity),0)::integer into v_already_returned
   from public.pos_sale_return_items where sale_item_id=v_sale_item.id;
   if v_qty > v_sale_item.quantity-v_already_returned then
     raise exception 'Return quantity exceeds remaining sold quantity for %',v_sale_item.product_name;
   end if;

   insert into public.pos_sale_return_items
     (return_id,sale_id,sale_item_id,product_id,product_name,unit_price,quantity,line_total)
   values(v_return_id,p_sale_id,v_sale_item.id,v_sale_item.product_id,v_sale_item.product_name,
     v_sale_item.unit_price,v_qty,v_sale_item.unit_price*v_qty)
   returning id into v_return_item_id;

   update public.products set stock=coalesce(stock,0)+v_qty where id=v_sale_item.product_id;
   if not found then raise exception 'Product not found'; end if;

   v_remaining:=v_qty;
   -- Put returned units back into the exact supplier batches used by the original sale.
   for v_alloc in
     select a.batch_id,a.quantity -
       coalesce((select sum(rba.quantity) from public.pos_return_batch_allocations rba
                 join public.pos_sale_return_items ri on ri.id=rba.return_item_id
                 where ri.sale_item_id=v_sale_item.id and rba.batch_id=a.batch_id),0) as available_qty
     from public.pos_sale_batch_allocations a
     where a.sale_item_id=v_sale_item.id
     order by a.id
   loop
     exit when v_remaining=0;
     if v_alloc.available_qty<=0 then continue; end if;
     v_take:=least(v_remaining,v_alloc.available_qty);
     update public.pos_purchase_batches
       set quantity_remaining=quantity_remaining+v_take,
           quantity_returned=quantity_returned+v_take
       where id=v_alloc.batch_id;
     insert into public.pos_return_batch_allocations(return_item_id,batch_id,quantity)
       values(v_return_item_id,v_alloc.batch_id,v_take);
     v_remaining:=v_remaining-v_take;
   end loop;

   -- Older bills from before supplier tracking have no allocation; retain the return
   -- in a clearly-labelled legacy batch rather than losing stock or guessing supplier.
   if v_remaining>0 then
     select id into v_batch_id from public.pos_purchase_batches
      where product_id=v_sale_item.product_id and supplier_name='Legacy Returns'
      order by id limit 1 for update;
     if v_batch_id is null then
       insert into public.pos_purchase_batches
         (product_id,supplier_name,purchase_date,quantity_received,quantity_remaining,quantity_returned,unit_cost)
       values(v_sale_item.product_id,'Legacy Returns',current_date,0,v_remaining,v_remaining,
         coalesce(v_sale_item.purchase_cost_at_sale,0))
       returning id into v_batch_id;
     else
       update public.pos_purchase_batches
        set quantity_remaining=quantity_remaining+v_remaining,
            quantity_returned=quantity_returned+v_remaining
        where id=v_batch_id;
     end if;
     insert into public.pos_return_batch_allocations(return_item_id,batch_id,quantity)
       values(v_return_item_id,v_batch_id,v_remaining);
   end if;

   v_total:=v_total+(v_sale_item.unit_price*v_qty);
 end loop;

 update public.pos_sale_returns set refund_total=v_total where id=v_return_id;
 if v_total>0 then
   insert into public.pos_ledger(entry_type,title,amount,entry_date,notes,created_by)
   values('out','Customer Return - Bill #'||p_sale_id,v_total,current_date,
     'Return #'||v_return_id||coalesce(' · '||nullif(trim(coalesce(p_reason,'')),''),''),auth.uid());
 end if;
 return query select v_return_id,v_total;
end; $$;

revoke all on function public.complete_pos_sale(jsonb,text,text,text) from public;
grant execute on function public.complete_pos_sale(jsonb,text,text,text) to authenticated;
revoke all on function public.process_pos_return(bigint,jsonb,text) from public;
grant execute on function public.process_pos_return(bigint,jsonb,text) to authenticated;

-- Supplier file view for admin pages: all purchase rows remain in pos_purchases.
