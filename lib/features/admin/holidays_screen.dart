import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../core/providers.dart';
import '../../core/utils.dart';

class Holiday {
  const Holiday({required this.date, this.note});

  final DateTime date;
  final String? note;

  factory Holiday.fromMap(Map<String, dynamic> m) => Holiday(
        date: DateTime.parse(m['holiday_date'] as String),
        note: m['note'] as String?,
      );
}

final holidaysProvider = FutureProvider.autoDispose<List<Holiday>>((ref) async {
  final rows = await ref
      .watch(supabaseProvider)
      .from('holidays')
      .select()
      .order('holiday_date');
  return rows.map(Holiday.fromMap).toList();
});

class HolidaysScreen extends ConsumerStatefulWidget {
  const HolidaysScreen({super.key});

  @override
  ConsumerState<HolidaysScreen> createState() => _HolidaysScreenState();
}

class _HolidaysScreenState extends ConsumerState<HolidaysScreen> {
  late DateTime _focused;
  DateTime? _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _focused = dhakaToday();
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _addHoliday(DateTime day) async {
    final noteCtl = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add holiday · ${prettyDate(day)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Any unlocked meals already scheduled for this date will be '
              'marked as holiday (Tk 0). Locked days are not changed.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Holiday name / note (optional)',
                hintText: 'e.g. Victory Day',
              ),
              onSubmitted: (_) => Navigator.pop(ctx, noteCtl.text.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, noteCtl.text.trim()),
            child: const Text('Add holiday'),
          ),
        ],
      ),
    );
    if (note == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(supabaseProvider).from('holidays').upsert({
        'holiday_date': dbDate(day),
        'note': note.isEmpty ? null : note,
      });
      ref.invalidate(holidaysProvider);
      _toast('Holiday added for ${prettyDate(day)}');
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeHoliday(Holiday h) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove holiday?'),
        content: Text(
          'Remove ${prettyDate(h.date)}${h.note == null ? '' : ' (${h.note})'} from holidays?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref
          .read(supabaseProvider)
          .from('holidays')
          .delete()
          .eq('holiday_date', dbDate(h.date));
      ref.invalidate(holidaysProvider);
      _toast('Holiday removed');
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final holidaysAsync = ref.watch(holidaysProvider);
    final theme = Theme.of(context);
    final today = dhakaToday();

    return Scaffold(
      appBar: AppBar(title: const Text('Holidays')),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: holidaysAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(friendlyError(e))),
              data: (holidays) {
                final byDate = <String, Holiday>{
                  for (final h in holidays) dbDate(h.date): h,
                };
                final upcoming = holidays
                    .where((h) => !h.date.isBefore(today))
                    .toList();
                final past = holidays
                    .where((h) => h.date.isBefore(today))
                    .toList()
                    .reversed
                    .toList();

                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(holidaysProvider);
                    await ref.read(holidaysProvider.future);
                  },
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: TableCalendar<Holiday>(
                            firstDay: DateTime(today.year - 1, 1, 1),
                            lastDay: DateTime(today.year + 2, 12, 31),
                            focusedDay: _focused,
                            currentDay: today,
                            weekendDays: const [DateTime.friday, DateTime.saturday],
                            startingDayOfWeek: StartingDayOfWeek.sunday,
                            headerStyle: const HeaderStyle(
                              formatButtonVisible: false,
                              titleCentered: true,
                            ),
                            selectedDayPredicate: (d) =>
                                _selected != null && isSameDay(_selected, d),
                            eventLoader: (d) {
                              final h = byDate[dbDate(d)];
                              return h == null ? const [] : [h];
                            },
                            calendarStyle: CalendarStyle(
                              markerDecoration: BoxDecoration(
                                color: theme.colorScheme.error,
                                shape: BoxShape.circle,
                              ),
                              weekendTextStyle: TextStyle(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            onPageChanged: (d) => setState(() => _focused = d),
                            onDaySelected: (selected, focused) {
                              final d = DateTime(
                                selected.year,
                                selected.month,
                                selected.day,
                              );
                              setState(() {
                                _selected = d;
                                _focused = focused;
                              });
                              if (_busy) return;
                              final existing = byDate[dbDate(d)];
                              if (existing != null) {
                                _removeHoliday(existing);
                              } else {
                                _addHoliday(d);
                              }
                            },
                          ),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: Text(
                          'Tap any date to add or remove a holiday. Fridays & Saturdays are automatic weekends.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Upcoming holidays (${upcoming.length})',
                        style: theme.textTheme.titleMedium,
                      ),
                      if (upcoming.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text('No upcoming holidays.'),
                        )
                      else
                        for (final h in upcoming)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.event_busy,
                              color: theme.colorScheme.error,
                            ),
                            title: Text(prettyDate(h.date)),
                            subtitle: h.note == null ? null : Text(h.note!),
                            trailing: IconButton(
                              tooltip: 'Remove',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: _busy ? null : () => _removeHoliday(h),
                            ),
                          ),
                      if (past.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Past holidays (${past.length})',
                          style: theme.textTheme.titleMedium,
                        ),
                        for (final h in past)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.history),
                            title: Text(prettyDate(h.date)),
                            subtitle: h.note == null ? null : Text(h.note!),
                            trailing: IconButton(
                              tooltip: 'Remove',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: _busy ? null : () => _removeHoliday(h),
                            ),
                          ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
