import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';

/// The 30 most recent payments.
final recentPaymentsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final rows = await ref
          .watch(supabaseProvider)
          .from('payments')
          .select(
            'amount, for_month, paid_on, method, note, employees!employee_id(name, emp_code)',
          )
          .order('id', ascending: false)
          .limit(30);
      return rows;
    });

class PaymentsScreen extends ConsumerStatefulWidget {
  const PaymentsScreen({super.key, required this.me});

  /// The signed-in manager, recorded as "recorded_by".
  final Employee me;

  @override
  ConsumerState<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends ConsumerState<PaymentsScreen> {
  final _employeeCtl = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  int? _employeeId;
  String _method = 'cash';
  late DateTime _month;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final t = dhakaToday();
    _month = DateTime(t.year, t.month, 1);
    // Pre-fill the amount with the monthly fee from settings.
    ref.read(monthlyFeeProvider.future).then((fee) {
      if (mounted && _amount.text.isEmpty) {
        _amount.text = fee.toStringAsFixed(0);
      }
    });
  }

  @override
  void dispose() {
    _employeeCtl.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.trim());
    if (_employeeId == null) {
      _toast('Choose an employee');
      return;
    }
    if (amount == null || amount <= 0) {
      _toast('Enter a valid amount');
      return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(supabaseProvider).from('payments').insert({
        'employee_id': _employeeId,
        'for_month': dbDate(_month),
        'amount': amount,
        'paid_on': dbDate(dhakaToday()),
        'method': _method,
        'recorded_by': widget.me.id,
        'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      });
      ref.invalidate(recentPaymentsProvider);
      if (!mounted) return;
      setState(() {
        _employeeId = null;
        _employeeCtl.clear();
        _note.clear();
      });
      _toast('Payment recorded');
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final employees = (ref.watch(employeesProvider).value ?? const <Employee>[])
        .where((e) => e.active)
        .toList();
    final recentAsync = ref.watch(recentPaymentsProvider);
    final theme = Theme.of(context);
    final today = dhakaToday();
    final months = [
      for (var i = -2; i <= 1; i++) DateTime(today.year, today.month + i, 1),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Record a payment', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                DropdownMenu<int>(
                  controller: _employeeCtl,
                  expandedInsets: EdgeInsets.zero,
                  enableFilter: true,
                  requestFocusOnTap: true,
                  label: const Text('Employee'),
                  dropdownMenuEntries: [
                    for (final e in employees)
                      DropdownMenuEntry(
                        value: e.id,
                        label: '${e.name} (${e.empCode})',
                      ),
                  ],
                  onSelected: (v) => setState(() => _employeeId = v),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _amount,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Amount (Tk)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _method,
                        decoration: const InputDecoration(labelText: 'Method'),
                        items: const [
                          DropdownMenuItem(value: 'cash', child: Text('Cash')),
                          DropdownMenuItem(
                            value: 'bkash',
                            child: Text('bKash'),
                          ),
                          DropdownMenuItem(
                            value: 'nagad',
                            child: Text('Nagad'),
                          ),
                          DropdownMenuItem(value: 'bank', child: Text('Bank')),
                        ],
                        onChanged: (v) => setState(() => _method = v ?? 'cash'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<DateTime>(
                  initialValue: _month,
                  decoration: const InputDecoration(labelText: 'For month'),
                  items: [
                    for (final m in months)
                      DropdownMenuItem(value: m, child: Text(monthLabel(m))),
                  ],
                  onChanged: (v) => setState(() => _month = v ?? _month),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _note,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          height: 16,
                          width: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check),
                  label: const Text('Save payment'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('Recent payments', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        recentAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Text(friendlyError(e)),
          data: (rows) {
            if (rows.isEmpty) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No payments recorded yet.'),
              );
            }
            return Column(
              children: [
                for (final p in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${(p['employees'] as Map)['name']} · ${taka(p['amount'] as num)}',
                    ),
                    subtitle: Text(
                      [
                        'For ${monthLabel(DateTime.parse(p['for_month'] as String))}',
                        if (p['method'] != null) p['method'] as String,
                        'paid ${p['paid_on']}',
                        if (p['note'] != null) p['note'] as String,
                      ].join(' · '),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
