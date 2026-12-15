-- HADI MALL Stock In V5: preserve product cost at the time each POS sale is made.
alter table public.pos_sale_items
  add column if not exists purchase_cost_at_sale numeric(12,2);

create or replace function public.set_pos_sale_item_purchase_cost()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.purchase_cost_at_sale is null then
    select coalesce(p.purchase_cost, 0)
      into new.purchase_cost_at_sale
      from public.products p
     where p.id = new.product_id;
    new.purchase_cost_at_sale := coalesce(new.purchase_cost_at_sale, 0);
  end if;
  return new;
end;
$$;

drop trigger if exists pos_sale_items_capture_purchase_cost on public.pos_sale_items;
create trigger pos_sale_items_capture_purchase_cost
before insert on public.pos_sale_items
for each row execute function public.set_pos_sale_item_purchase_cost();

revoke all on function public.set_pos_sale_item_purchase_cost() from public;
