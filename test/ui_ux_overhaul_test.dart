import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/main.dart';
import 'package:projectbygo/models/refresh_task_model.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/models/situation_model.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/screens/calendar_screen.dart';
import 'package:projectbygo/screens/settings_screen.dart';
import 'package:projectbygo/screens/situation_screen.dart';
import 'package:projectbygo/screens/todo_screen.dart';
import 'package:projectbygo/services/storage_service.dart';
import 'package:projectbygo/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void _usePhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

ThemeData _lightTheme() => AppTheme.build(
      brightness: Brightness.light,
      seedColorValue: Colors.indigo.toARGB32(),
      blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SettingsScreen.resetSyncPrefsCacheForTesting();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Main navigation, AppBar order, settings push, and tip dismiss', () {
    testWidgets(
      'uses 3-tab NavigationBar, anchors [sync][search][settings] with no duplicate sync, pushes live SettingsScreen, and dismisses tips',
      (tester) async {
        _usePhoneViewport(tester);
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);

        SharedPreferences.setMockInitialValues({
          SettingsScreen.prefKeyGoogleEmail: 'user@example.com',
          SettingsScreen.prefKeyGoogleCalSync: true,
          SettingsScreen.prefKeyGoogleTaskSync: true,
          'schedules': jsonEncode([
            Schedule(
              id: 's_today',
              date: today,
              title: '팀 미팅',
              time: '10:00',
            ).toJson(),
          ]),
          'todos': jsonEncode([
            TodoItem(
              id: 't_today',
              title: '보고서 제출',
              dueDate: today,
            ).toJson(),
          ]),
          'situations': jsonEncode([
            Situation(
              id: 'sit_1',
              name: '출근',
              iconCodePoint: Icons.work.codePoint,
              colorValue: Colors.indigo.toARGB32(),
              items: [ChecklistItem(id: 'i1', name: '사원증')],
            ).toJson(),
          ]),
        });

        await tester.pumpWidget(
          BygoApp(
            storageService: StorageService(),
            initNotificationsOverride: () async => false,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        // 1) NavigationBar: 3 tabs only (no '설정' tab), AppBar title '캘린더'
        final navBar = find.byType(NavigationBar);
        expect(navBar, findsOneWidget);
        expect(
          find.descendant(of: navBar, matching: find.byType(NavigationDestination)),
          findsNWidgets(3),
        );
        expect(
          find.descendant(of: navBar, matching: find.text('캘린더')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBar, matching: find.text('할 일')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBar, matching: find.text('상황')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: navBar, matching: find.text('설정')),
          findsNothing,
        );
        expect(
          find.descendant(of: find.byType(AppBar), matching: find.text('캘린더')),
          findsOneWidget,
        );

        // 2) Calendar tab: single sync icon, order sync < search < settings
        expect(find.byIcon(Icons.sync), findsOneWidget);
        final calSyncRect = tester.getRect(
          find.byKey(const ValueKey('appbar_sync_calendar_button')),
        );
        final calSearchRect = tester.getRect(
          find.byKey(const ValueKey('appbar_search_button')),
        );
        final calSettingsRect = tester.getRect(
          find.byKey(const ValueKey('appbar_settings_button')),
        );
        expect(calSyncRect.right, lessThanOrEqualTo(calSearchRect.left + 1));
        expect(calSearchRect.right, lessThanOrEqualTo(calSettingsRect.left + 1));

        // 3) Todo tab: single sync icon, search/settings anchored at same right positions
        await tester.tap(find.descendant(of: navBar, matching: find.text('할 일')));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.sync), findsOneWidget);
        final todoSyncRect = tester.getRect(
          find.byKey(const ValueKey('appbar_sync_tasks_button')),
        );
        final todoSearchRect = tester.getRect(
          find.byKey(const ValueKey('appbar_search_button')),
        );
        final todoSettingsRect = tester.getRect(
          find.byKey(const ValueKey('appbar_settings_button')),
        );
        expect(todoSyncRect.right, lessThanOrEqualTo(todoSearchRect.left + 1));
        expect(todoSearchRect.center.dx, closeTo(calSearchRect.center.dx, 0.5));
        expect(
          todoSettingsRect.center.dx,
          closeTo(calSettingsRect.center.dx, 0.5),
        );

        // 4) Situation tab: no sync icon, search/settings anchored at same positions
        await tester.tap(find.descendant(of: navBar, matching: find.text('상황')));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.sync), findsNothing);
        final sitSearchRect = tester.getRect(
          find.byKey(const ValueKey('appbar_search_button')),
        );
        final sitSettingsRect = tester.getRect(
          find.byKey(const ValueKey('appbar_settings_button')),
        );
        expect(sitSearchRect.center.dx, closeTo(calSearchRect.center.dx, 0.5));
        expect(
          sitSettingsRect.center.dx,
          closeTo(calSettingsRect.center.dx, 0.5),
        );

        // 5) Dismiss tip banner from calendar tab -> hidden across all tabs
        await tester.tap(find.descendant(of: navBar, matching: find.text('캘린더')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar_tip_close_button')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('calendar_tip_close_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('calendar_tip_close_button')),
          findsNothing,
        );
        await tester.tap(find.descendant(of: navBar, matching: find.text('할 일')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('todo_tip_close_button')),
          findsNothing,
        );

        // 6) Open Settings via gear button, toggle tips back ON live, pop back
        await tester.tap(find.byKey(const ValueKey('appbar_settings_button')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: find.byType(AppBar), matching: find.text('설정')),
          findsOneWidget,
        );
        final tipsSwitchFinder = find.widgetWithText(SwitchListTile, '화면 상단 사용 팁 표시');
        await tester.scrollUntilVisible(tipsSwitchFinder, 250);
        expect(tester.widget<SwitchListTile>(tipsSwitchFinder).value, isFalse);
        await tester.tap(tipsSwitchFinder);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(tipsSwitchFinder).value, isTrue);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('todo_tip_close_button')),
          findsOneWidget,
        );
      },
    );
  });

  group('Unified AppBar inline search across all 3 tabs', () {
    testWidgets(
      'searches calendar and jumps/closes, filters todo/refresh & situation, and auto-closes on tab switch',
      (tester) async {
        _usePhoneViewport(tester);
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final futureDay = today.add(const Duration(days: 3));

        SharedPreferences.setMockInitialValues({
          'schedules': jsonEncode([
            Schedule(
              id: 's_future',
              date: futureDay,
              title: '치과 예약',
              time: '15:00',
            ).toJson(),
          ]),
          'todos': jsonEncode([
            TodoItem(
              id: 't_1',
              title: '장보기',
              dueDate: today,
              subItems: [TodoSubItem(id: 'sub_1', name: '우유 사기')],
            ).toJson(),
            TodoItem(
              id: 't_2',
              title: '운동하기',
              dueDate: today,
            ).toJson(),
          ]),
          'bygo_refresh_tasks': jsonEncode([
            RefreshTask(
              id: 'r_1',
              title: '물 마시기',
              tag: '휴식',
              memo: '시원한 물 한 잔',
            ).toJson(),
            RefreshTask(
              id: 'r_2',
              title: '책상 정리',
              tag: '정리',
            ).toJson(),
          ]),
          'situations': jsonEncode([
            Situation(
              id: 'sit_work',
              name: '출근',
              iconCodePoint: Icons.work.codePoint,
              colorValue: Colors.indigo.toARGB32(),
              items: [
                ChecklistItem(id: 'cw1', name: '노트북'),
                ChecklistItem(id: 'cw2', name: '사원증'),
              ],
            ).toJson(),
            Situation(
              id: 'sit_gym',
              name: '헬스장',
              iconCodePoint: Icons.fitness_center.codePoint,
              colorValue: Colors.green.toARGB32(),
              items: [
                ChecklistItem(id: 'cg1', name: '운동화'),
              ],
            ).toJson(),
          ]),
        });

        await tester.pumpWidget(
          BygoApp(
            storageService: StorageService(),
            initNotificationsOverride: () async => false,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        final navBar = find.byType(NavigationBar);

        // Calendar search -> tap result -> jumps to date & closes search
        await tester.tap(find.byKey(const ValueKey('appbar_search_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('appbar_search_field')),
          '치과',
        );
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ListTile, '치과 예약'), findsOneWidget);
        await tester.tap(find.widgetWithText(ListTile, '치과 예약'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('appbar_search_field')), findsNothing);
        expect(
          find.textContaining('${futureDay.month}월 ${futureDay.day}일'),
          findsWidgets,
        );

        // Todo search by subItem name & auto-close on tab switch
        await tester.tap(find.descendant(of: navBar, matching: find.text('할 일')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('appbar_search_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('appbar_search_field')),
          '우유',
        );
        await tester.pumpAndSettle();
        expect(find.text('장보기'), findsOneWidget);
        expect(find.text('운동하기'), findsNothing);

        // Refresh mode search by tag/memo
        await tester.tap(find.text('리프레시'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('appbar_search_field')),
          '시원한',
        );
        await tester.pumpAndSettle();
        expect(find.text('물 마시기'), findsOneWidget);
        expect(find.text('책상 정리'), findsNothing);

        // Switch to Situation tab -> search auto-closes
        await tester.tap(find.descendant(of: navBar, matching: find.text('상황')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('appbar_search_field')), findsNothing);

        // Situation search by checklist item name filters situations and items
        await tester.tap(find.byKey(const ValueKey('appbar_search_button')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('appbar_search_field')),
          '운동화',
        );
        await tester.pumpAndSettle();
        expect(find.text('헬스장'), findsWidgets);
        expect(
          find.descendant(
            of: find.byType(SituationScreen),
            matching: find.text('운동화'),
          ),
          findsOneWidget,
        );
        expect(find.text('노트북'), findsNothing);
        expect(find.text('사원증'), findsNothing);
      },
    );
  });

  group('Quick filter chips, cardSurface consistency, and circular checkboxes', () {
    testWidgets('Todo quick filter chips filter accurately', (tester) async {
      _usePhoneViewport(tester);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      final nextWeek = today.add(const Duration(days: 7));

      final todos = [
        TodoItem(id: 't_late', title: '지연된 일', dueDate: yesterday),
        TodoItem(id: 't_today', title: '오늘 할 일', dueDate: today),
        TodoItem(id: 't_later', title: '다음 주 일', dueDate: nextWeek),
        TodoItem(id: 't_none', title: '기한 없는 일'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: _lightTheme(),
          home: TodoScreen(
            todos: todos,
            showTips: false,
            onTodosChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('지연된 일'), findsOneWidget);
      expect(find.text('오늘 할 일'), findsOneWidget);
      expect(find.text('다음 주 일'), findsOneWidget);
      expect(find.text('기한 없는 일'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('todo_quick_filter_today')));
      await tester.pumpAndSettle();
      expect(find.text('오늘 할 일'), findsOneWidget);
      expect(find.text('지연된 일'), findsNothing);
      expect(find.text('기한 없는 일'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('todo_quick_filter_overdue')));
      await tester.pumpAndSettle();
      expect(find.text('지연된 일'), findsOneWidget);
      expect(find.text('오늘 할 일'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('todo_quick_filter_noDue')));
      await tester.pumpAndSettle();
      expect(find.text('기한 없는 일'), findsOneWidget);
      expect(find.text('지연된 일'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('todo_quick_filter_all')));
      await tester.pumpAndSettle();
      expect(find.text('다음 주 일'), findsOneWidget);
    });

    testWidgets(
      'Refresh list and Situation checklist use cardSurface cards and circular checkboxes',
      (tester) async {
        _usePhoneViewport(tester);

        await tester.pumpWidget(
          MaterialApp(
            theme: _lightTheme(),
            home: TodoScreen(
              todos: const [],
              refreshTasks: [
                RefreshTask(id: 'r1', title: '스트레칭'),
              ],
              showTips: false,
              onTodosChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('리프레시'));
        await tester.pumpAndSettle();

        final refreshCard = tester.widget<Container>(
          find.byKey(const ValueKey('refresh_ongoing_card')),
        );
        expect(
          (refreshCard.decoration! as BoxDecoration).color,
          BygoPalette.light.cardSurface,
        );

        final situation = Situation(
          id: 'sit_check',
          name: '외출',
          iconCodePoint: Icons.backpack.codePoint,
          colorValue: Colors.blue.toARGB32(),
          items: [ChecklistItem(id: 'i1', name: '지갑')],
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: _lightTheme(),
            home: SituationScreen(
              situations: [situation],
              selectedSituationId: 'sit_check',
              showTips: false,
              onSituationsChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sitCard = tester.widget<Container>(
          find.byKey(const ValueKey('situation_checklist_card_sit_check')),
        );
        expect(
          (sitCard.decoration! as BoxDecoration).color,
          BygoPalette.light.cardSurface,
        );
        final checkbox = tester.widget<Checkbox>(find.byType(Checkbox));
        expect(checkbox.shape, isA<CircleBorder>());

        // Linked checklist sheet on CalendarScreen also uses CircleBorder
        final today = DateTime.now();
        final normToday = DateTime(today.year, today.month, today.day);
        await tester.pumpWidget(
          MaterialApp(
            theme: _lightTheme(),
            home: CalendarScreen(
              schedules: [
                Schedule(
                  id: 'sc_link',
                  date: normToday,
                  title: '출근 일정',
                  time: '09:00',
                  situationName: '외출',
                ),
              ],
              situations: [situation],
              showTips: false,
              initialFocusedDay: normToday,
              onSchedulesChanged: (_) {},
              onSituationsChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, '출근 일정'));
        await tester.pumpAndSettle();
        final sheetTile = tester.widget<CheckboxListTile>(
          find.widgetWithText(CheckboxListTile, '지갑'),
        );
        expect(sheetTile.checkboxShape, isA<CircleBorder>());
      },
    );
  });

  group('Collapsible 상세 옵션 in Schedule and Todo dialogs', () {
    testWidgets(
      'Schedule dialog collapses advanced options on new and auto-expands on edit when set',
      (tester) async {
        _usePhoneViewport(tester);
        final today = DateTime.now();
        final normToday = DateTime(today.year, today.month, today.day);
        final tagged = Schedule(
          id: 'sc_tagged',
          date: normToday,
          title: '태그 일정',
          time: '14:00',
          tags: ['업무'],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: _lightTheme(),
            home: CalendarScreen(
              schedules: [tagged],
              situations: const [],
              showTips: false,
              initialFocusedDay: normToday,
              onSchedulesChanged: (_) {},
              onSituationsChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // New schedule dialog -> collapsed by default
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.text('태그'), findsNothing);
        expect(find.text('준비시간'), findsNothing);
        expect(find.text('반복 주기 설정'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey('schedule_advanced_options_toggle')),
        );
        await tester.pumpAndSettle();
        expect(find.text('태그'), findsOneWidget);
        expect(find.text('준비시간'), findsOneWidget);
        expect(find.text('반복 주기 설정'), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, '취소'));
        await tester.pumpAndSettle();

        // Edit existing tagged schedule -> auto-expanded
        await tester.tap(find.widgetWithText(ListTile, '태그 일정'));
        await tester.pumpAndSettle();
        expect(find.text('태그'), findsOneWidget);
        expect(find.text('반복 주기 설정'), findsOneWidget);
      },
    );

    testWidgets(
      'Todo dialog collapses advanced options on new and auto-expands on edit when subItems exist',
      (tester) async {
        _usePhoneViewport(tester);
        final todo = TodoItem(
          id: 't_sub',
          title: '세부 포함 할 일',
          subItems: [TodoSubItem(id: 'sub1', name: '자료 조사')],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: _lightTheme(),
            home: TodoScreen(
              todos: [todo],
              showTips: false,
              onTodosChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // New todo dialog -> collapsed by default
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.text('세부 사항'), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey('todo_advanced_options_toggle')),
        );
        await tester.pumpAndSettle();
        expect(find.text('세부 사항'), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, '취소'));
        await tester.pumpAndSettle();

        // Edit existing todo with subItems -> auto-expanded
        await tester.tap(find.text('세부 포함 할 일'));
        await tester.pumpAndSettle();
        expect(find.text('세부 사항'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('자료 조사'),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
