import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.action,
    required this.doneAt,
    this.employeeId,
    this.mealDate,
    this.oldValue,
    this.newValue,
    this.reason,
    this.doneBy,
  });

  final int id;
  final int? employeeId;
  final String? mealDate;
  final String action;
  final String? oldValue;
  final String? newValue;
  final String? reason;
  final int? doneBy;
  final DateTime doneAt;

  factory AuditEntry.fromMap(Map<String, dynamic> m) => AuditEntry(
        id: m['id'] as int,
        employeeId: m['employee_id'] as int?,
        mealDate: m['meal_date'] as String?,
        action: m['action'] as String,
        oldValue: m['old_value'] as String?,
        newValue: m['new_value'] as String?,
        reason: m['reason'] as String?,
        doneBy: m['done_by'] as int?,
        doneAt: DateTime.parse(m['done_at'] as String),
      );
}

class AuditLogScreen extends ConsumerStatefulWidget {
  const AuditLogScreen({super.key, this.initialEmployeeId});

  final int? initialEmployeeId;

  @override
  ConsumerState<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends ConsumerState<AuditLogScreen> {
  static const _pageSize = 50;
  static const _actions = [
    'manager_edit',
    'employee_set',
    'login_created',
    'login_linked',
    'phone_changed',
    'employee_deactivated',
    'employee_activated',
    'password_reset',
  ];

  int? _employeeId;
  DateTime? _mealDate;
  String? _action;

  final List<AuditEntry> _entries = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _employeeId = widget.initialEmployeeId;
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _entries.clear();
        _hasMore = true;
      });
    } else {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }

    try {
      var q = ref.read(supabaseProvider).from('audit_log').select();
      if (_employeeId != null) q = q.eq('employee_id', _employeeId!);
      if (_mealDate != null) q = q.eq('meal_date', dbDate(_mealDate!));
      if (_action != null) q = q.eq('action', _action!);

      final from = _entries.length;
      final rows = await q
          .order('done_at', ascending: false)
          .order('id', ascending: false)
          .range(from, from + _pageSize - 1);

      final batch = rows.map(AuditEntry.fromMap).toList();
      if (!mounted) return;
      setState(() {
        _entries.addAll(batch);
        _hasMore = batch.length == _pageSize;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _pickDate() async {
    final today = dhakaToday();
    final picked = await showDatePicker(
      context: context,
      initialDate: _mealDate ?? today,
      firstDate: DateTime(today.year - 2),
      lastDate: DateTime(today.year + 2),
    );
    if (picked != null) {
      setState(() => _mealDate = picked);
      _load(reset: true);
    }
  }

  String _formatDhakaTime(DateTime utc) {
    final d = dhakaNow(utc);
    return DateFormat('d MMM yyyy, h:mm a').format(d);
  }

  @override
  Widget build(BuildContext context) {
    final employees = ref.watch(employeesProvider).value ?? const <Employee>[];
    final byId = {for (final e in employees) e.id: e};
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Audit log')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int?>(
                    initialValue: _employeeId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Employee',
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('All employees'),
                      ),
                      for (final e in employees)
                        DropdownMenuItem<int?>(
                          value: e.id,
                          child: Text('${e.name} (${e.empCode})'),
                        ),
                    ],
                    onChanged: (v) {
                      setState(() => _employeeId = v);
                      _load(reset: true);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    initialValue: _action,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      isDense: true,
                      labelText: 'Action',
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All actions'),
                      ),
                      for (final a in _actions)
                        DropdownMenuItem<String?>(value: a, child: Text(a)),
                    ],
                    onChanged: (v) {
                      setState(() => _action = v);
                      _load(reset: true);
                    },
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                ActionChip(
                  avatar: const Icon(Icons.calendar_today, size: 16),
                  label: Text(
                    _mealDate == null
                        ? 'Filter by meal date'
                        : 'Meal date: ${prettyDate(_mealDate!)}',
                  ),
                  onPressed: _pickDate,
                ),
                if (_mealDate != null) ...[
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Clear date',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      setState(() => _mealDate = null);
                      _load(reset: true);
                    },
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!),
                              const SizedBox(height: 8),
                              FilledButton(
                                onPressed: () => _load(reset: true),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _entries.isEmpty
                        ? RefreshIndicator(
                            onRefresh: () => _load(reset: true),
                            child: ListView(
                              children: const [
                                Padding(
                                  padding: EdgeInsets.all(32),
                                  child: Center(child: Text('No audit entries found.')),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: () => _load(reset: true),
                            child: ListView.separated(
                              itemCount: _entries.length + (_hasMore ? 1 : 0),
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (context, i) {
                                if (i == _entries.length) {
                                  return Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Center(
                                      child: OutlinedButton(
                                        onPressed:
                                            _loadingMore ? null : () => _load(reset: false),
                                        child: _loadingMore
                                            ? const SizedBox(
                                                height: 16,
                                                width: 16,
                                                child: CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                ),
                                              )
                                            : const Text('Load more'),
                                      ),
                                    ),
                                  );
                                }
                                final e = _entries[i];
                                final target = e.employeeId == null
                                    ? null
                                    : byId[e.employeeId];
                                final actor =
                                    e.doneBy == null ? null : byId[e.doneBy];
                                final change = [
                                  if (e.oldValue != null) e.oldValue!,
                                  if (e.newValue != null) e.newValue!,
                                ].join(' → ');

                                return ListTile(
                                  title: Text(
                                    '${e.action}${target == null ? '' : ' · ${target.name} (${target.empCode})'}',
                                    style: theme.textTheme.titleSmall,
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (change.isNotEmpty) Text(change),
                                      if (e.reason != null && e.reason!.isNotEmpty)
                                        Text('Reason: ${e.reason}'),
                                      Text(
                                        [
                                          if (e.mealDate != null) 'Meal ${e.mealDate}',
                                          if (actor != null) 'By ${actor.name}',
                                          _formatDhakaTime(e.doneAt),
                                        ].join(' · '),
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: theme.colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
