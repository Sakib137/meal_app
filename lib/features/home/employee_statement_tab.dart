import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/statement_calc.dart';
import '../../core/utils.dart';

class _MyStatementData {
  const _MyStatementData({
    required this.statement,
    required this.monthMeals,
    required this.allPayments,
  });

  final EmployeeMonthStatement statement;
  final List<Map<String, dynamic>> monthMeals;
  final List<Map<String, dynamic>> allPayments;
}

class EmployeeStatementTab extends ConsumerStatefulWidget {
  const EmployeeStatementTab({super.key, required this.me});

  final Employee me;

  @override
  ConsumerState<EmployeeStatementTab> createState() =>
      _EmployeeStatementTabState();
}

class _EmployeeStatementTabState extends ConsumerState<EmployeeStatementTab> {
  late DateTime _month;
  _MyStatementData? _data;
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
      final monthStart = DateTime(_month.year, _month.month, 1);
      final monthEnd = DateTime(_month.year, _month.month + 1, 0);
      final monthStartStr = dbDate(monthStart);
      final monthEndStr = dbDate(monthEnd);

      final results = await Future.wait<dynamic>([
        ref.read(monthlyFeeProvider.future),
        client
            .from('meal_records')
            .select('employee_id, meal_date, status, locked, rate_applied, comment')
            .eq('employee_id', widget.me.id)
            .lte('meal_date', monthEndStr)
            .order('meal_date'),
        client
            .from('payments')
            .select('id, employee_id, for_month, amount, paid_on, method, note')
            .eq('employee_id', widget.me.id)
            .order('paid_on', ascending: false)
            .order('id', ascending: false),
      ]);

      final fee = results[0] as double;
      final mealRows = List<Map<String, dynamic>>.from(results[1] as List);
      final paymentRows = List<Map<String, dynamic>>.from(results[2] as List);

      final report = buildMonthlyReport(
        month: monthStart,
        monthlyFee: fee,
        employees: [widget.me],
        mealsUpToMonthEnd: mealRows.map(MealRowInput.fromMap).toList(),
        paymentsUpToMonthEnd: paymentRows.map(PaymentRowInput.fromMap).toList(),
      );

      final monthMeals = mealRows.where((m) {
        final d = m['meal_date'] as String;
        return d.compareTo(monthStartStr) >= 0 && d.compareTo(monthEndStr) <= 0;
      }).toList();

      if (!mounted) return;
      setState(() {
        _data = _MyStatementData(
          statement: report.statements.first,
          monthMeals: monthMeals,
          allPayments: paymentRows,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = _data;

    if (_loading && d == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && d == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!),
              const SizedBox(height: 8),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }
    if (d == null) return const SizedBox.shrink();

    final s = d.statement;
    final totalPaidAllTime = d.allPayments.fold<double>(
      0,
      (sum, p) => sum + (p['amount'] as num).toDouble(),
    );

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chevron_left),
                        onPressed: _loading ? null : () => _shiftMonth(-1),
                      ),
                      Expanded(
                        child: Text(
                          monthLabel(_month),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.chevron_right),
                        onPressed: _loading ? null : () => _shiftMonth(1),
                      ),
                    ],
                  ),
                  const Divider(),
                  _StatLine('Opening balance', taka(s.openingBalance)),
                  _StatLine('Payments for month', taka(s.monthPayment)),
                  _StatLine(
                    'Meals charged (${s.mealsTaken} locked)',
                    '- ${taka(s.monthCharged)}',
                  ),
                  if (s.mealsSkipped > 0)
                    _StatLine('Skipped days', '${s.mealsSkipped}'),
                  if (s.mealsHoliday > 0)
                    _StatLine('Holidays', '${s.mealsHoliday}'),
                  const Divider(),
                  _StatLine(
                    'Closing balance',
                    taka(s.closingBalance),
                    bold: true,
                    color: s.closingBalance < 0
                        ? theme.colorScheme.error
                        : theme.colorScheme.primary,
                  ),
                  _StatLine(
                    'Estimated due next month',
                    taka(s.nextDue),
                    bold: true,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Only locked taken meals are charged. Unused balance carries forward automatically.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Daily meal log (${d.monthMeals.length})',
                  style: theme.textTheme.titleMedium,
                ),
                children: [
                  if (d.monthMeals.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 12),
                      child: Text('No meal records in this month.'),
                    )
                  else
                    for (final m in d.monthMeals)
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
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Payment history (${d.allPayments.length})',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (d.allPayments.isNotEmpty)
                Chip(label: Text('Total: ${taka(totalPaidAllTime)}')),
            ],
          ),
          const SizedBox(height: 6),
          if (d.allPayments.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('No payments recorded yet.'),
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < d.allPayments.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.payments_outlined),
                      title: Text(
                        '${taka(d.allPayments[i]['amount'] as num)} · ${monthLabel(DateTime.parse(d.allPayments[i]['for_month'] as String))}',
                      ),
                      subtitle: Text(
                        [
                          if (d.allPayments[i]['method'] != null)
                            d.allPayments[i]['method'] as String,
                          'paid ${d.allPayments[i]['paid_on']}',
                          if (d.allPayments[i]['note'] != null)
                            d.allPayments[i]['note'] as String,
                        ].join(' · '),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _StatLine extends StatelessWidget {
  const _StatLine(
    this.label,
    this.value, {
    this.bold = false,
    this.color,
  });

  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = bold
        ? Theme.of(context)
            .textTheme
            .titleSmall
            ?.copyWith(fontWeight: FontWeight.w600, color: color)
        : Theme.of(context).textTheme.bodyMedium?.copyWith(color: color);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}
