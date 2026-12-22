import { createClient } from "npm:@supabase/supabase-js@2";

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const reply = (status: number, body: object) => Response.json(body, { status });
  try {
    const token = req.headers.get("Authorization");
    if (!token?.startsWith("Bearer ")) return reply(401, { error: "Sign in first" });
    const url = Deno.env.get("SUPABASE_URL")!;
    const userClient = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: token } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: { user }, error: authError } = await userClient.auth.getUser(token.slice(7));
    if (authError || !user) return reply(401, { error: "Invalid session" });
    const body = await req.json();
    const email = String(body.email ?? "").trim().toLowerCase();
    const role = String(body.role ?? "");
    const permissions = Array.isArray(body.permissions) ? body.permissions : [];
    const { data: inviteId, error: permissionError } = await userClient.rpc("prepare_invite", {
      address: email, r: role, perms: permissions,
    });
    if (permissionError) return reply(403, { error: "Invitation not permitted or invalid" });
    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { error } = await admin.auth.admin.inviteUserByEmail(email, {
      data: { trackswift_invite_id: inviteId },
    });
    if (error) return reply(409, { error: "Email could not be sent. Check SMTP or whether the account already exists." });
    return reply(200, { ok: true });
  } catch {
    return reply(400, { error: "Invalid invitation request" });
  }
});
