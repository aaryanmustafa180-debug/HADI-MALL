# HADI MALL order email setup

The storefront now calls the Supabase Edge Function `hadi-order-email` for:
1. Order confirmation immediately after a COD order is created (order number, item summary, subtotal, and private tracking ID).
2. A second email after an admin saves delivery charges (delivery charge and final COD payable amount).

## Required one-time setup

Email sending is not active until an adult store owner completes these steps. Do not put API keys in `index.html`, GitHub, or a public message.

1. Create/manage a Resend account and verify a sending domain in Resend. Use a sender address on that verified domain.
2. In Supabase Dashboard, open the HADI MALL project, then Edge Functions / Secrets. Add:
   - `RESEND_API_KEY` = the Resend API key
   - `EMAIL_FROM` = for example `HADI MALL <orders@your-verified-domain.com>` (replace with the verified sender)
   Supabase supplies `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` to Edge Functions in the project environment. If they are not present in the project, add the matching project values as secrets; never expose the service-role key to the browser.
3. From a computer with the Supabase CLI installed and authenticated to this project, run:
   ```sh
   supabase functions deploy hadi-order-email --project-ref xvstkjwortwsxuwmcnzw
   ```
4. Confirm the current guest-checkout SQL has been run in Supabase, including the `track_hadi_order` RPC, and that the admin delivery-charge RPC `set_hadi_delivery_charge` works.
5. Test with a trusted adult's email address: place a low-value test order, confirm the first email, set a delivery charge in the admin dashboard, then confirm the second email and final total.

## Security notes

- The Resend API key and Supabase service-role key are server-side secrets only.
- The order email function verifies the order number and private tracking ID before sending the first email.
- Delivery-charge emails require a signed-in Supabase admin and the `is_admin()` check.
- The tracking ID is private. Do not forward it to anyone except the intended customer.
- The website must not be used for real customer orders until the email function, checkout database, RLS, and courier/COD arrangement have all been tested.
