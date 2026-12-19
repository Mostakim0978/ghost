// Supabase Edge Function: send-fcm-notification
// Dispatches due/overdue reminders and payment receipts via Firebase Cloud Messaging HTTP v1.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

interface NotificationPayload {
  organization_id: string;
  user_id?: string;
  title: string;
  body: string;
  data?: Record<string, string>;
}

Deno.serve(async (req: Request) => {
  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const fcmProjectId = Deno.env.get("FCM_PROJECT_ID");
    const fcmAccessToken = Deno.env.get("FCM_ACCESS_TOKEN");

    const payload: NotificationPayload = await req.json();
    const supabase = createClient(supabaseUrl, serviceRoleKey);

    let query = supabase
      .from("devices")
      .select("id, user_id, fcm_token")
      .eq("organization_id", payload.organization_id)
      .is("revoked_at", null)
      .not("fcm_token", "is", null);

    if (payload.user_id) {
      query = query.eq("user_id", payload.user_id);
    }

    const { data: devices, error } = await query;
    if (error) throw error;

    const deliveries = [];
    for (const device of devices ?? []) {
      if (!fcmProjectId || !fcmAccessToken) {
        deliveries.push({ device_id: device.id, status: "queued_no_fcm_creds" });
        continue;
      }

      const fcmRes = await fetch(
        `https://fcm.googleapis.com/v1/projects/${fcmProjectId}/messages:send`,
        {
          method: "POST",
          headers: {
            "Authorization": `Bearer ${fcmAccessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            message: {
              token: device.fcm_token,
              notification: { title: payload.title, body: payload.body },
              data: payload.data ?? {},
            },
          }),
        },
      );
      deliveries.push({ device_id: device.id, status: fcmRes.ok ? "sent" : "failed", code: fcmRes.status });
    }

    return new Response(JSON.stringify({ count: deliveries.length, deliveries }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(
      JSON.stringify({ error: err instanceof Error ? err.message : String(err) }),
      { status: 500, headers: { "Content-Type": "application/json" } },
    );
  }
});
