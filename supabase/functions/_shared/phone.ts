// Mirror of lib/core/phone.dart. Keep the two in sync.
// Stored format: +8801XXXXXXXXX (operators 013-019).

const BANGLA = "০১২৩৪৫৬৭৮৯";
const BD_MOBILE = /^\+8801[3-9]\d{8}$/;

export function normalizeBdPhone(input: unknown): string | null {
  if (typeof input !== "string") return null;
  let s = "";
  for (const ch of input.trim()) {
    const bn = BANGLA.indexOf(ch);
    if (bn >= 0) s += String(bn);
    else if (/[0-9+]/.test(ch)) s += ch;
    else if (/[\s\-().]/.test(ch)) continue;
    else return null;
  }
  if (s.startsWith("00")) s = "+" + s.slice(2);
  if (s.indexOf("+") > 0) return null;

  let digits: string;
  if (s.startsWith("+880")) digits = s.slice(4);
  else if (s.startsWith("880")) digits = s.slice(3);
  else if (s.startsWith("0")) digits = s.slice(1);
  else if (s.startsWith("+")) return null;
  else digits = s;

  const e164 = "+880" + digits;
  return BD_MOBILE.test(e164) ? e164 : null;
}

/** GoTrue stores phones without the leading '+'. */
export function authPhone(e164: string): string {
  return e164.replace(/^\+/, "");
}
