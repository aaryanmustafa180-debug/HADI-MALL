-- HADI MALL private customer-to-admin support chat
-- Run this once in Supabase SQL Editor. Existing order-linked chat tables are not changed.

create table if not exists public.mall_support_chats (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null unique references auth.users(id) on delete cascade,
  customer_name text,
  customer_email text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.mall_support_messages (
  id uuid primary key default gen_random_uuid(),
  chat_id uuid not null references public.mall_support_chats(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  sender_role text not null check (sender_role in ('customer','admin')),
  message text not null check (char_length(message) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index if not exists mall_support_messages_chat_created_idx
  on public.mall_support_messages(chat_id, created_at);

create or replace function public.touch_mall_support_chat_updated_at()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.mall_support_chats
  set updated_at = now()
  where id = new.chat_id;
  return new;
end;
$$;

drop trigger if exists mall_support_messages_touch_chat on public.mall_support_messages;
create trigger mall_support_messages_touch_chat
after insert on public.mall_support_messages
for each row execute function public.touch_mall_support_chat_updated_at();

alter table public.mall_support_chats enable row level security;
alter table public.mall_support_messages enable row level security;

drop policy if exists "Customer and admin can read support chats" on public.mall_support_chats;
create policy "Customer and admin can read support chats"
on public.mall_support_chats for select to authenticated
using (customer_id = auth.uid() or public.is_admin());

drop policy if exists "Customer can create own support chat" on public.mall_support_chats;
create policy "Customer can create own support chat"
on public.mall_support_chats for insert to authenticated
with check (customer_id = auth.uid());

drop policy if exists "Admin can update support chats" on public.mall_support_chats;
create policy "Admin can update support chats"
on public.mall_support_chats for update to authenticated
using (public.is_admin()) with check (public.is_admin());

drop policy if exists "Customer and admin can read support messages" on public.mall_support_messages;
create policy "Customer and admin can read support messages"
on public.mall_support_messages for select to authenticated
using (
  exists (
    select 1 from public.mall_support_chats c
    where c.id = chat_id
      and (c.customer_id = auth.uid() or public.is_admin())
  )
);

drop policy if exists "Customer can send own support messages" on public.mall_support_messages;
create policy "Customer can send own support messages"
on public.mall_support_messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and sender_role = 'customer'
  and exists (
    select 1 from public.mall_support_chats c
    where c.id = chat_id and c.customer_id = auth.uid()
  )
);

drop policy if exists "Admin can send support messages" on public.mall_support_messages;
create policy "Admin can send support messages"
on public.mall_support_messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and sender_role = 'admin'
  and public.is_admin()
  and exists (
    select 1 from public.mall_support_chats c where c.id = chat_id
  )
);

grant select, insert on public.mall_support_chats to authenticated;
grant update on public.mall_support_chats to authenticated;
grant select, insert on public.mall_support_messages to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'mall_support_messages'
  ) then
    alter publication supabase_realtime add table public.mall_support_messages;
  end if;
end $$;


-- Guest customer support inbox: no customer account or login required.
create table if not exists public.mall_guest_support_messages (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null check (char_length(customer_name) between 2 and 100),
  customer_email text not null check (char_length(customer_email) between 5 and 254),
  customer_phone text not null check (char_length(customer_phone) between 7 and 30),
  message text not null check (char_length(message) between 2 and 2000),
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists mall_guest_support_messages_created_idx
  on public.mall_guest_support_messages(created_at desc);
alter table public.mall_guest_support_messages enable row level security;
drop policy if exists "Anyone can send a support message" on public.mall_guest_support_messages;
create policy "Anyone can send a support message"
on public.mall_guest_support_messages for insert to anon, authenticated
with check (
  char_length(customer_name) between 2 and 100
  and char_length(customer_email) between 5 and 254
  and char_length(customer_phone) between 7 and 30
  and char_length(message) between 2 and 2000
);
drop policy if exists "Admins can read guest support inbox" on public.mall_guest_support_messages;
create policy "Admins can read guest support inbox"
on public.mall_guest_support_messages for select to authenticated
using (public.is_admin());
drop policy if exists "Admins can update guest support inbox" on public.mall_guest_support_messages;
create policy "Admins can update guest support inbox"
on public.mall_guest_support_messages for update to authenticated
using (public.is_admin()) with check (public.is_admin());
grant insert on public.mall_guest_support_messages to anon, authenticated;
grant select, update on public.mall_guest_support_messages to authenticated;
