import 'models.dart';

/// Minimal meal record shape needed for monthly reports & statements.
class MealRowInput {
  const MealRowInput({
    required this.employeeId,
    required this.mealDate,
    required this.status,
    required this.locked,
    required this.rateApplied,
  });

  final int employeeId;
  final DateTime mealDate;
  final String status; // 'taken' | 'skipped' | 'holiday'
  final bool locked;
  final double rateApplied;

  factory MealRowInput.fromMap(Map<String, dynamic> m) => MealRowInput(
        employeeId: m['employee_id'] as int,
        mealDate: DateTime.parse(m['meal_date'] as String),
        status: m['status'] as String,
        locked: m['locked'] as bool,
        rateApplied: m['rate_applied'] == null
            ? 0
            : (m['rate_applied'] as num).toDouble(),
      );
}

/// Minimal payment row shape needed for monthly statements.
class PaymentRowInput {
  const PaymentRowInput({
    required this.employeeId,
    required this.forMonth,
    required this.amount,
  });

  final int employeeId;
  final DateTime forMonth;
  final double amount;

  factory PaymentRowInput.fromMap(Map<String, dynamic> m) => PaymentRowInput(
        employeeId: m['employee_id'] as int,
        forMonth: DateTime.parse(m['for_month'] as String),
        amount: (m['amount'] as num).toDouble(),
      );
}

/// Month-end financial statement for one employee.
class EmployeeMonthStatement {
  const EmployeeMonthStatement({
    required this.employeeId,
    required this.empCode,
    required this.name,
    required this.department,
    required this.active,
    required this.leftOn,
    required this.openingBalance,
    required this.monthPayment,
    required this.mealsTaken,
    required this.mealsSkipped,
    required this.mealsHoliday,
    required this.monthCharged,
    required this.closingBalance,
    required this.nextDue,
    required this.refundDue,
  });

  final int employeeId;
  final String empCode;
  final String name;
  final String department;
  final bool active;
  final String? leftOn;

  /// Balance entering this month (positive = opening credit, negative = arrears).
  final double openingBalance;
  final double monthPayment;
  final int mealsTaken;
  final int mealsSkipped;
  final int mealsHoliday;
  final double monthCharged;

  /// openingBalance + monthPayment - monthCharged.
  final double closingBalance;

  /// Amount due next month: max(0, monthlyFee - closingBalance) for active staff,
  /// 0 for employees who have left.
  final double nextDue;

  /// Refund owed to an employee who left mid-month with a remaining positive balance.
  final double refundDue;

  bool get owesMoney => closingBalance < 0;
  bool get hasCredit => closingBalance > 0;
}

/// Aggregated monthly numbers for one department.
class DepartmentMonthSummary {
  const DepartmentMonthSummary({
    required this.department,
    required this.employeeCount,
    required this.mealsTaken,
    required this.mealsSkipped,
    required this.totalPayment,
    required this.totalCharged,
    required this.netBalance,
    required this.totalOwing,
    required this.totalCredit,
    required this.totalNextDue,
    required this.totalRefundDue,
  });

  final String department;
  final int employeeCount;
  final int mealsTaken;
  final int mealsSkipped;
  final double totalPayment;
  final double totalCharged;
  final double netBalance;
  final double totalOwing;
  final double totalCredit;
  final double totalNextDue;
  final double totalRefundDue;
}

/// Daily attendance counts for a single date in the selected month.
class DailyMealCount {
  const DailyMealCount({
    required this.date,
    required this.taken,
    required this.skipped,
    required this.holiday,
    required this.allLocked,
  });

  final DateTime date;
  final int taken;
  final int skipped;
  final int holiday;
  final bool allLocked;

  int get total => taken + skipped + holiday;
}

class MonthlyReportBundle {
  const MonthlyReportBundle({
    required this.month,
    required this.monthlyFee,
    required this.statements,
    required this.departments,
    required this.dailyCounts,
  });

