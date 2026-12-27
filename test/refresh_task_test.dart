import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/main.dart';
import 'package:projectbygo/models/refresh_task_model.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/screens/settings_screen.dart';
import 'package:projectbygo/screens/todo_screen.dart';
import 'package:projectbygo/services/storage_service.dart';
import 'package:projectbygo/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void usePhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SettingsScreen.resetSyncPrefsCacheForTesting();
  });

  group('RefreshTask model', () {
    test('normalizes optional fields, formats duration labels, and round-trips JSON', () {
      final task = RefreshTask(
        id: 'r1',
        title: '스트레칭',
        durationMinutes: 15,
        memo: '  목과 어깨 풀기  ',
        tag: '  몸 움직이기 ',
        repeatType: RefreshRepeatType.daily,
        repeatInterval: 3,
        createdAt: DateTime(2026, 12, 27, 9, 0),
      );

      expect(task.durationLabel, '15분');
      expect(task.memo, '목과 어깨 풀기');
      expect(task.tag, '몸 움직이기');
      expect(task.repeatSummaryText, '3일마다');

      final json = task.toJson();
      final decoded = RefreshTask.fromJson(json);
      expect(decoded.id, 'r1');
      expect(decoded.title, '스트레칭');
      expect(decoded.durationMinutes, 15);
      expect(decoded.memo, '목과 어깨 풀기');
      expect(decoded.tag, '몸 움직이기');
      expect(decoded.repeatType, RefreshRepeatType.daily);
      expect(decoded.repeatInterval, 3);

      final fromStringRepeat = RefreshTask.fromJson({
        ...json,
        'durationMinutes': 0,
        'memo': '   ',
        'tag': '',
        'repeatType': 'weekly',
        'repeatInterval': 0,
      });
      expect(fromStringRepeat.durationMinutes, isNull);
      expect(fromStringRepeat.memo, isNull);
      expect(fromStringRepeat.tag, isNull);
      expect(fromStringRepeat.repeatType, RefreshRepeatType.weekly);
      expect(fromStringRepeat.repeatInterval, 1);
      expect(fromStringRepeat.repeatSummaryText, '매주');

      expect(
        RefreshTask(id: 'd60', title: '산책', durationMinutes: 60).durationLabel,
        '1시간',
      );
      expect(
        RefreshTask(id: 'd75', title: '독서', durationMinutes: 75).durationLabel,
        '1시간 15분',
      );
    });

    test('computes nextActivationDate for daily, weekly, and monthly end-of-month clamping', () {
      final nonRepeating = RefreshTask(id: 'nr', title: '창문 열기');
      nonRepeating.toggleCompleted(true, DateTime(2026, 1, 10, 14, 0));
      expect(nonRepeating.isCompleted, isTrue);
      expect(nonRepeating.nextActivationDate, isNull);

      final daily = RefreshTask(
        id: 'rd',
        title: '물 마시기',
        repeatType: RefreshRepeatType.daily,
        repeatInterval: 2,
      );
      daily.toggleCompleted(true, DateTime(2026, 1, 10, 14, 0));
      expect(daily.nextActivationDate, DateTime(2026, 1, 12));

      final weekly = RefreshTask(
        id: 'rw',
        title: '책상 정리',
        repeatType: RefreshRepeatType.weekly,
        repeatInterval: 2,
      );
      weekly.toggleCompleted(true, DateTime(2026, 1, 10, 14, 0));
      expect(weekly.nextActivationDate, DateTime(2026, 1, 24));

      // Monthly anchorDay=31 clamps Jan 31 -> Feb 28 -> Mar 31 (2026 non-leap year)
      final monthly = RefreshTask(
        id: 'rm',
        title: '월간 정리',
        repeatType: RefreshRepeatType.monthly,
        repeatInterval: 1,
      );
      monthly.toggleCompleted(true, DateTime(2026, 1, 31, 12, 0));
      expect(monthly.anchorDay, 31);
      expect(monthly.nextActivationDate, DateTime(2026, 2, 28));

      expect(
        monthly.checkAndReactivateIfDue(DateTime(2026, 2, 28, 0, 0)),
        isTrue,
      );
      expect(monthly.isCompleted, isFalse);
      monthly.toggleCompleted(true, DateTime(2026, 2, 28, 15, 0));
      expect(monthly.nextActivationDate, DateTime(2026, 3, 31));
    });

    test('respects dailyResetTime for logical day and reactivation threshold', () {
      final task = RefreshTask(
        id: 'rt',
        title: '환기하기',
        repeatType: RefreshRepeatType.daily,
        repeatInterval: 1,
      );

      // Completed at 02:30 with dailyResetTime 04:00 -> logical day is Dec 26, next is Dec 27 04:00
      task.toggleCompleted(
        true,
        DateTime(2026, 12, 27, 2, 30),
        dailyResetTime: '04:00',
      );
      expect(task.nextActivationDate, DateTime(2026, 12, 27));
      expect(
        task.shouldReactivateAt(
          DateTime(2026, 12, 27, 3, 59),
          dailyResetTime: '04:00',
        ),
        isFalse,
      );
      expect(
        task.checkAndReactivateIfDue(
          DateTime(2026, 12, 27, 4, 0),
          dailyResetTime: '04:00',
        ),
        isTrue,
      );
      expect(task.isCompleted, isFalse);
      expect(task.completedAt, isNull);
      expect(task.nextActivationDate, isNull);
    });
  });

  group('StorageService RefreshTask persistence & backup', () {
    test('defaults to empty, saves/loads, and includes in loadStartupData', () async {
      final storage = StorageService();
      expect(await storage.loadRefreshTasks(), isEmpty);

      final task = RefreshTask(
        id: 'rs1',
        title: '먼지 털기',
        durationMinutes: 10,
        tag: '정리',
        memo: '책상 위만 간단히',
        repeatType: RefreshRepeatType.weekly,
      );
      expect(await storage.saveRefreshTasks([task]), isTrue);

      final loaded = await storage.loadRefreshTasks();
      expect(loaded, hasLength(1));
      expect(loaded.first.title, '먼지 털기');
      expect(loaded.first.durationMinutes, 10);

      final startup = await storage.loadStartupData();
      expect(startup.storageUnavailable, isFalse);
      expect(startup.refreshTasksResult.items, hasLength(1));
      expect(startup.refreshTasksResult.items.first.id, 'rs1');
    });

    test('backs up corrupted JSON and flags it in getCorruptedBackupFlags', () async {
      SharedPreferences.setMockInitialValues({
        'bygo_refresh_tasks': '{broken-json',
      });
      final storage = StorageService();

      final result = await storage.loadRefreshTasksWithStatus();
      expect(result.hasError, isTrue);
      expect(result.items, isEmpty);
      expect(result.rawBackupSaved, isTrue);

      final flags = await storage.getCorruptedBackupFlags();
      expect(flags['refreshTasks'], isTrue);
    });

    test('round-trips refreshTasks in version 3 backup and stays backward compatible', () async {
      final storage = StorageService();
      final task = RefreshTask(
        id: 'rb1',
        title: '차 한 잔 마시기',
        durationMinutes: 5,
        tag: '휴식',
      );
      await storage.saveTodos([TodoItem(id: 't1', title: '일반 할 일')]);
      await storage.saveRefreshTasks([task]);

      final exported = await storage.exportBackupJson();
      final decoded = jsonDecode(exported) as Map<String, dynamic>;
      expect(decoded['version'], 3);
      expect(decoded['refreshTasks'], hasLength(1));

      await storage.resetAllData();
      expect(await storage.loadRefreshTasks(), isEmpty);

      expect(await storage.importBackupJson(exported), isTrue);
      expect((await storage.loadRefreshTasks()).single.id, 'rb1');

      // Legacy version 3 backup without refreshTasks key still imports cleanly
      final legacyBackup = jsonEncode({
        'version': 3,
        'todos': [TodoItem(id: 't_legacy', title: '구버전 할 일').toJson()],
      });
      expect(await storage.importBackupJson(legacyBackup), isTrue);
      expect((await storage.loadTodos()).single.id, 't_legacy');
      expect((await storage.loadRefreshTasks()).single.id, 'rb1');
    });

    test('atomically rejects invalid refreshTasks backup without overwriting existing data', () async {
      final storage = StorageService();
      await storage.saveTodos([TodoItem(id: 't_keep', title: '유지할 할 일')]);
      await storage.saveRefreshTasks([
        RefreshTask(id: 'r_keep', title: '유지할 리프레시'),
      ]);

      final badTypeBackup = jsonEncode({
        'version': 3,
        'todos': [TodoItem(id: 't_new', title: '덮어쓰면 안됨').toJson()],
        'refreshTasks': 'invalid-type',
      });
      expect(await storage.importBackupJson(badTypeBackup), isFalse);

      final badEntryBackup = jsonEncode({
        'version': 3,
        'todos': [TodoItem(id: 't_new', title: '덮어쓰면 안됨').toJson()],
        'refreshTasks': ['not-a-map'],
      });
      expect(await storage.importBackupJson(badEntryBackup), isFalse);

      expect((await storage.loadTodos()).single.id, 't_keep');
      expect((await storage.loadRefreshTasks()).single.id, 'r_keep');
    });
  });

  group('TodoScreen Refresh Task mode UI', () {
    Widget buildTodoScreen({
      List<TodoItem> todos = const [],
      List<RefreshTask> refreshTasks = const [],
      ValueChanged<List<RefreshTask>>? onRefreshTasksChanged,
    }) {
      return MaterialApp(
        theme: AppTheme.build(
          brightness: Brightness.light,
          seedColorValue: Colors.indigo.toARGB32(),
          blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
        ),
        home: TodoScreen(
          todos: todos,
          refreshTasks: refreshTasks,
          showTips: false,
          onTodosChanged: (_) {},
          onRefreshTasksChanged: onRefreshTasksChanged,
        ),
      );
    }

    testWidgets('starts on todos mode, switches to clean empty refresh mode without picker or samples', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildTodoScreen());
      await tester.pumpAndSettle();

      expect(find.text('진행 중인 할 일이 없습니다.'), findsOneWidget);
      expect(find.text('리프레시'), findsOneWidget);

      await tester.tap(find.text('리프레시'));
      await tester.pumpAndSettle();

      expect(find.textContaining('등록된 리프레시 태스크가 없습니다.'), findsOneWidget);
      expect(find.textContaining('랜덤'), findsNothing);
      expect(find.textContaining('예시'), findsNothing);
      expect(find.text('최신순'), findsOneWidget);
      expect(find.text('짧은 순'), findsOneWidget);
      expect(find.text('긴 순'), findsOneWidget);
    });

    testWidgets('adds refresh task with custom duration, tag, memo, and repeat via + FAB', (tester) async {
      usePhoneViewport(tester);
      List<RefreshTask> latest = [];

      await tester.pumpWidget(
        buildTodoScreen(
          onRefreshTasksChanged: (updated) => latest = updated,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('리프레시'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, '제목 *'),
        '동네 한 바퀴 걷기',
      );
      await tester.tap(find.widgetWithText(ChoiceChip, '직접 입력'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '소요 시간 (분)'),
        '20',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '태그 직접 입력 (선택)'),
        '산책',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '메모 / 설명 (선택)'),
        '이어폰 없이 가볍게',
      );
      await tester.tap(find.widgetWithText(ChoiceChip, '일마다'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '간격'),
        '3',
      );

      await tester.tap(find.text('저장'));
      await tester.pumpAndSettle();

      expect(latest, hasLength(1));
      expect(latest.first.title, '동네 한 바퀴 걷기');
      expect(latest.first.durationMinutes, 20);
      expect(latest.first.tag, '산책');
      expect(latest.first.memo, '이어폰 없이 가볍게');
      expect(latest.first.repeatType, RefreshRepeatType.daily);
      expect(latest.first.repeatInterval, 3);

      expect(find.text('동네 한 바퀴 걷기'), findsOneWidget);
      expect(find.text('20분'), findsOneWidget);
      expect(find.text('#산책'), findsOneWidget);
      expect(find.text('이어폰 없이 가볍게'), findsOneWidget);
      expect(find.text('3일마다'), findsOneWidget);
    });

    testWidgets('sorts tasks by newest, shortest first, and longest first', (tester) async {
      usePhoneViewport(tester);
      final tasks = [
        RefreshTask(
          id: 't_old_30',
          title: '오래된 30분',
          durationMinutes: 30,
          createdAt: DateTime(2026, 12, 20, 10, 0),
        ),
        RefreshTask(
          id: 't_mid_none',
          title: '시간 미지정',
          createdAt: DateTime(2026, 12, 21, 10, 0),
        ),
        RefreshTask(
          id: 't_new_5',
          title: '최신 5분',
          durationMinutes: 5,
          createdAt: DateTime(2026, 12, 22, 10, 0),
        ),
      ];

      await tester.pumpWidget(buildTodoScreen(refreshTasks: tasks));
      await tester.pumpAndSettle();
      await tester.tap(find.text('리프레시'));
      await tester.pumpAndSettle();

      double yOf(String text) => tester.getTopLeft(find.text(text)).dy;

      // Default: newest
      expect(yOf('최신 5분'), lessThan(yOf('시간 미지정')));
      expect(yOf('시간 미지정'), lessThan(yOf('오래된 30분')));

      await tester.tap(find.widgetWithText(ChoiceChip, '짧은 순'));
      await tester.pumpAndSettle();
      expect(yOf('최신 5분'), lessThan(yOf('오래된 30분')));
      expect(yOf('오래된 30분'), lessThan(yOf('시간 미지정')));

      await tester.tap(find.widgetWithText(ChoiceChip, '긴 순'));
      await tester.pumpAndSettle();
      expect(yOf('오래된 30분'), lessThan(yOf('최신 5분')));
      expect(yOf('최신 5분'), lessThan(yOf('시간 미지정')));
    });

    testWidgets('completes to collapsed section, restores on uncheck, and supports swipe delete undo', (tester) async {
      usePhoneViewport(tester);
      final task = RefreshTask(
        id: 't_flow',
        title: '책상 닦기',
        durationMinutes: 5,
        repeatType: RefreshRepeatType.daily,
        repeatInterval: 1,
      );

      await tester.pumpWidget(buildTodoScreen(refreshTasks: [task]));
      await tester.pumpAndSettle();
      await tester.tap(find.text('리프레시'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(find.text('진행 중 (0)'), findsOneWidget);
      expect(find.text('완료됨 (1)'), findsOneWidget);
      expect(find.text('책상 닦기'), findsNothing);

      // Expand completed section and check return date + uncheck
      await tester.tap(find.text('완료됨 (1)'));
      await tester.pumpAndSettle();
      expect(find.text('책상 닦기'), findsOneWidget);
      expect(find.textContaining('복귀 예정'), findsOneWidget);

      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(find.text('진행 중 (1)'), findsOneWidget);
      expect(find.text('완료됨 (0)'), findsOneWidget);

      // Swipe delete and undo
      await tester.drag(
        find.byKey(const ValueKey('refresh_t_flow')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('진행 중 (0)'), findsOneWidget);
      expect(find.text('실행 취소'), findsOneWidget);

      await tester.tap(find.text('실행 취소'));
      await tester.pumpAndSettle();
      expect(find.text('진행 중 (1)'), findsOneWidget);
      expect(find.text('책상 닦기'), findsOneWidget);
    });
  });

  group('BygoApp RefreshTask lifecycle integration', () {
    testWidgets('auto-reactivates due repeating refresh task without touching todos', (tester) async {
      usePhoneViewport(tester);
      final dueTask = RefreshTask(
        id: 'r_due',
        title: '아침 기지개',
        repeatType: RefreshRepeatType.daily,
        repeatInterval: 1,
        isCompleted: true,
        completedAt: DateTime.now().subtract(const Duration(days: 2)),
        nextActivationDate: DateTime.now().subtract(const Duration(days: 1)),
      );
      final todo = TodoItem(
        id: 't_isolated',
        title: '일반 할 일 유지',
        isCompleted: true,
        completedAt: DateTime.now().subtract(const Duration(days: 2)),
      );

      SharedPreferences.setMockInitialValues({
        'bygo_refresh_tasks': jsonEncode([dueTask.toJson()]),
        'todos': jsonEncode([todo.toJson()]),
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

      final storage = StorageService();
      final savedRefresh = await storage.loadRefreshTasks();
      final savedTodos = await storage.loadTodos();

      expect(savedRefresh.single.isCompleted, isFalse);
      expect(savedTodos.single.isCompleted, isTrue);

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('할 일'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('리프레시'));
      await tester.pumpAndSettle();

      expect(find.text('진행 중 (1)'), findsOneWidget);
      expect(find.text('아침 기지개'), findsOneWidget);
    });
  });
}
