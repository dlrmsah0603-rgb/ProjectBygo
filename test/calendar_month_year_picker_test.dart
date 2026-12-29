import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/screens/calendar_screen.dart';
import 'package:projectbygo/screens/settings_screen.dart';
import 'package:projectbygo/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildCalendar({required DateTime initialDay}) {
    return MaterialApp(
      theme: AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: Colors.indigo.toARGB32(),
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      ),
      home: CalendarScreen(
        schedules: const [],
        situations: const [],
        todos: const [],
        initialFocusedDay: initialDay,
        showTips: false,
        hasInitialViewState: true,
        onSchedulesChanged: (_) {},
        onSituationsChanged: (_) {},
      ),
    );
  }

  void usePhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('헤더 탭 시 월/년도 바텀시트가 열리고 선택 월 이동 시 선택 날짜는 유지된다',
      (tester) async {
    usePhoneViewport(tester);
    await tester.pumpWidget(buildCalendar(initialDay: DateTime(2026, 12, 15)));
    await tester.pumpAndSettle();

    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('12월 15일 (화)'), findsOneWidget);

    await tester.tap(find.text('December 2026'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('month_year_picker_sheet')), findsOneWidget);
    expect(find.text('2026년'), findsOneWidget);
    for (int m = 1; m <= 12; m++) {
      expect(find.byKey(ValueKey('month_year_month_$m')), findsOneWidget);
    }

    // 다음 연도(2027년) -> 3월 선택
    await tester.tap(find.byKey(const ValueKey('month_year_next_year_button')));
    await tester.pumpAndSettle();
    expect(find.text('2027년'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('month_year_month_3')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('month_year_picker_sheet')), findsNothing);
    expect(find.text('March 2027'), findsOneWidget);
    // 선택된 날짜(_selectedDay)와 하단 헤더는 유지됨
    expect(find.text('12월 15일 (화)'), findsOneWidget);
  });

  testWidgets('연도 4x4 그리드를 좌우로 넘겨 1950~2077 범위 전환, 경계 비활성화, 이번 달 이동이 동작한다',
      (tester) async {
    usePhoneViewport(tester);
    await tester.pumpWidget(buildCalendar(initialDay: DateTime(2026, 12, 15)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('December 2026'));
    await tester.pumpAndSettle();

    // 연도 그리드 전환 -> 기본 페이지 2014–2029 (1950~2077의 5번째 페이지)
    await tester.tap(find.byKey(const ValueKey('month_year_toggle_year_button')));
    await tester.pumpAndSettle();
    expect(find.text('2014–2029'), findsOneWidget);
    expect(find.byKey(const ValueKey('month_year_year_2014')), findsOneWidget);
    expect(find.byKey(const ValueKey('month_year_year_2029')), findsOneWidget);

    final pager = find.byKey(const ValueKey('month_year_year_pager'));

    // 오른쪽으로 스와이프하여 첫 페이지 1950–1965 (< 비활성화)까지 이동
    for (final label in ['1998–2013', '1982–1997', '1966–1981', '1950–1965']) {
      await tester.drag(pager, const Offset(300, 0));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('month_year_year_1950')), findsOneWidget);
    expect(find.byKey(const ValueKey('month_year_year_1965')), findsOneWidget);
    final prevAtMin = tester.widget<IconButton>(
      find.byKey(const ValueKey('month_year_prev_year_button')),
    );
    expect(prevAtMin.onPressed, isNull);

    // > 버튼으로 1966–1981 이동 후 마지막 페이지 2062–2077 (> 비활성화)까지 이동
    await tester.tap(find.byKey(const ValueKey('month_year_next_year_button')));
    await tester.pumpAndSettle();
    expect(find.text('1966–1981'), findsOneWidget);

    for (final label in [
      '1982–1997',
      '1998–2013',
      '2014–2029',
      '2030–2045',
      '2046–2061',
      '2062–2077',
    ]) {
      await tester.drag(pager, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('month_year_year_2077')), findsOneWidget);
    final nextAtMax = tester.widget<IconButton>(
      find.byKey(const ValueKey('month_year_next_year_button')),
    );
    expect(nextAtMax.onPressed, isNull);

    // 2070년 5월로 이동
    await tester.tap(find.byKey(const ValueKey('month_year_year_2070')));
    await tester.pumpAndSettle();
    expect(find.text('2070년'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('month_year_month_5')));
    await tester.pumpAndSettle();

    expect(find.text('May 2070'), findsOneWidget);
    expect(find.text('12월 15일 (화)'), findsOneWidget);

    // 다시 열고 '이번 달' 빠른 이동 -> 현재 월로 이동, 선택 날짜는 여전히 유지
    await tester.tap(find.text('May 2070'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('month_year_this_month_button')));
    await tester.pumpAndSettle();

    const monthNames = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final now = DateTime.now();
    expect(
      find.text('${monthNames[now.month - 1]} ${now.year}'),
      findsOneWidget,
    );
    expect(find.text('12월 15일 (화)'), findsOneWidget);
  });
}
