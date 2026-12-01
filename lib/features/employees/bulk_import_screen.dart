import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/csv_parser.dart';
import '../../core/phone.dart';
import '../../core/providers.dart';
import '../../core/utils.dart';

class _ImportResultRow {
  const _ImportResultRow({
    required this.lineNumber,
    required this.ok,
    required this.name,
    required this.empCode,
    this.phone,
    this.error,
  });

  final int lineNumber;
  final bool ok;
  final String name;
  final String empCode;
  final String? phone;
  final String? error;
}

class BulkImportScreen extends ConsumerStatefulWidget {
  const BulkImportScreen({super.key});

  @override
  ConsumerState<BulkImportScreen> createState() => _BulkImportScreenState();
}

class _BulkImportScreenState extends ConsumerState<BulkImportScreen> {
  final _csv = TextEditingController();
  List<CsvEmployeeRow> _parsed = const [];
  List<_ImportResultRow>? _results;
  bool _running = false;
  int _done = 0;
  int _total = 0;

  @override
  void dispose() {
    _csv.dispose();
    super.dispose();
  }

  void _onCsvChanged(String text) {
    setState(() {
      _parsed = parseEmployeeCsv(text);
      _results = null;
    });
  }

  void _loadExample() {
    final depts = ref.read(departmentsProvider).value ?? const [];
    final dept = depts.isNotEmpty ? depts.first.name : '';
    final sample = 'name,emp_code,phone,department\n'
        'Rahim Ahmed,E101,01711000001,$dept\n'
        'Karim Hasan,E102,01811000002,$dept\n';
    _csv.text = sample;
    _onCsvChanged(sample);
  }

  Future<void> _runImport() async {
    final rows = _parsed;
    if (rows.isEmpty) return;

    final out = <_ImportResultRow>[];
    final validRows = <CsvEmployeeRow>[];
    for (final r in rows) {
      if (r.isValid) {
        validRows.add(r);
      } else {
        out.add(
          _ImportResultRow(
            lineNumber: r.lineNumber,
            ok: false,
            name: r.name,
            empCode: r.empCode,
            phone: r.rawPhone,
            error: r.validationError ?? 'Invalid row',
          ),
        );
      }
    }

    if (validRows.isEmpty) {
      setState(() => _results = out);
      return;
    }

    setState(() {
      _running = true;
      _done = 0;
      _total = validRows.length;
      _results = null;
    });

    final api = ref.read(adminApiProvider);
    const chunkSize = 50;

    try {
      for (var i = 0; i < validRows.length; i += chunkSize) {
        final chunk = validRows.sublist(
          i,
          (i + chunkSize).clamp(0, validRows.length),
        );
        try {
          final res = await api.bulkCreate(
            chunk.map((r) => r.toApiRow()).toList(),
          );
          final list = (res['results'] as List?) ?? const [];
          for (var j = 0; j < chunk.length; j++) {
            final src = chunk[j];
            final item = j < list.length && list[j] is Map
                ? Map<String, dynamic>.from(list[j] as Map)
                : <String, dynamic>{};
            final ok = item['ok'] == true;
            out.add(
              _ImportResultRow(
                lineNumber: src.lineNumber,
                ok: ok,
                name: (item['name'] as String?) ?? src.name,
                empCode: (item['emp_code'] as String?) ?? src.empCode,
                phone: (item['phone'] as String?) ?? src.normalizedPhone,
                error: ok ? null : (item['error'] as String?) ?? 'Failed',
              ),
            );
          }
        } catch (e) {
          final msg = friendlyError(e);
          for (final src in chunk) {
            out.add(
              _ImportResultRow(
                lineNumber: src.lineNumber,
                ok: false,
                name: src.name,
                empCode: src.empCode,
                phone: src.normalizedPhone,
                error: msg,
              ),
            );
          }
        }
        if (mounted) {
          setState(() => _done = (i + chunk.length).clamp(0, validRows.length));
        }
      }

      out.sort((a, b) => a.lineNumber.compareTo(b.lineNumber));
      ref.invalidate(employeesProvider);
      if (mounted) setState(() => _results = out);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final validCount = _parsed.where((r) => r.isValid).length;
    final invalidCount = _parsed.length - validCount;
    final results = _results;

    return Scaffold(
      appBar: AppBar(title: const Text('Bulk import employees')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('CSV format', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  const Text(
                    'One employee per line: name, emp_code, phone, department\n'
                    'Department is optional (must match an existing department name). '
                    'Imported employees are pre-approved to sign in with mobile OTP.',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: _running ? null : _loadExample,
                    icon: const Icon(Icons.description_outlined, size: 18),
                    label: const Text('Insert sample format'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _csv,
            enabled: !_running,
            minLines: 6,
            maxLines: 12,
            decoration: const InputDecoration(
              labelText: 'Paste CSV here',
              hintText: 'name,emp_code,phone,department',
              alignLabelWithHint: true,
            ),
            onChanged: _onCsvChanged,
          ),
          const SizedBox(height: 12),
          if (_parsed.isNotEmpty)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$validCount ready · $invalidCount invalid',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                FilledButton.icon(
                  onPressed: (_running || validCount == 0) ? null : _runImport,
                  icon: const Icon(Icons.upload),
                  label: Text(
                    'Import $validCount employee${validCount == 1 ? '' : 's'}',
                  ),
                ),
              ],
            ),
          if (_running) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: _total == 0 ? null : _done / _total,
            ),
            const SizedBox(height: 6),
            Text('Processing $_done of $_total...'),
          ],
          if (results != null) ...[
            const SizedBox(height: 16),
            _ResultSummary(results: results),
            const SizedBox(height: 8),
            for (final r in results)
              Card(
                child: ListTile(
                  leading: Icon(
                    r.ok ? Icons.check_circle : Icons.error_outline,
                    color: r.ok ? Colors.green : theme.colorScheme.error,
                  ),
                  title: Text(
                    'Line ${r.lineNumber}: ${r.name.isEmpty ? "(no name)" : r.name} (${r.empCode})',
                  ),
                  subtitle: Text(
                    r.ok
                        ? '${displayBdPhone(r.phone)} · Pre-approved for OTP sign-in'
                        : r.error ?? 'Failed',
                  ),
                ),
              ),
          ] else if (_parsed.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Preview', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            for (final r in _parsed)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  r.isValid ? Icons.check_circle_outline : Icons.warning_amber,
                  color: r.isValid ? Colors.green : theme.colorScheme.error,
                ),
                title: Text('Line ${r.lineNumber}: ${r.name} (${r.empCode})'),
                subtitle: Text(
                  r.isValid
                      ? [
                          displayBdPhone(r.normalizedPhone),
                          if (r.department.isNotEmpty) r.department,
                        ].join(' · ')
                      : r.validationError!,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ResultSummary extends StatelessWidget {
  const _ResultSummary({required this.results});

  final List<_ImportResultRow> results;

  @override
  Widget build(BuildContext context) {
    final created = results.where((r) => r.ok).length;
    final failed = results.length - created;
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Import complete: $created created, $failed failed',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (created > 0) ...[
              const SizedBox(height: 4),
              const Text(
                'Imported employees can now sign in by entering their mobile number and 6-digit OTP.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
