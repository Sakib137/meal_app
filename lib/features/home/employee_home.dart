import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../core/app_theme.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';
import '../auth/sign_out_helper.dart';
import 'employee_statement_tab.dart';

class MyMeal {
  const MyMeal({
    required this.date,
    required this.status,
    required this.locked,
    this.rateApplied,
    this.comment,
  });

  final DateTime date;
  final String status; // 'taken' | 'skipped' | 'holiday'
  final bool locked;
  final double? rateApplied;
  final String? comment;

  factory MyMeal.fromMap(Map<String, dynamic> m) => MyMeal(
        date: DateTime.parse(m['meal_date'] as String),
        status: m['status'] as String,
        locked: m['locked'] as bool,
        rateApplied: m['rate_applied'] == null
            ? null
            : (m['rate_applied'] as num).toDouble(),
        comment: m['comment'] as String?,
      );
}

/// Fetches this employee's meals for one calendar month (keyed by employeeId + YYYY-MM).
final myMonthMealsProvider = FutureProvider.autoDispose
    .family<List<MyMeal>, ({int employeeId, int year, int month})>((ref, args) async {
  final start = DateTime(args.year, args.month, 1);
  final end = DateTime(args.year, args.month + 1, 0);
  final rows = await ref
      .watch(supabaseProvider)
      .from('meal_records')
      .select('meal_date, status, locked, rate_applied, comment')
      .eq('employee_id', args.employeeId)
      .gte('meal_date', dbDate(start))
      .lte('meal_date', dbDate(end))
      .order('meal_date');
  return rows.map(MyMeal.fromMap).toList();
});

