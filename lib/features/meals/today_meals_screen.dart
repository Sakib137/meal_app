import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_theme.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';
import '../reports/balances_screen.dart';

class DayMeal {
  const DayMeal({
    required this.employeeId,
    required this.status,
    required this.locked,
    required this.comment,
    required this.name,
    required this.code,
    required this.departmentId,
    required this.departmentName,
  });

  final int employeeId;
  final String status;
  final bool locked;
  final String? comment;
  final String name;
  final String code;
  final int? departmentId;
  final String? departmentName;

  factory DayMeal.fromMap(Map<String, dynamic> m) {
    final e = m['employees'] as Map<String, dynamic>;
    final dept = e['departments'];
    return DayMeal(
      employeeId: m['employee_id'] as int,
      status: m['status'] as String,
      locked: m['locked'] as bool,
      comment: m['comment'] as String?,
      name: e['name'] as String,
      code: e['emp_code'] as String,
      departmentId: e['department_id'] as int?,
      departmentName: dept is Map ? dept['name'] as String? : null,
    );
  }
}

/// All meal rows for one date (key = 'yyyy-MM-dd').
final dayMealsProvider = FutureProvider.autoDispose.family<List<DayMeal>, String>((
  ref,
  date,
) async {
  final rows = await ref
      .watch(supabaseProvider)
      .from('meal_records')
      .select(
        'employee_id, status, locked, comment, '
        'employees!employee_id(name, emp_code, department_id, departments(name))',
      )
      .eq('meal_date', date);
  final list = rows.map(DayMeal.fromMap).toList();
  list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return list;
});

class TodayMealsScreen extends ConsumerStatefulWidget {
  const TodayMealsScreen({super.key});

  @override
  ConsumerState<TodayMealsScreen> createState() => _TodayMealsScreenState();
}

class _TodayMealsScreenState extends ConsumerState<TodayMealsScreen> {
  DateTime _date = dhakaToday();
  String _search = '';
  int? _deptId;
  bool _skippedOnly = false;

  String get _key => dbDate(_date);

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2025),
      lastDate: DateTime(2035),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _edit(DayMeal meal) async {
    final result = await showDialog<({String status, String reason})>(
      context: context,
      builder: (_) => _EditMealDialog(meal: meal, date: _date),
    );
    if (result == null || !mounted) return;

    try {
      await ref
          .read(supabaseProvider)
          .rpc(
            'manager_set_meal',
            params: {
              'p_employee': meal.employeeId,
              'p_date': _key,
              'p_status': result.status,
              'p_reason': result.reason,
            },
          );
      ref.invalidate(dayMealsProvider(_key));
      ref.invalidate(balancesProvider);
      _toast('${meal.name} updated');
    } catch (e) {
      _toast(friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final mealsAsync = ref.watch(dayMealsProvider(_key));
    final departments = ref.watch(departmentsProvider).value ?? const [];

    return Column(
      children: [
        // Date bar
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                  () => _date = _date.subtract(const Duration(days: 1)),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  icon: const Icon(Icons.calendar_today, size: 18),
                  label: Text(prettyDate(_date)),
                  onPressed: _pickDate,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () =>
                    setState(() => _date = _date.add(const Duration(days: 1))),
              ),
            ],
          ),
        ),

        // Filters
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
                      DropdownMenuItem<int?>(value: d.id, child: Text(d.name)),
                  ],
                  onChanged: (v) => setState(() => _deptId = v),
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: mealsAsync.when(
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
                      onPressed: () => ref.invalidate(dayMealsProvider(_key)),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
            data: (all) {
              if (all.isEmpty) {
                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(dayMealsProvider(_key));
                    await ref.read(dayMealsProvider(_key).future);
                  },
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [
                      Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'No meal records for this date.\n'
                          'It may be a weekend, a holiday, or not generated yet.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                );
              }

              final taken = all.where((m) => m.status == 'taken').length;
              final skipped = all.where((m) => m.status == 'skipped').length;
              final q = _search.trim().toLowerCase();
              final shown = all.where((m) {
                if (_deptId != null && m.departmentId != _deptId) return false;
                if (_skippedOnly && m.status != 'skipped') return false;
                if (q.isNotEmpty &&
                    !m.name.toLowerCase().contains(q) &&
                    !m.code.toLowerCase().contains(q)) {
                  return false;
                }
                return true;
              }).toList();

              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: StatTile(
                            label: 'Taken',
                            value: '$taken',
                            valueColor: AppBrand.success,
                            tint: AppBrand.successSoft,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: StatTile(
                            label: 'Skipped',
                            value: '$skipped',
                            valueColor: AppBrand.warning,
                            tint: AppBrand.warningSoft,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: StatTile(
                            label: 'Total',
                            value: '${all.length}',
                            valueColor: AppBrand.navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilterChip(
                        label: const Text('Skipped only'),
                        selected: _skippedOnly,
                        onSelected: (v) => setState(() => _skippedOnly = v),
                      ),
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () async {
                        ref.invalidate(dayMealsProvider(_key));
                        await ref.read(dayMealsProvider(_key).future);
                      },
                      child: shown.isEmpty
                          ? ListView(
                              children: const [
                                Padding(
                                  padding: EdgeInsets.all(32),
                                  child: Center(
                                    child: Text('No matching employees.'),
                                  ),
                                ),
                              ],
                            )
                          : ListView.separated(
                              itemCount: shown.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, i) => _MealTile(
                                meal: shown[i],
                                onTap: () => _edit(shown[i]),
                              ),
                            ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MealTile extends StatelessWidget {
  const _MealTile({required this.meal, required this.onTap});

  final DayMeal meal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (meal.status) {
      'taken' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      'skipped' => (scheme.errorContainer, scheme.onErrorContainer),
      _ => (scheme.surfaceContainerHighest, scheme.onSurface),
    };

    final details = [
      meal.code,
      if (meal.departmentName != null) meal.departmentName!,
      if (meal.comment != null && meal.comment!.isNotEmpty) '“${meal.comment}”',
    ].join(' · ');

    return ListTile(
      title: Text(meal.name),
      subtitle: Text(details),
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (meal.locked)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Icon(Icons.lock, size: 16),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              meal.status,
              style: TextStyle(color: fg, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _EditMealDialog extends StatefulWidget {
  const _EditMealDialog({required this.meal, required this.date});

  final DayMeal meal;
  final DateTime date;

  @override
  State<_EditMealDialog> createState() => _EditMealDialogState();
}

class _EditMealDialogState extends State<_EditMealDialog> {
  late String _status = widget.meal.status == 'skipped' ? 'skipped' : 'taken';
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _save() {
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'A reason is required');
      return;
    }
    Navigator.pop(context, (status: _status, reason: reason));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.meal.name),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(prettyDate(widget.date)),
            if (widget.meal.locked)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'This day is locked. The change will update the balance and be logged.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'taken', label: Text('Taken')),
                ButtonSegment(value: 'skipped', label: Text('Skipped')),
              ],
              selected: {_status},
              onSelectionChanged: (s) => setState(() => _status = s.first),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _reason,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Reason (required)',
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
