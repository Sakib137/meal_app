import 'package:flutter_test/flutter_test.dart';
import 'package:meal_app/core/models.dart';
import 'package:meal_app/core/statement_calc.dart';

void main() {
  const empActive = Employee(
    id: 1,
    empCode: 'E001',
    name: 'Alice',
    role: 'employee',
    active: true,
    departmentId: 1,
    departmentName: 'Backend',
  );
  const empCreditHigh = Employee(
    id: 2,
    empCode: 'E002',
    name: 'Bob',
    role: 'employee',
    active: true,
    departmentId: 1,
    departmentName: 'Backend',
  );
  const empOwing = Employee(
    id: 3,
    empCode: 'E003',
    name: 'Charlie',
    role: 'employee',
    active: true,
    departmentId: 2,
    departmentName: 'QA',
  );
  const empLeft = Employee(
    id: 4,
    empCode: 'E004',
    name: 'Dina',
    role: 'employee',
    active: false,
    leftOn: '2026-12-10',
    departmentId: 2,
    departmentName: 'QA',
  );

  test('computes opening credit, carry-forward, next due, refunds, and daily counts', () {
    final report = buildMonthlyReport(
      month: DateTime(2026, 12, 1),
      monthlyFee: 2500,
      employees: const [empActive, empCreditHigh, empOwing, empLeft],
      paymentsUpToMonthEnd: [
        // Prior month (Nov): Alice paid 2500, took 20 meals (2000) -> opening +500
        PaymentRowInput(employeeId: 1, forMonth: DateTime(2026, 11, 1), amount: 2500),
        // Dec: Alice paid 2000, took 22 meals (2200) -> closing +300, nextDue 2200
        PaymentRowInput(employeeId: 1, forMonth: DateTime(2026, 12, 1), amount: 2000),
        // Bob paid 5000 in Dec, took 1 meal -> closing +4900, nextDue clamped to 0
        PaymentRowInput(employeeId: 2, forMonth: DateTime(2026, 12, 1), amount: 5000),
        // Charlie paid 0 in Dec, took 3 meals -> closing -300, nextDue 2800
        // Dina paid 2500 in Dec, took 5 meals, left mid-month -> closing +2000, refundDue 2000, nextDue 0
        PaymentRowInput(employeeId: 4, forMonth: DateTime(2026, 12, 1), amount: 2500),
      ],
      mealsUpToMonthEnd: [
        // Alice Nov: 20 locked taken meals @ 100 = 2000
        for (var i = 1; i <= 20; i++)
          MealRowInput(
            employeeId: 1,
            mealDate: DateTime(2026, 11, i),
            status: 'taken',
            locked: true,
            rateApplied: 100,
          ),
        // Alice Dec: 22 locked taken meals @ 100 = 2200 + 1 unlocked (not charged yet!)
        for (var i = 1; i <= 22; i++)
          MealRowInput(
            employeeId: 1,
            mealDate: DateTime(2026, 12, i),
            status: 'taken',
            locked: true,
            rateApplied: 100,
          ),
        MealRowInput(
          employeeId: 1,
          mealDate: DateTime(2026, 12, 23),
          status: 'taken',
          locked: false,
          rateApplied: 0,
        ),
        // Bob Dec: 1 locked taken + 1 skipped + 1 holiday
        MealRowInput(
          employeeId: 2,
          mealDate: DateTime(2026, 12, 1),
          status: 'taken',
          locked: true,
          rateApplied: 100,
        ),
        MealRowInput(
          employeeId: 2,
          mealDate: DateTime(2026, 12, 2),
          status: 'skipped',
          locked: true,
          rateApplied: 0,
        ),
        MealRowInput(
          employeeId: 2,
          mealDate: DateTime(2026, 12, 16),
          status: 'holiday',
          locked: true,
          rateApplied: 0,
        ),
        // Charlie Dec: 3 locked taken
        for (var i = 1; i <= 3; i++)
          MealRowInput(
            employeeId: 3,
            mealDate: DateTime(2026, 12, i),
            status: 'taken',
            locked: true,
            rateApplied: 100,
          ),
        // Dina Dec: 5 locked taken
        for (var i = 1; i <= 5; i++)
          MealRowInput(
            employeeId: 4,
            mealDate: DateTime(2026, 12, i),
            status: 'taken',
            locked: true,
            rateApplied: 100,
          ),
      ],
    );

    final byId = {for (final s in report.statements) s.employeeId: s};

    // Alice
    expect(byId[1]!.openingBalance, 500);
    expect(byId[1]!.monthPayment, 2000);
    expect(byId[1]!.mealsTaken, 22);
    expect(byId[1]!.monthCharged, 2200);
    expect(byId[1]!.closingBalance, 300);
    expect(byId[1]!.nextDue, 2200);
    expect(byId[1]!.refundDue, 0);

    // Bob (nextDue never below 0)
    expect(byId[2]!.closingBalance, 4900);
    expect(byId[2]!.nextDue, 0);
    expect(byId[2]!.mealsSkipped, 1);
    expect(byId[2]!.mealsHoliday, 1);

    // Charlie (owing)
    expect(byId[3]!.closingBalance, -300);
    expect(byId[3]!.owesMoney, isTrue);
    expect(byId[3]!.nextDue, 2800);
    expect(byId[3]!.refundDue, 0);

    // Dina (left mid-month -> refund due = remaining positive balance)
    expect(byId[4]!.closingBalance, 2000);
    expect(byId[4]!.nextDue, 0);
    expect(byId[4]!.refundDue, 2000);

    // Lists
    expect(report.owingList.map((s) => s.employeeId), [3]);
    expect(report.creditList.map((s) => s.employeeId), [2, 1]);
    expect(report.refundList.map((s) => s.employeeId), [4]);

    // Department rollup
    expect(report.departments.map((d) => d.department), ['Backend', 'QA']);
    final qa = report.departments.firstWhere((d) => d.department == 'QA');
    expect(qa.employeeCount, 2);
    expect(qa.totalOwing, 300);
    expect(qa.totalRefundDue, 2000);

    // Daily counts: Dec 1 had Alice, Bob, Charlie, Dina = 4 taken
    final dec1 = report.dailyCounts.firstWhere(
      (d) => d.date == DateTime(2026, 12, 1),
    );
    expect(dec1.taken, 4);
    expect(dec1.skipped, 0);
    expect(dec1.allLocked, isTrue);

    // Dec 23 had 1 unlocked taken meal
    final dec23 = report.dailyCounts.firstWhere(
      (d) => d.date == DateTime(2026, 12, 23),
    );
    expect(dec23.taken, 1);
    expect(dec23.allLocked, isFalse);
  });
}
