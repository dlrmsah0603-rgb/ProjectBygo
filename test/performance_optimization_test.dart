import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/screens/calendar_screen.dart';
import 'package:projectbygo/services/notification_service.dart';
import 'package:projectbygo/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_10y.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tz.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Seoul'));
  });

  group('NotificationService digest deduplication', () {
    test('skips schedule OS IPC when only unrelated checklist state changes', () async {
      int pendingCalls = 0;
      int scheduleCalls = 0;
      int cancelCalls = 0;
      final prefs = await SharedPreferences.getInstance();

      final service = NotificationService.forTesting(
        initializeTimeZonesOverride: () {},
        localTimezoneGetter: () async => 'Asia/Seoul',
        initializePluginOverride: (_, _) async => true,
        createChannelOverride: () async {},
        prefsProviderOverride: () async => prefs,
        pendingNotificationsOverride: () async {
          pendingCalls++;
          return const [
            PendingNotificationRequest(11, 'old', 'body', 'schedule:old'),
          ];
        },
        cancelNotificationOverride: (_) async => cancelCalls++,
        zonedScheduleOverride: ({
          required int id,
          required String? title,
          required String? body,
          required tz.TZDateTime scheduledDate,
          required NotificationDetails details,
          required String payload,
        }) async {
          scheduleCalls++;
        },
      );

      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final base = Schedule(
        id: 'sc_1',
        date: DateTime(tomorrow.year, tomorrow.month, tomorrow.day),
        title: '출근',
        time: '09:00',
        prepMinutesBefore: 30,
      );

      await service.syncScheduleNotifications([base]);
      expect(pendingCalls, 1);
      expect(cancelCalls, 1);
      expect(scheduleCalls, 1);

      // Mutating only checkedItemIdsByDate must NOT trigger OS IPC
      final checkedCopy = base.copyWith(
        checkedItemIdsByDate: {
          Schedule.dateKey(base.date): ['item_1'],
        },
      );
      await service.syncScheduleNotifications([checkedCopy]);
      expect(pendingCalls, 1);
      expect(cancelCalls, 1);
      expect(scheduleCalls, 1);

      // Changing time DOES change the digest and triggers re-sync
      final updatedTime = checkedCopy.copyWith(time: '10:00');
      await service.syncScheduleNotifications([updatedTime]);
      expect(pendingCalls, 2);
      expect(cancelCalls, 2);
      expect(scheduleCalls, 2);
    });

    test('skips todo OS IPC when planned reminder entries are unchanged', () async {
      int pendingCalls = 0;
      int scheduleCalls = 0;
      final prefs = await SharedPreferences.getInstance();

      final service = NotificationService.forTesting(
        initializeTimeZonesOverride: () {},
        localTimezoneGetter: () async => 'Asia/Seoul',
        initializePluginOverride: (_, _) async => true,
        createChannelOverride: () async {},
        prefsProviderOverride: () async => prefs,
        pendingNotificationsOverride: () async {
          pendingCalls++;
          return const [];
        },
        cancelNotificationOverride: (_) async {},
        zonedScheduleOverride: ({
          required int id,
          required String? title,
          required String? body,
          required tz.TZDateTime scheduledDate,
          required NotificationDetails details,
          required String payload,
        }) async {
          scheduleCalls++;
        },
      );

      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final todo = TodoItem(
        id: 't_1',
        title: '보고서 제출',
        dueDate: DateTime(tomorrow.year, tomorrow.month, tomorrow.day),
        dueTime: '18:00',
        reminderMinutesBefore: 60,
      );

      await service.syncTodoNotifications([todo]);
      expect(pendingCalls, 1);
      expect(scheduleCalls, 1);

      // Identical reminder target skips IPC
      await service.syncTodoNotifications([todo.copyWith()]);
      expect(pendingCalls, 1);
      expect(scheduleCalls, 1);

      // Changing title triggers re-sync
      await service.syncTodoNotifications([todo.copyWith(title: '최종 보고서 제출')]);
      expect(pendingCalls, 2);
      expect(scheduleCalls, 2);
    });
  });

  group('StorageService startup calendar view prefs', () {
    test('loads calendarHeightStage, selectedTags, and showTodos in single snapshot', () async {
      SharedPreferences.setMockInitialValues({
        'bygo_calendar_height_stage': 'expanded',
        'bygo_calendar_selected_tags': ['업무', '운동'],
        'bygo_calendar_show_todos': false,
      });

      final storage = StorageService();
      final snapshot = await storage.loadStartupData();

      expect(snapshot.storageUnavailable, isFalse);
      expect(snapshot.calendarHeightStage, 'expanded');
      expect(snapshot.calendarSelectedTags, ['업무', '운동']);
      expect(snapshot.calendarShowTodos, isFalse);
    });
  });

  group('CalendarScreen localized drag and initial view state', () {
    testWidgets('uses initial view state synchronously and drags smoothly', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: CalendarScreen(
            schedules: const [],
            situations: const [],
            showTips: false,
            hasInitialViewState: true,
            initialHeightStage: 'month',
            initialSelectedTags: const [],
            initialShowTodos: false,
            onSchedulesChanged: (_) {},
            onSituationsChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final todoChip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, '할 일'),
      );
      expect(todoChip.selected, isFalse);

      final handle = find.byKey(const ValueKey('calendar_drag_handle'));
      expect(handle, findsOneWidget);

      await tester.drag(handle, const Offset(0, -160));
      await tester.pumpAndSettle();

      expect(find.byType(CalendarScreen), findsOneWidget);
    });
  });
}
