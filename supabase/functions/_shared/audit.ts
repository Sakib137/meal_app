import { admin, Caller } from "./auth.ts";

function asText(v: unknown): string | null {
  if (v === undefined || v === null) return null;
  return typeof v === "string" ? v : JSON.stringify(v);
}

// Verified against live public.audit_log columns:
// employee_id (int), meal_date (date), action (text), old_value (text),
// new_value (text), reason (text), done_by (int FK -> employees.id).
export async function audit(
  caller: Caller,
  e: {
    employeeId: number;
    action: string;
    oldValue?: unknown;
    newValue?: unknown;
    reason?: string | null;
  },
): Promise<void> {
  const { error } = await admin.from("audit_log").insert({
    employee_id: e.employeeId,
    action: e.action,
    old_value: asText(e.oldValue),
    new_value: asText(e.newValue),
    reason: e.reason ?? null,
    done_by: caller.employeeId,
  });
  // The account change already happened; never fail the request on this,
  // but make it visible in the function logs.
  if (error) console.error(`AUDIT WRITE FAILED (${e.action}): ${error.message}`);
}