  final DateTime month;
  final double monthlyFee;
  final List<EmployeeMonthStatement> statements;
  final List<DepartmentMonthSummary> departments;
  final List<DailyMealCount> dailyCounts;

  List<EmployeeMonthStatement> get owingList =>
      statements.where((s) => s.owesMoney).toList()
        ..sort((a, b) => a.closingBalance.compareTo(b.closingBalance));

  List<EmployeeMonthStatement> get creditList =>
      statements.where((s) => s.hasCredit && s.active).toList()
        ..sort((a, b) => b.closingBalance.compareTo(a.closingBalance));

  List<EmployeeMonthStatement> get refundList =>
      statements.where((s) => s.refundDue > 0).toList()
        ..sort((a, b) => b.refundDue.compareTo(a.refundDue));

  double get totalPayments =>
      statements.fold(0, (s, r) => s + r.monthPayment);
  double get totalCharged =>
      statements.fold(0, (s, r) => s + r.monthCharged);
  double get totalOwing => statements
      .where((r) => r.closingBalance < 0)
      .fold(0, (s, r) => s + r.closingBalance.abs());
  double get totalCredit => statements
      .where((r) => r.closingBalance > 0)
      .fold(0, (s, r) => s + r.closingBalance);
  double get totalNextDue => statements.fold(0, (s, r) => s + r.nextDue);
  double get totalRefundDue => statements.fold(0, (s, r) => s + r.refundDue);
  int get totalMealsTaken => statements.fold(0, (s, r) => s + r.mealsTaken);
  int get totalMealsSkipped => statements.fold(0, (s, r) => s + r.mealsSkipped);
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Pure calculation of a full month-end report (employee statements,
/// department rollups, and daily taken/skipped/holiday counts).
MonthlyReportBundle buildMonthlyReport({
  required DateTime month,
  required double monthlyFee,
  required List<Employee> employees,
  required List<MealRowInput> mealsUpToMonthEnd,
  required List<PaymentRowInput> paymentsUpToMonthEnd,
}) {
  final monthStart = DateTime(month.year, month.month, 1);
  final monthEnd = DateTime(month.year, month.month + 1, 0);

  // Per-employee accumulators.
  final payBefore = <int, double>{};
  final payInMonth = <int, double>{};
  for (final p in paymentsUpToMonthEnd) {
    final d = _dateOnly(p.forMonth);
    if (d.isBefore(monthStart)) {
      payBefore[p.employeeId] = (payBefore[p.employeeId] ?? 0) + p.amount;
    } else if (!d.isAfter(monthEnd)) {
      payInMonth[p.employeeId] = (payInMonth[p.employeeId] ?? 0) + p.amount;
    }
  }

  final chargeBefore = <int, double>{};
  final chargeInMonth = <int, double>{};
  final takenInMonth = <int, int>{};
  final skippedInMonth = <int, int>{};
  final holidayInMonth = <int, int>{};

  // Daily accumulators for the selected month only.
  final dayTaken = <DateTime, int>{};
  final daySkipped = <DateTime, int>{};
  final dayHoliday = <DateTime, int>{};
  final dayHasUnlocked = <DateTime, bool>{};

  for (final m in mealsUpToMonthEnd) {
    final d = _dateOnly(m.mealDate);
    if (d.isBefore(monthStart)) {
      if (m.locked && m.status == 'taken') {
        chargeBefore[m.employeeId] =
            (chargeBefore[m.employeeId] ?? 0) + m.rateApplied;
      }
    } else if (!d.isAfter(monthEnd)) {
      if (m.status == 'taken') {
        dayTaken[d] = (dayTaken[d] ?? 0) + 1;
        if (m.locked) {
          takenInMonth[m.employeeId] = (takenInMonth[m.employeeId] ?? 0) + 1;
          chargeInMonth[m.employeeId] =
              (chargeInMonth[m.employeeId] ?? 0) + m.rateApplied;
        }
      } else if (m.status == 'skipped') {
        daySkipped[d] = (daySkipped[d] ?? 0) + 1;
        skippedInMonth[m.employeeId] = (skippedInMonth[m.employeeId] ?? 0) + 1;
      } else if (m.status == 'holiday') {
        dayHoliday[d] = (dayHoliday[d] ?? 0) + 1;
        holidayInMonth[m.employeeId] = (holidayInMonth[m.employeeId] ?? 0) + 1;
      }
      if (!m.locked) dayHasUnlocked[d] = true;
    }
  }

  final statements = <EmployeeMonthStatement>[];
  for (final e in employees) {
    final open = (payBefore[e.id] ?? 0) - (chargeBefore[e.id] ?? 0);
    final pay = payInMonth[e.id] ?? 0;
    final charged = chargeInMonth[e.id] ?? 0;
    final closing = open + pay - charged;

    final nextDue = e.active
        ? (monthlyFee - closing).clamp(0.0, double.infinity)
        : 0.0;
    final refundDue = (!e.active && closing > 0) ? closing : 0.0;

    statements.add(
      EmployeeMonthStatement(
        employeeId: e.id,
        empCode: e.empCode,
        name: e.name,
        department: (e.departmentName == null || e.departmentName!.trim().isEmpty)
            ? 'Unassigned'
            : e.departmentName!,
        active: e.active,
        leftOn: e.leftOn,
        openingBalance: open,
        monthPayment: pay,
        mealsTaken: takenInMonth[e.id] ?? 0,
        mealsSkipped: skippedInMonth[e.id] ?? 0,
        mealsHoliday: holidayInMonth[e.id] ?? 0,
        monthCharged: charged,
        closingBalance: closing,
        nextDue: nextDue,
        refundDue: refundDue,
      ),
    );
  }
  statements.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  // Department rollup.
  final byDept = <String, List<EmployeeMonthStatement>>{};
  for (final s in statements) {
    byDept.putIfAbsent(s.department, () => []).add(s);
  }
  final deptNames = byDept.keys.toList()..sort();
  final departments = [
    for (final name in deptNames)
      () {
        final list = byDept[name]!;
        return DepartmentMonthSummary(
          department: name,
          employeeCount: list.length,
          mealsTaken: list.fold(0, (s, r) => s + r.mealsTaken),
          mealsSkipped: list.fold(0, (s, r) => s + r.mealsSkipped),
          totalPayment: list.fold(0, (s, r) => s + r.monthPayment),
          totalCharged: list.fold(0, (s, r) => s + r.monthCharged),
          netBalance: list.fold(0, (s, r) => s + r.closingBalance),
          totalOwing: list
              .where((r) => r.closingBalance < 0)
              .fold(0, (s, r) => s + r.closingBalance.abs()),
          totalCredit: list
              .where((r) => r.closingBalance > 0)
              .fold(0, (s, r) => s + r.closingBalance),
          totalNextDue: list.fold(0, (s, r) => s + r.nextDue),
          totalRefundDue: list.fold(0, (s, r) => s + r.refundDue),
        );
      }(),
  ];

  // Daily counts sorted chronologically.
  final dates = <DateTime>{
    ...dayTaken.keys,
    ...daySkipped.keys,
    ...dayHoliday.keys,
  }.toList()
    ..sort();
  final dailyCounts = [
    for (final d in dates)
      DailyMealCount(
        date: d,
        taken: dayTaken[d] ?? 0,
        skipped: daySkipped[d] ?? 0,
        holiday: dayHoliday[d] ?? 0,
        allLocked: !(dayHasUnlocked[d] ?? false),
      ),
  ];

  return MonthlyReportBundle(
    month: monthStart,
    monthlyFee: monthlyFee,
    statements: statements,
    departments: departments,
    dailyCounts: dailyCounts,
  );
}
