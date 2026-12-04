import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_api.dart';

/// All meal rules run on Bangladesh time (UTC+6, no daylight saving), no
/// matter where the phone is. The returned value carries Dhaka wall-clock
/// fields (year, month, day, hour). [now] is only for tests.
DateTime dhakaNow([DateTime? now]) =>
    (now ?? DateTime.now()).toUtc().add(const Duration(hours: 6));

/// Today's date in Dhaka, with the time part set to midnight.
DateTime dhakaToday([DateTime? now]) {
  final n = dhakaNow(now);
  return DateTime(n.year, n.month, n.day);
}

/// Changes for today close at 11:00 AM Dhaka.
const employeeCutoffHour = 11;

/// 2026-11-22, the format the database expects for date columns.
String dbDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

String prettyDate(DateTime d) => DateFormat('EEE, d MMM yyyy').format(d);

String monthLabel(DateTime d) => DateFormat('MMMM yyyy').format(d);

/// Amounts are shown as "Tk 2,500" (the taka symbol is missing from some fonts).
String taka(num v) => 'Tk ${NumberFormat('#,##0.##').format(v)}';

/// Mirrors the database rule in set_my_meal(): an employee may change a meal
/// on any future date, or on today before 11:00 AM Dhaka time. The server still
/// enforces this; the app only uses it to enable or disable the switch.
bool employeeCanEdit(DateTime date, {DateTime? now}) {
  final today = dhakaToday(now);
  final d = DateTime(date.year, date.month, date.day);
  if (d.isAfter(today)) return true;
  if (d == today) return dhakaNow(now).hour < employeeCutoffHour;
  return false;
}

String friendlyError(Object e) {
  if (e is AdminApiException) return e.message;
  if (e is PostgrestException) return e.message;
  if (e is AuthException) {
    final msg = e.message.toLowerCase();
    if (msg.contains('signups not allowed') ||
        msg.contains('user not found') ||
        msg.contains('otp_disabled')) {
      return 'This mobile number is not registered yet. Ask the manager to add you first.';
    }
    if (msg.contains('token has expired') ||
        (msg.contains('invalid') && msg.contains('otp')) ||
        msg.contains('expired or is invalid')) {
      return 'Invalid or expired OTP code. Please try again.';
    }
    if (msg.contains('security purposes') || msg.contains('rate limit')) {
      return 'Too many OTP requests. Please wait a minute and try again.';
    }
    if (msg.contains('invalid login credentials')) {
      return 'Wrong credentials. Please try again.';
    }
    if (msg.contains('banned')) {
      return 'Your account is inactive. Contact the manager.';
    }
    if (msg.contains('phone') && msg.contains('disabled')) {
      return 'Mobile OTP login is not enabled in Supabase Auth settings yet.';
    }
    return e.message;
  }
  return e.toString();
}
