import 'package:flutter_test/flutter_test.dart';
import 'package:meal_app/core/utils.dart';

/// Builds a UTC instant from a Dhaka wall-clock time (Dhaka = UTC+6).
DateTime dhaka(int y, int m, int d, int h, [int min = 0]) =>
    DateTime.utc(y, m, d, h, min).subtract(const Duration(hours: 6));

void main() {
  group('Dhaka time', () {
    test('dhakaToday rolls over at Dhaka midnight, not UTC midnight', () {
      // 18:30 UTC on 1 Dec = 00:30 on 2 Dec in Dhaka.
      expect(dhakaToday(DateTime.utc(2026, 12, 1, 18, 30)), DateTime(2026, 12, 2));
      // 17:59 UTC on 1 Dec = 23:59 on 1 Dec in Dhaka.
      expect(dhakaToday(DateTime.utc(2026, 12, 1, 17, 59)), DateTime(2026, 12, 1));
    });

    test('result does not depend on the phone time zone offset', () {
      final instant = dhaka(2026, 12, 1, 12, 59);
      expect(dhakaNow(instant.toLocal()).hour, 12);
      expect(dhakaNow(instant).hour, 12);
    });
  });

  group('employeeCanEdit (11 AM rule)', () {
    final today = DateTime(2026, 12, 1);

    test('today before 11 AM is editable', () {
      expect(employeeCanEdit(today, now: dhaka(2026, 12, 1, 10, 59)), isTrue);
    });

    test('today at exactly 11:00 AM is closed', () {
      expect(employeeCanEdit(today, now: dhaka(2026, 12, 1, 11, 0)), isFalse);
    });

    test('today in the afternoon is closed', () {
      expect(employeeCanEdit(today, now: dhaka(2026, 12, 1, 12, 30)), isFalse);
    });

    test('tomorrow is editable even late at night', () {
      expect(
        employeeCanEdit(DateTime(2026, 12, 2), now: dhaka(2026, 12, 1, 23, 59)),
        isTrue,
      );
    });

    test('past days are never editable', () {
      expect(
        employeeCanEdit(DateTime(2026, 11, 30), now: dhaka(2026, 12, 1, 8)),
        isFalse,
      );
    });

    test('just after Dhaka midnight the new day is editable', () {
      // 18:05 UTC on 1 Dec is 00:05 on 2 Dec in Dhaka.
      expect(
        employeeCanEdit(DateTime(2026, 12, 2), now: DateTime.utc(2026, 12, 1, 18, 5)),
        isTrue,
      );
      expect(
        employeeCanEdit(DateTime(2026, 12, 1), now: DateTime.utc(2026, 12, 1, 18, 5)),
        isFalse,
      );
    });
  });
}
