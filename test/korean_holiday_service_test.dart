import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/services/korean_holiday_service.dart';

void main() {
  final service = KoreanHolidayService.instance;

  group('KoreanHolidayService fixed holidays', () {
    test('recognizes core fixed solar holidays', () {
      expect(service.getHoliday(DateTime(2026, 1, 1))?.name, '신정');
      expect(service.getHoliday(DateTime(2026, 3, 1))?.name, '삼일절');
      expect(service.getHoliday(DateTime(2026, 5, 5))?.name, '어린이날');
      expect(service.getHoliday(DateTime(2026, 6, 6))?.name, '현충일');
      expect(service.getHoliday(DateTime(2026, 8, 15))?.name, '광복절');
      expect(service.getHoliday(DateTime(2026, 10, 3))?.name, '개천절');
      expect(service.getHoliday(DateTime(2026, 10, 9))?.name, '한글날');
      expect(service.getHoliday(DateTime(2026, 12, 25))?.name, '성탄절');
      expect(service.getHoliday(DateTime(2026, 4, 2)), isNull);
    });

    test('handles 제헌절 re-designation starting 2026 and substitute holiday', () {
      expect(service.getHoliday(DateTime(2025, 7, 17)), isNull);

      final h2026 = service.getHoliday(DateTime(2026, 7, 17));
      expect(h2026, isNotNull);
      expect(h2026!.name, '제헌절');
      expect(h2026.isSubstitute, isFalse);

      // 2027-07-17 is Saturday -> 2027-07-19 (Mon) substitute holiday
      final sub2027 = service.getHoliday(DateTime(2027, 7, 19));
      expect(sub2027, isNotNull);
      expect(sub2027!.isSubstitute, isTrue);
      expect(sub2027.shortName, '대체공휴일');
      expect(sub2027.name, contains('제헌절'));
    });
  });

  group('KoreanHolidayService lunar, election, and substitute rules (2025–2030)', () {
    test('2025: overlap deduplication on 5/5 and Chuseok substitute on 10/8', () {
      expect(service.getHoliday(DateTime(2025, 1, 27))?.isTemporary, isTrue);
      expect(service.getHoliday(DateTime(2025, 1, 29))?.name, '설날');
      expect(service.getHoliday(DateTime(2025, 3, 3))?.isSubstitute, isTrue);

      final may5 = service.getHoliday(DateTime(2025, 5, 5));
      expect(may5?.name, '어린이날 · 부처님오신날');

      final may6 = service.getHoliday(DateTime(2025, 5, 6));
      expect(may6?.isSubstitute, isTrue);
      // Only 1 substitute holiday allocated for the overlap
      expect(service.getHoliday(DateTime(2025, 5, 7)), isNull);

      expect(service.getHoliday(DateTime(2025, 6, 3))?.name, '대통령선거일');
      expect(service.getHoliday(DateTime(2025, 10, 6))?.name, '추석');
      expect(service.getHoliday(DateTime(2025, 10, 8))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2025, 10, 9))?.name, '한글날');
    });

    test('2026: substitutes, local election, no substitute for 현충일 or Sat-ending Chuseok', () {
      expect(service.getHoliday(DateTime(2026, 2, 16))?.name, '설날 연휴');
      expect(service.getHoliday(DateTime(2026, 2, 17))?.name, '설날');
      expect(service.getHoliday(DateTime(2026, 2, 18))?.name, '설날 연휴');

      expect(service.getHoliday(DateTime(2026, 3, 2))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2026, 5, 24))?.name, '부처님오신날');
      expect(service.getHoliday(DateTime(2026, 5, 25))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2026, 6, 3))?.shortName, '지방선거일');

      // 현충일 (Sat 2026-06-06) has no substitute holiday
      expect(service.getHoliday(DateTime(2026, 6, 8)), isNull);

      expect(service.getHoliday(DateTime(2026, 8, 17))?.isSubstitute, isTrue);

      // Chuseok 2026-09-24(Thu)..26(Sat) has no Sunday and no overlap -> no substitute on 9/28
      expect(service.getHoliday(DateTime(2026, 9, 25))?.name, '추석');
      expect(service.getHoliday(DateTime(2026, 9, 28)), isNull);

      // 개천절 (Sat 2026-10-03) -> 2026-10-05 substitute
      expect(service.getHoliday(DateTime(2026, 10, 5))?.isSubstitute, isTrue);
    });

    test('2027–2030: Seollal/Chuseok overlaps and weekend substitutes', () {
      // 2027
      expect(service.getHoliday(DateTime(2027, 2, 9))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2027, 7, 19))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2027, 8, 16))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2027, 10, 4))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2027, 10, 11))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2027, 12, 27))?.isSubstitute, isTrue);

      // 2028: Chuseok (10/2..10/4) overlaps 개천절 (10/3) -> single substitute on 10/5
      expect(service.getHoliday(DateTime(2028, 10, 3))?.name, contains('추석'));
      expect(service.getHoliday(DateTime(2028, 10, 3))?.name, contains('개천절'));
      expect(service.getHoliday(DateTime(2028, 10, 5))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2028, 10, 6)), isNull);

      // 2029
      expect(service.getHoliday(DateTime(2029, 5, 7))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2029, 5, 21))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2029, 9, 24))?.isSubstitute, isTrue);

      // 2030
      expect(service.getHoliday(DateTime(2030, 2, 5))?.isSubstitute, isTrue);
      expect(service.getHoliday(DateTime(2030, 5, 6))?.isSubstitute, isTrue);
    });

    test('supports lunar holidays across 1950–2077', () {
      expect(service.getHoliday(DateTime(1950, 2, 17))?.name, '설날');
      expect(service.getHoliday(DateTime(1988, 2, 18))?.name, '설날');
      expect(service.getHoliday(DateTime(2000, 2, 5))?.name, '설날');
      expect(service.getHoliday(DateTime(2036, 10, 4))?.name, '추석');
      expect(service.getHoliday(DateTime(2050, 1, 23))?.name, '설날');
      expect(service.getHoliday(DateTime(2077, 1, 24))?.name, '설날');
      expect(service.getHoliday(DateTime(2077, 10, 1))?.name, '추석');
    });
  });
}
