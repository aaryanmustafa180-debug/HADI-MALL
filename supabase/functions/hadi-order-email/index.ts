import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

const escapeHtml = (value: unknown) =>
  String(value ?? "").replace(/[&<>"']/g, (c) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
  } as Record<string, string>)[c]);

const money = (value: unknown) =>
  "Rs. " + Number(value ?? 0).toLocaleString("en-PK", { maximumFractionDigits: 2 });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const resendKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("EMAIL_FROM");
  if (!supabaseUrl || !anonKey || !serviceKey || !resendKey || !from) {
    return json({ error: "Email service is not configured. Set Supabase and Resend secrets." }, 503);
  }

  try {
    const body = await req.json();
    const service = createClient(supabaseUrl, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    let order: any;
    let subject = "";
    let heading = "";
    let intro = "";
    let extra = "";

    if (body.type === "order_confirmation") {
      const orderNumber = String(body.order_number ?? "").trim().toUpperCase();
      const trackingToken = String(body.tracking_token ?? "").trim();
      if (!/^HM-[A-Z0-9]{10}$/.test(orderNumber) || !/^[a-f0-9]{64}$/i.test(trackingToken)) {
        return json({ error: "Invalid order reference." }, 400);
      }

      const publicClient = createClient(supabaseUrl, anonKey, {
        auth: { persistSession: false, autoRefreshToken: false },
      });
      const { data: verified, error: verifyError } = await publicClient.rpc("track_hadi_order", {
        p_order_number: orderNumber,
        p_tracking_token: trackingToken,
      });
      if (verifyError || !verified?.length) return json({ error: "Order verification failed." }, 403);

      const { data, error } = await service.from("mall_orders")
        .select("id,order_number,customer_name,customer_email,total,delivery_charge,delivery_charge_status,payment_method,mall_order_items(product_name,unit_price,quantity)")
        .eq("order_number", orderNumber).single();
      if (error || !data?.customer_email) return json({ error: "Order email address not found." }, 404);
      order = data;
      subject = "HADI MALL order confirmed — " + order.order_number;
      heading = "Your order has been received!";
      intro = "Thank you for shopping at HADI MALL. Your Cash on Delivery order is now recorded.";
      extra = `<p><b>Private tracking ID:</b> ${escapeHtml(trackingToken)}</p><p>Please keep this tracking ID private. Use it with your order number on the HADI MALL Track Order page.</p><p><b>Delivery charges:</b> To be confirmed by our admin. A second email will share the delivery charges and final payable amount.</p>`;
    } else if (body.type === "delivery_update") {
      const authHeader = req.headers.get("Authorization") ?? "";
      if (!authHeader.startsWith("Bearer ")) return json({ error: "Admin sign-in required." }, 401);
      const adminClient = createClient(supabaseUrl, anonKey, {
        global: { headers: { Authorization: authHeader } },
        auth: { persistSession: false, autoRefreshToken: false },
      });
      const { data: userData, error: userError } = await adminClient.auth.getUser();
      if (userError || !userData.user) return json({ error: "Admin sign-in required." }, 401);
      const { data: isAdmin, error: adminError } = await adminClient.rpc("is_admin");
      if (adminError || isAdmin !== true) return json({ error: "Admin permission required." }, 403);

      const orderId = Number(body.order_id);
      if (!Number.isSafeInteger(orderId) || orderId < 1) return json({ error: "Invalid order." }, 400);
      const { data, error } = await service.from("mall_orders")
        .select("id,order_number,customer_name,customer_email,total,delivery_charge,delivery_charge_status,payment_method")
        .eq("id", orderId).single();
      if (error || !data?.customer_email) return json({ error: "Order email address not found." }, 404);
      // Match the live schema in supabase-hadi-mall-features.sql.
      // The email is sent only after the admin RPC marks the charge for customer approval.
      if (data.delivery_charge_status !== "awaiting_customer" || data.delivery_charge == null) {
        return json({ error: "Delivery charge has not been saved for customer approval." }, 409);
      }
      order = data;
      subject = "HADI MALL — delivery charges and final total";
      heading = "Your delivery charges are ready";
      intro = "Your order is being prepared. Please review the delivery charges and final payable amount below.";
      extra = `<p><b>Delivery charges:</b> ${money(order.delivery_charge)}</p><p><b>Final payable amount (COD):</b> <strong>${money(Number(order.total) + Number(order.delivery_charge ?? 0))}</strong></p><p>Please contact HADI MALL if you have a question about the amount.</p>`;
    } else {
      return json({ error: "Unknown email type." }, 400);
    }

    const itemRows = (order.mall_order_items ?? []).map((item: any) =>
      `<tr><td style="padding:8px;border-bottom:1px solid #e5e7eb">${escapeHtml(item.product_name)} × ${Number(item.quantity)}</td><td style="padding:8px;text-align:right;border-bottom:1px solid #e5e7eb">${money(Number(item.unit_price) * Number(item.quantity))}</td></tr>`
    ).join("");
    const itemsHtml = itemRows
      ? `<h3>Order items</h3><table style="width:100%;border-collapse:collapse">${itemRows}</table>`
      : "";
    const subtotalHtml = body.type === "order_confirmation"
      ? `<p><b>Subtotal:</b> ${money(order.total)}</p>`
      : `<p><b>Subtotal:</b> ${money(order.total)}</p>`;

    const html = `<div style="font-family:Arial,sans-serif;max-width:620px;margin:auto;color:#172033;line-height:1.6"><h2 style="color:#075ecb">HADI MALL</h2><h2>${heading}</h2><p>Hello ${escapeHtml(order.customer_name)},</p><p>${intro}</p><p><b>Order number:</b> ${escapeHtml(order.order_number)}</p>${itemsHtml}${subtotalHtml}${extra}<p>Payment method: Cash on Delivery (COD)</p><p><a href="https://aaryanmustafa180-debug.github.io/HADI-MALL/" style="color:#075ecb">Visit HADI MALL</a></p><p>Thank you,<br>HADI MALL Team</p></div>`;
    const response = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${resendKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        from,
        to: [order.customer_email],
        subject,
        html,
        text: `${heading}\nOrder number: ${order.order_number}\nSubtotal: ${money(order.total)}\n${body.type === "delivery_update" ? "Delivery charges: " + money(order.delivery_charge) + "\nFinal COD total: " + money(Number(order.total) + Number(order.delivery_charge ?? 0)) : "Tracking ID: " + String(body.tracking_token)}\nHADI MALL`,
      }),
    });
    const result = await response.json().catch(() => ({}));
    if (!response.ok) return json({ error: "Email provider rejected the message.", details: result }, 502);
    return json({ success: true, email_id: result.id });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : "Unexpected email error." }, 500);
  }
});
