import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/models/situation_model.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/screens/calendar_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  List<Schedule> buildSchedulesFor(DateTime day, int count) {
    return List.generate(
      count,
      (i) => Schedule(
        id: 'sc_$i',
        date: DateTime(day.year, day.month, day.day),
        title: '일정 ${i + 1}',
        time: '${(9 + i).toString().padLeft(2, '0')}:00',
      ),
    );
  }

  Widget buildTestApp(List<Schedule> schedules) {
    return MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: CalendarScreen(
        schedules: schedules,
        situations: const [],
        showTips: false,
        onSchedulesChanged: (_) {},
        onSituationsChanged: (_) {},
      ),
    );
  }

  testWidgets(
      'Today cell uses border highlight (not circle) when selected and unselected',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    await tester.pumpWidget(buildTestApp(const []));
    await tester.pumpAndSettle();

    final todayCellFinder = find.byKey(
      ValueKey('calendar_cell_${now.year}_${now.month}_${now.day}'),
    );
    expect(todayCellFinder, findsOneWidget);

    void verifyTodayBorder() {
      final container = tester.widget<AnimatedContainer>(todayCellFinder);
      final decoration = container.decoration as BoxDecoration;
      final ctx = tester.element(todayCellFinder);
      final expectedPrimary = Theme.of(ctx).colorScheme.primary;

      expect(decoration.shape, BoxShape.rectangle);
      expect(decoration.border, isA<Border>());
      final border = decoration.border! as Border;
      expect(border.top.color, expectedPrimary);
      expect(border.top.width, greaterThanOrEqualTo(1.5));
    }

    // Initial state: today is also selected
    verifyTodayBorder();

    // Tap another day in the same month so today becomes unselected
    final otherDay = now.day == 1 ? 2 : 1;
    final otherDayTextFinder = find.byKey(
      ValueKey('calendar_day_text_${now.year}_${now.month}_$otherDay'),
    );
    expect(otherDayTextFinder, findsOneWidget);
    await tester.tap(otherDayTextFinder);
    await tester.pumpAndSettle();

    // Today must still retain its border highlight
    verifyTodayBorder();
  });

  testWidgets(
      'Date number sits at top without overlapping events and renders more than 2 badges when space allows',
      (tester) async {
    // Tall viewport so month rowHeight grows well above the old 74px / 2-badge limit
    tester.view.physicalSize = const Size(1080, 2800);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final schedules = buildSchedulesFor(now, 6);

    await tester.pumpWidget(buildTestApp(schedules));
    await tester.pumpAndSettle();

    // Verify zero layout overflow errors occurred
    expect(tester.takeException(), isNull);

    final todayTextFinder = find.byKey(
      ValueKey('calendar_day_text_${now.year}_${now.month}_${now.day}'),
    );
    expect(todayTextFinder, findsOneWidget);

    // Drag the handle bar downward to snap into expanded stage for maximum cell height
    final dragHandleFinder = find.byWidgetPredicate(
      (w) =>
          w is GestureDetector &&
          w.behavior == HitTestBehavior.opaque &&
          w.onVerticalDragUpdate != null &&
          w.onVerticalDragEnd != null,
    );
    expect(dragHandleFinder, findsOneWidget);
    await tester.drag(dragHandleFinder, const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify date number bottom edge <= first rendered event badge top edge (no overlap)
    final todayTextRect = tester.getRect(todayTextFinder);
    final firstBadgeFinder = find.descendant(
      of: find.byKey(
        ValueKey('calendar_cell_${now.year}_${now.month}_${now.day}'),
      ),
      matching: find.text('일정 1'),
    );
    expect(firstBadgeFinder, findsOneWidget);
    final firstBadgeRect = tester.getRect(firstBadgeFinder);
    expect(todayTextRect.bottom, lessThanOrEqualTo(firstBadgeRect.top));

    // Verify more than 2 event badges render in today's cell when height allows
    final todayCellFinder = find.byKey(
      ValueKey('calendar_cell_${now.year}_${now.month}_${now.day}'),
    );
    final renderedBadges = [
      for (int i = 1; i <= 6; i++)
        if (find
            .descendant(of: todayCellFinder, matching: find.text('일정 $i'))
            .evaluate()
            .isNotEmpty)
          i,
    ];
    expect(renderedBadges.length, greaterThan(2));
  });

  testWidgets(
      'Days-of-week labels are unclipped and cells fill down to drag handle in month and expanded views',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildTestApp(const []));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final tableCalendarFinder = find.byType(TableCalendar<Object>);
    expect(tableCalendarFinder, findsOneWidget);
    final tableCalendar = tester.widget<TableCalendar<Object>>(tableCalendarFinder);
    expect(tableCalendar.daysOfWeekHeight, greaterThanOrEqualTo(24.0));
    expect(tableCalendar.shouldFillViewport, isTrue);

    // Check rendered weekday label height is strictly less than daysOfWeekHeight
    final sunTextFinder = find.text('Sun');
    expect(sunTextFinder, findsOneWidget);
    final sunRect = tester.getRect(sunTextFinder);
    expect(sunRect.height, lessThan(tableCalendar.daysOfWeekHeight));

    final dragHandleFinder = find.byWidgetPredicate(
      (w) =>
          w is GestureDetector &&
          w.behavior == HitTestBehavior.opaque &&
          w.onVerticalDragUpdate != null &&
          w.onVerticalDragEnd != null,
    );
    expect(dragHandleFinder, findsOneWidget);

    double maxCellBottom() {
      final cellFinder = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('calendar_cell_'),
      );
      final cells = cellFinder.evaluate().toList();
      expect(cells, isNotEmpty);
      double maxBottom = 0.0;
      for (final el in cells) {
        final box = el.renderObject! as RenderBox;
        final bottom =
            box.localToGlobal(Offset(0, box.size.height)).dy;
        if (bottom > maxBottom) maxBottom = bottom;
      }
      return maxBottom;
    }

    // Month view: cells fill right down to the drag handle bar
    final monthHandleTop = tester.getRect(dragHandleFinder).top;
    expect((monthHandleTop - maxCellBottom()).abs(), lessThanOrEqualTo(4.0));

    // Drag handle downward to snap into expanded view
    await tester.drag(dragHandleFinder, const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final expandedHandleTop = tester.getRect(dragHandleFinder).top;
    expect(expandedHandleTop, greaterThan(monthHandleTop));
    expect((expandedHandleTop - maxCellBottom()).abs(), lessThanOrEqualTo(4.0));

    // Drag upward from month/expanded view to minimum height without overflow
    await tester.drag(dragHandleFinder, const Offset(0, -450));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Default filter shows all schedules including untagged and filters when tag chip selected',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final schedules = [
      Schedule(
        id: 'sc_work',
        date: today,
        title: '업무 미팅',
        time: '10:00',
        tags: const ['업무'],
      ),
      Schedule(
        id: 'sc_plain',
        date: today,
        title: '태그 없는 일정',
        time: '12:00',
      ),
    ];
    final todos = [
      TodoItem(id: 'td_1', title: '장보기', dueDate: today),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
          useMaterial3: true,
        ),
        home: CalendarScreen(
          schedules: schedules,
          situations: const [],
          todos: todos,
          showTips: false,
          onSchedulesChanged: (_) {},
          onSituationsChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Default: no tag selected -> all schedules and todos visible
    expect(find.text('업무 미팅'), findsWidgets);
    expect(find.text('태그 없는 일정'), findsWidgets);
    expect(find.text('장보기'), findsWidgets);

    // Select #업무 chip -> only tagged schedule shown
    await tester.tap(find.widgetWithText(FilterChip, '#업무'));
    await tester.pumpAndSettle();

    expect(find.text('업무 미팅'), findsWidgets);
    expect(find.text('태그 없는 일정'), findsNothing);

    // Toggle 할 일 off -> todo hidden, while 전체 chip remains selected (all schedules still shown)
    await tester.tap(find.widgetWithText(FilterChip, '할 일'));
    await tester.pumpAndSettle();
    expect(find.text('장보기'), findsNothing);
    expect(find.text('업무 미팅'), findsWidgets);

    // Tap 전체 -> restores all schedules (할 일 remains independent)
    await tester.tap(find.widgetWithText(FilterChip, '전체'));
    await tester.pumpAndSettle();
    expect(find.text('업무 미팅'), findsWidgets);
    expect(find.text('태그 없는 일정'), findsWidgets);
    expect(find.text('장보기'), findsNothing);

    // Unchecking 할 일 when no tags are selected keeps 전체 chip visually selected
    final allChipAfter = tester.widget<FilterChip>(
      find.widgetWithText(FilterChip, '전체'),
    );
    expect(allChipAfter.selected, isTrue);

    // Toggle 할 일 back on -> todo visible again
    await tester.tap(find.widgetWithText(FilterChip, '할 일'));
    await tester.pumpAndSettle();
    expect(find.text('장보기'), findsWidgets);
  });

  testWidgets(
      'Persists and restores calendar height stage and filter state via SharedPreferences',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final schedules = [
      Schedule(
        id: 'sc_work',
        date: today,
        title: '업무 미팅',
        time: '10:00',
        tags: const ['업무'],
      ),
      Schedule(
        id: 'sc_plain',
        date: today,
        title: '태그 없는 일정',
        time: '12:00',
      ),
    ];
    final todos = [
      TodoItem(id: 'td_1', title: '장보기', dueDate: today),
    ];

    Widget buildScreen() => MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
            useMaterial3: true,
          ),
          home: CalendarScreen(
            key: UniqueKey(),
            schedules: schedules,
            situations: const [],
            todos: todos,
            showTips: false,
            onSchedulesChanged: (_) {},
            onSituationsChanged: (_) {},
          ),
        );

    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, '#업무'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, '할 일'));
    await tester.pumpAndSettle();

    final dragHandleFinder = find.byWidgetPredicate(
      (w) =>
          w is GestureDetector &&
          w.behavior == HitTestBehavior.opaque &&
          w.onVerticalDragUpdate != null &&
          w.onVerticalDragEnd != null,
    );
    await tester.drag(dragHandleFinder, const Offset(0, -450));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('bygo_calendar_height_stage'), 'twoWeeks');
    expect(prefs.getStringList('bygo_calendar_selected_tags'), ['업무']);
    expect(prefs.getBool('bygo_calendar_show_todos'), isFalse);

    // Mount a fresh CalendarScreen and verify state restoration
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    final tableCalendar = tester.widget<TableCalendar<Object>>(
      find.byType(TableCalendar<Object>),
    );
    expect(tableCalendar.calendarFormat, CalendarFormat.twoWeeks);
    expect(find.text('업무 미팅'), findsWidgets);
    expect(find.text('태그 없는 일정'), findsNothing);
    expect(find.text('장보기'), findsNothing);
  });

  testWidgets(
      'Checklist progress is isolated per schedule and date without mutating Situation original',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final situation = Situation(
      id: 'sit_work',
      name: '출근',
      iconCodePoint: Icons.work.codePoint,
      colorValue: Colors.blue.toARGB32(),
      items: [
        ChecklistItem(id: 'w1', name: '사원증'),
        ChecklistItem(id: 'w2', name: '지갑'),
      ],
    );
    final scheduleA = Schedule(
      id: 'sc_a',
      date: today,
      title: '일정 A',
      time: '09:00',
      situationName: '출근',
      repeatType: ScheduleRepeatType.daily,
    );
    final scheduleB = Schedule(
      id: 'sc_b',
      date: today,
      title: '일정 B',
      time: '14:00',
      situationName: '출근',
    );

    int schedulesChangedCalls = 0;
    int situationsChangedCalls = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
          useMaterial3: true,
        ),
        home: CalendarScreen(
          schedules: [scheduleA, scheduleB],
          situations: [situation],
          showTips: false,
          onSchedulesChanged: (_) => schedulesChangedCalls++,
          onSituationsChanged: (_) => situationsChangedCalls++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Initially both schedules show 0/2
    expect(find.text('출근 0/2'), findsNWidgets(2));

    // Open checklist sheet for 일정 A
    await tester.tap(find.widgetWithText(ListTile, '일정 A'));
    await tester.pumpAndSettle();

    // Check 사원증 inside bottom sheet
    await tester.tap(find.widgetWithText(CheckboxListTile, '사원증'));
    await tester.pumpAndSettle();

    // Close bottom sheet
    await tester.tapAt(const Offset(100, 100));
    await tester.pumpAndSettle();

    expect(situation.items.every((i) => !i.isChecked), isTrue);
    expect(situationsChangedCalls, 0);
    expect(schedulesChangedCalls, 1);
    expect(find.text('출근 1/2'), findsOneWidget);
    expect(find.text('출근 0/2'), findsOneWidget);

    // Complete 일정 A via 전체 체크
    await tester.tap(find.widgetWithText(ListTile, '일정 A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('전체 체크'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(100, 100));
    await tester.pumpAndSettle();

    expect(situation.items.every((i) => !i.isChecked), isTrue);
    expect(situationsChangedCalls, 0);
    expect(find.text('준비 완료 🎉'), findsOneWidget);
    expect(find.text('출근 0/2'), findsOneWidget);

    // If tomorrow is in the same month, verify repeating 일정 A is 0/2 on tomorrow
    if (tomorrow.month == today.month) {
      final tomorrowFinder = find.byKey(
        ValueKey(
          'calendar_day_text_${tomorrow.year}_${tomorrow.month}_${tomorrow.day}',
        ),
      );
      await tester.tap(tomorrowFinder);
      await tester.pumpAndSettle();

      expect(find.text('출근 0/2'), findsOneWidget);
      expect(find.text('준비 완료 🎉'), findsNothing);
    }
  });

  testWidgets(
      'Displays Korean holiday red text, cell label, and selected banner when enabled',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget buildHolidayScreen({required bool showHolidays}) => MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
            useMaterial3: true,
          ),
          home: CalendarScreen(
            key: UniqueKey(),
            schedules: const [],
            situations: const [],
            showTips: false,
            showHolidays: showHolidays,
            initialFocusedDay: DateTime(2026, 3, 1),
            onSchedulesChanged: (_) {},
            onSituationsChanged: (_) {},
          ),
        );

    await tester.pumpWidget(buildHolidayScreen(showHolidays: true));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final mar1Text = tester.widget<Text>(
      find.byKey(const ValueKey('calendar_day_text_2026_3_1')),
    );
    expect(mar1Text.style?.color, const Color(0xFFD32F2F));

    expect(
      find.byKey(const ValueKey('calendar_holiday_text_2026_3_1')),
      findsOneWidget,
    );
    expect(find.text('삼일절'), findsWidgets);
    expect(
      find.byKey(const ValueKey('calendar_holiday_text_2026_3_2')),
      findsOneWidget,
    );
    expect(find.text('대체공휴일'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('selected_day_holiday_banner')),
      findsOneWidget,
    );

    // Shrink drag to minimum height without RenderFlex overflow
    final dragHandleFinder = find.byWidgetPredicate(
      (w) =>
          w is GestureDetector &&
          w.behavior == HitTestBehavior.opaque &&
          w.onVerticalDragUpdate != null &&
          w.onVerticalDragEnd != null,
    );
    await tester.drag(dragHandleFinder, const Offset(0, -450));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Hide holidays when toggle is off
    await tester.pumpWidget(buildHolidayScreen(showHolidays: false));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('calendar_holiday_text_2026_3_1')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('selected_day_holiday_banner')),
      findsNothing,
    );
  });

  testWidgets(
      'Unselected calendar cells match selected RGB with alpha 0 and omit non-uniform border with borderRadius',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
          useMaterial3: true,
        ),
        home: CalendarScreen(
          schedules: const [],
          situations: const [],
          showTips: false,
          showHolidays: true,
          initialFocusedDay: DateTime(2026, 3, 2),
          onSchedulesChanged: (_) {},
          onSituationsChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Non-holiday selected (Mar 2 is substitute holiday, pick Mar 10 non-holiday and Mar 11 unselected)
    await tester.tap(find.byKey(const ValueKey('calendar_day_text_2026_3_10')));
    await tester.pumpAndSettle();

    final selectedContainer = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('calendar_cell_2026_3_10')),
    );
    final unselectedContainer = tester.widget<AnimatedContainer>(
      find.byKey(const ValueKey('calendar_cell_2026_3_11')),
    );

    final selectedDeco = selectedContainer.decoration as BoxDecoration;
    final unselectedDeco = unselectedContainer.decoration as BoxDecoration;
    final selectedColor = selectedDeco.color!;
    final unselectedColor = unselectedDeco.color!;

    expect(unselectedColor.a, 0.0);
    expect(unselectedColor.r, closeTo(selectedColor.r, 0.001));
    expect(unselectedColor.g, closeTo(selectedColor.g, 0.001));
    expect(unselectedColor.b, closeTo(selectedColor.b, 0.001));

    // Non-today cell with borderRadius must not carry a non-uniform border
    if (unselectedDeco.border != null) {
      expect(unselectedDeco.border!.isUniform, isTrue);
    }
    if (selectedDeco.border != null) {
      expect(selectedDeco.border!.isUniform, isTrue);
    }

    // Holiday unselected cell uses holidayBg RGB with alpha 0
    await tester.tap(find.byKey(const ValueKey('calendar_day_text_2026_3_1')));
    await tester.pumpAndSettle();
    final mar1Selected = (tester
            .widget<AnimatedContainer>(
                find.byKey(const ValueKey('calendar_cell_2026_3_1')))
            .decoration as BoxDecoration)
        .color!;
    final mar2Unselected = (tester
            .widget<AnimatedContainer>(
                find.byKey(const ValueKey('calendar_cell_2026_3_2')))
            .decoration as BoxDecoration)
        .color!;
    expect(mar2Unselected.a, 0.0);
    expect(mar2Unselected.r, closeTo(mar1Selected.r, 0.001));
    expect(mar2Unselected.g, closeTo(mar1Selected.g, 0.001));
    expect(mar2Unselected.b, closeTo(mar1Selected.b, 0.001));
  });

  testWidgets(
      'CalendarScreen disables resizeToAvoidBottomInset and add dialog does not autofocus keyboard',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildTestApp(const []));
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.resizeToAvoidBottomInset, isFalse);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    final titleField = tester.widget<TextField>(
      find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == '일정 이름 *',
      ),
    );
    expect(titleField.autofocus, isFalse);
  });

  testWidgets(
      'Detail empty state does not overflow in short split-screen aspect ratios',
      (tester) async {
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> pumpAt(Size physicalSize, DateTime day) async {
      tester.view.physicalSize = physicalSize;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
            useMaterial3: true,
          ),
          home: CalendarScreen(
            key: UniqueKey(),
            schedules: const [],
            situations: const [],
            showTips: false,
            showHolidays: true,
            initialFocusedDay: day,
            onSchedulesChanged: (_) {},
            onSituationsChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // Split-screen height (~410x480 logical px) on non-holiday and holiday
    await pumpAt(const Size(820, 960), DateTime(2027, 1, 2));
    await pumpAt(const Size(820, 960), DateTime(2027, 1, 1));

    // Even tighter split-screen (~410x380 logical px) + drag handle down to expanded
    await pumpAt(const Size(820, 760), DateTime(2027, 1, 1));
    final dragHandleFinder = find.byWidgetPredicate(
      (w) =>
          w is GestureDetector &&
          w.behavior == HitTestBehavior.opaque &&
          w.onVerticalDragUpdate != null &&
          w.onVerticalDragEnd != null,
    );
    await tester.drag(dragHandleFinder, const Offset(0, 260));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
