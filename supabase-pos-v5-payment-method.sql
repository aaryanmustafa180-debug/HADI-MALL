-- HADI MALL POS payment method: cash or bank transfer.
alter table public.pos_sales add column if not exists payment_method text not null default 'cash'
 check (payment_method in ('cash','bank_transfer'));
alter table public.pos_ledger add column if not exists payment_method text not null default 'cash'
 check (payment_method in ('cash','bank_transfer'));

drop function if exists public.complete_pos_sale(jsonb,text,text);

create or replace function public.complete_pos_sale(
 p_items jsonb,p_customer_name text,p_customer_phone text default null,p_payment_method text default 'cash'
) returns table(sale_id bigint,total numeric)
language plpgsql security definer set search_path=public as $$
declare v_sale_id bigint; v_total numeric(12,2):=0; v_item jsonb; v_product public.products%rowtype; v_qty integer; v_price numeric(12,2); v_method text;
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin permission required'; end if;
 if coalesce(trim(p_customer_name),'')='' then raise exception 'Customer name is required'; end if;
 if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items)=0 then raise exception 'Bill is empty'; end if;
 v_method:=coalesce(nullif(trim(p_payment_method),''),'cash');
 if v_method not in ('cash','bank_transfer') then raise exception 'Invalid payment method'; end if;
 insert into public.pos_sales(total,created_by,customer_name,customer_phone,payment_method)
 values(0,auth.uid(),trim(p_customer_name),nullif(trim(p_customer_phone),''),v_method) returning id into v_sale_id;
 for v_item in select value from jsonb_array_elements(p_items) loop
  v_qty:=(v_item->>'quantity')::integer;
  if v_qty < 1 then raise exception 'Invalid quantity'; end if;
  select * into v_product from public.products where id=(v_item->>'product_id')::bigint for update;
  if not found then raise exception 'Product not found'; end if;
  if coalesce(v_product.stock,0)<v_qty then raise exception 'Insufficient stock for %',v_product.name; end if;
  v_price:=case when coalesce(v_product.sale_price,0)>0 and v_product.sale_price<v_product.price then v_product.sale_price else v_product.price end;
  insert into public.pos_sale_items(sale_id,product_id,product_name,unit_price,quantity,line_total) values(v_sale_id,v_product.id,v_product.name,v_price,v_qty,v_price*v_qty);
  update public.products set stock=coalesce(stock,0)-v_qty where id=v_product.id;
  v_total:=v_total+v_price*v_qty;
 end loop;
 update public.pos_sales set total=v_total where id=v_sale_id;
 insert into public.pos_ledger(entry_type,title,amount,entry_date,notes,created_by,payment_method)
 values('in','POS Sale #'||v_sale_id||' - '||trim(p_customer_name),v_total,current_date,
 case when v_method='bank_transfer' then 'Automatic POS sale received by bank transfer' else 'Automatic POS sale received in cash' end,auth.uid(),v_method);
 return query select v_sale_id,v_total;
end; $$;
revoke all on function public.complete_pos_sale(jsonb,text,text,text) from public;
grant execute on function public.complete_pos_sale(jsonb,text,text,text) to authenticated;
