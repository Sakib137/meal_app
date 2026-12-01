// POST { rows: [{ name, emp_code, phone, department }] }   (max 50 rows/call;
// the app sends a 200-row file in chunks to stay inside the function time limit)
// `department` is a department NAME (case-insensitive) or empty.
// Manager only. Each row is independent: one failure does not stop the rest.
// Returns { created, failed, results: [{ row, ok, ...result | error }] }.
import { admin, requireManager } from "../_shared/auth.ts";
import { createEmployeeLogin } from "../_shared/create_login.ts";
import { HttpError, serve } from "../_shared/http.ts";

const MAX_ROWS = 50;

serve(async (req, body) => {
  const caller = await requireManager(req);
  const rows = body.rows;
  if (!Array.isArray(rows) || rows.length === 0) {
    throw new HttpError(400, "rows must be a non-empty array", "invalid_input");
  }
  if (rows.length > MAX_ROWS) {
    throw new HttpError(400, `At most ${MAX_ROWS} rows per import`, "too_many_rows");
  }

  const { data: depts, error } = await admin.from("departments").select("id, name");
  if (error) throw new Error(error.message);
  const deptByName = new Map(
    (depts ?? []).map((d: { id: number; name: string }) => [d.name.trim().toLowerCase(), d.id]),
  );

  const results: Record<string, unknown>[] = [];
  // Sequential on purpose: keeps Auth admin API calls well under rate limits
  // and makes duplicate detection inside the same file deterministic.
  for (let i = 0; i < rows.length; i++) {
    const r = (rows[i] ?? {}) as Record<string, unknown>;
    const rowNo = i + 1;
    try {
      const deptName = typeof r.department === "string" ? r.department.trim() : "";
      let departmentId: number | null = null;
      if (deptName) {
        const id = deptByName.get(deptName.toLowerCase());
        if (id === undefined) {
          throw new HttpError(400, `Unknown department "${deptName}"`, "invalid_department");
        }
        departmentId = id;
      }
      const res = await createEmployeeLogin(caller, {
        name: r.name,
        emp_code: r.emp_code,
        phone: r.phone,
        department_id: departmentId,
      });
      results.push({ row: rowNo, ok: true, ...res });
    } catch (e) {
      const message = e instanceof HttpError ? e.message : "Internal error";
      if (!(e instanceof HttpError)) console.error(e);
      results.push({
        row: rowNo,
        ok: false,
        emp_code: typeof r.emp_code === "string" ? r.emp_code : null,
        name: typeof r.name === "string" ? r.name : null,
        error: message,
      });
    }
  }

  const created = results.filter((r) => r.ok).length;
  return { created, failed: results.length - created, results };
});
