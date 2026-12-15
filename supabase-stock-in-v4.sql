-- HADI MALL Stock In V4: separate product amount and delivery, weighted per-unit landed cost.
alter table public.pos_purchases add column if not exists product_amount numeric(12,2) not null default 0 check (product_amount >= 0);
alter table public.pos_purchases add column if not exists delivery_charges numeric(12,2) not null default 0 check (delivery_charges >= 0);
alter table public.products add column if not exists purchase_cost numeric(12,2);

create or replace function public.record_pos_purchase(
 p_supplier_name text,
 p_items_description text,
 p_amount_paid numeric,
 p_purchase_date date,
 p_notes text default null,
 p_product_id bigint default null,
 p_quantity integer default 0,
 p_delivery_charges numeric default 0
) returns bigint language plpgsql security definer set search_path=public as $$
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
 if coalesce(p_amount_paid,0)<0 or coalesce(p_delivery_charges,0)<0 or coalesce(p_quantity,0)<0 then raise exception 'Invalid amount, delivery charges or quantity'; end if;
 v_total := coalesce(p_amount_paid,0)+coalesce(p_delivery_charges,0);
 if coalesce(p_quantity,0)>0 and p_product_id is null then raise exception 'Select a product for stock received'; end if;
 if p_product_id is not null and coalesce(p_quantity,0)>0 then
  select coalesce(stock,0),purchase_cost into v_old_stock,v_old_cost
  from public.products where id=p_product_id for update;
  if not found then raise exception 'Product not found'; end if;
  v_batch_unit_cost := v_total / p_quantity;
  update public.products
  set stock=coalesce(stock,0)+p_quantity,
      purchase_cost=case when v_old_stock+p_quantity>0
        then case when v_old_stock=0 or v_old_cost is null then v_batch_unit_cost
          else ((v_old_cost*v_old_stock)+v_total)/(v_old_stock+p_quantity) end
        else v_batch_unit_cost end
  where id=p_product_id;
 end if;
 insert into public.pos_purchases(supplier_name,items_description,amount_paid,purchase_date,notes,product_id,quantity,created_by,product_amount,delivery_charges)
 values(trim(p_supplier_name),trim(p_items_description),v_total,coalesce(p_purchase_date,current_date),nullif(trim(p_notes),''),p_product_id,coalesce(p_quantity,0),auth.uid(),coalesce(p_amount_paid,0),coalesce(p_delivery_charges,0))
 returning id into v_purchase_id;
 if v_total>0 then
  insert into public.pos_ledger(entry_type,title,amount,entry_date,notes,created_by)
  values('out','Supplier: '||trim(p_supplier_name),v_total,coalesce(p_purchase_date,current_date),
    'Product amount: '||coalesce(p_amount_paid,0)||'; Delivery: '||coalesce(p_delivery_charges,0)||'; Purchase: '||trim(p_items_description),auth.uid());
 end if;
 return v_purchase_id;
end; $$;
revoke all on function public.record_pos_purchase(text,text,numeric,date,text,bigint,integer,numeric) from public;
grant execute on function public.record_pos_purchase(text,text,numeric,date,text,bigint,integer,numeric) to authenticated;
