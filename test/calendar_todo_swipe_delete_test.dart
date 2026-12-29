import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/screens/calendar_screen.dart';
import 'package:projectbygo/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('캘린더 하단 로컬 할 일을 왼쪽으로 밀어 삭제하고 실행 취소할 수 있다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final targetDate = DateTime(2026, 12, 29);
    final todos = <TodoItem>[
      TodoItem(
        id: 'local_todo_1',
        title: '장보기 리스트 확인',
        dueDate: targetDate,
      ),
    ];

    List<TodoItem> latestTodos = List.of(todos);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(
          brightness: Brightness.light,
          seedColorValue: 0xFF3F51B5,
          blackAndWhiteColorValue: 0xFF000000,
        ),
        home: CalendarScreen(
          schedules: const [],
          situations: const [],
          todos: todos,
          initialFocusedDay: targetDate,
          showTips: false,
          onSchedulesChanged: (_) {},
          onSituationsChanged: (_) {},
          onTodosChanged: (updated) {
            latestTodos = List.of(updated);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final todoRowFinder = find.byKey(const ValueKey('cal_todo_local_todo_1'));
    expect(todoRowFinder, findsOneWidget);

    await tester.drag(todoRowFinder, const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(latestTodos, isEmpty);
    expect(find.text("'장보기 리스트 확인' 할 일이 삭제되었습니다."), findsOneWidget);
    expect(find.text('실행 취소'), findsOneWidget);

    await tester.tap(find.text('실행 취소'));
    await tester.pumpAndSettle();

    expect(latestTodos, hasLength(1));
    expect(latestTodos.first.id, 'local_todo_1');
    expect(todoRowFinder, findsOneWidget);
  });

  testWidgets('캘린더 하단 Google 연동 할 일은 밀어서 삭제 시 soft-delete 후 실행 취소로 복원된다',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final targetDate = DateTime(2026, 12, 29);
    final todos = <TodoItem>[
      TodoItem(
        id: 'google_todo_1',
        title: '구글 동기화 할 일',
        dueDate: targetDate,
        googleTaskId: 'gtask_123',
      ),
    ];

    List<TodoItem> latestTodos = List.of(todos);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(
          brightness: Brightness.light,
          seedColorValue: 0xFF3F51B5,
          blackAndWhiteColorValue: 0xFF000000,
        ),
        home: CalendarScreen(
          schedules: const [],
          situations: const [],
          todos: todos,
          initialFocusedDay: targetDate,
          showTips: false,
          onSchedulesChanged: (_) {},
          onSituationsChanged: (_) {},
          onTodosChanged: (updated) {
            latestTodos = List.of(updated);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final todoRowFinder = find.byKey(const ValueKey('cal_todo_google_todo_1'));
    expect(todoRowFinder, findsOneWidget);

    await tester.drag(todoRowFinder, const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(latestTodos, hasLength(1));
    expect(latestTodos.first.isDeleted, isTrue);
    expect(todoRowFinder, findsNothing);

    await tester.tap(find.text('실행 취소'));
    await tester.pumpAndSettle();

    expect(latestTodos, hasLength(1));
    expect(latestTodos.first.isDeleted, isFalse);
    expect(todoRowFinder, findsOneWidget);
  });
}
