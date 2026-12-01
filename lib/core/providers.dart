import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_api.dart';
import 'models.dart';

final supabaseProvider =
    Provider<SupabaseClient>((ref) => Supabase.instance.client);

final adminApiProvider =
    Provider<AdminApi>((ref) => AdminApi(ref.watch(supabaseProvider)));

/// Emits whenever someone signs in, signs out or the session refreshes.
final authStateProvider = StreamProvider<AuthState>(
  (ref) => ref.watch(supabaseProvider).auth.onAuthStateChange,
);

/// The employees-table row linked to the signed-in login (null if none).
final currentEmployeeProvider = FutureProvider<Employee?>((ref) async {
  ref.watch(authStateProvider);
  final client = ref.watch(supabaseProvider);
  final user = client.auth.currentUser;
  if (user == null) return null;

  final row = await client
      .from('employees')
      .select('*, departments(name)')
      .eq('auth_user_id', user.id)
      .maybeSingle();
  return row == null ? null : Employee.fromMap(row);
});

final departmentsProvider =
    FutureProvider.autoDispose<List<Department>>((ref) async {
  final rows =
      await ref.watch(supabaseProvider).from('departments').select().order('name');
  return rows.map(Department.fromMap).toList();
});

final employeesProvider =
    FutureProvider.autoDispose<List<Employee>>((ref) async {
  final rows = await ref
      .watch(supabaseProvider)
      .from('employees')
      .select('*, departments(name)')
      .order('name');
  return rows.map(Employee.fromMap).toList();
});

/// All key/value settings from the settings table.
final settingsMapProvider =
    FutureProvider.autoDispose<Map<String, String>>((ref) async {
  final rows = await ref.watch(supabaseProvider).from('settings').select();
  return {
    for (final r in rows) r['key'] as String: r['value'] as String,
  };
});

/// The monthly fee from the settings table (2500 by default).
final monthlyFeeProvider = FutureProvider.autoDispose<double>((ref) async {
  final map = await ref.watch(settingsMapProvider.future);
  return double.tryParse(map['monthly_fee'] ?? '') ?? 2500;
});

/// The per-meal rate from the settings table (100 by default).
final perMealRateProvider = FutureProvider.autoDispose<double>((ref) async {
  final map = await ref.watch(settingsMapProvider.future);
  return double.tryParse(map['per_meal_rate'] ?? '') ?? 100;
});
