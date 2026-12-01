import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/phone.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';
import '../admin/audit_log_screen.dart';
import 'edit_employee_dialog.dart';

class _EmployeeDetailData {
  const _EmployeeDetailData({
    required this.employee,
    required this.totalPaid,
    required this.mealsTaken,
    required this.totalCharged,
    required this.balance,
    required this.monthMeals,
    required this.payments,
    required this.audits,
  });

  final Employee employee;
  final double totalPaid;
  final int mealsTaken;
  final double totalCharged;
  final double balance;
  final List<Map<String, dynamic>> monthMeals;
  final List<Map<String, dynamic>> payments;
  final List<AuditEntry> audits;
}

class EmployeeDetailScreen extends ConsumerStatefulWidget {
  const EmployeeDetailScreen({super.key, required this.employeeId});

  final int employeeId;

  @override
  ConsumerState<EmployeeDetailScreen> createState() =>
      _EmployeeDetailScreenState();
}

class _EmployeeDetailScreenState extends ConsumerState<EmployeeDetailScreen> {
  late DateTime _month;
  _EmployeeDetailData? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final t = dhakaToday();
    _month = DateTime(t.year, t.month, 1);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ref.read(supabaseProvider);
      final id = widget.employeeId;
      final monthStart = dbDate(_month);
      final monthEnd = dbDate(DateTime(_month.year, _month.month + 1, 0));

      final results = await Future.wait<dynamic>([
        client
            .from('employees')
            .select('*, departments(name)')
            .eq('id', id)
            .single(),
        client
            .from('employee_balance')
            .select()
            .eq('employee_id', id)
            .maybeSingle(),
        client
            .from('meal_records')
            .select('meal_date, status, rate_applied, locked, comment')
            .eq('employee_id', id)
            .gte('meal_date', monthStart)
            .lte('meal_date', monthEnd)
            .order('meal_date'),
        client
            .from('payments')
            .select('id, amount, for_month, paid_on, method, note')
            .eq('employee_id', id)
            .order('paid_on', ascending: false)
            .order('id', ascending: false),
        client
            .from('audit_log')
            .select()
            .eq('employee_id', id)
            .order('done_at', ascending: false)
            .order('id', ascending: false)
            .limit(20),
      ]);

      final emp = Employee.fromMap(results[0] as Map<String, dynamic>);
      final bal = results[1] as Map<String, dynamic>?;
      final meals = List<Map<String, dynamic>>.from(results[2] as List);
      final payments = List<Map<String, dynamic>>.from(results[3] as List);
      final audits = (results[4] as List)
          .map((e) => AuditEntry.fromMap(e as Map<String, dynamic>))
          .toList();

      if (!mounted) return;
      setState(() {
        _data = _EmployeeDetailData(
          employee: emp,
          totalPaid: bal == null ? 0 : (bal['total_paid'] as num).toDouble(),
          mealsTaken: bal == null ? 0 : (bal['meals_taken'] as num).toInt(),
          totalCharged:
              bal == null ? 0 : (bal['total_charged'] as num).toDouble(),
          balance: bal == null ? 0 : (bal['balance'] as num).toDouble(),
          monthMeals: meals,
          payments: payments,
          audits: audits,
        );
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta, 1);
    });
    _load();
  }

  Future<void> _edit() async {
    final emp = _data?.employee;
    if (emp == null) return;
    final me = ref.read(currentEmployeeProvider).value;
    final changed = await showEditEmployeeDialog(
      context,
      ref,
      emp,
      currentManagerId: me?.id,
    );
    if (changed) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final fee = ref.watch(monthlyFeeProvider).value ?? 2500;
    final employees = ref.watch(employeesProvider).value ?? const <Employee>[];
    final byId = {for (final e in employees) e.id: e};
    final theme = Theme.of(context);
    final d = _data;

    return Scaffold(
      appBar: AppBar(
        title: Text(d?.employee.name ?? 'Employee details'),
        actions: [
          if (d != null)
            IconButton(
              tooltip: 'Edit employee',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _edit,
            ),
        ],
      ),
      body: _loading && d == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && d == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 8),
                      FilledButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : d == null
                  ? const SizedBox.shrink()
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (_loading) const LinearProgressIndicator(minHeight: 2),
                          _ProfileBalanceCard(data: d, fee: fee),
                          const SizedBox(height: 16),
                          _MonthStatementCard(
                            month: _month,
                            meals: d.monthMeals,
                            payments: d.payments,
                            onPrev: () => _shiftMonth(-1),
                            onNext: () => _shiftMonth(1),
                          ),
                          const SizedBox(height: 16),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Payments (${d.payments.length})',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: 6),
                                  if (d.payments.isEmpty)
                                    const Text('No payments recorded yet.')
                                  else
                                    for (final p in d.payments)
                                      ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        title: Text(
                                          '${taka(p['amount'] as num)} · ${monthLabel(DateTime.parse(p['for_month'] as String))}',
                                        ),
                                        subtitle: Text(
                                          [
                                            if (p['method'] != null)
                                              p['method'] as String,
                                            'paid ${p['paid_on']}',
                                            if (p['note'] != null)
                                              p['note'] as String,
                                          ].join(' · '),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Edit history',
                                          style: theme.textTheme.titleMedium,
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) => AuditLogScreen(
                                                initialEmployeeId: d.employee.id,
                                              ),
                                            ),
                                          );
                                        },
                                        child: const Text('View all'),
                                      ),
                                    ],
                                  ),
                                  if (d.audits.isEmpty)
                                    const Text('No edits recorded yet.')
                                  else
                                    for (final a in d.audits)
                                      ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        title: Text(a.action),
                                        subtitle: Text(
                                          [
                                            if (a.mealDate != null)
                                              'Meal ${a.mealDate}',
                                            if (a.oldValue != null ||
                                                a.newValue != null)
                                              [
                                                if (a.oldValue != null)
                                                  a.oldValue!,
                                                if (a.newValue != null)
                                                  a.newValue!,
                                              ].join(' → '),
                                            if (a.reason != null &&
                                                a.reason!.isNotEmpty)
                                              a.reason!,
                                            if (a.doneBy != null &&
                                                byId[a.doneBy] != null)
                                              'by ${byId[a.doneBy]!.name}',
                                            DateFormat('d MMM, h:mm a')
                                                .format(dhakaNow(a.doneAt)),
                                          ].join(' · '),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
    );
  }
}

