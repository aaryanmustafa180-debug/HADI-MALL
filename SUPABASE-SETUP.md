# MALL OF HADI — Supabase setup

This guide matches the current **guest-checkout** website. Back up your Supabase project before running SQL. Run the required files in this order:

## Required for the current store

1. `supabase-orders-cod.sql` — creates COD orders, order items, and private order tracking.
2. `supabase-hadi-mall-features.sql` — adds sale prices, order/customer metadata, delivery-charge fields, and homepage banner settings. Run after step 1.
3. `supabase-guest-checkout.sql` — enables guest COD orders without customer sign-in or email verification. It makes the customer link nullable and installs the 9-argument guest checkout RPC. Run after steps 1–2.
4. `supabase-guest-cancel-order-24h.sql` — lets a guest cancel an unprocessed order within 24 hours using the order number and private tracking code. Run after step 3.
5. `supabase-guest-chat.sql` — enables secure guest-to-seller messages. Customers must verify an order using its order number and private tracking code; the code is not stored by the website. Run after step 3.

The website's customer flow is guest checkout. Customers enter their name, email, phone and address at checkout. If they tick **Remember my details on this device**, the browser stores those details locally on that device. The store receives order details when an order is submitted.

## Approved seller marketplace (new)

6. `supabase-approved-sellers.sql` — adds Admin-created seller invitations, seller-owned product permissions, seller store profiles, and seller visibility into their own order lines. Run after the four required files above.
7. `supabase-marketplace-chat.sql` — enables product-first customer-to-seller chat before purchase. Run after step 5. No seller self-registration is public: the Admin must first add the seller email and store name. The invited person creates their own password in the private seller portal; never collect or store another person's password in the Admin panel. This migration does not collect CNIC numbers or identity-document images.

The private Seller Portal is `seller.html`; it is not linked from the customer navigation. Share that address only with the person you have approved in Admin. Creating an account there does not create a store unless the email already has an Admin invitation.

The seller migration adds a `seller_id` to products and order items. Existing Admin-created products remain Admin-owned (seller_id stays null). Existing Admin policies and guest COD checkout are intended to remain in place. After running it, test the SQL policies before enabling real sellers.

## Optional / legacy signed-in features

The current guest customer flow does not use customer accounts, saved cloud address books, account order history, cloud wishlists, or signed-in customer chat. The website may still show local wishlist items and public product ratings. These optional SQL files are for older signed-in customer features and are not required for guest checkout:

- `supabase-cancel-order-24h.sql` (legacy signed-in customer cancellation; guest checkout uses the new guest cancellation migration)
- `supabase-customer-address-book.sql`
- `supabase-ratings.sql`
- `supabase-wishlist.sql`
- `supabase-chat.sql` (legacy signed-in chat; do not run for guest chat)

Do not run the old `supabase-passwordless-*.sql` files for the current guest-only customer flow. They belong to the previous email-verification/customer-account setup and can conflict with the intended setup.

## Admin and storage

- Keep admin authentication enabled for the store administrator only. The customer side does not need customer email verification.
- Keep the existing `product-images` Storage bucket.
- Admin product and banner uploads should remain restricted to authenticated admins using the existing `is_admin()` policy. The approved-seller migration separately allows an active invited seller to upload only into their own `sellers/<user-id>/` folder.
- Never put a Supabase service-role key in `index.html` or share passwords, OTPs, or secret keys in chat.
- Admin order/customer data must remain protected by Row Level Security. Never grant anonymous users direct table access to customer orders or order items; guest checkout uses the restricted RPC and private tracking RPC.

## Before accepting real orders

1. Confirm the four required SQL files ran without errors.
2. Test product loading and admin product/image management.
3. Use a test product and place one small COD test order.
4. Confirm the admin can see the order and its item details.
5. Confirm public visitors cannot read order/customer tables directly.
6. Test tracking with both the order number and private tracking code.
7. Confirm courier charges with the customer before dispatch, as shown at checkout.

GitHub Pages build success only confirms that website files were published. It does not prove that Supabase permissions, checkout, courier delivery, or customer data protection have been fully tested.
