class Employee {
  const Employee({
    required this.id,
    required this.empCode,
    required this.name,
    required this.role,
    required this.active,
    this.phone,
    this.departmentId,
    this.departmentName,
    this.authUserId,
    this.leftOn,
  });

  final int id;
  final String empCode;
  final String name;
  final String role;
  final bool active;
  final String? phone;
  final int? departmentId;
  final String? departmentName;
  final String? authUserId;
  final String? leftOn;

  bool get isManager => role == 'manager';
  bool get hasLogin => authUserId != null && authUserId!.isNotEmpty;

  /// Expects a row from: select('*, departments(name)')
  factory Employee.fromMap(Map<String, dynamic> m) {
    final dept = m['departments'];
    return Employee(
      id: m['id'] as int,
      empCode: m['emp_code'] as String,
      name: m['name'] as String,
      role: m['role'] as String,
      active: m['active'] as bool,
      phone: m['phone'] as String?,
      departmentId: m['department_id'] as int?,
      departmentName: dept is Map ? dept['name'] as String? : null,
      authUserId: m['auth_user_id'] as String?,
      leftOn: m['left_on'] as String?,
    );
  }
}

class Department {
  const Department({required this.id, required this.name});

  final int id;
  final String name;

  factory Department.fromMap(Map<String, dynamic> m) =>
      Department(id: m['id'] as int, name: m['name'] as String);
}
