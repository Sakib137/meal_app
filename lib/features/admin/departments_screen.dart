import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';

class DepartmentsScreen extends ConsumerStatefulWidget {
  const DepartmentsScreen({super.key});

  @override
  ConsumerState<DepartmentsScreen> createState() => _DepartmentsScreenState();
}

class _DepartmentsScreenState extends ConsumerState<DepartmentsScreen> {
  bool _busy = false;

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<String?> _promptName({required String title, String initial = ''}) {
    final ctl = TextEditingController(text: initial);
    String? err;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Department name'),
                onSubmitted: (_) {
                  final v = ctl.text.trim();
                  if (v.isEmpty) {
                    setLocal(() => err = 'Name is required');
                  } else {
                    Navigator.pop(ctx, v);
                  }
                },
              ),
              if (err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    err!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final v = ctl.text.trim();
                if (v.isEmpty) {
                  setLocal(() => err = 'Name is required');
                } else {
                  Navigator.pop(ctx, v);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _add() async {
    final name = await _promptName(title: 'Add department');
    if (name == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(supabaseProvider).from('departments').insert({'name': name});
      ref.invalidate(departmentsProvider);
      _toast('Added "$name"');
    } on PostgrestException catch (e) {
      _toast(e.code == '23505' ? 'Department "$name" already exists.' : e.message);
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(Department dept) async {
    final name = await _promptName(title: 'Rename department', initial: dept.name);
    if (name == null || name == dept.name || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(supabaseProvider)
          .from('departments')
          .update({'name': name})
          .eq('id', dept.id);
      ref.invalidate(departmentsProvider);
      ref.invalidate(employeesProvider);
      _toast('Renamed to "$name"');
    } on PostgrestException catch (e) {
      _toast(e.code == '23505' ? 'Department "$name" already exists.' : e.message);
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Department dept, int employeeCount) async {
    if (employeeCount > 0) {
      _toast(
        'Cannot delete "${dept.name}": $employeeCount employee${employeeCount == 1 ? '' : 's'} assigned. Reassign them first.',
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete department?'),
        content: Text('Delete "${dept.name}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(supabaseProvider).from('departments').delete().eq('id', dept.id);
      ref.invalidate(departmentsProvider);
      _toast('Deleted "${dept.name}"');
    } on PostgrestException catch (e) {
      _toast(
        e.code == '23503'
            ? 'Cannot delete "${dept.name}": employees are still assigned to it.'
            : e.message,
      );
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final deptsAsync = ref.watch(departmentsProvider);
    final employees = ref.watch(employeesProvider).value ?? const <Employee>[];
    final counts = <int, int>{};
    for (final e in employees) {
      if (e.departmentId != null) {
        counts[e.departmentId!] = (counts[e.departmentId!] ?? 0) + 1;
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Departments')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _add,
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: deptsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(friendlyError(e))),
              data: (depts) {
                if (depts.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: () async {
                      ref.invalidate(departmentsProvider);
                      await ref.read(departmentsProvider.future);
                    },
                    child: ListView(
                      children: const [
                        Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: Text('No departments yet. Tap Add to create one.')),
                        ),
                      ],
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(departmentsProvider);
                    ref.invalidate(employeesProvider);
                    await ref.read(departmentsProvider.future);
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: depts.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final d = depts[i];
                      final n = counts[d.id] ?? 0;
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.business)),
                        title: Text(d.name),
                        subtitle: Text('$n employee${n == 1 ? '' : 's'}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Rename',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: _busy ? null : () => _rename(d),
                            ),
                            IconButton(
                              tooltip: n > 0
                                  ? 'Cannot delete while employees are assigned'
                                  : 'Delete',
                              icon: Icon(
                                Icons.delete_outline,
                                color: n > 0
                                    ? Theme.of(context).disabledColor
                                    : Theme.of(context).colorScheme.error,
                              ),
                              onPressed: _busy ? null : () => _delete(d, n),
                            ),
                          ],
                        ),
                      );
                    },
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
