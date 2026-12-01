import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../reports/reports_screen.dart';
import 'audit_log_screen.dart';
import 'departments_screen.dart';
import 'holidays_screen.dart';
import 'settings_screen.dart';

/// Hub for M&J Group manager administration & reporting tools.
class ManagerMoreScreen extends StatelessWidget {
  const ManagerMoreScreen({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Widget _badge(IconData icon, Color bg, Color fg) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, color: fg, size: 21),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          decoration: BoxDecoration(
            gradient: AppBrand.heroGradient,
            borderRadius: BorderRadius.circular(18),
          ),
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              const MjLogoMark(size: 52, inverted: true),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'M&J GROUP',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      AppBrand.subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: _badge(
                  Icons.summarize_outlined,
                  AppBrand.navy.withValues(alpha: 0.1),
                  AppBrand.navy,
                ),
                title: const Text(
                  'Monthly reports & export',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Daily counts, statements, refunds, Excel & PDF',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, const ReportsScreen()),
              ),
              const Divider(height: 1),
              ListTile(
                leading: _badge(
                  Icons.business_outlined,
                  AppBrand.successSoft,
                  AppBrand.success,
                ),
                title: const Text(
                  'Departments',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Add, rename, and manage office departments',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, const DepartmentsScreen()),
              ),
              const Divider(height: 1),
              ListTile(
                leading: _badge(
                  Icons.event_busy_outlined,
                  AppBrand.warningSoft,
                  AppBrand.warning,
                ),
                title: const Text(
                  'Holidays',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Calendar of company holidays (rate Tk 0)',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, const HolidaysScreen()),
              ),
              const Divider(height: 1),
              ListTile(
                leading: _badge(
                  Icons.settings_outlined,
                  AppBrand.bronzeSoft,
                  AppBrand.bronze,
                ),
                title: const Text(
                  'Meal settings',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Monthly fee, meals per month, and per-meal rate',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _open(context, const SettingsScreen()),
              ),
              const Divider(height: 1),
              ListTile(
                leading: _badge(
                  Icons.history_outlined,
                  AppBrand.surfaceBg,
                  AppBrand.textPrimary,
                ),
                title: const Text(
                  'Audit log',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Read-only history of edits and account actions',
                ),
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
