import { admin, Caller } from "./auth.ts";
import { HttpError, requireText } from "./http.ts";
import { MIN_PASSWORD } from "./password.ts";
import { authPhone, normalizeBdPhone } from "./phone.ts";
import { audit } from "./audit.ts";

export interface CreateInput {
  name?: unknown;
  emp_code?: unknown;
  phone?: unknown;
  department_id?: unknown;
  password?: unknown;
  /** Optional: create a login for an employee row that has none yet. */
  employee_id?: unknown;
}

export interface CreateResult {
  employee_id: number;
  emp_code: string;
  name: string;
  phone: string;
  linked_existing: boolean;
}

function optionalDept(v: unknown): number | null {
  if (v === undefined || v === null || v === "") return null;
  const n = typeof v === "string" ? Number(v) : v;
  if (typeof n !== "number" || !Number.isInteger(n) || n <= 0) {
    throw new HttpError(400, "department_id must be a positive integer", "invalid_input");
  }
  return n;
}

function isDuplicateAuthError(msg: string): boolean {
  return /already (been )?registered|already exists|duplicate/i.test(msg);
}

/**
 * Creates a confirmed phone+password auth user and the matching employees
 * row (or links an existing row). If the database step fails, the auth user
 * is deleted again so no orphan login is left behind.
 */
export async function createEmployeeLogin(
  caller: Caller,
  input: CreateInput,
): Promise<CreateResult> {
  const phone = normalizeBdPhone(input.phone);
  if (!phone) {
    throw new HttpError(400, "Enter a valid Bangladesh mobile number (01XXXXXXXXX)", "invalid_phone");
  }
  let optionalPassword: string | undefined;
  if (input.password !== undefined && input.password !== null && input.password !== "") {
    if (
      typeof input.password !== "string" ||
      input.password.length < MIN_PASSWORD ||
      input.password.length > 72
    ) {
      throw new HttpError(400, `Password must be ${MIN_PASSWORD} to 72 characters`, "weak_password");
    }
    optionalPassword = input.password;
  }

  // Existing employee row without a login?
  let existing: { id: number; name: string; emp_code: string; auth_user_id: string | null } | null =
    null;
  if (input.employee_id !== undefined && input.employee_id !== null) {
    const id = Number(input.employee_id);
    const { data, error } = await admin
      .from("employees")
      .select("id, name, emp_code, auth_user_id")
      .eq("id", id)
      .maybeSingle();
    if (error) throw new Error(error.message);
    if (!data) throw new HttpError(404, "Employee not found", "not_found");
    if (data.auth_user_id) {
      throw new HttpError(409, `${data.name} already has a login`, "already_linked");
    }
    existing = data;
  }

  const name = existing ? existing.name : requireText(input.name, "name", 100);
  const empCode = existing ? existing.emp_code : requireText(input.emp_code, "emp_code", 30);
  const departmentId = existing ? undefined : optionalDept(input.department_id);

  // Friendly duplicate checks (the database unique constraints are the real guard).
  const { data: phoneOwner, error: dupErr } = await admin
    .from("employees")
    .select("id, name")
    .eq("phone", phone)
    .maybeSingle();
  if (dupErr) throw new Error(dupErr.message);
  if (phoneOwner && phoneOwner.id !== existing?.id) {
    throw new HttpError(409, `Phone ${phone} already belongs to ${phoneOwner.name}`, "duplicate_phone");
  }
  if (!existing) {
    const { data: codeOwner, error } = await admin
      .from("employees")
      .select("id")
      .eq("emp_code", empCode)
      .maybeSingle();
    if (error) throw new Error(error.message);
    if (codeOwner) {
      throw new HttpError(409, `Employee code ${empCode} already exists`, "duplicate_code");
    }
  }

  // 1. Auth user (pre-approved for phone OTP login; password omitted by default).
  const { data: created, error: authErr } = await admin.auth.admin.createUser({
    phone: authPhone(phone),
    phone_confirm: true,
    ...(optionalPassword ? { password: optionalPassword } : {}),
    user_metadata: { name, emp_code: empCode },
  });
  if (authErr || !created?.user) {
    const msg = authErr?.message ?? "unknown error";
    if (isDuplicateAuthError(msg)) {
      throw new HttpError(409, `A login with phone ${phone} already exists`, "duplicate_phone");
    }
    throw new HttpError(400, `Could not create login: ${msg}`, "auth_error");
  }
  const authUserId = created.user.id;

  // 2. Employee row. Roll back the auth user on any failure.
  let employeeId: number;
  try {
    if (existing) {
      const { data, error } = await admin
        .from("employees")
        .update({ auth_user_id: authUserId, phone })
        .eq("id", existing.id)
        .is("auth_user_id", null) // guards against a concurrent link
        .select("id")
        .maybeSingle();
      if (error) throw error;
      if (!data) throw new Error("Employee was linked by someone else meanwhile");
      employeeId = data.id;
    } else {
      const { data, error } = await admin
        .from("employees")
        .insert({
          emp_code: empCode,
          name,
          phone,
          department_id: departmentId,
          role: "employee",
          active: true,
          auth_user_id: authUserId,
        })
        .select("id")
        .single();
      if (error) throw error;
      employeeId = data.id;
    }
  } catch (e) {
    const { error: delErr } = await admin.auth.admin.deleteUser(authUserId);
    if (delErr) {
      console.error(`ROLLBACK FAILED: orphan auth user ${authUserId}: ${delErr.message}`);
    }
    const msg = (e as { message?: string })?.message ?? String(e);
    const code = (e as { code?: string })?.code;
    if (code === "23505") throw new HttpError(409, `Duplicate: ${msg}`, "duplicate");
    if (code === "23503") throw new HttpError(400, "Unknown department", "invalid_department");
    throw new HttpError(500, `Could not save employee: ${msg}`, "db_error");
  }

  await audit(caller, {
    employeeId,
    action: existing ? "login_linked" : "login_created",
    newValue: { emp_code: empCode, name, phone, department_id: departmentId ?? null },
  });

  return {
    employee_id: employeeId,
    emp_code: empCode,
    name,
    phone,
    linked_existing: existing !== null,
  };
}
