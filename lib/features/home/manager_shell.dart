import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_theme.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../admin/manager_more_screen.dart';
import '../employees/employees_screen.dart';
import '../meals/today_meals_screen.dart';
import '../payments/payments_screen.dart';
import '../reports/balances_screen.dart';

/// M&J Group Manager shell: five Material 3 navigation tabs.
class ManagerShell extends ConsumerStatefulWidget {
  const ManagerShell({super.key, required this.me});

  final Employee me;

  @override
  ConsumerState<ManagerShell> createState() => _ManagerShellState();
}

class _ManagerShellState extends ConsumerState<ManagerShell> {
  int _index = 0;

  static const _titles = ['Meals', 'Employees', 'Payments', 'Balances', 'More'];

  Widget _body() {
    switch (_index) {
      case 0:
        return const TodayMealsScreen();
      case 1:
        return const EmployeesScreen();
      case 2:
        return PaymentsScreen(me: widget.me);
      case 3:
        return const BalancesScreen();
      default:
        return const ManagerMoreScreen();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Row(
          children: [
            const MjLogoMark(size: 32),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_titles[_index]),
                const Text(
                  AppBrand.companyName,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppBrand.textMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: AppBrand.surfaceBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppBrand.border),
            ),
            child: Text(
              widget.me.name,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppBrand.navy,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () => ref.read(supabaseProvider).auth.signOut(),
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: _body(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.restaurant_outlined),
            selectedIcon: Icon(Icons.restaurant),
            label: 'Meals',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Employees',
          ),
          NavigationDestination(
            icon: Icon(Icons.payments_outlined),
            selectedIcon: Icon(Icons.payments),
            label: 'Payments',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet),
            label: 'Balances',
          ),
          NavigationDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view_rounded),
            label: 'More',
          ),
        ],
      ),
    );
  }
}
