import 'package:flutter_test/flutter_test.dart';
import 'package:meal_app/core/phone.dart';

void main() {
  group('normalizeBdPhone', () {
    const want = '+8801712345678';

    for (final input in [
      '01712345678',
      '1712345678',
      '8801712345678',
      '+8801712345678',
      '008801712345678',
      ' 01712-345678 ',
      '+880 1712 345 678',
      '(017) 1234.5678',
      '০১৭১২৩৪৫৬৭৮', // Bangla digits
    ]) {
      test('accepts "$input"', () => expect(normalizeBdPhone(input), want));
    }

    for (final input in [
      null,
      '',
      '0171234567', // too short
      '017123456789', // too long
      '01212345678', // 012 is not a mobile operator
      '01112345678',
      '+911712345678', // other country
      '+88017123456+78',
      '0171234567a',
      'user1@gmail.com',
    ]) {
      test('rejects "$input"', () => expect(normalizeBdPhone(input), isNull));
    }

    test('every operator prefix 013-019 is accepted', () {
      for (var op = 3; op <= 9; op++) {
        expect(normalizeBdPhone('01${op}12345678'), '+8801${op}12345678');
      }
    });
  });

  test('displayBdPhone', () {
    expect(displayBdPhone('+8801712345678'), '01712-345678');
    expect(displayBdPhone(null), '');
    expect(displayBdPhone('weird'), 'weird');
  });
}
