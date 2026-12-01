import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/statement_calc.dart';
import '../../core/utils.dart';
import '../employees/employee_detail_screen.dart';
import 'report_exporter.dart';

/// Fetches all rows of a query in 1000-row pages so large offices (200 staff x
/// 12 months) never hit PostgREST's default 1000-row cap silently.
Future<List<Map<String, dynamic>>> _fetchAllPages(
  PostgrestTransformBuilder<PostgrestList> Function(int from, int to) query,
) async {
  const pageSize = 1000;
  final out = <Map<String, dynamic>>[];
  for (var offset = 0; ; offset += pageSize) {
    final batch = await query(offset, offset + pageSize - 1);
    out.addAll(batch);
    if (batch.length < pageSize) break;
  }
  return out;
}

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  late DateTime _month;
  MonthlyReportBundle? _report;
  bool _loading = true;
  bool _exporting = false;
  String? _error;

  String _search = '';
  String? _deptFilter;
  int _balanceSegment = 0; // 0 = Owing, 1 = Credit, 2 = Refunds

  @override
  void initState() {
    super.initState();
    final t = dhakaToday();
    _month = DateTime(t.year, t.month, 1);
    _load();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ref.read(supabaseProvider);
      final monthEndStr = dbDate(DateTime(_month.year, _month.month + 1, 0));

      final results = await Future.wait<dynamic>([
        ref.read(monthlyFeeProvider.future),
        client
            .from('employees')
            .select('*, departments(name)')
            .order('name'),
        _fetchAllPages(
          (from, to) => client
              .from('meal_records')
              .select('employee_id, meal_date, status, locked, rate_applied')
              .lte('meal_date', monthEndStr)
              .order('id')
              .range(from, to),
        ),
        _fetchAllPages(
          (from, to) => client
              .from('payments')
              .select('employee_id, for_month, amount')
              .lte('for_month', monthEndStr)
              .order('id')
              .range(from, to),
        ),
      ]);

      final fee = results[0] as double;
      final employees = (results[1] as List)
          .map((m) => Employee.fromMap(m as Map<String, dynamic>))
          .toList();
      final meals = (results[2] as List<Map<String, dynamic>>)
          .map(MealRowInput.fromMap)
          .toList();
      final payments = (results[3] as List<Map<String, dynamic>>)
          .map(PaymentRowInput.fromMap)
          .toList();

      final bundle = buildMonthlyReport(
        month: _month,
        monthlyFee: fee,
        employees: employees,
        mealsUpToMonthEnd: meals,
        paymentsUpToMonthEnd: payments,
      );

      if (!mounted) return;
      setState(() => _report = bundle);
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

  Future<void> _exportPdf() async {
    final report = _report;
    if (report == null) return;
    setState(() => _exporting = true);
    try {
      await exportReportPdf(report);
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportExcel() async {
    final report = _report;
    if (report == null) return;
    setState(() => _exporting = true);
    try {
      await exportReportExcel(report);
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _openEmployee(int employeeId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EmployeeDetailScreen(employeeId: employeeId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Monthly reports'),
          actions: [
            IconButton(
              tooltip: 'Export PDF',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: (_loading || _exporting || report == null)
                  ? null
                  : _exportPdf,
            ),
            IconButton(
              tooltip: 'Export Excel',
              icon: const Icon(Icons.table_chart_outlined),
              onPressed: (_loading || _exporting || report == null)
                  ? null
                  : _exportExcel,
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Statements'),
              Tab(text: 'Departments'),
              Tab(text: 'Daily'),
              Tab(text: 'Owing & Refunds'),
            ],
          ),
        ),
        body: Column(
          children: [
            if (_loading || _exporting)
              const LinearProgressIndicator(minHeight: 2),
            Material(
              elevation: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      onPressed: _loading ? null : () => _shiftMonth(-1),
                    ),
                    Expanded(
                      child: Text(
                        monthLabel(_month),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      onPressed: _loading ? null : () => _shiftMonth(1),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _loading && report == null
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null && report == null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!),
                              const SizedBox(height: 8),
                              FilledButton(
                                onPressed: _load,
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        )
                      : report == null
                          ? const SizedBox.shrink()
                          : TabBarView(
                              children: [
                                _buildStatementsTab(report),
                                _buildDepartmentsTab(report),
                                _buildDailyTab(report),
                                _buildOwingCreditTab(report),
                              ],
                            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatementsTab(MonthlyReportBundle report) {
    final theme = Theme.of(context);
    final deptNames = [for (final d in report.departments) d.department];
    final q = _search.trim().toLowerCase();
    final rows = report.statements.where((r) {
      if (_deptFilter != null && r.department != _deptFilter) return false;
      if (q.isNotEmpty &&
          !r.name.toLowerCase().contains(q) &&
          !r.empCode.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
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
                  initialValue:
                      deptNames.contains(_deptFilter) ? _deptFilter : null,
                  isExpanded: true,
                  decoration: const InputDecoration(isDense: true),
                  hint: const Text('Department'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All'),
                    ),
                    for (final d in deptNames)
                      DropdownMenuItem<String?>(value: d, child: Text(d)),
                  ],
                  onChanged: (v) => setState(() => _deptFilter = v),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              Chip(label: Text('Paid: ${taka(report.totalPayments)}')),
              Chip(
                label: Text(
                  'Charged (${report.totalMealsTaken}): ${taka(report.totalCharged)}',
                ),
              ),
              Chip(label: Text('Next due: ${taka(report.totalNextDue)}')),
              if (report.totalRefundDue > 0)
                Chip(
                  label: Text('Refunds: ${taka(report.totalRefundDue)}'),
                  backgroundColor: theme.colorScheme.tertiaryContainer,
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: rows.isEmpty
                ? ListView(
                    children: const [
                      Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: Text('No matching statements.')),
                      ),
                    ],
                  )
                : ListView.separated(
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final r = rows[i];
                      return ListTile(
                        onTap: () => _openEmployee(r.employeeId),
                        title: Text(
                          r.active ? r.name : '${r.name} (Left)',
                        ),
                        subtitle: Text(
                          '${r.empCode} · ${r.department}\n'
                          'Open ${taka(r.openingBalance)} · Paid ${taka(r.monthPayment)} · '
                          '${r.mealsTaken} meals (${taka(r.monthCharged)})\n'
                          '${r.refundDue > 0 ? 'Refund due: ${taka(r.refundDue)}' : 'Next month due: ${taka(r.nextDue)}'}',
                        ),
                        isThreeLine: true,
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              taka(r.closingBalance),
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: r.closingBalance < 0
                                    ? theme.colorScheme.error
                                    : null,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              r.closingBalance < 0 ? 'owes' : 'closing',
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildDepartmentsTab(MonthlyReportBundle report) {
    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: report.departments.isEmpty
          ? ListView(
              children: const [
                Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: Text('No department data yet.')),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Card(
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: [
                        Text(
                          'All Departments (${report.statements.length} staff)',
                          style: theme.textTheme.titleSmall,
                        ),
                        Text('Meals: ${report.totalMealsTaken} taken, ${report.totalMealsSkipped} skipped'),
                        Text('Paid: ${taka(report.totalPayments)}'),
                        Text('Charged: ${taka(report.totalCharged)}'),
                        Text('Owing: ${taka(report.totalOwing)}'),
                        if (report.totalRefundDue > 0)
                          Text('Refunds: ${taka(report.totalRefundDue)}'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                for (final d in report.departments)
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
                                  d.department,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                              Text(
                                '${d.employeeCount} staff',
                                style: theme.textTheme.labelMedium,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Chip(label: Text('Taken: ${d.mealsTaken}')),
                              Chip(label: Text('Skipped: ${d.mealsSkipped}')),
                              Chip(label: Text('Paid: ${taka(d.totalPayment)}')),
                              Chip(label: Text('Charged: ${taka(d.totalCharged)}')),
                              Chip(label: Text('Next due: ${taka(d.totalNextDue)}')),
                              if (d.totalOwing > 0)
                                Chip(
                                  label: Text('Owing: ${taka(d.totalOwing)}'),
                                  backgroundColor:
                                      theme.colorScheme.errorContainer,
                                ),
                              if (d.totalRefundDue > 0)
                                Chip(
                                  label: Text('Refund: ${taka(d.totalRefundDue)}'),
                                  backgroundColor:
                                      theme.colorScheme.tertiaryContainer,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildDailyTab(MonthlyReportBundle report) {
    final days = report.dailyCounts;
    final totalTaken = days.fold<int>(0, (s, d) => s + d.taken);
    final totalSkipped = days.fold<int>(0, (s, d) => s + d.skipped);
    final totalHoliday = days.fold<int>(0, (s, d) => s + d.holiday);

    return RefreshIndicator(
      onRefresh: _load,
      child: days.isEmpty
          ? ListView(
              children: const [
                Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: Text('No meal records for this month.')),
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Chip(label: Text('Days: ${days.length}')),
                    Chip(label: Text('Total taken: $totalTaken')),
                    Chip(label: Text('Total skipped: $totalSkipped')),
                    if (totalHoliday > 0)
                      Chip(label: Text('Holiday rows: $totalHoliday')),
                  ],
                ),
                const SizedBox(height: 8),
                for (final d in days)
                  Card(
                    child: ListTile(
                      title: Text(prettyDate(d.date)),
                      subtitle: Text(
                        'Taken: ${d.taken} · Skipped: ${d.skipped}'
                        '${d.holiday > 0 ? ' · Holiday: ${d.holiday}' : ''}',
                      ),
                      trailing: Chip(
                        label: Text(d.allLocked ? 'Locked' : 'Open'),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildOwingCreditTab(MonthlyReportBundle report) {
    final theme = Theme.of(context);
    final list = switch (_balanceSegment) {
      0 => report.owingList,
      1 => report.creditList,
      _ => report.refundList,
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: SegmentedButton<int>(
            segments: [
              ButtonSegment(
                value: 0,
                label: Text('Owes (${report.owingList.length})'),
              ),
              ButtonSegment(
                value: 1,
                label: Text('Credit (${report.creditList.length})'),
              ),
              ButtonSegment(
                value: 2,
                label: Text('Refunds (${report.refundList.length})'),
              ),
            ],
            selected: {_balanceSegment},
            onSelectionChanged: (s) =>
                setState(() => _balanceSegment = s.first),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: list.isEmpty
                ? ListView(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(32),
                        child: Center(
                          child: Text(
                            switch (_balanceSegment) {
                              0 => 'Nobody owes money for this month.',
                              1 => 'No active employees with credit balance.',
                              _ => 'No pending mid-month leave refunds.',
                            },
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final r = list[i];
                      final amount = _balanceSegment == 2
                          ? r.refundDue
                          : r.closingBalance.abs();
                      return ListTile(
                        onTap: () => _openEmployee(r.employeeId),
                        title: Text(r.name),
                        subtitle: Text(
                          [
                            r.empCode,
                            r.department,
                            if (_balanceSegment == 0)
                              'Next month due: ${taka(r.nextDue)}',
                            if (_balanceSegment == 1)
                              'Next month due: ${taka(r.nextDue)}',
                            if (_balanceSegment == 2)
                              r.leftOn == null
                                  ? 'Inactive · refund remaining credit'
                                  : 'Left ${r.leftOn} · refund remaining credit',
                          ].join(' · '),
                        ),
                        trailing: Text(
                          taka(amount),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: _balanceSegment == 0
                                ? theme.colorScheme.error
                                : theme.colorScheme.primary,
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
  }
}
