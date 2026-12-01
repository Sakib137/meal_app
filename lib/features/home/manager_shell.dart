import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../admin/manager_more_screen.dart';
import '../employees/employees_screen.dart';
import '../meals/today_meals_screen.dart';
import '../payments/payments_screen.dart';
import '../reports/balances_screen.dart';

/// The manager's app: five tabs along the bottom.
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
        title: Text(_titles[_index]),
        actions: [
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(widget.me.name),
            ),
          ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(supabaseProvider).auth.signOut(),
          ),
        ],
      ),
      body: _body(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.restaurant), label: 'Meals'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Employees'),
          NavigationDestination(icon: Icon(Icons.payments), label: 'Payments'),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet),
            label: 'Balances',
          ),
          NavigationDestination(icon: Icon(Icons.tune), label: 'More'),
        ],
      ),
    );
  }
}
