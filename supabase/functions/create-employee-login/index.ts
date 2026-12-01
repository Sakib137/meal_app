// POST { name, emp_code, phone, department_id?, password? }
//   or { employee_id, phone, password? }  (add a login to an existing row)
// Manager only. Returns { employee_id, emp_code, name, phone, temp_password? }.
import { requireManager } from "../_shared/auth.ts";
import { createEmployeeLogin } from "../_shared/create_login.ts";
import { serve } from "../_shared/http.ts";

serve(async (req, body) => {
  const caller = await requireManager(req);
  return await createEmployeeLogin(caller, body);
});