/// This employee's current overall balance (credit is positive, owed is negative).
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
  int _tabIndex = 0;
  late DateTime _focusedDay;
  DateTime? _selectedDay;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _focusedDay = dhakaToday();
    _selectedDay = _focusedDay;
  }

  ({int employeeId, int year, int month}) get _monthKey => (
        employeeId: widget.me.id,
        year: _focusedDay.year,
        month: _focusedDay.month,
      );

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Calls the server function that enforces the 11:00 AM Dhaka rule.
  Future<void> _setMeals(
    DateTime from,
    DateTime to,
    String status, {
    String? comment,
  }) async {
    setState(() => _saving = true);
    try {
      final res = await ref.read(supabaseProvider).rpc('set_my_meal', params: {
        'p_from': dbDate(from),
        'p_to': dbDate(to),
        'p_status': status,
        'p_comment': comment,
      });
      final n = (res as num).toInt();
      ref.invalidate(myMonthMealsProvider);
      ref.invalidate(myBalanceProvider(widget.me.id));
      if (n == 0) {
        _toast('Nothing changed: those days are closed, locked, or have no meal.');
      } else {
        _toast(
          status == 'skipped'
              ? 'Marked leave for $n day${n == 1 ? '' : 's'}'
              : 'Marked taking meal for $n day${n == 1 ? '' : 's'}',
        );
      }
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickRange(String status, {DateTime? initialStart}) async {
    final today = dhakaToday();
    final first = employeeCanEdit(today)
        ? today
        : today.add(const Duration(days: 1));
    final last = today.add(const Duration(days: 120));
    final start = (initialStart != null && !initialStart.isBefore(first))
        ? initialStart
        : first;

    final range = await showDateRangePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDateRange: DateTimeRange(
        start: start,
        end: start.isBefore(last) ? start : last,
      ),
      helpText: status == 'skipped'
          ? 'Select leave dates'
          : 'Select days to resume meals',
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

  Future<void> _onDayTap(DateTime rawDay, Map<String, MyMeal> byDate) async {
    final day = DateTime(rawDay.year, rawDay.month, rawDay.day);
    setState(() => _selectedDay = day);
    if (_saving) return;

    final meal = byDate[dbDate(day)];
    final today = dhakaToday();

    if (meal == null) {
      _toast('No meal scheduled on ${prettyDate(day)} (weekend/holiday or not generated yet).');
      return;
    }
    if (meal.status == 'holiday') {
      _toast('${prettyDate(day)} is a company holiday (Tk 0).');
      return;
    }
    if (meal.locked) {
      _toast(
        '${prettyDate(day)} is locked (${meal.status}, ${taka(meal.rateApplied ?? 0)}).',
      );
      return;
    }
    if (!employeeCanEdit(day)) {
      _toast(
        day == today
            ? 'Changes closed at 11:00 AM. Contact the manager if needed.'
            : 'Past days cannot be changed.',
      );
      return;
    }

    final nextStatus = meal.status == 'taken' ? 'skipped' : 'taken';
    await _setMeals(day, day, nextStatus);
  }

  Future<void> _onDayLongPress(DateTime rawDay) async {
    if (_saving) return;
    final day = DateTime(rawDay.year, rawDay.month, rawDay.day);
    final today = dhakaToday();
    if (day.isBefore(today) || (day == today && !employeeCanEdit(day))) {
      _toast(
        day == today
            ? 'Changes closed at 11:00 AM.'
            : 'Select today (before 11:00 AM) or a future date for leave.',
      );
      return;
    }
    await _pickRange('skipped', initialStart: day);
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
                Text(_tabIndex == 0 ? 'My Meals' : 'Statement'),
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
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () => confirmAndSignOut(context, ref),
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: _tabIndex == 0
          ? _buildMealsTab(context)
          : EmployeeStatementTab(me: widget.me),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.calendar_month),
            label: 'Meals',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long),
            label: 'Statement',
          ),
        ],
      ),
    );
  }

  Widget _buildMealsTab(BuildContext context) {
    final mealsAsync = ref.watch(myMonthMealsProvider(_monthKey));
    final balanceAsync = ref.watch(myBalanceProvider(widget.me.id));
    final fee = ref.watch(monthlyFeeProvider).value ?? 2500;
    final theme = Theme.of(context);
    final today = dhakaToday();
    final todayKey = (
      employeeId: widget.me.id,
      year: today.year,
      month: today.month,
    );
    final todayMonthMeals = ref.watch(myMonthMealsProvider(todayKey)).value;

    MyMeal? todayMeal;
    if (todayMonthMeals != null) {
      for (final m in todayMonthMeals) {
        if (m.date == today) todayMeal = m;
      }
    }

    return Column(
      children: [
        if (_saving) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(myMonthMealsProvider);
              ref.invalidate(myBalanceProvider(widget.me.id));
              await ref.read(myMonthMealsProvider(_monthKey).future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(14),
              children: [
                // Executive M&J Group balance hero card
                Container(
                  decoration: BoxDecoration(
                    gradient: AppBrand.heroGradient,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: AppBrand.navy.withValues(alpha: 0.18),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.me.name,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    widget.me.empCode,
                                    if (widget.me.departmentName != null)
                                      widget.me.departmentName!,
                                  ].join(' · '),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.75),
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: AppBrand.bronze.withValues(alpha: 0.55),
                              ),
                            ),
                            child: const Text(
                              'M&J Meal',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'CURRENT BALANCE',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      balanceAsync.when(
                        loading: () => const Text(
                          '...',
                          style: TextStyle(color: Colors.white, fontSize: 26),
                        ),
                        error: (e, _) => Text(
                          friendlyError(e),
                          style: const TextStyle(color: Colors.white),
                        ),
                        data: (b) {
                          final nextDue = (fee - b).clamp(0.0, double.infinity);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                taka(b),
                                style: TextStyle(
                                  color: b < 0
                                      ? const Color(0xFFFCA5A5)
                                      : Colors.white,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                b < 0
                                    ? 'Amount owed · Est. next due ${taka(nextDue)}'
                                    : 'Credit carried forward · Est. next due ${taka(nextDue)}',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.82),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Today's quick toggle + 1:00 PM cutoff notice
                _TodayCard(
                  meal: todayMeal,
                  saving: _saving,
                  onChanged: (taking) =>
                      _setMeals(today, today, taking ? 'taken' : 'skipped'),
                ),
                const SizedBox(height: 10),

                // Range leave / resume buttons
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        icon: const Icon(Icons.event_busy),
                        label: const Text('Mark leave'),
                        onPressed: _saving ? null : () => _pickRange('skipped'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.event_available),
                        label: const Text('Resume meals'),
                        onPressed: _saving ? null : () => _pickRange('taken'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Month calendar
                mealsAsync.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (e, _) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(friendlyError(e)),
                          const SizedBox(height: 8),
                          FilledButton(
                            onPressed: () =>
                                ref.invalidate(myMonthMealsProvider(_monthKey)),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  data: (meals) {
                    final byDate = {
                      for (final m in meals) dbDate(m.date): m,
                    };
                    final selectedMeal = _selectedDay == null
                        ? null
                        : byDate[dbDate(_selectedDay!)];

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
                            child: Column(
                              children: [
                                TableCalendar<MyMeal>(
                                  firstDay: DateTime(today.year - 1, 1, 1),
                                  lastDay: DateTime(today.year + 1, 12, 31),
                                  focusedDay: _focusedDay,
                                  currentDay: today,
                                  weekendDays: const [
                                    DateTime.friday,
                                    DateTime.saturday,
                                  ],
                                  startingDayOfWeek: StartingDayOfWeek.sunday,
                                  headerStyle: const HeaderStyle(
                                    formatButtonVisible: false,
                                    titleCentered: true,
                                  ),
                                  selectedDayPredicate: (d) =>
                                      _selectedDay != null &&
                                      isSameDay(_selectedDay, d),
                                  onPageChanged: (d) =>
                                      setState(() => _focusedDay = d),
                                  onDaySelected: (selected, focused) {
                                    setState(() => _focusedDay = focused);
                                    _onDayTap(selected, byDate);
                                  },
                                  onDayLongPressed: (selected, focused) {
                                    setState(() => _focusedDay = focused);
                                    _onDayLongPress(selected);
                                  },
                                  calendarBuilders: CalendarBuilders(
                                    defaultBuilder: (ctx, day, _) => _DayCell(
                                      day: day,
                                      meal: byDate[dbDate(day)],
                                      isToday: false,
                                      isSelected: false,
                                    ),
                                    todayBuilder: (ctx, day, _) => _DayCell(
                                      day: day,
                                      meal: byDate[dbDate(day)],
                                      isToday: true,
                                      isSelected: false,
                                    ),
                                    selectedBuilder: (ctx, day, _) => _DayCell(
                                      day: day,
                                      meal: byDate[dbDate(day)],
                                      isToday: isSameDay(day, today),
                                      isSelected: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const _CalendarLegend(),
                                const SizedBox(height: 4),
                                Text(
                                  'Tap a day to toggle · Long-press a date for leave range',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (_selectedDay != null && selectedMeal != null) ...[
                          const SizedBox(height: 8),
                          _SelectedDayInfo(meal: selectedMeal),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.meal,
    required this.isToday,
    required this.isSelected,
  });

  final DateTime day;
  final MyMeal? meal;
  final bool isToday;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isWeekend =
        day.weekday == DateTime.friday || day.weekday == DateTime.saturday;

    Color? bg;
    Color fg = isWeekend
        ? theme.colorScheme.onSurfaceVariant
        : theme.colorScheme.onSurface;

    if (meal != null) {
      switch (meal!.status) {
        case 'taken':
          bg = meal!.locked
              ? Colors.green.withValues(alpha: 0.25)
              : Colors.green.withValues(alpha: 0.16);
          fg = Colors.green.shade900;
        case 'skipped':
          bg = Colors.orange.withValues(alpha: 0.22);
          fg = Colors.orange.shade900;
        case 'holiday':
          bg = Colors.blueGrey.withValues(alpha: 0.2);
          fg = Colors.blueGrey.shade800;
      }
    }

    return Container(
      margin: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: isSelected
            ? Border.all(color: theme.colorScheme.primary, width: 2)
            : isToday
                ? Border.all(color: theme.colorScheme.outline, width: 1.2)
                : null,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Text(
            '${day.day}',
            style: TextStyle(
              color: fg,
              fontWeight: isToday || isSelected ? FontWeight.bold : null,
            ),
          ),
          if (meal?.locked == true)
            Positioned(
              right: 2,
              bottom: 2,
              child: Icon(Icons.lock, size: 10, color: fg.withValues(alpha: 0.7)),
            ),
        ],
      ),
    );
  }
}

class _CalendarLegend extends StatelessWidget {
  const _CalendarLegend();

  Widget _dot(Color color, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      alignment: WrapAlignment.center,
      children: [
        _dot(Colors.green.withValues(alpha: 0.35), 'Taken'),
        _dot(Colors.orange.withValues(alpha: 0.35), 'Skipped'),
        _dot(Colors.blueGrey.withValues(alpha: 0.3), 'Holiday'),
        const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock, size: 12),
            SizedBox(width: 3),
            Text('Locked', style: TextStyle(fontSize: 12)),
          ],
        ),
      ],
    );
  }
}

class _SelectedDayInfo extends StatelessWidget {
  const _SelectedDayInfo({required this.meal});

  final MyMeal meal;

  @override
  Widget build(BuildContext context) {
    final canEdit =
        employeeCanEdit(meal.date) && !meal.locked && meal.status != 'holiday';
    final statusText = switch (meal.status) {
      'taken' => 'Taking meal',
      'skipped' => 'Skipped (leave)',
      _ => 'Company holiday (Tk 0)',
    };
    final note = meal.locked
        ? 'Locked · Charged ${taka(meal.rateApplied ?? 0)}'
        : canEdit
            ? 'Editable · tap calendar date to toggle'
            : (meal.date == dhakaToday()
                ? 'Changes closed at 11:00 AM'
                : 'Read-only');

    return Card(
      child: ListTile(
        dense: true,
        title: Text('${prettyDate(meal.date)} · $statusText'),
        subtitle: Text(
          [
            note,
            if (meal.comment != null && meal.comment!.isNotEmpty) meal.comment!,
          ].join(' · '),
        ),
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({
    required this.meal,
    required this.saving,
    required this.onChanged,
  });

  final MyMeal? meal;
  final bool saving;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = meal;

    if (m == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            'No meal today (holiday or weekend).',
            style: theme.textTheme.bodyLarge,
          ),
        ),
      );
    }

    if (m.status == 'holiday') {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.celebration_outlined),
          title: const Text('Today is a holiday'),
          subtitle: Text(m.comment ?? 'No meal charge (Tk 0).'),
        ),
      );
    }

    final canEdit = employeeCanEdit(m.date) && !m.locked;
    final helper = m.locked
        ? 'Today is locked (${taka(m.rateApplied ?? 0)}).'
        : canEdit
            ? 'You can change this until 11:00 AM (Dhaka).'
            : 'Changes closed at 11:00 AM. Contact the manager if needed.';

    return Card(
      child: SwitchListTile(
        title: Text(
          m.status == 'taken' ? 'Taking meal today' : 'Not taking meal today',
          style: theme.textTheme.titleMedium,
        ),
        subtitle: Text(
          helper,
          style: !canEdit && !m.locked
              ? TextStyle(color: theme.colorScheme.error)
              : null,
        ),
        value: m.status == 'taken',
        onChanged: (canEdit && !saving) ? onChanged : null,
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
