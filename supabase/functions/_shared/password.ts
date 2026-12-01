import { HttpError } from "./http.ts";

// No 0/O/1/l/I so it can be read out over the phone without mistakes.
const ALPHABET = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789";

/** 10 random characters from a CSPRNG, always with a letter and a digit. */
export function tempPassword(length = 10): string {
  while (true) {
    const bytes = crypto.getRandomValues(new Uint8Array(length));
    // 256 % 54 bias is negligible for a temporary password.
    const p = Array.from(bytes, (b) => ALPHABET[b % ALPHABET.length]).join("");
    if (/[a-zA-Z]/.test(p) && /\d/.test(p)) return p;
  }
}

export const MIN_PASSWORD = 8;

/** Uses the given password if valid, otherwise generates one. */
export function pickPassword(given: unknown): { password: string; generated: boolean } {
  if (given === undefined || given === null || given === "") {
    return { password: tempPassword(), generated: true };
  }
  if (typeof given !== "string" || given.length < MIN_PASSWORD || given.length > 72) {
    throw new HttpError(
      400,
      `Password must be ${MIN_PASSWORD} to 72 characters`,
      "weak_password",
    );
  }
  return { password: given, generated: false };
}
