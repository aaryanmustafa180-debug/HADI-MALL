-- MALL OF HADI: allow the public customer storefront to read the product catalogue.
-- This does not grant public insert, update, or delete access.
-- Existing authenticated Admin policies are preserved.

grant select on table public.products to anon, authenticated;

drop policy if exists "Public can view store products" on public.products;
create policy "Public can view store products"
on public.products
for select
to anon, authenticated
using (true);
