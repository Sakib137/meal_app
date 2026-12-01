// POST { employee_id, phone }
// Manager only. Changes the employee's mobile number in both the auth user
// (confirmed, so it works for sign-in at once) and the employees row.
// Used to give the existing email-based manager a phone login: the same
// auth user then accepts both email and phone, so nothing has to be relinked.
import { admin, requireManager } from "../_shared/auth.ts";
import { audit } from "../_shared/audit.ts";
import { loadEmployee } from "../_shared/employee.ts";
import { HttpError, serve } from "../_shared/http.ts";
import { authPhone, normalizeBdPhone } from "../_shared/phone.ts";

serve(async (req, body) => {
  const caller = await requireManager(req);
  const emp = await loadEmployee(body.employee_id);
  const phone = normalizeBdPhone(body.phone);
  if (!phone) {
    throw new HttpError(400, "Enter a valid Bangladesh mobile number (01XXXXXXXXX)", "invalid_phone");
  }
  if (phone === emp.phone) return { employee_id: emp.id, phone, changed: false };

  const { data: owner, error: dupErr } = await admin
    .from("employees")
    .select("id, name")
    .eq("phone", phone)
    .neq("id", emp.id)
    .maybeSingle();
  if (dupErr) throw new Error(dupErr.message);
  if (owner) throw new HttpError(409, `Phone already belongs to ${owner.name}`, "duplicate_phone");

  let oldAuthPhone: string | null = null;
  if (emp.auth_user_id) {
    const { data: u, error: getErr } = await admin.auth.admin.getUserById(emp.auth_user_id);
    if (getErr) throw new HttpError(400, getErr.message, "auth_error");
    oldAuthPhone = u.user?.phone || null;
    const { error } = await admin.auth.admin.updateUserById(emp.auth_user_id, {
      phone: authPhone(phone),
      phone_confirm: true,
    });
    if (error) {
      const dup = /already|registered|exists/i.test(error.message);
      throw new HttpError(dup ? 409 : 400, `Could not change login phone: ${error.message}`,
        dup ? "duplicate_phone" : "auth_error");
    }
  }

  const { error: dbErr } = await admin.from("employees").update({ phone }).eq("id", emp.id);
  if (dbErr) {
    // Put the auth phone back so login and record stay consistent.
    if (emp.auth_user_id) {
      const { error: rbErr } = await admin.auth.admin.updateUserById(emp.auth_user_id, {
        phone: oldAuthPhone ?? "",
        phone_confirm: true,
      });
      if (rbErr) console.error(`ROLLBACK FAILED for ${emp.auth_user_id}: ${rbErr.message}`);
    }
    if (dbErr.code === "23505" || dbErr.code === "23514") {
      throw new HttpError(409, `Could not save phone: ${dbErr.message}`, "db_error");
    }
    throw new Error(dbErr.message);
  }

  await audit(caller, {
    employeeId: emp.id,
    action: "phone_changed",
    oldValue: { phone: emp.phone },
    newValue: { phone },
  });
  return { employee_id: emp.id, phone, changed: true, has_login: emp.auth_user_id !== null };
});
