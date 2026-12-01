// POST { employee_id, password? }
// Manager only. Sets a new password (generated if not given) for the
// employee's login and returns it once as temp_password (if generated).
import { admin, requireManager } from "../_shared/auth.ts";
import { audit } from "../_shared/audit.ts";
import { loadEmployee } from "../_shared/employee.ts";
import { HttpError, serve } from "../_shared/http.ts";
import { pickPassword } from "../_shared/password.ts";

serve(async (req, body) => {
  const caller = await requireManager(req);
  const emp = await loadEmployee(body.employee_id);
  if (!emp.auth_user_id) {
    throw new HttpError(400, `${emp.name} has no login yet. Create one first.`, "no_login");
  }
  const { password, generated } = pickPassword(body.password);

  const { error } = await admin.auth.admin.updateUserById(emp.auth_user_id, { password });
  if (error) throw new HttpError(400, `Could not reset password: ${error.message}`, "auth_error");

  await audit(caller, { employeeId: emp.id, action: "password_reset" });
  return {
    employee_id: emp.id,
    name: emp.name,
    ...(generated ? { temp_password: password } : {}),
  };
});
