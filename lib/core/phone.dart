/// Bangladesh mobile number handling. The single source of truth for the app.
///
/// Stored format (E.164): +8801XXXXXXXXX, e.g. +8801712345678.
/// The same rules are mirrored in supabase/functions/_shared/phone.ts.
library;

const _banglaDigits = '০১২৩৪৫৬৭৮৯';

/// Valid operator prefixes are 013 to 019.
final _bdMobile = RegExp(r'^\+8801[3-9]\d{8}$');

/// Turns what a user types into +8801XXXXXXXXX, or returns null if it is not
/// a valid Bangladesh mobile number.
///
/// Accepts: 01712345678, 1712345678, 8801712345678, +8801712345678,
/// 008801712345678, with spaces, dashes, dots or brackets, and Bangla digits.
String? normalizeBdPhone(String? input) {
  if (input == null) return null;
  final buf = StringBuffer();
  for (final ch in input.trim().split('')) {
    final bn = _banglaDigits.indexOf(ch);
    if (bn >= 0) {
      buf.write(bn);
    } else if (RegExp(r'[0-9+]').hasMatch(ch)) {
      buf.write(ch);
    } else if (RegExp(r'[\s\-().]').hasMatch(ch)) {
      continue;
    } else {
      return null; // letters or other symbols
    }
  }
  var s = buf.toString();
  if (s.startsWith('00')) s = '+${s.substring(2)}';
  if (s.indexOf('+') > 0) return null;

  String digits;
  if (s.startsWith('+880')) {
    digits = s.substring(4);
  } else if (s.startsWith('880')) {
    digits = s.substring(3);
  } else if (s.startsWith('0')) {
    digits = s.substring(1);
  } else if (s.startsWith('+')) {
    return null; // another country code
  } else {
    digits = s;
  }
  final e164 = '+880$digits';
  return _bdMobile.hasMatch(e164) ? e164 : null;
}

bool isValidBdPhone(String? input) => normalizeBdPhone(input) != null;

/// +8801712345678 -> 01712-345678 (for display only).
String displayBdPhone(String? e164) {
  if (e164 == null || !_bdMobile.hasMatch(e164)) return e164 ?? '';
  final local = '0${e164.substring(4)}';
  return '${local.substring(0, 5)}-${local.substring(5)}';
}
