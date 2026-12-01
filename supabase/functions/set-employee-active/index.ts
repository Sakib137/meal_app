// POST { employee_id, active: boolean, left_on?: 'YYYY-MM-DD', reason? }
// Manager only.
// Deactivate: employees.active=false, left_on (default: today in Dhaka),
//             and the auth user is banned so they cannot sign in or refresh.
// Activate:   the ban is lifted, active=true, left_on=null.
import { admin, requireManager } from "../_shared/auth.ts";
import { audit } from "../_shared/audit.ts";
import { loadEmployee } from "../_shared/employee.ts";
import { dhakaToday, HttpError, serve } from "../_shared/http.ts";

const BAN_FOREVER = "876000h"; // ~100 years
const DATE = /^\d{4}-\d{2}-\d{2}$/;

serve(async (req, body) => {
  const caller = await requireManager(req);
  const emp = await loadEmployee(body.employee_id);
  if (typeof body.active !== "boolean") {
    throw new HttpError(400, "active must be true or false", "invalid_input");
  }
  const active = body.active;
  const reason = typeof body.reason === "string" ? body.reason.trim() || null : null;

  if (!active && emp.id === caller.employeeId) {
    throw new HttpError(400, "You cannot deactivate your own account", "self_lockout");
  }

  let leftOn: string | null = null;
  if (!active) {
    leftOn = typeof body.left_on === "string" && body.left_on ? body.left_on : dhakaToday();
    if (!DATE.test(leftOn) || isNaN(Date.parse(leftOn))) {
      throw new HttpError(400, "left_on must be YYYY-MM-DD", "invalid_input");
    }
  }

  if (active) {
    // Unban first so a failure leaves the person still blocked (safe side).
    if (emp.auth_user_id) {
      const { error } = await admin.auth.admin.updateUserById(emp.auth_user_id, {
        ban_duration: "none",
      });
      if (error) throw new HttpError(400, `Could not enable login: ${error.message}`, "auth_error");
    }
    const { error } = await admin
      .from("employees")
      .update({ active: true, left_on: null })
      .eq("id", emp.id);
    if (error) throw new Error(error.message);
  } else {
    // Database first: AuthGate already blocks inactive employees, so even if
    // the ban below fails the person loses access to meal data.
    const { error } = await admin
      .from("employees")
      .update({ active: false, left_on: leftOn })
      .eq("id", emp.id);
    if (error) throw new Error(error.message);
    if (emp.auth_user_id) {
      const { error: banErr } = await admin.auth.admin.updateUserById(emp.auth_user_id, {
        ban_duration: BAN_FOREVER,
      });
      if (banErr) {
        throw new HttpError(
          500,
          `Employee deactivated, but the login could not be disabled: ${banErr.message}. Try again.`,
          "auth_error",
        );
      }
    }
  }

  await audit(caller, {
    employeeId: emp.id,
    action: active ? "employee_activated" : "employee_deactivated",
    oldValue: { active: emp.active, left_on: emp.left_on },
    newValue: { active, left_on: leftOn },
    reason,
  });
  return { employee_id: emp.id, active, left_on: leftOn };
});
