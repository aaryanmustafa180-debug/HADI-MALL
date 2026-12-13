-- MALL OF HADI customer wishlist cloud sync
-- Run once in Supabase SQL Editor. This creates a private per-customer wishlist.
create table if not exists public.customer_wishlist (
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id bigint not null references public.products(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, product_id)
);

alter table public.customer_wishlist enable row level security;

drop policy if exists "Customers read own wishlist" on public.customer_wishlist;
create policy "Customers read own wishlist"
on public.customer_wishlist for select
to authenticated
using (auth.uid() = user_id);

drop policy if exists "Customers add to own wishlist" on public.customer_wishlist;
create policy "Customers add to own wishlist"
on public.customer_wishlist for insert
to authenticated
with check (auth.uid() = user_id);

drop policy if exists "Customers remove from own wishlist" on public.customer_wishlist;
create policy "Customers remove from own wishlist"
on public.customer_wishlist for delete
to authenticated
using (auth.uid() = user_id);

grant select, insert, delete on public.customer_wishlist to authenticated;
