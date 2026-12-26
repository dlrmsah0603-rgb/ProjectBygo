/// 오프라인 대한민국 법정공휴일 / 대체공휴일 / 주요 선거·임시공휴일 데이터 모델 및 조회 서비스.
class KoreanHoliday {
  final DateTime date;
  final String name;
  final String shortName;
  final bool isSubstitute;
  final bool isTemporary;

  const KoreanHoliday({
    required this.date,
    required this.name,
    required this.shortName,
    this.isSubstitute = false,
    this.isTemporary = false,
  });
}

class _LunarYearDates {
  final DateTime seollal;
  final DateTime buddhaBirthday;
  final DateTime chuseok;

  const _LunarYearDates({
    required this.seollal,
    required this.buddhaBirthday,
    required this.chuseok,
  });
}

class _BaseHolidayEntry {
  final DateTime date;
  final String name;
  final String shortName;
  final bool isTemporary;
  final bool isLunarBlock; // 설날·추석 3일 연휴 여부
  final String? blockKey; // 'seollal' | 'chuseok'
  final String? sourceLabel;
  final bool eligibleForSubstitute;

  const _BaseHolidayEntry({
    required this.date,
    required this.name,
    required this.shortName,
    this.isTemporary = false,
    this.isLunarBlock = false,
    this.blockKey,
    this.sourceLabel,
    this.eligibleForSubstitute = false,
  });
}

class _SubstituteRequest {
  final DateTime anchorDate;
  final Set<DateTime> coveredDates;
  final List<String> sourceNames;

  _SubstituteRequest({
    required this.anchorDate,
    required this.coveredDates,
    required this.sourceNames,
  });
}

class KoreanHolidayService {
  KoreanHolidayService._();

  static final KoreanHolidayService instance = KoreanHolidayService._();

  final Map<int, Map<String, KoreanHoliday>> _cache = {};

  /// 2020~2035 음력 기반 공휴일(설날 당일, 부처님오신날, 추석 당일)의 양력 날짜 테이블.
  static final Map<int, _LunarYearDates> _lunarTable = {
    2020: _LunarYearDates(
      seollal: DateTime(2020, 1, 25),
      buddhaBirthday: DateTime(2020, 4, 30),
      chuseok: DateTime(2020, 10, 1),
    ),
    2021: _LunarYearDates(
      seollal: DateTime(2021, 2, 12),
      buddhaBirthday: DateTime(2021, 5, 19),
      chuseok: DateTime(2021, 9, 21),
    ),
    2022: _LunarYearDates(
      seollal: DateTime(2022, 2, 1),
      buddhaBirthday: DateTime(2022, 5, 8),
      chuseok: DateTime(2022, 9, 10),
    ),
    2023: _LunarYearDates(
      seollal: DateTime(2023, 1, 22),
      buddhaBirthday: DateTime(2023, 5, 27),
      chuseok: DateTime(2023, 9, 29),
    ),
    2024: _LunarYearDates(
      seollal: DateTime(2024, 2, 10),
      buddhaBirthday: DateTime(2024, 5, 15),
      chuseok: DateTime(2024, 9, 17),
    ),
    2025: _LunarYearDates(
      seollal: DateTime(2025, 1, 29),
      buddhaBirthday: DateTime(2025, 5, 5),
      chuseok: DateTime(2025, 10, 6),
    ),
    2026: _LunarYearDates(
      seollal: DateTime(2026, 2, 17),
      buddhaBirthday: DateTime(2026, 5, 24),
      chuseok: DateTime(2026, 9, 25),
    ),
    2027: _LunarYearDates(
      seollal: DateTime(2027, 2, 7),
      buddhaBirthday: DateTime(2027, 5, 13),
      chuseok: DateTime(2027, 9, 15),
    ),
    2028: _LunarYearDates(
      seollal: DateTime(2028, 1, 27),
      buddhaBirthday: DateTime(2028, 5, 2),
      chuseok: DateTime(2028, 10, 3),
    ),
    2029: _LunarYearDates(
      seollal: DateTime(2029, 2, 13),
      buddhaBirthday: DateTime(2029, 5, 20),
      chuseok: DateTime(2029, 9, 22),
    ),
    2030: _LunarYearDates(
      seollal: DateTime(2030, 2, 3),
      buddhaBirthday: DateTime(2030, 5, 9),
      chuseok: DateTime(2030, 9, 12),
    ),
    2031: _LunarYearDates(
      seollal: DateTime(2031, 1, 23),
      buddhaBirthday: DateTime(2031, 5, 28),
      chuseok: DateTime(2031, 10, 1),
    ),
    2032: _LunarYearDates(
      seollal: DateTime(2032, 2, 11),
      buddhaBirthday: DateTime(2032, 5, 16),
      chuseok: DateTime(2032, 9, 19),
    ),
    2033: _LunarYearDates(
      seollal: DateTime(2033, 1, 31),
      buddhaBirthday: DateTime(2033, 5, 6),
      chuseok: DateTime(2033, 9, 8),
    ),
    2034: _LunarYearDates(
      seollal: DateTime(2034, 2, 19),
      buddhaBirthday: DateTime(2034, 5, 25),
      chuseok: DateTime(2034, 9, 27),
    ),
    2035: _LunarYearDates(
      seollal: DateTime(2035, 2, 8),
      buddhaBirthday: DateTime(2035, 5, 15),
      chuseok: DateTime(2035, 9, 16),
    ),
  };

