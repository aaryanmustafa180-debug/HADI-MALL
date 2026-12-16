-- MALL OF HADI customer reviews: run this in Supabase SQL Editor.
create table if not exists public.customer_reviews (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 60),
  rating integer not null check (rating between 1 and 5),
  message text not null check (char_length(message) between 1 and 500),
  bill text not null default '',
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);

alter table public.customer_reviews enable row level security;

drop policy if exists "Public can submit pending reviews" on public.customer_reviews;
create policy "Public can submit pending reviews"
on public.customer_reviews for insert to anon
with check (
  status = 'pending'
  and char_length(name) between 1 and 60
  and rating between 1 and 5
  and char_length(message) between 1 and 500
);

drop policy if exists "Admins can read reviews" on public.customer_reviews;
create policy "Admins can read reviews"
on public.customer_reviews for select to authenticated
using ((select public.is_admin()));

drop policy if exists "Admins can update reviews" on public.customer_reviews;
create policy "Admins can update reviews"
on public.customer_reviews for update to authenticated
using ((select public.is_admin()))
with check ((select public.is_admin()));

drop policy if exists "Admins can delete reviews" on public.customer_reviews;
create policy "Admins can delete reviews"
on public.customer_reviews for delete to authenticated
using ((select public.is_admin()));

grant insert on public.customer_reviews to anon;
grant select, update, delete on public.customer_reviews to authenticated;
