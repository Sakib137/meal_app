import { admin } from "./auth.ts";
import { HttpError, requireInt } from "./http.ts";

export interface TargetEmployee {
  id: number;
  name: string;
  emp_code: string;
  phone: string | null;
  role: string;
  active: boolean;
  left_on: string | null;
  auth_user_id: string | null;
}

export async function loadEmployee(idValue: unknown): Promise<TargetEmployee> {
  const id = requireInt(idValue, "employee_id");
  const { data, error } = await admin
    .from("employees")
    .select("id, name, emp_code, phone, role, active, left_on, auth_user_id")
    .eq("id", id)
    .maybeSingle();
  if (error) throw new Error(error.message);
  if (!data) throw new HttpError(404, "Employee not found", "not_found");
  return data as TargetEmployee;
}