  /// 확정된 공직선거일 및 임시공휴일 목록.
  static final Map<String, ({String name, String shortName})>
      _specialHolidays = {
    '2020-04-15': (name: '국회의원선거일', shortName: '국회의원선거'),
    '2020-08-17': (name: '임시공휴일', shortName: '임시공휴일'),
    '2022-03-09': (name: '대통령선거일', shortName: '대통령선거'),
    '2022-06-01': (name: '지방선거일', shortName: '지방선거일'),
    '2023-10-02': (name: '임시공휴일', shortName: '임시공휴일'),
    '2024-04-10': (name: '국회의원선거일', shortName: '국회의원선거'),
    '2024-10-01': (name: '임시공휴일 (국군의 날)', shortName: '임시공휴일'),
    '2025-01-27': (name: '임시공휴일', shortName: '임시공휴일'),
    '2025-06-03': (name: '대통령선거일', shortName: '대통령선거'),
    '2026-06-03': (name: '제9회 전국동시지방선거일', shortName: '지방선거일'),
    '2028-04-12': (name: '국회의원선거일', shortName: '국회의원선거'),
    '2030-06-05': (name: '지방선거일', shortName: '지방선거일'),
  };

  static String _key(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// 지정한 날짜가 공휴일이면 [KoreanHoliday]를, 아니면 `null`을 반환합니다.
  KoreanHoliday? getHoliday(DateTime date) {
    final normalized = _dateOnly(date);
    final yearMap = _getOrBuildYearMap(normalized.year);
    return yearMap[_key(normalized)];
  }

  /// 지정한 날짜가 대한민국 공휴일인지 반환합니다.
  bool isHoliday(DateTime date) => getHoliday(date) != null;

  /// 지정한 연도의 모든 대한민국 공휴일 맵(날짜 -> [KoreanHoliday])을 반환합니다.
  Map<DateTime, KoreanHoliday> getHolidaysForYear(int year) {
    final yearMap = _getOrBuildYearMap(year);
    return {
      for (final holiday in yearMap.values) holiday.date: holiday,
    };
  }

  Map<String, KoreanHoliday> _getOrBuildYearMap(int year) {
    return _cache.putIfAbsent(year, () => _buildYearMap(year));
  }

  Map<String, KoreanHoliday> _buildYearMap(int year) {
    final baseEntries = <_BaseHolidayEntry>[
      _BaseHolidayEntry(
        date: DateTime(year, 1, 1),
        name: '신정',
        shortName: '신정',
        sourceLabel: '신정',
        eligibleForSubstitute: false,
      ),
      _BaseHolidayEntry(
        date: DateTime(year, 3, 1),
        name: '삼일절',
        shortName: '삼일절',
        sourceLabel: '삼일절',
        eligibleForSubstitute: year >= 2022,
      ),
      _BaseHolidayEntry(
        date: DateTime(year, 5, 5),
        name: '어린이날',
        shortName: '어린이날',
        sourceLabel: '어린이날',
        eligibleForSubstitute: true,
      ),
      _BaseHolidayEntry(
        date: DateTime(year, 6, 6),
        name: '현충일',
        shortName: '현충일',
        sourceLabel: '현충일',
        eligibleForSubstitute: false,
      ),
      if (year >= 2026)
        _BaseHolidayEntry(
          date: DateTime(year, 7, 17),
          name: '제헌절',
          shortName: '제헌절',
          sourceLabel: '제헌절',
          eligibleForSubstitute: true,
        ),
      _BaseHolidayEntry(
        date: DateTime(year, 8, 15),
        name: '광복절',
        shortName: '광복절',
        sourceLabel: '광복절',
        eligibleForSubstitute: year >= 2021,
      ),
      _BaseHolidayEntry(
        date: DateTime(year, 10, 3),
        name: '개천절',
        shortName: '개천절',
        sourceLabel: '개천절',
        eligibleForSubstitute: year >= 2021,
      ),
      _BaseHolidayEntry(
        date: DateTime(year, 10, 9),
        name: '한글날',
        shortName: '한글날',
        sourceLabel: '한글날',
        eligibleForSubstitute: year >= 2021,
      ),
      _BaseHolidayEntry(
        date: DateTime(year, 12, 25),
        name: '성탄절',
        shortName: '성탄절',
        sourceLabel: '성탄절',
        eligibleForSubstitute: year >= 2023,
      ),
    ];

    final lunar = _lunarTable[year];
    if (lunar != null) {
      for (final offset in const [-1, 0, 1]) {
        final d = lunar.seollal.add(Duration(days: offset));
        baseEntries.add(
          _BaseHolidayEntry(
            date: _dateOnly(d),
            name: offset == 0 ? '설날' : '설날 연휴',
            shortName: offset == 0 ? '설날' : '설날 연휴',
            isLunarBlock: true,
            blockKey: 'seollal',
            sourceLabel: '설날',
            eligibleForSubstitute: true,
          ),
        );
      }

      baseEntries.add(
        _BaseHolidayEntry(
          date: _dateOnly(lunar.buddhaBirthday),
          name: '부처님오신날',
          shortName: '부처님오신날',
          sourceLabel: '부처님오신날',
          eligibleForSubstitute: year >= 2023,
        ),
      );

      for (final offset in const [-1, 0, 1]) {
        final d = lunar.chuseok.add(Duration(days: offset));
        baseEntries.add(
          _BaseHolidayEntry(
            date: _dateOnly(d),
            name: offset == 0 ? '추석' : '추석 연휴',
            shortName: offset == 0 ? '추석' : '추석 연휴',
            isLunarBlock: true,
            blockKey: 'chuseok',
            sourceLabel: '추석',
            eligibleForSubstitute: true,
          ),
        );
      }
    }

    for (final entry in _specialHolidays.entries) {
      final parsedYear = int.tryParse(entry.key.substring(0, 4));
      if (parsedYear != year) continue;
      final parts = entry.key.split('-');
      final d = DateTime(
        int.parse(parts[0]),
        int.parse(parts[1]),
        int.parse(parts[2]),
      );
      baseEntries.add(
        _BaseHolidayEntry(
          date: d,
          name: entry.value.name,
          shortName: entry.value.shortName,
          isTemporary: true,
          eligibleForSubstitute: false,
        ),
      );
    }

    // 날짜별 기본 공휴일 묶기
    final entriesByDate = <String, List<_BaseHolidayEntry>>{};
    for (final e in baseEntries) {
      if (e.date.year != year) continue;
      entriesByDate.putIfAbsent(_key(e.date), () => []).add(e);
    }

    final result = <String, KoreanHoliday>{};
    for (final mapEntry in entriesByDate.entries) {
      final list = mapEntry.value;
      final date = list.first.date;
      if (list.length == 1) {
        final item = list.first;
        result[mapEntry.key] = KoreanHoliday(
          date: date,
          name: item.name,
          shortName: item.shortName,
          isTemporary: item.isTemporary,
        );
      } else {
        final combinedName = list.map((e) => e.name).toSet().join(' · ');
        final combinedShort = _combineShortNames(list);
        result[mapEntry.key] = KoreanHoliday(
          date: date,
          name: combinedName,
          shortName: combinedShort,
          isTemporary: list.every((e) => e.isTemporary),
        );
      }
    }

    // 대체공휴일 계산 (관공서의 공휴일에 관한 규정 제3조)
    final requests = <_SubstituteRequest>[];

    // 1) 설날·추석 3일 연휴 블록: 일요일 또는 다른 공휴일과 겹칠 때 1일 부여
    final blockGroups = <String, List<_BaseHolidayEntry>>{};
    for (final e in baseEntries) {
      if (e.isLunarBlock && e.blockKey != null && e.date.year == year) {
        blockGroups.putIfAbsent(e.blockKey!, () => []).add(e);
      }
    }
    for (final block in blockGroups.values) {
      block.sort((a, b) => a.date.compareTo(b.date));
      final covered = block.map((e) => e.date).toSet();
      final hasSunday = block.any((e) => e.date.weekday == DateTime.sunday);
      final overlapNames = <String>[];
      for (final e in block) {
        final sameDayEntries = entriesByDate[_key(e.date)] ?? const [];
        for (final other in sameDayEntries) {
          if (other.blockKey != e.blockKey) {
            final label = other.sourceLabel ?? other.name;
            if (!overlapNames.contains(label)) overlapNames.add(label);
          }
        }
      }

      if (hasSunday || overlapNames.isNotEmpty) {
        final blockLabel = block.first.sourceLabel ?? block.first.name;
        requests.add(
          _SubstituteRequest(
            anchorDate: block.last.date,
            coveredDates: covered,
            sourceNames: [blockLabel, ...overlapNames],
          ),
        );
      }
    }

    // 2) 단일 공휴일: 토요일·일요일 또는 다른 공휴일과 겹칠 때 1일 부여
    // 이미 같은 날짜를 커버하는 대체공휴일 요청이 있으면 중복 부여하지 않고 원인 명칭만 병합
    for (final e in baseEntries) {
      if (e.isLunarBlock || !e.eligibleForSubstitute || e.date.year != year) {
        continue;
      }
      final sameDayEntries = entriesByDate[_key(e.date)] ?? const [];
      final overlapsOther = sameDayEntries.length > 1;
      final isWeekend =
          e.date.weekday == DateTime.saturday || e.date.weekday == DateTime.sunday;

      if (!isWeekend && !overlapsOther) continue;

      final label = e.sourceLabel ?? e.name;
      _SubstituteRequest? existing;
      for (final req in requests) {
        if (req.coveredDates.contains(e.date)) {
          existing = req;
          break;
        }
      }
      if (existing != null) {
        if (!existing.sourceNames.contains(label)) {
          existing.sourceNames.add(label);
        }
      } else {
        requests.add(
          _SubstituteRequest(
            anchorDate: e.date,
            coveredDates: {e.date},
            sourceNames: [label],
          ),
        );
      }
    }

    requests.sort((a, b) => a.anchorDate.compareTo(b.anchorDate));

    for (final req in requests) {
      var candidate = req.anchorDate.add(const Duration(days: 1));
      while (candidate.weekday == DateTime.saturday ||
          candidate.weekday == DateTime.sunday ||
          result.containsKey(_key(candidate))) {
        candidate = candidate.add(const Duration(days: 1));
      }
      if (candidate.year != year) continue;
      final sourceText = req.sourceNames.join(' · ');
      result[_key(candidate)] = KoreanHoliday(
        date: _dateOnly(candidate),
        name: '대체공휴일 ($sourceText)',
        shortName: '대체공휴일',
        isSubstitute: true,
      );
    }

    return result;
  }

  static String _combineShortNames(List<_BaseHolidayEntry> entries) {
    final labels = entries.map((e) {
      final s = e.shortName;
      if (s == '부처님오신날') return '석가';
      if (s == '설날 연휴') return '설연휴';
      if (s == '추석 연휴') return '추석연휴';
      return s;
    }).toSet();
    return labels.join('·');
  }
}