class _ProfileBalanceCard extends StatelessWidget {
  const _ProfileBalanceCard({required this.data, required this.fee});

  final _EmployeeDetailData data;
  final double fee;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = data.employee;
    final nextDue = (fee - data.balance).clamp(0, double.infinity);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(e.name, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              [
                e.empCode,
                if (e.departmentName != null) e.departmentName!,
                if (e.phone != null && e.phone!.isNotEmpty)
                  displayBdPhone(e.phone),
                e.role,
                e.active
                    ? 'active'
                    : 'inactive${e.leftOn == null ? '' : ' (left ${e.leftOn})'}',
              ].join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Balance', style: theme.textTheme.labelMedium),
                      Text(
                        taka(data.balance),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: data.balance < 0
                              ? theme.colorScheme.error
                              : null,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!e.active && data.balance > 0)
                  Chip(
                    avatar: const Icon(Icons.currency_exchange, size: 16),
                    label: Text('Refund due: ${taka(data.balance)}'),
                    backgroundColor: theme.colorScheme.tertiaryContainer,
                  )
                else
                  Chip(label: Text('Next due: ${taka(nextDue)}')),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(label: Text('Total paid: ${taka(data.totalPaid)}')),
                Chip(label: Text('Locked meals: ${data.mealsTaken}')),
                Chip(label: Text('Total charged: ${taka(data.totalCharged)}')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthStatementCard extends StatelessWidget {
  const _MonthStatementCard({
    required this.month,
    required this.meals,
    required this.payments,
    required this.onPrev,
    required this.onNext,
  });

  final DateTime month;
  final List<Map<String, dynamic>> meals;
  final List<Map<String, dynamic>> payments;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monthKey = dbDate(month);
    final takenLocked = meals
        .where((m) => m['status'] == 'taken' && m['locked'] == true)
        .length;
    final takenOpen = meals
        .where((m) => m['status'] == 'taken' && m['locked'] != true)
        .length;
    final skipped = meals.where((m) => m['status'] == 'skipped').length;
    final holiday = meals.where((m) => m['status'] == 'holiday').length;
    final charged = meals.fold<double>(
      0,
      (sum, m) =>
          sum +
          ((m['locked'] == true && m['rate_applied'] != null)
              ? (m['rate_applied'] as num).toDouble()
              : 0),
    );
    final paidForMonth = payments
        .where((p) => (p['for_month'] as String).startsWith(monthKey.substring(0, 7)))
        .fold<double>(0, (sum, p) => sum + (p['amount'] as num).toDouble());

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: onPrev,
                ),
                Expanded(
                  child: Text(
                    monthLabel(month),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: onNext,
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(label: Text('Taken (locked): $takenLocked')),
                if (takenOpen > 0) Chip(label: Text('Upcoming taken: $takenOpen')),
                Chip(label: Text('Skipped: $skipped')),
                if (holiday > 0) Chip(label: Text('Holiday: $holiday')),
                Chip(label: Text('Charged: ${taka(charged)}')),
                Chip(label: Text('Paid for month: ${taka(paidForMonth)}')),
              ],
            ),
            const SizedBox(height: 8),
            if (meals.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No meal records in this month.'),
              )
            else
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Daily meal records (${meals.length})'),
                children: [
                  for (final m in meals)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        prettyDate(DateTime.parse(m['meal_date'] as String)),
                      ),
                      subtitle: m['comment'] == null
                          ? null
                          : Text(m['comment'] as String),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            m['locked'] == true
                                ? '${m['status']} · ${taka((m['rate_applied'] as num?) ?? 0)}'
                                : m['status'] as String,
                          ),
                          if (m['locked'] == true) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.lock_outline, size: 14),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
