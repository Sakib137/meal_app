export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export class HttpError extends Error {
  constructor(public status: number, message: string, public code = "error") {
    super(message);
  }
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

/** Wraps a handler: CORS preflight, POST only, JSON body, uniform errors. */
export function serve(
  handler: (req: Request, body: Record<string, unknown>) => Promise<unknown>,
) {
  Deno.serve(async (req) => {
    if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
    try {
      if (req.method !== "POST") throw new HttpError(405, "Use POST");
      let body: Record<string, unknown>;
      try {
        body = await req.json();
      } catch {
        throw new HttpError(400, "Body must be JSON");
      }
      if (body === null || typeof body !== "object" || Array.isArray(body)) {
        throw new HttpError(400, "Body must be a JSON object");
      }
      return json(await handler(req, body));
    } catch (e) {
      if (e instanceof HttpError) {
        return json({ error: e.message, code: e.code }, e.status);
      }
      console.error(e);
      return json({ error: "Internal error", code: "internal" }, 500);
    }
  });
}

/** Today's date in Asia/Dhaka (UTC+6, no DST) as YYYY-MM-DD. */
export function dhakaToday(): string {
  return new Date(Date.now() + 6 * 3600 * 1000).toISOString().slice(0, 10);
}

export function requireInt(v: unknown, field: string): number {
  const n = typeof v === "string" && v.trim() !== "" ? Number(v) : v;
  if (typeof n !== "number" || !Number.isInteger(n) || n <= 0) {
    throw new HttpError(400, `${field} must be a positive integer`, "invalid_input");
  }
  return n;
}

export function requireText(v: unknown, field: string, max = 100): string {
  if (typeof v !== "string" || v.trim() === "") {
    throw new HttpError(400, `${field} is required`, "invalid_input");
  }
  const t = v.trim();
  if (t.length > max) {
    throw new HttpError(400, `${field} is too long (max ${max})`, "invalid_input");
  }
  return t;
}
