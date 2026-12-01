import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';
import '../reports/balances_screen.dart';
import 'payments_screen.dart';

class BulkPaymentsScreen extends ConsumerStatefulWidget {
  const BulkPaymentsScreen({super.key, required this.me});

  final Employee me;

  @override
  ConsumerState<BulkPaymentsScreen> createState() => _BulkPaymentsScreenState();
}

class _BulkPaymentsScreenState extends ConsumerState<BulkPaymentsScreen> {
  late DateTime _month;
  String _method = 'cash';
  String _search = '';
  int? _deptId;
  bool _loadingPaid = false;
  bool _saving = false;

  /// Employee IDs ticked as paid.
  final Set<int> _selected = {};

  /// Per-employee editable amount controllers (pre-filled with monthly_fee).
  final Map<int, TextEditingController> _amountCtls = {};

  /// Amount already recorded for [_month] per employee (to prevent duplicates).
  Map<int, double> _alreadyPaid = const {};

  @override
  void initState() {
    super.initState();
    final t = dhakaToday();
    _month = DateTime(t.year, t.month, 1);
    _loadAlreadyPaid();
  }

  @override
  void dispose() {
    for (final c in _amountCtls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctlFor(int employeeId, double defaultFee) {
    return _amountCtls.putIfAbsent(
      employeeId,
      () => TextEditingController(text: defaultFee.toStringAsFixed(0)),
    );
  }

  Future<void> _loadAlreadyPaid() async {
    setState(() => _loadingPaid = true);
    try {
      final rows = await ref
          .read(supabaseProvider)
          .from('payments')
          .select('employee_id, amount')
          .eq('for_month', dbDate(_month));
      final map = <int, double>{};
      for (final r in rows) {
        final id = r['employee_id'] as int;
        map[id] = (map[id] ?? 0) + (r['amount'] as num).toDouble();
      }
      if (!mounted) return;
      setState(() {
        _alreadyPaid = map;
        _selected.clear();
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => _loadingPaid = false);
    }
  }

  Future<void> _saveSelected(double defaultFee) async {
    if (_selected.isEmpty) return;
    final todayStr = dbDate(dhakaToday());
    final monthStr = dbDate(_month);
    final payload = <Map<String, dynamic>>[];

    for (final empId in _selected) {
      final text = _ctlFor(empId, defaultFee).text.trim();
      final amt = double.tryParse(text);
      if (amt == null || amt <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Every ticked employee must have a valid positive amount.'),
          ),
        );
        return;
      }
      payload.add({
        'employee_id': empId,
        'for_month': monthStr,
        'amount': amt,
        'paid_on': todayStr,
        'method': _method,
        'recorded_by': widget.me.id,
        'note': 'Bulk entry (${monthLabel(_month)})',
      });
    }

    setState(() => _saving = true);
    try {
      await ref.read(supabaseProvider).from('payments').insert(payload);
      ref.invalidate(recentPaymentsProvider);
      ref.invalidate(balancesProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Recorded ${payload.length} payment${payload.length == 1 ? '' : 's'} for ${monthLabel(_month)}.',
          ),
        ),
      );
      await _loadAlreadyPaid();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final employeesAsync = ref.watch(employeesProvider);
    final departments = ref.watch(departmentsProvider).value ?? const [];
    final fee = ref.watch(monthlyFeeProvider).value ?? 2500;
    final today = dhakaToday();
    final months = [
      for (var i = -2; i <= 1; i++) DateTime(today.year, today.month + i, 1),
    ];

    double selectedTotal = 0;
    for (final id in _selected) {
      selectedTotal +=
          double.tryParse(_ctlFor(id, fee).text.trim()) ?? 0;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Bulk monthly payments')),
      body: Column(
        children: [
          if (_loadingPaid || _saving)
            const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<DateTime>(
                    initialValue: _month,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'For month',
                    ),
                    items: [
                      for (final m in months)
                        DropdownMenuItem(value: m, child: Text(monthLabel(m))),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) {
                            if (v == null || v == _month) return;
                            setState(() => _month = v);
                            _loadAlreadyPaid();
                          },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _method,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Method',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('Cash')),
                      DropdownMenuItem(value: 'bkash', child: Text('bKash')),
                      DropdownMenuItem(value: 'nagad', child: Text('Nagad')),
                      DropdownMenuItem(value: 'bank', child: Text('Bank')),
                    ],
                    onChanged: _saving
                        ? null
                        : (v) => setState(() => _method = v ?? 'cash'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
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
                  child: DropdownButtonFormField<int?>(
                    initialValue: _deptId,
                    isExpanded: true,
                    decoration: const InputDecoration(isDense: true),
                    hint: const Text('Department'),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('All'),
                      ),
                      for (final d in departments)
                        DropdownMenuItem<int?>(
                          value: d.id,
                          child: Text(d.name),
                        ),
                    ],
                    onChanged: (v) => setState(() => _deptId = v),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: employeesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(friendlyError(e))),
              data: (all) {
                final q = _search.trim().toLowerCase();
                final shown = all.where((e) {
                  if (!e.active) return false;
                  if (_deptId != null && e.departmentId != _deptId) return false;
                  if (q.isNotEmpty &&
                      !e.name.toLowerCase().contains(q) &&
                      !e.empCode.toLowerCase().contains(q)) {
                    return false;
                  }
                  return true;
                }).toList();

                final unpaidShown =
                    shown.where((e) => !_alreadyPaid.containsKey(e.id)).toList();

                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Text(
                            '${unpaidShown.length} unpaid of ${shown.length} active',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: _saving || unpaidShown.isEmpty
                                ? null
                                : () => setState(() {
                                      for (final e in unpaidShown) {
                                        _ctlFor(e.id, fee);
                                        _selected.add(e.id);
                                      }
                                    }),
                            child: const Text('Tick all unpaid'),
                          ),
                          TextButton(
                            onPressed: _saving || _selected.isEmpty
                                ? null
                                : () => setState(_selected.clear),
                            child: const Text('Clear'),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: shown.isEmpty
                          ? const Center(child: Text('No matching active employees.'))
                          : ListView.separated(
                              itemCount: shown.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, i) {
                                final e = shown[i];
                                final paid = _alreadyPaid[e.id];
                                final checked = _selected.contains(e.id);
                                final ctl = _ctlFor(e.id, fee);

                                return ListTile(
                                  leading: Checkbox(
                                    value: checked,
                                    onChanged: _saving
                                        ? null
                                        : (v) => setState(() {
                                              if (v == true) {
                                                _selected.add(e.id);
                                              } else {
                                                _selected.remove(e.id);
                                              }
                                            }),
                                  ),
                                  title: Text(e.name),
                                  subtitle: Text(
                                    [
                                      e.empCode,
                                      if (e.departmentName != null)
                                        e.departmentName!,
                                      if (paid != null)
                                        'Already paid ${taka(paid)}',
                                    ].join(' · '),
                                    style: paid != null
                                        ? TextStyle(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                          )
                                        : null,
                                  ),
                                  trailing: SizedBox(
                                    width: 96,
                                    child: TextField(
                                      controller: ctl,
                                      enabled: !_saving,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                      textAlign: TextAlign.end,
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        prefixText: 'Tk ',
                                        contentPadding: EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 8,
                                        ),
                                      ),
                                      onChanged: (_) => setState(() {}),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                border: Border(
                  top: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_selected.length} ticked',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        Text(
                          'Total: ${taka(selectedTotal)}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: (_saving || _selected.isEmpty)
                        ? null
                        : () => _saveSelected(fee),
                    icon: const Icon(Icons.check),
                    label: Text('Record (${_selected.length})'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
