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

  /// 1950~2077 음력 기반 공휴일(설날 당일, 부처님오신날, 추석 당일)의 양력 날짜 테이블.
  static final Map<int, _LunarYearDates> _lunarTable = {
    1950: _LunarYearDates(
      seollal: DateTime(1950, 2, 17),
      buddhaBirthday: DateTime(1950, 5, 24),
      chuseok: DateTime(1950, 9, 26),
    ),
    1951: _LunarYearDates(
      seollal: DateTime(1951, 2, 6),
      buddhaBirthday: DateTime(1951, 5, 13),
      chuseok: DateTime(1951, 9, 15),
    ),
    1952: _LunarYearDates(
      seollal: DateTime(1952, 1, 27),
      buddhaBirthday: DateTime(1952, 5, 1),
      chuseok: DateTime(1952, 10, 3),
    ),
    1953: _LunarYearDates(
      seollal: DateTime(1953, 2, 14),
      buddhaBirthday: DateTime(1953, 5, 20),
      chuseok: DateTime(1953, 9, 22),
    ),
    1954: _LunarYearDates(
      seollal: DateTime(1954, 2, 4),
      buddhaBirthday: DateTime(1954, 5, 10),
      chuseok: DateTime(1954, 9, 11),
    ),
    1955: _LunarYearDates(
      seollal: DateTime(1955, 1, 24),
      buddhaBirthday: DateTime(1955, 5, 29),
      chuseok: DateTime(1955, 9, 30),
    ),
    1956: _LunarYearDates(
      seollal: DateTime(1956, 2, 12),
      buddhaBirthday: DateTime(1956, 5, 17),
      chuseok: DateTime(1956, 9, 19),
    ),
    1957: _LunarYearDates(
      seollal: DateTime(1957, 1, 31),
      buddhaBirthday: DateTime(1957, 5, 7),
      chuseok: DateTime(1957, 9, 8),
    ),
    1958: _LunarYearDates(
      seollal: DateTime(1958, 2, 19),
      buddhaBirthday: DateTime(1958, 5, 26),
      chuseok: DateTime(1958, 9, 27),
    ),
    1959: _LunarYearDates(
      seollal: DateTime(1959, 2, 8),
      buddhaBirthday: DateTime(1959, 5, 15),
      chuseok: DateTime(1959, 9, 17),
    ),
    1960: _LunarYearDates(
      seollal: DateTime(1960, 1, 28),
      buddhaBirthday: DateTime(1960, 5, 3),
      chuseok: DateTime(1960, 10, 5),
    ),
    1961: _LunarYearDates(
      seollal: DateTime(1961, 2, 15),
      buddhaBirthday: DateTime(1961, 5, 22),
      chuseok: DateTime(1961, 9, 24),
    ),
    1962: _LunarYearDates(
      seollal: DateTime(1962, 2, 5),
      buddhaBirthday: DateTime(1962, 5, 11),
      chuseok: DateTime(1962, 9, 13),
    ),
    1963: _LunarYearDates(
      seollal: DateTime(1963, 1, 25),
      buddhaBirthday: DateTime(1963, 5, 1),
      chuseok: DateTime(1963, 10, 2),
    ),
    1964: _LunarYearDates(
      seollal: DateTime(1964, 2, 13),
      buddhaBirthday: DateTime(1964, 5, 19),
      chuseok: DateTime(1964, 9, 20),
    ),
    1965: _LunarYearDates(
      seollal: DateTime(1965, 2, 2),
      buddhaBirthday: DateTime(1965, 5, 8),
      chuseok: DateTime(1965, 9, 10),
    ),
    1966: _LunarYearDates(
      seollal: DateTime(1966, 1, 22),
      buddhaBirthday: DateTime(1966, 5, 27),
      chuseok: DateTime(1966, 9, 29),
    ),
    1967: _LunarYearDates(
      seollal: DateTime(1967, 2, 9),
      buddhaBirthday: DateTime(1967, 5, 16),
      chuseok: DateTime(1967, 9, 18),
    ),
    1968: _LunarYearDates(
      seollal: DateTime(1968, 1, 30),
      buddhaBirthday: DateTime(1968, 5, 5),
      chuseok: DateTime(1968, 10, 6),
    ),
    1969: _LunarYearDates(
      seollal: DateTime(1969, 2, 17),
      buddhaBirthday: DateTime(1969, 5, 23),
      chuseok: DateTime(1969, 9, 26),
    ),
    1970: _LunarYearDates(
      seollal: DateTime(1970, 2, 6),
      buddhaBirthday: DateTime(1970, 5, 12),
      chuseok: DateTime(1970, 9, 15),
    ),
    1971: _LunarYearDates(
      seollal: DateTime(1971, 1, 27),
      buddhaBirthday: DateTime(1971, 5, 2),
      chuseok: DateTime(1971, 10, 3),
    ),
    1972: _LunarYearDates(
      seollal: DateTime(1972, 2, 15),
      buddhaBirthday: DateTime(1972, 5, 20),
      chuseok: DateTime(1972, 9, 22),
    ),
    1973: _LunarYearDates(
      seollal: DateTime(1973, 2, 3),
      buddhaBirthday: DateTime(1973, 5, 10),
      chuseok: DateTime(1973, 9, 11),
    ),
    1974: _LunarYearDates(
      seollal: DateTime(1974, 1, 23),
      buddhaBirthday: DateTime(1974, 4, 29),
      chuseok: DateTime(1974, 9, 30),
    ),
    1975: _LunarYearDates(
      seollal: DateTime(1975, 2, 11),
      buddhaBirthday: DateTime(1975, 5, 18),
      chuseok: DateTime(1975, 9, 20),
    ),
    1976: _LunarYearDates(
      seollal: DateTime(1976, 1, 31),
      buddhaBirthday: DateTime(1976, 5, 6),
      chuseok: DateTime(1976, 9, 8),
    ),
    1977: _LunarYearDates(
      seollal: DateTime(1977, 2, 18),
      buddhaBirthday: DateTime(1977, 5, 25),
      chuseok: DateTime(1977, 9, 27),
    ),
    1978: _LunarYearDates(
      seollal: DateTime(1978, 2, 7),
      buddhaBirthday: DateTime(1978, 5, 14),
      chuseok: DateTime(1978, 9, 17),
    ),
    1979: _LunarYearDates(
      seollal: DateTime(1979, 1, 28),
      buddhaBirthday: DateTime(1979, 5, 3),
      chuseok: DateTime(1979, 10, 5),
    ),
    1980: _LunarYearDates(
      seollal: DateTime(1980, 2, 16),
      buddhaBirthday: DateTime(1980, 5, 21),
      chuseok: DateTime(1980, 9, 23),
    ),
    1981: _LunarYearDates(
      seollal: DateTime(1981, 2, 5),
      buddhaBirthday: DateTime(1981, 5, 11),
      chuseok: DateTime(1981, 9, 12),
    ),
    1982: _LunarYearDates(
      seollal: DateTime(1982, 1, 25),
      buddhaBirthday: DateTime(1982, 5, 1),
      chuseok: DateTime(1982, 10, 1),
    ),
    1983: _LunarYearDates(
      seollal: DateTime(1983, 2, 13),
      buddhaBirthday: DateTime(1983, 5, 20),
      chuseok: DateTime(1983, 9, 21),
    ),
    1984: _LunarYearDates(
      seollal: DateTime(1984, 2, 2),
      buddhaBirthday: DateTime(1984, 5, 8),
      chuseok: DateTime(1984, 9, 10),
    ),
    1985: _LunarYearDates(
      seollal: DateTime(1985, 1, 21),
      buddhaBirthday: DateTime(1985, 4, 27),
      chuseok: DateTime(1985, 8, 30),
    ),
    1986: _LunarYearDates(
      seollal: DateTime(1986, 2, 9),
      buddhaBirthday: DateTime(1986, 5, 16),
      chuseok: DateTime(1986, 9, 18),
    ),
    1987: _LunarYearDates(
      seollal: DateTime(1987, 1, 29),
      buddhaBirthday: DateTime(1987, 5, 5),
      chuseok: DateTime(1987, 10, 7),
    ),
    1988: _LunarYearDates(
      seollal: DateTime(1988, 2, 18),
      buddhaBirthday: DateTime(1988, 5, 23),
      chuseok: DateTime(1988, 9, 25),
    ),
    1989: _LunarYearDates(
      seollal: DateTime(1989, 2, 6),
      buddhaBirthday: DateTime(1989, 5, 12),
      chuseok: DateTime(1989, 9, 14),
    ),
    1990: _LunarYearDates(
      seollal: DateTime(1990, 1, 27),
      buddhaBirthday: DateTime(1990, 5, 2),
      chuseok: DateTime(1990, 10, 3),
    ),
    1991: _LunarYearDates(
      seollal: DateTime(1991, 2, 15),
      buddhaBirthday: DateTime(1991, 5, 21),
      chuseok: DateTime(1991, 9, 22),
    ),
    1992: _LunarYearDates(
      seollal: DateTime(1992, 2, 4),
      buddhaBirthday: DateTime(1992, 5, 10),
      chuseok: DateTime(1992, 9, 11),
    ),
    1993: _LunarYearDates(
      seollal: DateTime(1993, 1, 23),
      buddhaBirthday: DateTime(1993, 5, 28),
      chuseok: DateTime(1993, 9, 30),
    ),
    1994: _LunarYearDates(
      seollal: DateTime(1994, 2, 10),
      buddhaBirthday: DateTime(1994, 5, 18),
      chuseok: DateTime(1994, 9, 20),
    ),
    1995: _LunarYearDates(
      seollal: DateTime(1995, 1, 31),
      buddhaBirthday: DateTime(1995, 5, 7),
      chuseok: DateTime(1995, 9, 9),
    ),
    1996: _LunarYearDates(
      seollal: DateTime(1996, 2, 19),
      buddhaBirthday: DateTime(1996, 5, 24),
      chuseok: DateTime(1996, 9, 27),
    ),
    1997: _LunarYearDates(
      seollal: DateTime(1997, 2, 8),
      buddhaBirthday: DateTime(1997, 5, 14),
      chuseok: DateTime(1997, 9, 16),
    ),
    1998: _LunarYearDates(
      seollal: DateTime(1998, 1, 28),
      buddhaBirthday: DateTime(1998, 5, 3),
      chuseok: DateTime(1998, 10, 5),
    ),
    1999: _LunarYearDates(
      seollal: DateTime(1999, 2, 16),
      buddhaBirthday: DateTime(1999, 5, 22),
      chuseok: DateTime(1999, 9, 24),
    ),
    2000: _LunarYearDates(
      seollal: DateTime(2000, 2, 5),
      buddhaBirthday: DateTime(2000, 5, 11),
      chuseok: DateTime(2000, 9, 12),
    ),
    2001: _LunarYearDates(
      seollal: DateTime(2001, 1, 24),
      buddhaBirthday: DateTime(2001, 5, 1),
      chuseok: DateTime(2001, 10, 1),
    ),
    2002: _LunarYearDates(
      seollal: DateTime(2002, 2, 12),
      buddhaBirthday: DateTime(2002, 5, 19),
      chuseok: DateTime(2002, 9, 21),
    ),
    2003: _LunarYearDates(
      seollal: DateTime(2003, 2, 1),
      buddhaBirthday: DateTime(2003, 5, 8),
      chuseok: DateTime(2003, 9, 11),
    ),
    2004: _LunarYearDates(
      seollal: DateTime(2004, 1, 22),
      buddhaBirthday: DateTime(2004, 5, 26),
      chuseok: DateTime(2004, 9, 28),
    ),
    2005: _LunarYearDates(
      seollal: DateTime(2005, 2, 9),
      buddhaBirthday: DateTime(2005, 5, 15),
      chuseok: DateTime(2005, 9, 18),
    ),
    2006: _LunarYearDates(
      seollal: DateTime(2006, 1, 29),
      buddhaBirthday: DateTime(2006, 5, 5),
      chuseok: DateTime(2006, 10, 6),
    ),
    2007: _LunarYearDates(
      seollal: DateTime(2007, 2, 18),
      buddhaBirthday: DateTime(2007, 5, 24),
      chuseok: DateTime(2007, 9, 25),
    ),
    2008: _LunarYearDates(
      seollal: DateTime(2008, 2, 7),
      buddhaBirthday: DateTime(2008, 5, 12),
      chuseok: DateTime(2008, 9, 14),
    ),
    2009: _LunarYearDates(
      seollal: DateTime(2009, 1, 26),
      buddhaBirthday: DateTime(2009, 5, 2),
      chuseok: DateTime(2009, 10, 3),
    ),
    2010: _LunarYearDates(
      seollal: DateTime(2010, 2, 14),
      buddhaBirthday: DateTime(2010, 5, 21),
      chuseok: DateTime(2010, 9, 22),
    ),
    2011: _LunarYearDates(
      seollal: DateTime(2011, 2, 3),
      buddhaBirthday: DateTime(2011, 5, 10),
      chuseok: DateTime(2011, 9, 12),
    ),
    2012: _LunarYearDates(
      seollal: DateTime(2012, 1, 23),
      buddhaBirthday: DateTime(2012, 5, 28),
      chuseok: DateTime(2012, 9, 30),
    ),
    2013: _LunarYearDates(
      seollal: DateTime(2013, 2, 10),
      buddhaBirthday: DateTime(2013, 5, 17),
      chuseok: DateTime(2013, 9, 19),
    ),
    2014: _LunarYearDates(
      seollal: DateTime(2014, 1, 31),
      buddhaBirthday: DateTime(2014, 5, 6),
      chuseok: DateTime(2014, 9, 8),
    ),
    2015: _LunarYearDates(
      seollal: DateTime(2015, 2, 19),
      buddhaBirthday: DateTime(2015, 5, 25),
      chuseok: DateTime(2015, 9, 27),
    ),
    2016: _LunarYearDates(
      seollal: DateTime(2016, 2, 8),
      buddhaBirthday: DateTime(2016, 5, 14),
      chuseok: DateTime(2016, 9, 15),
    ),
    2017: _LunarYearDates(
      seollal: DateTime(2017, 1, 28),
      buddhaBirthday: DateTime(2017, 5, 3),
      chuseok: DateTime(2017, 10, 4),
    ),
    2018: _LunarYearDates(
      seollal: DateTime(2018, 2, 16),
      buddhaBirthday: DateTime(2018, 5, 22),
      chuseok: DateTime(2018, 9, 24),
    ),
    2019: _LunarYearDates(
      seollal: DateTime(2019, 2, 5),
      buddhaBirthday: DateTime(2019, 5, 12),
      chuseok: DateTime(2019, 9, 13),
    ),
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
    2036: _LunarYearDates(
      seollal: DateTime(2036, 1, 28),
      buddhaBirthday: DateTime(2036, 5, 3),
      chuseok: DateTime(2036, 10, 4),
    ),
    2037: _LunarYearDates(
      seollal: DateTime(2037, 2, 15),
      buddhaBirthday: DateTime(2037, 5, 22),
      chuseok: DateTime(2037, 9, 24),
    ),
    2038: _LunarYearDates(
      seollal: DateTime(2038, 2, 4),
      buddhaBirthday: DateTime(2038, 5, 11),
      chuseok: DateTime(2038, 9, 13),
    ),
    2039: _LunarYearDates(
      seollal: DateTime(2039, 1, 24),
      buddhaBirthday: DateTime(2039, 4, 30),
      chuseok: DateTime(2039, 10, 2),
    ),
    2040: _LunarYearDates(
      seollal: DateTime(2040, 2, 12),
      buddhaBirthday: DateTime(2040, 5, 18),
      chuseok: DateTime(2040, 9, 21),
    ),
    2041: _LunarYearDates(
      seollal: DateTime(2041, 2, 1),
      buddhaBirthday: DateTime(2041, 5, 7),
      chuseok: DateTime(2041, 9, 10),
    ),
    2042: _LunarYearDates(
      seollal: DateTime(2042, 1, 22),
      buddhaBirthday: DateTime(2042, 5, 26),
      chuseok: DateTime(2042, 9, 28),
    ),
    2043: _LunarYearDates(
      seollal: DateTime(2043, 2, 10),
      buddhaBirthday: DateTime(2043, 5, 16),
      chuseok: DateTime(2043, 9, 17),
    ),
    2044: _LunarYearDates(
      seollal: DateTime(2044, 1, 30),
      buddhaBirthday: DateTime(2044, 5, 5),
      chuseok: DateTime(2044, 10, 5),
    ),
    2045: _LunarYearDates(
      seollal: DateTime(2045, 2, 17),
      buddhaBirthday: DateTime(2045, 5, 24),
      chuseok: DateTime(2045, 9, 25),
    ),
    2046: _LunarYearDates(
      seollal: DateTime(2046, 2, 6),
      buddhaBirthday: DateTime(2046, 5, 13),
      chuseok: DateTime(2046, 9, 15),
    ),
    2047: _LunarYearDates(
      seollal: DateTime(2047, 1, 26),
      buddhaBirthday: DateTime(2047, 5, 2),
      chuseok: DateTime(2047, 10, 4),
    ),
    2048: _LunarYearDates(
      seollal: DateTime(2048, 2, 14),
      buddhaBirthday: DateTime(2048, 5, 20),
      chuseok: DateTime(2048, 9, 22),
    ),
    2049: _LunarYearDates(
      seollal: DateTime(2049, 2, 2),
      buddhaBirthday: DateTime(2049, 5, 9),
      chuseok: DateTime(2049, 9, 11),
    ),
    2050: _LunarYearDates(
      seollal: DateTime(2050, 1, 23),
      buddhaBirthday: DateTime(2050, 5, 28),
      chuseok: DateTime(2050, 9, 30),
    ),
    2051: _LunarYearDates(
      seollal: DateTime(2051, 2, 11),
      buddhaBirthday: DateTime(2051, 5, 17),
      chuseok: DateTime(2051, 9, 19),
    ),
    2052: _LunarYearDates(
      seollal: DateTime(2052, 2, 1),
      buddhaBirthday: DateTime(2052, 5, 6),
      chuseok: DateTime(2052, 9, 7),
    ),
    2053: _LunarYearDates(
      seollal: DateTime(2053, 2, 19),
      buddhaBirthday: DateTime(2053, 5, 25),
      chuseok: DateTime(2053, 9, 26),
    ),
    2054: _LunarYearDates(
      seollal: DateTime(2054, 2, 8),
      buddhaBirthday: DateTime(2054, 5, 15),
      chuseok: DateTime(2054, 9, 16),
    ),
    2055: _LunarYearDates(
      seollal: DateTime(2055, 1, 28),
      buddhaBirthday: DateTime(2055, 5, 4),
      chuseok: DateTime(2055, 10, 5),
    ),
    2056: _LunarYearDates(
      seollal: DateTime(2056, 2, 15),
      buddhaBirthday: DateTime(2056, 5, 22),
      chuseok: DateTime(2056, 9, 24),
    ),
    2057: _LunarYearDates(
      seollal: DateTime(2057, 2, 4),
      buddhaBirthday: DateTime(2057, 5, 11),
      chuseok: DateTime(2057, 9, 13),
    ),
    2058: _LunarYearDates(
      seollal: DateTime(2058, 1, 24),
      buddhaBirthday: DateTime(2058, 4, 30),
      chuseok: DateTime(2058, 10, 2),
    ),
    2059: _LunarYearDates(
      seollal: DateTime(2059, 2, 12),
      buddhaBirthday: DateTime(2059, 5, 19),
      chuseok: DateTime(2059, 9, 21),
    ),
    2060: _LunarYearDates(
      seollal: DateTime(2060, 2, 2),
      buddhaBirthday: DateTime(2060, 5, 7),
      chuseok: DateTime(2060, 9, 9),
    ),
    2061: _LunarYearDates(
      seollal: DateTime(2061, 1, 22),
      buddhaBirthday: DateTime(2061, 5, 26),
      chuseok: DateTime(2061, 9, 28),
    ),
    2062: _LunarYearDates(
      seollal: DateTime(2062, 2, 9),
      buddhaBirthday: DateTime(2062, 5, 16),
      chuseok: DateTime(2062, 9, 17),
    ),
    2063: _LunarYearDates(
      seollal: DateTime(2063, 1, 29),
      buddhaBirthday: DateTime(2063, 5, 5),
      chuseok: DateTime(2063, 10, 6),
    ),
    2064: _LunarYearDates(
      seollal: DateTime(2064, 2, 17),
      buddhaBirthday: DateTime(2064, 5, 23),
      chuseok: DateTime(2064, 9, 25),
    ),
    2065: _LunarYearDates(
      seollal: DateTime(2065, 2, 5),
      buddhaBirthday: DateTime(2065, 5, 12),
      chuseok: DateTime(2065, 9, 15),
    ),
    2066: _LunarYearDates(
      seollal: DateTime(2066, 1, 26),
      buddhaBirthday: DateTime(2066, 5, 1),
      chuseok: DateTime(2066, 10, 3),
    ),
    2067: _LunarYearDates(
      seollal: DateTime(2067, 2, 14),
      buddhaBirthday: DateTime(2067, 5, 20),
      chuseok: DateTime(2067, 9, 23),
    ),
    2068: _LunarYearDates(
      seollal: DateTime(2068, 2, 3),
      buddhaBirthday: DateTime(2068, 5, 9),
      chuseok: DateTime(2068, 9, 11),
    ),
    2069: _LunarYearDates(
      seollal: DateTime(2069, 1, 23),
      buddhaBirthday: DateTime(2069, 4, 28),
      chuseok: DateTime(2069, 9, 29),
    ),
    2070: _LunarYearDates(
      seollal: DateTime(2070, 2, 11),
      buddhaBirthday: DateTime(2070, 5, 17),
      chuseok: DateTime(2070, 9, 19),
    ),
    2071: _LunarYearDates(
      seollal: DateTime(2071, 1, 31),
      buddhaBirthday: DateTime(2071, 5, 7),
      chuseok: DateTime(2071, 9, 8),
    ),
    2072: _LunarYearDates(
      seollal: DateTime(2072, 2, 19),
      buddhaBirthday: DateTime(2072, 5, 25),
      chuseok: DateTime(2072, 9, 26),
    ),
    2073: _LunarYearDates(
      seollal: DateTime(2073, 2, 7),
      buddhaBirthday: DateTime(2073, 5, 14),
      chuseok: DateTime(2073, 9, 16),
    ),
    2074: _LunarYearDates(
      seollal: DateTime(2074, 1, 27),
      buddhaBirthday: DateTime(2074, 5, 3),
      chuseok: DateTime(2074, 10, 5),
    ),
    2075: _LunarYearDates(
      seollal: DateTime(2075, 2, 15),
      buddhaBirthday: DateTime(2075, 5, 22),
      chuseok: DateTime(2075, 9, 24),
    ),
    2076: _LunarYearDates(
      seollal: DateTime(2076, 2, 5),
      buddhaBirthday: DateTime(2076, 5, 10),
      chuseok: DateTime(2076, 9, 12),
    ),
    2077: _LunarYearDates(
      seollal: DateTime(2077, 1, 24),
      buddhaBirthday: DateTime(2077, 4, 30),
      chuseok: DateTime(2077, 10, 1),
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
