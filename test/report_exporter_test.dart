import 'package:flutter_test/flutter_test.dart';
import 'package:meal_app/core/models.dart';
import 'package:meal_app/core/statement_calc.dart';
import 'package:meal_app/features/reports/report_exporter.dart';

void main() {
  final sampleReport = buildMonthlyReport(
    month: DateTime(2026, 12, 1),
    monthlyFee: 2500,
    employees: const [
      Employee(
        id: 1,
        empCode: 'E001',
        name: 'Rahim',
        role: 'employee',
        active: true,
        departmentId: 1,
        departmentName: 'IT',
      ),
      Employee(
        id: 2,
        empCode: 'E002',
        name: 'Karim',
        role: 'employee',
        active: false,
        leftOn: '2026-12-10',
        departmentId: 1,
        departmentName: 'IT',
      ),
    ],
    mealsUpToMonthEnd: [
      MealRowInput(
        employeeId: 1,
        mealDate: DateTime(2026, 12, 1),
        status: 'taken',
        locked: true,
        rateApplied: 100,
      ),
      MealRowInput(
        employeeId: 2,
        mealDate: DateTime(2026, 12, 1),
        status: 'skipped',
        locked: true,
        rateApplied: 0,
      ),
    ],
    paymentsUpToMonthEnd: [
      PaymentRowInput(
        employeeId: 2,
        forMonth: DateTime(2026, 12, 1),
        amount: 2500,
      ),
    ],
  );

  test('buildMonthlyExcelBytes emits a valid XLSX archive', () {
    final bytes = buildMonthlyExcelBytes(sampleReport);
    expect(bytes.length, greaterThan(1000));
    // XLSX is a ZIP archive starting with 'PK'.
    expect(bytes[0], 0x50);
    expect(bytes[1], 0x4B);
  });

  test('buildMonthlyPdfBytes emits a valid PDF document', () async {
    final bytes = await buildMonthlyPdfBytes(sampleReport);
    expect(bytes.length, greaterThan(500));
    // PDF files start with '%PDF-'.
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
  });
}
