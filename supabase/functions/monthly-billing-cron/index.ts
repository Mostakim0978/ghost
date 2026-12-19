// Supabase Edge Function: monthly-billing-cron
// Scheduled via pg_cron or Supabase Scheduled Functions at 00:05 Asia/Dhaka on the 1st of each month.
// Uses SUPABASE_SERVICE_ROLE_KEY strictly on the server (never shipped in mobile app).

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";

Deno.serve(async (req: Request) => {
  try {
    const authHeader = req.headers.get("Authorization");
    const expectedSecret = Deno.env.get("CRON_WEBHOOK_SECRET");
    if (expectedSecret && authHeader !== `Bearer ${expectedSecret}`) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { "Content-Type": "application/json" },
      });
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(supabaseUrl, serviceRoleKey);

    // Evaluate current year/month in Asia/Dhaka (UTC+6)
    const nowUtc = new Date();
    const dhakaMs = nowUtc.getTime() + 6 * 60 * 60 * 1000;
    const dhakaDate = new Date(dhakaMs);
    const body = req.method === "POST" ? await req.json().catch(() => ({})) : {};
    const year = Number(body.year ?? dhakaDate.getUTCFullYear());
    const month = Number(body.month ?? dhakaDate.getUTCMonth() + 1);

    const { data: orgs, error: orgError } = await supabase
      .from("organizations")
      .select("id, name")
      .eq("is_active", true)
      .is("deleted_at", null);

    if (orgError) throw orgError;

    const results = [];
    for (const org of orgs ?? []) {
      const { data, error } = await supabase.rpc("generate_monthly_invoices", {
        p_org_id: org.id,
        p_year: year,
        p_month: month,
      });
      results.push({
        organization_id: org.id,
        organization_name: org.name,
        result: data,
        error: error?.message ?? null,
      });
    }

    return new Response(
      JSON.stringify({ timezone: "Asia/Dhaka", year, month, results }),
      { status: 200, headers: { "Content-Type": "application/json" } },
    );
  } catch (err) {
    return new Response(
      JSON.stringify({ error: err instanceof Error ? err.message : String(err) }),
      { status: 500, headers: { "Content-Type": "application/json" } },
    );
  }
});
