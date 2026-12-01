import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';

class MyMeal {
  const MyMeal({
    required this.date,
    required this.status,
    required this.locked,
    this.comment,
  });

  final DateTime date;
  final String status;
  final bool locked;
  final String? comment;

  factory MyMeal.fromMap(Map<String, dynamic> m) => MyMeal(
        date: DateTime.parse(m['meal_date'] as String),
        status: m['status'] as String,
        locked: m['locked'] as bool,
        comment: m['comment'] as String?,
      );
}

/// Today and the next 14 days of this employee's meals.
final myMealsProvider =
    FutureProvider.autoDispose.family<List<MyMeal>, int>((ref, employeeId) async {
  final rows = await ref
      .watch(supabaseProvider)
      .from('meal_records')
      .select('meal_date, status, locked, comment')
      .eq('employee_id', employeeId)
      .gte('meal_date', dbDate(dhakaToday()))
      .order('meal_date')
      .limit(15);
  return rows.map(MyMeal.fromMap).toList();
});

/// This employee's balance (credit is positive, owed is negative).
final myBalanceProvider =
    FutureProvider.autoDispose.family<double, int>((ref, employeeId) async {
  final row = await ref
      .watch(supabaseProvider)
      .from('employee_balance')
      .select('balance')
      .eq('employee_id', employeeId)
      .maybeSingle();
  return row == null ? 0 : (row['balance'] as num).toDouble();
});

class EmployeeHome extends ConsumerStatefulWidget {
  const EmployeeHome({super.key, required this.me});

  final Employee me;

  @override
  ConsumerState<EmployeeHome> createState() => _EmployeeHomeState();
}

class _EmployeeHomeState extends ConsumerState<EmployeeHome> {
  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Calls the server function that enforces the 1 PM rule.
  Future<void> _setMeals(
    DateTime from,
    DateTime to,
    String status, {
    String? comment,
  }) async {
    try {
      final res = await ref.read(supabaseProvider).rpc('set_my_meal', params: {
        'p_from': dbDate(from),
        'p_to': dbDate(to),
        'p_status': status,
        'p_comment': comment,
      });
      final n = (res as num).toInt();
      ref.invalidate(myMealsProvider(widget.me.id));
      if (n == 0) {
        _toast('Nothing changed: those days are closed or have no meal.');
      } else {
        _toast('Updated $n day${n == 1 ? '' : 's'}');
      }
    } catch (e) {
      _toast(friendlyError(e));
    }
  }

  Future<void> _pickRange(String status) async {
    final today = dhakaToday();
    final range = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 120)),
      helpText: status == 'skipped' ? 'Select leave dates' : 'Select days to resume',
    );
    if (range == null || !mounted) return;

    final comment = await showDialog<String>(
      context: context,
      builder: (_) => const _CommentDialog(),
    );
    if (comment == null) return; // cancelled
    await _setMeals(
      range.start,
      range.end,
      status,
      comment: comment.isEmpty ? null : comment,
    );
  }

  @override
  Widget build(BuildContext context) {
    final mealsAsync = ref.watch(myMealsProvider(widget.me.id));
    final balanceAsync = ref.watch(myBalanceProvider(widget.me.id));
    final theme = Theme.of(context);
    final today = dhakaToday();

    return Scaffold(
      appBar: AppBar(
        title: const Text('My meals'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(supabaseProvider).auth.signOut(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(myMealsProvider(widget.me.id));
          ref.invalidate(myBalanceProvider(widget.me.id));
          await ref.read(myMealsProvider(widget.me.id).future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            // Welcome + balance
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Hello, ${widget.me.name}', style: theme.textTheme.titleLarge),
                    if (widget.me.departmentName != null)
                      Text(widget.me.departmentName!),
                    const SizedBox(height: 12),
                    Text('Balance', style: theme.textTheme.labelLarge),
                    balanceAsync.when(
                      loading: () => const Text('...'),
                      error: (e, _) => Text(friendlyError(e)),
                      data: (b) => Text(
                        taka(b),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: b < 0 ? theme.colorScheme.error : null,
                        ),
                      ),
                    ),
                    const Text(
                      'Positive = credit carried forward. Negative = amount you owe.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            mealsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Text(friendlyError(e)),
              data: (meals) {
                MyMeal? todayMeal;
                for (final m in meals) {
                  if (m.date == today) todayMeal = m;
                }
                final upcoming = meals.where((m) => m.date.isAfter(today)).toList();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _TodayCard(
                      meal: todayMeal,
                      onChanged: (taking) =>
                          _setMeals(today, today, taking ? 'taken' : 'skipped'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.tonalIcon(
                            icon: const Icon(Icons.event_busy),
                            label: const Text('Mark leave'),
                            onPressed: () => _pickRange('skipped'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.event_available),
                            label: const Text('Resume meals'),
                            onPressed: () => _pickRange('taken'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text('Upcoming days', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 4),
                    if (upcoming.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text('No upcoming meal days yet.'),
                      ),
                    for (final m in upcoming)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(prettyDate(m.date)),
                        subtitle: Text(
                          m.status == 'taken'
                              ? 'Taking meal'
                              : 'Leave${m.comment == null ? '' : ' · ${m.comment}'}',
                        ),
                        value: m.status == 'taken',
                        onChanged: employeeCanEdit(m.date) && !m.locked
                            ? (v) => _setMeals(m.date, m.date, v ? 'taken' : 'skipped')
                            : null,
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.meal, required this.onChanged});

  final MyMeal? meal;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = meal;

    if (m == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No meal today (holiday or weekend).',
            style: theme.textTheme.bodyLarge,
          ),
        ),
      );
    }

    final canEdit = employeeCanEdit(m.date) && !m.locked;
    final helper = m.locked
        ? 'Today is locked.'
        : canEdit
            ? 'You can change this until 1:00 PM.'
            : 'Changes closed at 1:00 PM. Ask the manager if needed.';

    return Card(
      child: SwitchListTile(
        title: Text(
          m.status == 'taken' ? 'Taking meal today' : 'Not taking meal today',
          style: theme.textTheme.titleMedium,
        ),
        subtitle: Text(helper),
        value: m.status == 'taken',
        onChanged: canEdit ? onChanged : null,
      ),
    );
  }
}

class _CommentDialog extends StatefulWidget {
  const _CommentDialog();

  @override
  State<_CommentDialog> createState() => _CommentDialogState();
}

class _CommentDialogState extends State<_CommentDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a comment?'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(labelText: 'Comment (optional)'),
        maxLines: 2,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}
