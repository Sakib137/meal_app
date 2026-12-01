import 'package:flutter/material.dart';

import '../reports/reports_screen.dart';
import 'audit_log_screen.dart';
import 'departments_screen.dart';
import 'holidays_screen.dart';
import 'settings_screen.dart';

/// Hub for secondary manager screens (Departments, Holidays, Settings, Audit log).
class ManagerMoreScreen extends StatelessWidget {
  const ManagerMoreScreen({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.summarize_outlined),
                title: const Text('Monthly reports & export'),
                subtitle: const Text('Daily counts, statements, refunds, Excel & PDF'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, const ReportsScreen()),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.business_outlined),
                title: const Text('Departments'),
                subtitle: const Text('Add, rename, and manage office departments'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, const DepartmentsScreen()),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.event_busy_outlined),
                title: const Text('Holidays'),
                subtitle: const Text('Calendar of company holidays (rate Tk 0)'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, const HolidaysScreen()),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.settings_outlined),
                title: const Text('Meal settings'),
                subtitle: const Text('Monthly fee, meals per month, and per-meal rate'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, const SettingsScreen()),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.history_outlined),
                title: const Text('Audit log'),
                subtitle: const Text('Read-only history of edits and account actions'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, const AuditLogScreen()),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
