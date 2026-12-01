import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";
import { HttpError } from "./http.ts";

// Keys are injected by the Edge Functions runtime. They never leave the server.
// New-style keys arrive as JSON maps; legacy keys as plain strings.
function pickKey(jsonVar: string, legacyVar: string): string {
  const raw = Deno.env.get(jsonVar);
  if (raw) {
    try {
      const map = JSON.parse(raw) as Record<string, string>;
      if (map.default) return map.default;
      const first = Object.values(map)[0];
      if (first) return first;
    } catch { /* fall through */ }
  }
  const legacy = Deno.env.get(legacyVar);
  if (legacy) return legacy;
  throw new Error(`Missing ${jsonVar} / ${legacyVar}`);
}

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SECRET_KEY = pickKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
const PUBLIC_KEY = pickKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");

const noSession = { auth: { persistSession: false, autoRefreshToken: false } };

/** Bypasses RLS. Use only after requireManager() has passed. */
export const admin: SupabaseClient = createClient(SUPABASE_URL, SECRET_KEY, noSession);

export interface Caller {
  userId: string;
  employeeId: number;
  name: string;
}

/**
 * Verifies the caller's access token with Supabase Auth, then asks the
 * database (as that user) whether they are a manager via is_manager().
 * Throws 401/403 otherwise.
 */
export async function requireManager(req: Request): Promise<Caller> {
  const header = req.headers.get("Authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token || token === PUBLIC_KEY) {
    throw new HttpError(401, "Sign in first", "unauthenticated");
  }

  const { data: userData, error: userErr } = await admin.auth.getUser(token);
  if (userErr || !userData?.user) {
    throw new HttpError(401, "Session expired. Sign in again.", "unauthenticated");
  }

  const asUser = createClient(SUPABASE_URL, PUBLIC_KEY, {
    ...noSession,
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: isMgr, error: mgrErr } = await asUser.rpc("is_manager");
  if (mgrErr) throw new Error(`is_manager failed: ${mgrErr.message}`);
  if (isMgr !== true) throw new HttpError(403, "Managers only", "forbidden");

  const { data: me, error: meErr } = await admin
    .from("employees")
    .select("id, name, active")
    .eq("auth_user_id", userData.user.id)
    .maybeSingle();
  if (meErr) throw new Error(meErr.message);
  if (!me || me.active !== true) throw new HttpError(403, "Managers only", "forbidden");

  return { userId: userData.user.id, employeeId: me.id, name: me.name };
}
