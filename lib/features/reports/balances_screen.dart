import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_theme.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';
import '../employees/employee_detail_screen.dart';
import 'reports_screen.dart';

class BalanceRow {
  const BalanceRow({
    required this.employeeId,
    required this.code,
    required this.name,
    required this.department,
    required this.totalPaid,
    required this.mealsTaken,
    required this.totalCharged,
    required this.balance,
  });

  final int employeeId;
  final String code;
  final String name;
  final String? department;
  final double totalPaid;
  final int mealsTaken;
  final double totalCharged;
  final double balance;

  factory BalanceRow.fromMap(Map<String, dynamic> m) => BalanceRow(
        employeeId: m['employee_id'] as int,
        code: m['emp_code'] as String,
        name: m['name'] as String,
        department: m['department'] as String?,
        totalPaid: (m['total_paid'] as num).toDouble(),
        mealsTaken: (m['meals_taken'] as num).toInt(),
        totalCharged: (m['total_charged'] as num).toDouble(),
        balance: (m['balance'] as num).toDouble(),
      );
}

final balancesProvider =
    FutureProvider.autoDispose<List<BalanceRow>>((ref) async {
  final rows = await ref
      .watch(supabaseProvider)
      .from('employee_balance')
      .select()
      .order('name');
  return rows.map(BalanceRow.fromMap).toList();
});

class BalancesScreen extends ConsumerStatefulWidget {
  const BalancesScreen({super.key});

  @override
  ConsumerState<BalancesScreen> createState() => _BalancesScreenState();
}

class _BalancesScreenState extends ConsumerState<BalancesScreen> {
  String _search = '';
  String? _dept;
  bool _owingOnly = false;

  @override
  Widget build(BuildContext context) {
    final balancesAsync = ref.watch(balancesProvider);
    final fee = ref.watch(monthlyFeeProvider).value ?? 2500;
    final theme = Theme.of(context);

    return balancesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(friendlyError(e), textAlign: TextAlign.center),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => ref.invalidate(balancesProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (all) {
        final departments = <String>{
          for (final r in all)
            if (r.department != null) r.department!,
        }.toList()
          ..sort();

        final q = _search.trim().toLowerCase();
        final shown = all.where((r) {
          if (_dept != null && r.department != _dept) return false;
          if (_owingOnly && r.balance >= 0) return false;
          if (q.isNotEmpty &&
              !r.name.toLowerCase().contains(q) &&
              !r.code.toLowerCase().contains(q)) {
            return false;
          }
          return true;
        }).toList();

        final collected = shown.fold<double>(0, (s, r) => s + r.totalPaid);
        final charged = shown.fold<double>(0, (s, r) => s + r.totalCharged);
        final owed = shown
            .where((r) => r.balance < 0)
            .fold<double>(0, (s, r) => s + r.balance.abs());

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search name or code',
                      ),
                      onChanged: (v) => setState(() => _search = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String?>(
                      initialValue: _dept,
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true),
                      hint: const Text('Department'),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('All')),
                        for (final d in departments)
                          DropdownMenuItem<String?>(value: d, child: Text(d)),
                      ],
                      onChanged: (v) => setState(() => _dept = v),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: StatTile(
                      label: 'Collected',
                      value: taka(collected),
                      valueColor: AppBrand.success,
                      tint: AppBrand.successSoft,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Charged',
                      value: taka(charged),
                      valueColor: AppBrand.navy,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Owed',
                      value: taka(owed),
                      valueColor: owed > 0 ? AppBrand.danger : AppBrand.textPrimary,
                      tint: owed > 0 ? AppBrand.dangerSoft : Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    label: const Text('Owing only'),
                    selected: _owingOnly,
                    onSelected: (v) => setState(() => _owingOnly = v),
                  ),
                  ActionChip(
                    avatar: const Icon(
                      Icons.summarize_outlined,
                      size: 18,
                      color: AppBrand.navy,
                    ),
                    label: const Text('Monthly report & export'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ReportsScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(balancesProvider);
                  await ref.read(balancesProvider.future);
                },
                child: shown.isEmpty
                    ? ListView(
                        children: const [
                          Padding(
                            padding: EdgeInsets.all(32),
                            child: Center(child: Text('No matching employees.')),
                          ),
                        ],
                      )
                    : ListView.separated(
                        itemCount: shown.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final r = shown[i];
                          // Next payment = monthly fee minus any credit (never below 0).
                          final nextDue = (fee - r.balance).clamp(0, double.infinity);
                          return ListTile(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => EmployeeDetailScreen(
                                    employeeId: r.employeeId,
                                  ),
                                ),
                              );
                            },
                            title: Text(r.name),
                            subtitle: Text(
                              [
                                r.code,
                                if (r.department != null) r.department!,
                                'paid ${taka(r.totalPaid)}',
                                '${r.mealsTaken} meals',
                                'next due ${taka(nextDue)}',
                              ].join(' · '),
                            ),
                            trailing: Text(
                              taka(r.balance),
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: r.balance < 0 ? theme.colorScheme.error : null,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}
