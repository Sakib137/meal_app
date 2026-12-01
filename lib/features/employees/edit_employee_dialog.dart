import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/phone.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';

/// Opens a dialog to edit an employee's name, phone, department, and role.
/// Phone updates go through the update-employee-phone Edge Function so
/// auth.users and public.employees stay synchronized.
Future<bool> showEditEmployeeDialog(
  BuildContext context,
  WidgetRef ref,
  Employee employee, {
  required int? currentManagerId,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => _EditEmployeeDialog(
      employee: employee,
      isSelf: currentManagerId != null && employee.id == currentManagerId,
    ),
  );
  return saved == true;
}

class _EditEmployeeDialog extends ConsumerStatefulWidget {
  const _EditEmployeeDialog({
    required this.employee,
    required this.isSelf,
  });

  final Employee employee;
  final bool isSelf;

  @override
  ConsumerState<_EditEmployeeDialog> createState() =>
      _EditEmployeeDialogState();
}

class _EditEmployeeDialogState extends ConsumerState<_EditEmployeeDialog> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  int? _deptId;
  late String _role;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.employee.name);
    _phone = TextEditingController(text: widget.employee.phone ?? '');
    _deptId = widget.employee.departmentId;
    _role = widget.employee.role;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Name is required');
      return;
    }

    final rawPhone = _phone.text.trim();
    String? normalizedPhone;
    if (rawPhone.isNotEmpty) {
      normalizedPhone = normalizeBdPhone(rawPhone);
      if (normalizedPhone == null) {
        setState(
          () => _error = 'Enter a valid Bangladesh mobile number (01XXXXXXXXX)',
        );
        return;
      }
    } else if (widget.employee.phone != null && widget.employee.phone!.isNotEmpty) {
      setState(() => _error = 'Mobile number cannot be cleared once set');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final phoneChanged =
          normalizedPhone != null && normalizedPhone != widget.employee.phone;
      if (phoneChanged) {
        await ref
            .read(adminApiProvider)
            .updatePhone(widget.employee.id, normalizedPhone);
      }

      final profileChanged = name != widget.employee.name ||
          _deptId != widget.employee.departmentId ||
          _role != widget.employee.role;
      if (profileChanged) {
        await ref.read(supabaseProvider).from('employees').update({
          'name': name,
          'department_id': _deptId,
          'role': widget.isSelf ? widget.employee.role : _role,
        }).eq('id', widget.employee.id);
      }

      ref.invalidate(employeesProvider);
      ref.invalidate(currentEmployeeProvider);
      if (mounted) Navigator.pop(context, phoneChanged || profileChanged);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final departments = ref.watch(departmentsProvider).value ?? const [];

    return AlertDialog(
      title: Text('Edit ${widget.employee.empCode}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              enabled: !_saving,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              enabled: !_saving,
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
              onChanged: _saving ? null : (v) => setState(() => _deptId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _role,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Role',
                helperText: widget.isSelf
                    ? 'You cannot change your own role'
                    : null,
              ),
              items: const [
                DropdownMenuItem(value: 'employee', child: Text('Employee')),
                DropdownMenuItem(value: 'manager', child: Text('Manager')),
              ],
              onChanged: (_saving || widget.isSelf)
                  ? null
                  : (v) => setState(() => _role = v ?? 'employee'),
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
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}
