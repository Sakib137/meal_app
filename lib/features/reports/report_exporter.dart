import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/statement_calc.dart';
import '../../core/utils.dart';

String _fileSlug(DateTime month) => DateFormat('yyyy_MM').format(month);

String _num(double v) => NumberFormat('#,##0.##').format(v);

/// Builds a 4-sheet Excel (.xlsx) workbook for the selected month.
Uint8List buildMonthlyExcelBytes(MonthlyReportBundle report) {
  final excel = Excel.createExcel();
  final defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';

  // Sheet 1: Employee Month-End Statements
  excel.rename(defaultSheet, 'Statements');
  final st = excel['Statements'];
  st.appendRow([
    TextCellValue('Code'),
    TextCellValue('Name'),
    TextCellValue('Department'),
    TextCellValue('Status'),
    TextCellValue('Opening Balance'),
    TextCellValue('Payment'),
    TextCellValue('Meals Taken'),
    TextCellValue('Skipped'),
    TextCellValue('Charged'),
    TextCellValue('Closing Balance'),
    TextCellValue('Next Month Due'),
    TextCellValue('Refund Due'),
  ]);
  for (final r in report.statements) {
    st.appendRow([
      TextCellValue(r.empCode),
      TextCellValue(r.name),
      TextCellValue(r.department),
      TextCellValue(
        r.active ? 'Active' : 'Left${r.leftOn == null ? '' : ' (${r.leftOn})'}',
      ),
      DoubleCellValue(r.openingBalance),
      DoubleCellValue(r.monthPayment),
      IntCellValue(r.mealsTaken),
      IntCellValue(r.mealsSkipped),
      DoubleCellValue(r.monthCharged),
      DoubleCellValue(r.closingBalance),
      DoubleCellValue(r.nextDue),
      DoubleCellValue(r.refundDue),
    ]);
  }
  st.appendRow([
    TextCellValue('TOTAL'),
    TextCellValue('${report.statements.length} employees'),
    TextCellValue(''),
    TextCellValue(''),
    DoubleCellValue(
      report.statements.fold(0.0, (s, r) => s + r.openingBalance),
    ),
    DoubleCellValue(report.totalPayments),
    IntCellValue(report.totalMealsTaken),
    IntCellValue(report.totalMealsSkipped),
    DoubleCellValue(report.totalCharged),
    DoubleCellValue(
      report.statements.fold(0.0, (s, r) => s + r.closingBalance),
    ),
    DoubleCellValue(report.totalNextDue),
    DoubleCellValue(report.totalRefundDue),
  ]);

  // Sheet 2: Department Summary
  final deptSheet = excel['Departments'];
  deptSheet.appendRow([
    TextCellValue('Department'),
    TextCellValue('Employees'),
    TextCellValue('Meals Taken'),
    TextCellValue('Skipped'),
    TextCellValue('Payments'),
    TextCellValue('Charged'),
    TextCellValue('Net Balance'),
    TextCellValue('Total Owing'),
    TextCellValue('Total Credit'),
    TextCellValue('Next Due'),
    TextCellValue('Refund Due'),
  ]);
  for (final d in report.departments) {
    deptSheet.appendRow([
      TextCellValue(d.department),
      IntCellValue(d.employeeCount),
      IntCellValue(d.mealsTaken),
      IntCellValue(d.mealsSkipped),
      DoubleCellValue(d.totalPayment),
      DoubleCellValue(d.totalCharged),
      DoubleCellValue(d.netBalance),
      DoubleCellValue(d.totalOwing),
      DoubleCellValue(d.totalCredit),
      DoubleCellValue(d.totalNextDue),
      DoubleCellValue(d.totalRefundDue),
    ]);
  }

  // Sheet 3: Daily Counts
  final dailySheet = excel['Daily Counts'];
  dailySheet.appendRow([
    TextCellValue('Date'),
    TextCellValue('Day'),
    TextCellValue('Taken'),
    TextCellValue('Skipped'),
    TextCellValue('Holiday'),
    TextCellValue('State'),
  ]);
  for (final d in report.dailyCounts) {
    dailySheet.appendRow([
      TextCellValue(dbDate(d.date)),
      TextCellValue(DateFormat('EEEE').format(d.date)),
      IntCellValue(d.taken),
      IntCellValue(d.skipped),
      IntCellValue(d.holiday),
      TextCellValue(d.allLocked ? 'Locked' : 'Open'),
    ]);
  }

  // Sheet 4: Owing & Refunds
  final actionSheet = excel['Owing & Refunds'];
  actionSheet.appendRow([
    TextCellValue('Category'),
    TextCellValue('Code'),
    TextCellValue('Name'),
    TextCellValue('Department'),
    TextCellValue('Amount (Tk)'),
    TextCellValue('Note'),
  ]);
  for (final r in report.owingList) {
    actionSheet.appendRow([
      TextCellValue('Owes'),
      TextCellValue(r.empCode),
      TextCellValue(r.name),
      TextCellValue(r.department),
      DoubleCellValue(r.closingBalance.abs()),
      TextCellValue('Next month due: ${taka(r.nextDue)}'),
    ]);
  }
  for (final r in report.refundList) {
    actionSheet.appendRow([
      TextCellValue('Refund'),
      TextCellValue(r.empCode),
      TextCellValue(r.name),
      TextCellValue(r.department),
      DoubleCellValue(r.refundDue),
      TextCellValue(r.leftOn == null ? 'Inactive employee' : 'Left ${r.leftOn}'),
    ]);
  }

  final encoded = excel.encode();
  if (encoded == null) {
    throw StateError('Failed to encode Excel workbook');
  }
  return Uint8List.fromList(encoded);
}

