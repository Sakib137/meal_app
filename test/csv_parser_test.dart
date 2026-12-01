import 'package:flutter_test/flutter_test.dart';
import 'package:meal_app/core/csv_parser.dart';

void main() {
  group('parseEmployeeCsv', () {
    test('parses header, quoted fields, Bangla digits, and optional department', () {
      const csv = '\uFEFFname,emp_code,phone,department\r\n'
          '"Ahmed, Rahim",E001,01712345678,IT\r\n'
          'Karim,E002,০১৮১২৩৪৫৬৭৮,\r\n'
          '\r\n'
          'Nadia,E003,+880 1912-345678\r\n';

      final rows = parseEmployeeCsv(csv);
      expect(rows, hasLength(3));

      expect(rows[0].isValid, isTrue);
      expect(rows[0].name, 'Ahmed, Rahim');
      expect(rows[0].empCode, 'E001');
      expect(rows[0].normalizedPhone, '+8801712345678');
      expect(rows[0].department, 'IT');

      expect(rows[1].isValid, isTrue);
      expect(rows[1].normalizedPhone, '+8801812345678');
      expect(rows[1].department, '');

      expect(rows[2].isValid, isTrue);
      expect(rows[2].normalizedPhone, '+8801912345678');
    });

    test('works without a header row and flags invalid rows', () {
      const csv = 'Sakib,E010,01712345678,Dev\n'
          'BadPhone,E011,12345,Dev\n'
          ',E012,01712345679,Dev\n'
          'ShortLine,E013\n';

      final rows = parseEmployeeCsv(csv);
      expect(rows, hasLength(4));
      expect(rows[0].isValid, isTrue);
      expect(rows[1].isValid, isFalse);
      expect(rows[1].validationError, contains('Invalid Bangladesh mobile'));
      expect(rows[2].isValid, isFalse);
      expect(rows[2].validationError, contains('Name'));
      expect(rows[3].isValid, isFalse);
      expect(rows[3].validationError, contains('3 columns'));
    });

    test('csvEscape quotes commas and inner quotes', () {
      expect(csvEscape('plain'), 'plain');
      expect(csvEscape('A, B'), '"A, B"');
      expect(csvEscape('He said "hi"'), '"He said ""hi"""');
    });
  });
}
