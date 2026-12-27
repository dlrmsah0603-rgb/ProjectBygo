import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/models/situation_model.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/screens/calendar_screen.dart';
import 'package:projectbygo/services/notification_service.dart';
import 'package:projectbygo/utils/calendar_week_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Schedule multi-day model', () {
    test('normalizes endDate, computes durationDays, and handles JSON UTC Z', () {
      final single = Schedule(
        id: 's1',
        date: DateTime(2026, 12, 28),
        endDate: DateTime(2026, 12, 28),
        title: '당일 일정',
        time: '09:00',
      );
      expect(single.endDate, isNull);
      expect(single.durationDays, 0);
      expect(single.isMultiDay, isFalse);

      final earlier = Schedule(
        id: 's2',
        date: DateTime(2026, 12, 28),
        endDate: DateTime(2026, 12, 26),
        title: '잘못된 종료일',
        time: '09:00',
      );
      expect(earlier.endDate, isNull);

      final trip = Schedule(
        id: 's3',
        date: DateTime(2026, 12, 28),
        endDate: DateTime(2026, 12, 30),
        title: '3일 여행',
        time: '14:00',
        endTime: '10:00',
      );
      expect(trip.durationDays, 2);
      expect(trip.isMultiDay, isTrue);
      expect(trip.occursOn(DateTime(2026, 12, 27)), isFalse);
      expect(trip.occursOn(DateTime(2026, 12, 28)), isTrue);
      expect(trip.occursOn(DateTime(2026, 12, 29)), isTrue);
      expect(trip.occursOn(DateTime(2026, 12, 30)), isTrue);
      expect(trip.occursOn(DateTime(2026, 12, 31)), isFalse);
      expect(trip.startsOn(DateTime(2026, 12, 28)), isTrue);
      expect(trip.startsOn(DateTime(2026, 12, 29)), isFalse);
      expect(trip.startsOn(DateTime(2026, 12, 30)), isFalse);
      expect(trip.rangeDisplayTextForDay(DateTime(2026, 12, 28)),
          '12/28 14:00 ~ 12/30 10:00');
      expect(trip.rangeDisplayTextForDay(DateTime(2026, 12, 29)),
          '12/28 14:00 ~ 12/30 10:00');
      expect(trip.rangeDisplayTextForDay(DateTime(2026, 12, 30)),
          '12/28 14:00 ~ 12/30 10:00');

      final parsed = Schedule.fromJson({
        'id': 's_utc',
        'date': '2026-12-28T00:00:00.000Z',
        'endDate': '2026-12-30T00:00:00.000Z',
        'title': 'UTC 여행',
        'time': '00:00',
        'isAllDay': true,
      });
      expect(parsed.date, DateTime(2026, 12, 28));
      expect(parsed.endDate, DateTime(2026, 12, 30));
      expect(parsed.rangeDisplayTextForDay(DateTime(2026, 12, 29)),
          '12/28 ~ 12/30 종일');
      expect(parsed.copyWith(clearEndDate: true).endDate, isNull);
    });

    test('supports repeating multi-day schedules, excludedDates, shared checklist per occurrence, and start-day-only notifications', () {
      final repeating = Schedule(
        id: 'rep_trip',
        date: DateTime(2026, 12, 4), // 금요일
        endDate: DateTime(2026, 12, 6), // 일요일 (3일간)
        title: '주말 캠핑',
        time: '18:00',
        endTime: '20:00',
        prepMinutesBefore: 30,
        repeatType: ScheduleRepeatType.weekly,
        repeatWeekdays: const [5], // 매주 금요일
      );

      expect(repeating.occurrenceStartOn(DateTime(2026, 12, 5)),
          DateTime(2026, 12, 4));
      expect(repeating.occurrenceStartOn(DateTime(2026, 12, 13)),
          DateTime(2026, 12, 11));
      expect(repeating.occursOn(DateTime(2026, 12, 12)), isTrue);
      expect(repeating.startsOn(DateTime(2026, 12, 12)), isFalse);

      // 제외된 시작일의 회차 전체가 숨겨져야 함
      repeating.excludedDates.add('2026-12-04');
      expect(repeating.occursOn(DateTime(2026, 12, 4)), isFalse);
      expect(repeating.occursOn(DateTime(2026, 12, 5)), isFalse);
      expect(repeating.occursOn(DateTime(2026, 12, 6)), isFalse);
      expect(repeating.occursOn(DateTime(2026, 12, 11)), isTrue);

      // 체크리스트 진행도는 같은 회차 내에서 공유, 다음 회차는 독립
      repeating.setChecklistItemChecked(DateTime(2026, 12, 12), 'item_1', true);
      expect(repeating.isChecklistItemChecked(DateTime(2026, 12, 11), 'item_1'),
          isTrue);
      expect(repeating.isChecklistItemChecked(DateTime(2026, 12, 13), 'item_1'),
          isTrue);
      expect(repeating.isChecklistItemChecked(DateTime(2026, 12, 18), 'item_1'),
          isFalse);

      // 준비시간 알림 창은 회차 시작일 1회만
      expect(repeating.isInPrepWindowAt(DateTime(2026, 12, 11, 17, 45)), isTrue);
      expect(repeating.isInPrepWindowAt(DateTime(2026, 12, 12, 17, 45)), isFalse);

      // 알림 예약일 계산도 회차 시작일만 포함
      final notifDays = NotificationService.computeScheduleNotificationDays(
        repeating,
        now: DateTime(2026, 12, 10, 9, 0),
        horizonDays: 14,
      );
      expect(notifDays, [DateTime(2026, 12, 11), DateTime(2026, 12, 18)]);

      // 교차 회차 조회 (12/06 일 ~ 12/12 토 주간)
      final hits = repeating.occurrenceStartsIntersecting(
        DateTime(2026, 12, 6),
        DateTime(2026, 12, 12),
      );
      expect(hits, [DateTime(2026, 12, 11)]);
    });
  });

  group('CalendarWeekLayout', () {
    test('packs spanning bars across week boundaries and mixes non-overlapping single events on lane 0', () {
      final weekStart = DateTime(2026, 12, 27); // 일요일
      final crossPrev = Schedule(
        id: 'cross_prev',
        date: DateTime(2026, 12, 25),
        endDate: DateTime(2026, 12, 28),
        title: '이전주 연속',
        time: '00:00',
        isAllDay: true,
      );
      final sunSingle = Schedule(
        id: 'sun_single',
        date: DateTime(2026, 12, 27),
        title: '일요 미팅',
        time: '10:00',
      );
      final monWed = Schedule(
        id: 'mon_wed',
        date: DateTime(2026, 12, 28),
        endDate: DateTime(2026, 12, 30),
        title: '월수 워크숍',
        time: '09:00',
      );
      final crossNext = Schedule(
        id: 'cross_next',
        date: DateTime(2026, 12, 31),
        endDate: DateTime(2027, 1, 4),
        title: '다음주 연속',
        time: '00:00',
        isAllDay: true,
      );

      final layout = CalendarWeekLayout.compute(
        weekStart: weekStart,
        schedules: [crossPrev, sunSingle, monWed, crossNext],
        todos: [
          TodoItem(id: 't1', title: '할 일', dueDate: DateTime(2026, 12, 27)),
        ],
      );

      final crossPrevPlaced =
          layout.placed.firstWhere((p) => p.segment.id == 'cross_prev');
      expect(crossPrevPlaced.segment.startCol, 0);
      expect(crossPrevPlaced.segment.endCol, 1);
      expect(crossPrevPlaced.segment.continuesFromPrevWeek, isTrue);
      expect(crossPrevPlaced.segment.continuesToNextWeek, isFalse);
      expect(crossPrevPlaced.lane, 0);

      final crossNextPlaced =
          layout.placed.firstWhere((p) => p.segment.id == 'cross_next');
      expect(crossNextPlaced.segment.startCol, 4);
      expect(crossNextPlaced.segment.endCol, 6);
      expect(crossNextPlaced.segment.continuesFromPrevWeek, isFalse);
      expect(crossNextPlaced.segment.continuesToNextWeek, isTrue);
      expect(crossNextPlaced.lane, 0); // 앞 구간과 겹치지 않으므로 Lane 0 재사용

      final monWedPlaced =
          layout.placed.firstWhere((p) => p.segment.id == 'mon_wed');
      expect(monWedPlaced.lane, 1);

      expect(layout.overflowCount(0, 1), 2);
      expect(layout.hasMultiDaySpan, isTrue);
    });
  });

  group('CalendarScreen multi-day & Today button UI', () {
    testWidgets(
      'renders continuous spanning bar across 3 days, shows full range on every day, shares checklist, and keeps Today button at far right',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final sit = Situation(
          id: 'sit_trip',
          name: '여행',
          iconCodePoint: Icons.flight.codePoint,
          colorValue: Colors.teal.toARGB32(),
          items: [
            ChecklistItem(id: 'c1', name: '여권'),
            ChecklistItem(id: 'c2', name: '충전기'),
          ],
        );
        final multiDay = Schedule(
          id: 'trip_28_30',
          date: DateTime(2026, 12, 28),
          endDate: DateTime(2026, 12, 30),
          title: '제주 여행',
          time: '14:00',
          endTime: '10:00',
          situationName: '여행',
        );
        final midSingle = Schedule(
          id: 'mid_single',
          date: DateTime(2026, 12, 29),
          title: '렌터카 수령',
          time: '11:00',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
              useMaterial3: true,
            ),
            home: CalendarScreen(
              schedules: [multiDay, midSingle],
              situations: [sit],
              showTips: false,
              isGoogleCalendarSynced: true,
              initialFocusedDay: DateTime(2026, 12, 28),
              onSchedulesChanged: (_) {},
              onSituationsChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 1) 상단 바 버튼 순서 검증: 검색 -> 동기화 -> 오늘(제일 오른쪽)
        final searchRect = tester.getRect(find.byTooltip('일정 검색'));
        final syncRect = tester.getRect(find.byTooltip('Google 캘린더 동기화'));
        final todayRect = tester.getRect(find.text('오늘'));
        expect(searchRect.right, lessThanOrEqualTo(syncRect.left + 4.0));
        expect(syncRect.right, lessThanOrEqualTo(todayRect.left));

        // 2) 연속 가로 바 폭이 단일 셀 폭의 2배 초과
        final cell28Rect = tester.getRect(
          find.byKey(const ValueKey('calendar_cell_2026_12_28')),
        );
        final spanFinder = find.byKey(
          const ValueKey('calendar_span_trip_28_30_2026-12-27_1_3'),
        );
        expect(spanFinder, findsOneWidget);
        final spanRect = tester.getRect(spanFinder);
        expect(spanRect.width, greaterThan(cell28Rect.width * 2));

        // 3) 중간일 단일 일정 배지가 연속 바 아래 레인에 위치 (겹침 없음)
        final cell29Finder =
            find.byKey(const ValueKey('calendar_cell_2026_12_29'));
        final midBadgeFinder = find.descendant(
          of: cell29Finder,
          matching: find.text('렌터카 수령'),
        );
        expect(midBadgeFinder, findsOneWidget);
        final midBadgeRect = tester.getRect(midBadgeFinder);
        expect(midBadgeRect.top, greaterThanOrEqualTo(spanRect.bottom));

        // 4) 1일차/2일차/3일차 선택 시 전체 기간 동일 표시 및 체크리스트 공유
        expect(find.text('12/28 14:00 ~ 12/30 10:00'), findsOneWidget);
        await tester.tap(find.widgetWithText(ListTile, '제주 여행'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(CheckboxListTile, '여권'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(100, 100));
        await tester.pumpAndSettle();
        expect(find.text('여행 1/2'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('calendar_day_text_2026_12_29')),
        );
        await tester.pumpAndSettle();
        expect(find.text('12/28 14:00 ~ 12/30 10:00'), findsOneWidget);
        expect(find.text('여행 1/2'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('calendar_day_text_2026_12_30')),
        );
        await tester.pumpAndSettle();
        expect(find.text('12/28 14:00 ~ 12/30 10:00'), findsOneWidget);
        expect(find.text('여행 1/2'), findsOneWidget);

        // 5) 극단 축소 드래그 시 오버플로 예외 없음
        final dragHandleFinder = find.byWidgetPredicate(
          (w) =>
              w is GestureDetector &&
              w.behavior == HitTestBehavior.opaque &&
              w.onVerticalDragUpdate != null &&
              w.onVerticalDragEnd != null,
        );
        await tester.drag(dragHandleFinder, const Offset(0, -450));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'holiday row stays aligned and does not overlap spanning bar on holiday week',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final holidaySpan = Schedule(
          id: 'mar_span',
          date: DateTime(2026, 3, 1),
          endDate: DateTime(2026, 3, 3),
          title: '봄 연휴',
          time: '00:00',
          isAllDay: true,
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
              useMaterial3: true,
            ),
            home: CalendarScreen(
              schedules: [holidaySpan],
              situations: const [],
              showTips: false,
              showHolidays: true,
              initialFocusedDay: DateTime(2026, 3, 1),
              onSchedulesChanged: (_) {},
              onSituationsChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final mar1HolidayRect = tester.getRect(
          find.byKey(const ValueKey('calendar_holiday_text_2026_3_1')),
        );
        final mar2HolidayRect = tester.getRect(
          find.byKey(const ValueKey('calendar_holiday_text_2026_3_2')),
        );
        final spanRect = tester.getRect(
          find.byKey(const ValueKey('calendar_span_mar_span_2026-03-01_0_2')),
        );
        expect(mar1HolidayRect.bottom, lessThanOrEqualTo(spanRect.top));
        expect(mar2HolidayRect.bottom, lessThanOrEqualTo(spanRect.top));
      },
    );

    testWidgets(
      'add schedule dialog lets user pick end date and renders spanning bar',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final schedules = <Schedule>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
              useMaterial3: true,
            ),
            home: CalendarScreen(
              schedules: schedules,
              situations: const [],
              showTips: false,
              initialFocusedDay: DateTime(2026, 12, 10),
              onSchedulesChanged: (_) {},
              onSituationsChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.labelText == '일정 이름 *',
          ),
          '워크숍',
        );
        await tester.tap(find.byKey(const ValueKey('schedule_end_date_button')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('12').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(find.textContaining('3일간'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, '저장'));
        await tester.pumpAndSettle();

        expect(schedules, hasLength(1));
        expect(schedules.first.date, DateTime(2026, 12, 10));
        expect(schedules.first.endDate, DateTime(2026, 12, 12));
        expect(
          find.byKey(
            ValueKey('calendar_span_${schedules.first.id}_2026-12-06_4_6'),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
