# MALL OF HADI — Supabase setup

This guide is for the MALL OF HADI GitHub Pages website. Back up your Supabase project before running database changes. Run each SQL file in the Supabase SQL Editor, in this order:

1. `supabase-orders-cod.sql` — creates COD orders, order items, and private tracking.
2. `supabase-hadi-mall-features.sql` — adds customer-linked orders, sale prices, delivery-charge approval, and homepage banner settings. Run after step 1.
3. `supabase-cancel-order-24h.sql` — allows customers to cancel their own pending orders within 24 hours.
4. `supabase-customer-address-book.sql` — creates saved customer addresses.
5. `supabase-ratings.sql` — public rating display; only signed-in customers can submit one rating per product.
6. `supabase-wishlist.sql` — private customer wishlists.
7. `supabase-chat.sql` — private customer/admin product chat. Requires the existing `public.is_admin()` function and products table.

## Important account settings

- Authentication → Providers → Email: enable email/password sign-in.
- If the shop is configured for no email confirmation, turn **Confirm email** off. Customers must still sign in before ordering, saving addresses, chatting, or rating.
- Authentication → URL Configuration: allow the exact redirect URL:
  `https://aaryanmustafa180-debug.github.io/HADI-MALL/`
- Keep the existing `product-images` Storage bucket. Product and banner uploads should remain restricted to authenticated admins using the existing `is_admin()` policy.
- Never put a Supabase service-role key in `index.html` or share it in chat.

## Before launch

- Confirm the SQL files ran without errors.
- Test customer signup/login and password reset.
- Test adding a product and uploading its image from the admin panel.
- Test a small COD order with a test product, then cancel it within 24 hours to confirm stock is restored.
- Test tracking with both the order number and private tracking code.
- Test wishlist, rating, customer chat, and admin reply using separate customer/admin sessions.
- Do not accept real customer orders until the database and delivery process have been checked.

GitHub Pages build success only confirms that the website files were published; it does not confirm that Supabase SQL or live checkout works.
