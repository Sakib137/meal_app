import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/phone.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';
import 'bulk_import_screen.dart';
import 'edit_employee_dialog.dart';
import 'employee_detail_screen.dart';

enum _EmployeeAction {
  edit,
  createLogin,
  changePhone,
  toggleActive,
}

class EmployeesScreen extends ConsumerStatefulWidget {
  const EmployeesScreen({super.key});

  @override
  ConsumerState<EmployeesScreen> createState() => _EmployeesScreenState();
}

class _EmployeesScreenState extends ConsumerState<EmployeesScreen> {
  String _search = '';
  int? _deptId;
  bool _busy = false;

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _add() async {
    final input = await showDialog<_NewEmployeeInput>(
      context: context,
      builder: (_) => const _AddEmployeeDialog(),
    );
    if (input == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final res = await ref.read(adminApiProvider).createLogin(
            name: input.name,
            empCode: input.empCode,
            phone: input.phone,
            departmentId: input.departmentId,
          );
      ref.invalidate(employeesProvider);
      final phone = (res['phone'] as String?) ?? input.phone;
      _toast(
        '${input.name} added — they can now sign in with OTP on ${displayBdPhone(phone)}',
      );
    } catch (e) {
      _toast(friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createLoginForExisting(Employee e) async {
    final phone = await showDialog<String>(
      context: context,
      builder: (_) => _PhonePromptDialog(
        title: 'Enable OTP login for ${e.name}',
        initialPhone: e.phone,
        confirmLabel: 'Enable login',
      ),
    );
    if (phone == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(adminApiProvider).createLogin(
            employeeId: e.id,
            phone: phone,
          );
      ref.invalidate(employeesProvider);
      _toast(
        '${e.name} can now sign in with OTP on ${displayBdPhone(phone)}',
      );
    } catch (err) {
      _toast(friendlyError(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePhone(Employee e) async {
    final phone = await showDialog<String>(
      context: context,
      builder: (_) => _PhonePromptDialog(
        title: e.phone == null
            ? 'Set mobile number for ${e.name}'
            : 'Change mobile number for ${e.name}',
        initialPhone: e.phone,
        confirmLabel: 'Save',
      ),
    );
    if (phone == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(adminApiProvider).updatePhone(e.id, phone);
      ref.invalidate(employeesProvider);
      ref.invalidate(currentEmployeeProvider);
      _toast('Mobile number updated to ${displayBdPhone(phone)}');
    } catch (err) {
      _toast(friendlyError(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setActive(Employee e, bool active) async {
    String? reason;
    if (!active) {
      final result = await showDialog<_ConfirmDeactivate>(
        context: context,
        builder: (_) => _DeactivateDialog(name: e.name),
      );
      if (result == null || !mounted) return;
      reason = result.reason;
    }

    setState(() => _busy = true);
    try {
      await ref.read(adminApiProvider).setActive(
            e.id,
            active,
            reason: reason,
          );
      ref.invalidate(employeesProvider);
      _toast(
        active
            ? '${e.name} activated and login re-enabled'
            : '${e.name} deactivated and login disabled',
      );
    } catch (err) {
      _toast(friendlyError(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openBulkImport() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const BulkImportScreen()),
    );
    ref.invalidate(employeesProvider);
  }

  Future<void> _editEmployee(Employee e) async {
    final me = ref.read(currentEmployeeProvider).value;
    final changed = await showEditEmployeeDialog(
      context,
      ref,
      e,
      currentManagerId: me?.id,
    );
    if (changed) _toast('Updated ${e.name}');
  }

  void _openDetail(Employee e) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EmployeeDetailScreen(employeeId: e.id),
      ),
    );
  }

  void _onAction(Employee e, _EmployeeAction action) {
    switch (action) {
      case _EmployeeAction.edit:
        _editEmployee(e);
      case _EmployeeAction.createLogin:
        _createLoginForExisting(e);
      case _EmployeeAction.changePhone:
        _changePhone(e);
      case _EmployeeAction.toggleActive:
        _setActive(e, !e.active);
    }
  }

  @override
  Widget build(BuildContext context) {
    final employeesAsync = ref.watch(employeesProvider);
    final departments = ref.watch(departmentsProvider).value ?? const [];

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _add,
        icon: const Icon(Icons.person_add),
        label: const Text('Add'),
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search name, code, phone',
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
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  tooltip: 'Bulk CSV import',
                  onPressed: _busy ? null : _openBulkImport,
                  icon: const Icon(Icons.upload_file),
                ),
              ],
            ),
          ),
          Expanded(
            child: employeesAsync.when(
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
                        onPressed: () => ref.invalidate(employeesProvider),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
              data: (all) {
                final q = _search.trim().toLowerCase();
                final shown = all.where((e) {
                  if (_deptId != null && e.departmentId != _deptId) return false;
                  if (q.isNotEmpty &&
                      !e.name.toLowerCase().contains(q) &&
                      !e.empCode.toLowerCase().contains(q) &&
                      !(e.phone ?? '').toLowerCase().contains(q)) {
                    return false;
                  }
                  return true;
                }).toList();

                if (shown.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: () async {
                      ref.invalidate(employeesProvider);
                      await ref.read(employeesProvider.future);
                    },
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: Text('No employees found.')),
                        ),
                      ],
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(employeesProvider);
                    await ref.read(employeesProvider.future);
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final e = shown[i];
                      final details = [
                        e.empCode,
                        if (e.departmentName != null) e.departmentName!,
                        if (e.phone != null && e.phone!.isNotEmpty)
                          displayBdPhone(e.phone),
                        if (!e.hasLogin) 'no login',
                        if (e.isManager) 'manager',
                        if (!e.active) 'inactive',
                      ].join(' · ');
                      return ListTile(
                        onTap: () => _openDetail(e),
                        leading: CircleAvatar(
                          backgroundColor: e.active
                              ? null
                              : Theme.of(context).colorScheme.surfaceContainerHighest,
                          child: Text(
                            e.name.isEmpty ? '?' : e.name[0].toUpperCase(),
                          ),
                        ),
                        title: Text(
                          e.name,
                          style: e.active
                              ? null
                              : TextStyle(
                                  color: Theme.of(context).disabledColor,
                                ),
                        ),
                        subtitle: Text(details),
                        trailing: PopupMenuButton<_EmployeeAction>(
                          enabled: !_busy,
                          onSelected: (a) => _onAction(e, a),
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: _EmployeeAction.edit,
                              child: Text('Edit details'),
                            ),
                            if (!e.hasLogin)
                              const PopupMenuItem(
                                value: _EmployeeAction.createLogin,
                                child: Text('Enable OTP login'),
                              ),
                            PopupMenuItem(
                              value: _EmployeeAction.changePhone,
                              child: Text(
                                e.phone == null
                                    ? 'Set mobile number'
                                    : 'Change mobile number',
                              ),
                            ),
                            PopupMenuItem(
                              value: _EmployeeAction.toggleActive,
                              child: Text(
                                e.active ? 'Deactivate' : 'Activate',
                              ),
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

class _NewEmployeeInput {
  const _NewEmployeeInput({
    required this.empCode,
    required this.name,
    required this.phone,
    this.departmentId,
  });

  final String empCode;
  final String name;
  final String phone;
  final int? departmentId;
}

class _AddEmployeeDialog extends ConsumerStatefulWidget {
  const _AddEmployeeDialog();

  @override
  ConsumerState<_AddEmployeeDialog> createState() => _AddEmployeeDialogState();
}

class _AddEmployeeDialogState extends ConsumerState<_AddEmployeeDialog> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  int? _deptId;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _save() {
    final code = _code.text.trim();
    final name = _name.text.trim();
    final phone = normalizeBdPhone(_phone.text);

    if (code.isEmpty || name.isEmpty) {
      setState(() => _error = 'Employee code and name are required');
      return;
    }
    if (phone == null) {
      setState(
        () => _error = 'Enter a valid Bangladesh mobile number (01XXXXXXXXX)',
      );
      return;
    }

    Navigator.pop(
      context,
      _NewEmployeeInput(
        empCode: code,
        name: name,
        phone: phone,
        departmentId: _deptId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final departments = ref.watch(departmentsProvider).value ?? const [];

    return AlertDialog(
      title: const Text('Add employee'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _code,
              decoration: const InputDecoration(labelText: 'Employee code'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Mobile number',
                hintText: '01712345678',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: _deptId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Department'),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('None')),
                for (final d in departments)
                  DropdownMenuItem<int?>(value: d.id, child: Text(d.name)),
              ],
              onChanged: (v) => setState(() => _deptId = v),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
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
        FilledButton(onPressed: _save, child: const Text('Add')),
      ],
    );
  }
}

class _PhonePromptDialog extends StatefulWidget {
  const _PhonePromptDialog({
    required this.title,
    required this.confirmLabel,
    this.initialPhone,
  });

  final String title;
  final String confirmLabel;
  final String? initialPhone;

  @override
  State<_PhonePromptDialog> createState() => _PhonePromptDialogState();
}

class _PhonePromptDialogState extends State<_PhonePromptDialog> {
  late final TextEditingController _phone;
  String? _error;

  @override
  void initState() {
    super.initState();
    _phone = TextEditingController(text: widget.initialPhone ?? '');
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  void _submit() {
    final normalized = normalizeBdPhone(_phone.text);
    if (normalized == null) {
      setState(
        () => _error = 'Enter a valid Bangladesh mobile number (01XXXXXXXXX)',
      );
      return;
    }
    Navigator.pop(context, normalized);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Mobile number',
              hintText: '01712345678',
            ),
            onSubmitted: (_) => _submit(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

class _ConfirmDeactivate {
  const _ConfirmDeactivate(this.reason);
  final String? reason;
}

class _DeactivateDialog extends StatefulWidget {
  const _DeactivateDialog({required this.name});

  final String name;

  @override
  State<_DeactivateDialog> createState() => _DeactivateDialogState();
}

class _DeactivateDialogState extends State<_DeactivateDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Deactivate ${widget.name}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'This marks the employee inactive, sets their leave date to today, '
            'and disables their OTP login immediately.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            decoration: const InputDecoration(labelText: 'Reason (optional)'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final r = _reason.text.trim();
            Navigator.pop(context, _ConfirmDeactivate(r.isEmpty ? null : r));
          },
          child: const Text('Deactivate'),
        ),
      ],
    );
  }
}