/// Builds a multi-page landscape A4 PDF report for the selected month.
Future<Uint8List> buildMonthlyPdfBytes(MonthlyReportBundle report) async {
  final doc = pw.Document();
  final generated = DateFormat('d MMM yyyy, h:mm a').format(dhakaNow());

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      header: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'M&J Group - Meal Report (${monthLabel(report.month)})',
                style: pw.TextStyle(
                  fontSize: 16,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                'Generated $generated (Dhaka)',
                style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
              ),
            ],
          ),
          pw.Divider(),
        ],
      ),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
        ),
      ),
      build: (ctx) => [
        // Top KPI summary strip
        pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: PdfColors.grey100,
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              _pdfStat('Monthly Fee', taka(report.monthlyFee)),
              _pdfStat('Payments', taka(report.totalPayments)),
              _pdfStat('Charged (${report.totalMealsTaken})', taka(report.totalCharged)),
              _pdfStat('Total Credit', taka(report.totalCredit)),
              _pdfStat('Total Owing', taka(report.totalOwing)),
              _pdfStat('Next Due', taka(report.totalNextDue)),
              _pdfStat('Refunds Due', taka(report.totalRefundDue)),
            ],
          ),
        ),
        pw.SizedBox(height: 14),

        // Department Summary
        pw.Text(
          'Department Summary',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
          cellStyle: const pw.TextStyle(fontSize: 9),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
          headers: const [
            'Department',
            'Staff',
            'Taken',
            'Skipped',
            'Paid (Tk)',
            'Charged (Tk)',
            'Owing (Tk)',
            'Next Due (Tk)',
            'Refund (Tk)',
          ],
          data: [
            for (final d in report.departments)
              [
                d.department,
                '${d.employeeCount}',
                '${d.mealsTaken}',
                '${d.mealsSkipped}',
                _num(d.totalPayment),
                _num(d.totalCharged),
                _num(d.totalOwing),
                _num(d.totalNextDue),
                _num(d.totalRefundDue),
              ],
          ],
        ),
        pw.SizedBox(height: 16),

        // Month-end Employee Statements
        pw.Text(
          'Employee Month-End Statements',
          style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5),
          cellStyle: const pw.TextStyle(fontSize: 8.5),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
          headers: const [
            'Code',
            'Name',
            'Dept',
            'Opening',
            'Paid',
            'Meals',
            'Charged',
            'Closing',
            'Next Due',
            'Refund',
          ],
          data: [
            for (final r in report.statements)
              [
                r.empCode,
                r.active ? r.name : '${r.name} (Left)',
                r.department,
                _num(r.openingBalance),
                _num(r.monthPayment),
                '${r.mealsTaken}',
                _num(r.monthCharged),
                _num(r.closingBalance),
                _num(r.nextDue),
                r.refundDue > 0 ? _num(r.refundDue) : '-',
              ],
          ],
        ),

        if (report.dailyCounts.isNotEmpty) ...[
          pw.SizedBox(height: 16),
          pw.Text(
            'Daily Meal Counts',
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
            headers: const ['Date', 'Taken', 'Skipped', 'Holiday', 'State'],
            data: [
              for (final d in report.dailyCounts)
                [
                  prettyDate(d.date),
                  '${d.taken}',
                  '${d.skipped}',
                  '${d.holiday}',
                  d.allLocked ? 'Locked' : 'Open',
                ],
            ],
          ),
        ],
      ],
    ),
  );

  return doc.save();
}

pw.Widget _pdfStat(String label, String value) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
        pw.Text(
          value,
          style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
        ),
      ],
    );

/// Opens the native print / save / share preview for the PDF report.
Future<void> exportReportPdf(MonthlyReportBundle report) async {
  final bytes = await buildMonthlyPdfBytes(report);
  final name = 'meal_report_${_fileSlug(report.month)}.pdf';
  await Printing.layoutPdf(name: name, onLayout: (_) async => bytes);
}

/// Generates the Excel workbook and opens the system share/save sheet.
Future<void> exportReportExcel(MonthlyReportBundle report) async {
  final bytes = buildMonthlyExcelBytes(report);
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/meal_report_${_fileSlug(report.month)}.xlsx');
  await file.writeAsBytes(bytes, flush: true);

  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path)],
      subject: 'M&J Group Meal Report - ${monthLabel(report.month)}',
    ),
  );
}
