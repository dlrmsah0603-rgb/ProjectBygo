import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/screens/todo_screen.dart';
import 'package:projectbygo/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _keyOf(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Widget buildApp(List<TodoItem> todos) {
    return MaterialApp(
      theme: AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: Colors.indigo.toARGB32(),
        blackAndWhiteColorValue: 0xFF000000,
      ),
      home: TodoScreen(
        todos: todos,
        showTips: false,
        onTodosChanged: (_) {},
      ),
    );
  }

  testWidgets(
      'collapses/expands date groups independently per section and supports expand/collapse all',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final todayKey = _keyOf(today);

    final todos = [
      TodoItem(id: 'o_today', title: '진행 오늘 할 일', dueDate: today),
      TodoItem(id: 'o_none', title: '진행 기한 없음 일'),
      TodoItem(
        id: 'c_today',
        title: '완료 오늘 할 일',
        dueDate: today,
        isCompleted: true,
      ),
    ];

    await tester.pumpWidget(buildApp(todos));
    await tester.pumpAndSettle();

    // Initially ongoing date groups are expanded
    expect(find.text('진행 오늘 할 일'), findsOneWidget);
    expect(find.text('진행 기한 없음 일'), findsOneWidget);

    // Collapse ongoing today group
    await tester.tap(find.byKey(ValueKey('todo_date_header_ongoing_$todayKey')));
    await tester.pumpAndSettle();
    expect(find.text('진행 오늘 할 일'), findsNothing);
    expect(find.text('진행 기한 없음 일'), findsOneWidget);

    // Expand completed section: completed today group stays independently expanded
    await tester.tap(find.text('완료됨 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('완료 오늘 할 일'), findsOneWidget);

    // Collapse completed today group -> does not affect ongoing 'none'
    await tester.tap(
      find.byKey(ValueKey('todo_date_header_completed_$todayKey')),
    );
    await tester.pumpAndSettle();
    expect(find.text('완료 오늘 할 일'), findsNothing);
    expect(find.text('진행 기한 없음 일'), findsOneWidget);

    // Ongoing '전체 접기' collapses remaining ongoing group, button becomes '전체 펼치기'
    await tester.tap(find.byKey(const ValueKey('todo_toggle_all_ongoing')));
    await tester.pumpAndSettle();
    expect(find.text('진행 오늘 할 일'), findsNothing);
    expect(find.text('진행 기한 없음 일'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('todo_toggle_all_ongoing')),
        matching: find.text('전체 펼치기'),
      ),
      findsOneWidget,
    );

    // Ongoing '전체 펼치기' expands all ongoing groups again
    await tester.tap(find.byKey(const ValueKey('todo_toggle_all_ongoing')));
    await tester.pumpAndSettle();
    expect(find.text('진행 오늘 할 일'), findsOneWidget);
    expect(find.text('진행 기한 없음 일'), findsOneWidget);

    // Completed '전체 펼치기' expands completed today group
    await tester.tap(find.byKey(const ValueKey('todo_toggle_all_completed')));
    await tester.pumpAndSettle();
    expect(find.text('완료 오늘 할 일'), findsOneWidget);
  });

  testWidgets(
      'shows semantic badges only in ongoing section and separates subItems surface color',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final tomorrow = today.add(const Duration(days: 1));

    final todos = [
      TodoItem(
        id: 'o_late',
        title: '어제 지연 항목',
        dueDate: yesterday,
        subItems: [TodoSubItem(id: 'sub1', name: '세부 작업')],
      ),
      TodoItem(id: 'o_today', title: '오늘 항목', dueDate: today),
      TodoItem(id: 'o_tmrw', title: '내일 항목', dueDate: tomorrow),
      TodoItem(
        id: 'c_late',
        title: '완료된 과거 항목',
        dueDate: yesterday.subtract(const Duration(days: 2)),
        isCompleted: true,
      ),
    ];

    await tester.pumpWidget(buildApp(todos));
    await tester.pumpAndSettle();

    expect(find.text('지연 D+1'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(ValueKey('todo_date_header_ongoing_${_keyOf(today)}')),
        matching: find.text('오늘'),
      ),
      findsOneWidget,
    );
    expect(find.text('내일'), findsOneWidget);

    // Expand completed section: no semantic badge for past due completed item
    await tester.tap(find.text('완료됨 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('완료된 과거 항목'), findsOneWidget);
    expect(find.text('지연 D+3'), findsNothing);

    // Verify subItems container background differs from outer cardSurface
    final outerCard = tester.widget<Container>(
      find.byKey(ValueKey('todo_date_card_ongoing_${_keyOf(yesterday)}')),
    );
    final subBox = tester.widget<Container>(
      find.byKey(const ValueKey('todo_subitems_o_late')),
    );
    final outerColor = (outerCard.decoration! as BoxDecoration).color;
    final subColor = (subBox.decoration! as BoxDecoration).color;
    expect(outerColor, BygoPalette.light.cardSurface);
    expect(subColor, BygoPalette.light.subtleSurface);
    expect(subColor, isNot(outerColor));
  });

  testWidgets('adding a new todo auto-expands its collapsed date group',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final todos = <TodoItem>[
      TodoItem(id: 'o_none_existing', title: '기존 기한 없음 할 일'),
    ];

    await tester.pumpWidget(buildApp(todos));
    await tester.pumpAndSettle();

    // Collapse '기한 없음' group
    await tester.tap(find.byKey(const ValueKey('todo_date_header_ongoing_none')));
    await tester.pumpAndSettle();
    expect(find.text('기존 기한 없음 할 일'), findsNothing);

    // Add a new todo with no due date (defaults to '기한 없음')
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == '할 일 제목 *',
      ),
      '새로 추가한 할 일',
    );
    await tester.tap(find.widgetWithText(FilledButton, '저장'));
    await tester.pumpAndSettle();

    // '기한 없음' group auto-expands and shows both existing and new todo
    expect(find.text('기존 기한 없음 할 일'), findsOneWidget);
    expect(find.text('새로 추가한 할 일'), findsOneWidget);
  });
}
