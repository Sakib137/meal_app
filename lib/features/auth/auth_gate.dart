import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/utils.dart';
import '../home/employee_home.dart';
import '../home/manager_shell.dart';
import 'login_screen.dart';
import 'message_screen.dart';

/// Decides which screen to show: login, manager app or employee app.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(supabaseProvider);
    final authAsync = ref.watch(authStateProvider);
    final session = authAsync.value?.session ?? client.auth.currentSession;

    if (session == null) return const LoginScreen();

    final employeeAsync = ref.watch(currentEmployeeProvider);
    return employeeAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => MessageScreen(
        title: 'Could not load your profile',
        message: friendlyError(e),
        onRetry: () => ref.invalidate(currentEmployeeProvider),
      ),
      data: (employee) {
        if (employee == null) {
          return const MessageScreen(
            title: 'No employee profile',
            message:
                'This login is not linked to an employee record yet. Ask the manager to link it.',
          );
        }
        if (!employee.active) {
          return const MessageScreen(
            title: 'Account inactive',
            message: 'Your meal account is no longer active. Contact the manager.',
          );
        }
        return employee.isManager
            ? ManagerShell(me: employee)
            : EmployeeHome(me: employee);
      },
    );
  }
}
