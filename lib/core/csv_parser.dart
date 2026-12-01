import 'phone.dart';

/// One parsed row from a bulk employee import CSV:
/// `name, emp_code, phone, department` (department is optional).
class CsvEmployeeRow {
  const CsvEmployeeRow({
    required this.lineNumber,
    required this.name,
    required this.empCode,
    required this.rawPhone,
    required this.department,
    this.normalizedPhone,
    this.validationError,
  });

  final int lineNumber;
  final String name;
  final String empCode;
  final String rawPhone;
  final String department;
  final String? normalizedPhone;
  final String? validationError;

  bool get isValid => validationError == null && normalizedPhone != null;

  Map<String, String> toApiRow() => {
        'name': name,
        'emp_code': empCode,
        'phone': normalizedPhone ?? rawPhone,
        'department': department,
      };
}

/// Parses CSV text with columns: name, emp_code, phone, department.
/// Skips blank lines and an optional header row.
List<CsvEmployeeRow> parseEmployeeCsv(String input) {
  final cleaned = input.startsWith('\uFEFF') ? input.substring(1) : input;
  final rawLines = _splitCsvLines(cleaned);
  final out = <CsvEmployeeRow>[];
  var checkedHeader = false;

  for (var i = 0; i < rawLines.length; i++) {
    final lineNo = i + 1;
    final line = rawLines[i].trim();
    if (line.isEmpty) continue;

    final cols = _parseCsvFields(line).map((c) => c.trim()).toList();
    if (!checkedHeader) {
      checkedHeader = true;
      if (_looksLikeHeader(cols)) continue;
    }

    final name = cols.isNotEmpty ? cols[0] : '';
    final empCode = cols.length > 1 ? cols[1] : '';
    final rawPhone = cols.length > 2 ? cols[2] : '';
    final dept = cols.length > 3 ? cols[3] : '';
    final normalized = normalizeBdPhone(rawPhone);

    String? error;
    if (cols.length < 3) {
      error = 'Expected at least 3 columns: name, emp_code, phone';
    } else if (name.isEmpty) {
      error = 'Name is required';
    } else if (empCode.isEmpty) {
      error = 'Employee code is required';
    } else if (normalized == null) {
      error = 'Invalid Bangladesh mobile number "$rawPhone"';
    }

    out.add(
      CsvEmployeeRow(
        lineNumber: lineNo,
        name: name,
        empCode: empCode,
        rawPhone: rawPhone,
        department: dept,
        normalizedPhone: normalized,
        validationError: error,
      ),
    );
  }
  return out;
}

bool _looksLikeHeader(List<String> cols) {
  if (cols.length < 3) return false;
  final c0 = cols[0].toLowerCase();
  final c1 = cols[1].toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
  final c2 = cols[2].toLowerCase();
  return c0.contains('name') &&
      (c1.contains('code') || c1.contains('emp') || c1 == 'id') &&
      (c2.contains('phone') || c2.contains('mobile'));
}

List<String> _splitCsvLines(String text) {
  final lines = <String>[];
  final buf = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (ch == '"') {
      inQuotes = !inQuotes;
      buf.write(ch);
    } else if ((ch == '\n' || ch == '\r') && !inQuotes) {
      if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      lines.add(buf.toString());
      buf.clear();
    } else {
      buf.write(ch);
    }
  }
  if (buf.isNotEmpty) lines.add(buf.toString());
  return lines;
}

List<String> _parseCsvFields(String line) {
  final fields = <String>[];
  final buf = StringBuffer();
  var inQuotes = false;

  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          buf.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buf.write(ch);
      }
    } else {
      if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        fields.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
  }
  fields.add(buf.toString());
  return fields;
}

/// Escapes a CSV field per RFC 4180 (for exporting generated credentials).
String csvEscape(String value) {
  if (value.contains(',') || value.contains('"') || value.contains('\n')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}
