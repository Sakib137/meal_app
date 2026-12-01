import 'package:supabase_flutter/supabase_flutter.dart';

/// Thrown when an Edge Function returns an error. [message] is safe to show.
class AdminApiException implements Exception {
  AdminApiException(this.message, {this.code, this.status});
  final String message;
  final String? code;
  final int? status;
  @override
  String toString() => message;
}

/// Manager-only account operations. These run in Supabase Edge Functions,
/// which hold the service key; the app only sends the signed-in user's token.
/// The server re-checks that the caller is a manager on every call.
class AdminApi {
  AdminApi(this._client);
  final SupabaseClient _client;

  Future<Map<String, dynamic>> _call(String fn, Map<String, dynamic> body) async {
    try {
      final res = await _client.functions.invoke(fn, body: body);
      final data = res.data;
      if (data is Map<String, dynamic>) return data;
      throw AdminApiException('Unexpected reply from server');
    } on FunctionException catch (e) {
      final d = e.details;
      if (d is Map && d['error'] is String) {
        throw AdminApiException(
          d['error'] as String,
          code: d['code'] as String?,
          status: e.status,
        );
      }
      if (e.status == 404) {
        throw AdminApiException('Server function "$fn" is not deployed yet', status: 404);
      }
      throw AdminApiException('Server error (${e.status})', status: e.status);
    }
  }

  /// Creates a phone+password login and the employee record.
  /// Pass [employeeId] instead of name/code to add a login to an existing row.
  Future<Map<String, dynamic>> createLogin({
    String? name,
    String? empCode,
    required String phone,
    int? departmentId,
    String? password,
    int? employeeId,
  }) =>
      _call('create-employee-login', {
        'name': ?name,
        'emp_code': ?empCode,
        'phone': phone,
        'department_id': ?departmentId,
        if (password != null && password.isNotEmpty) 'password': password,
        'employee_id': ?employeeId,
      });

  /// Up to 50 rows per call: {name, emp_code, phone, department}.
  Future<Map<String, dynamic>> bulkCreate(List<Map<String, String>> rows) =>
      _call('bulk-create-employee-logins', {'rows': rows});

  Future<Map<String, dynamic>> resetPassword(int employeeId, {String? password}) =>
      _call('reset-employee-password', {
        'employee_id': employeeId,
        if (password != null && password.isNotEmpty) 'password': password,
      });

  Future<Map<String, dynamic>> setActive(
    int employeeId,
    bool active, {
    String? leftOn,
    String? reason,
  }) =>
      _call('set-employee-active', {
        'employee_id': employeeId,
        'active': active,
        'left_on': ?leftOn,
        'reason': ?reason,
      });

  Future<Map<String, dynamic>> updatePhone(int employeeId, String phone) =>
      _call('update-employee-phone', {'employee_id': employeeId, 'phone': phone});
}
