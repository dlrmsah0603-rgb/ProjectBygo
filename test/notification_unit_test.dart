import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/services/notification_service.dart';

void main() {
  group('Notification & Reminder calculations', () {
    test('TodoItem reminder calculation with due time', () {
      final todo = TodoItem(
        id: '1',
        title: '과제 제출',
        dueDate: DateTime(2026, 11, 4),
        dueTime: '15:00',
        reminderMinutesBefore: 30,
      );

      expect(todo.hasReminder, isTrue);
      expect(todo.reminderSummaryText, '30분 전');
      expect(todo.reminderDateTime, DateTime(2026, 11, 4, 14, 30));
    });

    test('TodoItem without reminder or dueTime returns null reminderDateTime', () {
      final todoNoTime = TodoItem(
        id: '2',
        title: '시간 미지정 할 일',
        dueDate: DateTime(2026, 11, 4),
        reminderMinutesBefore: 30,
      );
      expect(todoNoTime.reminderDateTime, isNull);

      final todoNoReminder = TodoItem(
        id: '3',
        title: '알림 미설정 할 일',
        dueDate: DateTime(2026, 11, 4),
        dueTime: '18:00',
      );
      expect(todoNoReminder.hasReminder, isFalse);
      expect(todoNoReminder.reminderDateTime, isNull);
    });

    test('Schedule prepDateTime calculation', () {
      final schedule = Schedule(
        id: 's1',
        title: '회의',
        date: DateTime(2026, 11, 4),
        time: '10:00',
        prepMinutesBefore: 15,
      );

      expect(schedule.hasPrepTime, isTrue);
      expect(schedule.prepSummaryText, '15분 전 (09:45)');
      final prepDt = schedule.prepDateTimeForDay(DateTime(2026, 11, 4));
      expect(prepDt, DateTime(2026, 11, 4, 9, 45));
    });

    test('TodoItem copyWith and JSON serialization preserves reminderMinutesBefore', () {
      final original = TodoItem(
        id: 't_json',
        title: '테스트',
        dueDate: DateTime(2026, 11, 4),
        dueTime: '20:00',
        reminderMinutesBefore: 60,
      );

      final json = original.toJson();
      expect(json['reminderMinutesBefore'], 60);

      final fromJson = TodoItem.fromJson(json);
      expect(fromJson.reminderMinutesBefore, 60);
      expect(fromJson.reminderSummaryText, '1시간 전');

      final copied = fromJson.copyWith(clearReminderMinutes: true);
      expect(copied.reminderMinutesBefore, isNull);
      expect(copied.hasReminder, isFalse);
    });
  });

  group('NotificationService.computeScheduleNotificationDays', () {
    final now = DateTime(2026, 12, 19, 10, 0);

    test('includes future non-repeating schedule dates beyond today', () {
      final tomorrow = Schedule(
        id: 's_tomorrow',
        title: '내일 회의',
        date: DateTime(2026, 12, 20),
        time: '09:00',
        prepMinutesBefore: 30,
      );
      final tenDaysAhead = Schedule(
        id: 's_10d',
        title: '열흘 뒤 일정',
        date: DateTime(2026, 12, 29),
        time: '14:00',
        prepMinutesBefore: 15,
      );

      expect(
        NotificationService.computeScheduleNotificationDays(tomorrow, now: now),
        [DateTime(2026, 12, 20)],
      );
      expect(
        NotificationService.computeScheduleNotificationDays(
          tenDaysAhead,
          now: now,
        ),
        [DateTime(2026, 12, 29)],
      );
    });

    test('returns empty for past, deleted, all-day, or auto-record schedules', () {
      final past = Schedule(
        id: 's_past',
        title: '지난 일정',
        date: DateTime(2026, 12, 19),
        time: '09:00',
        prepMinutesBefore: 30,
      );
      final deleted = Schedule(
        id: 's_del',
        title: '삭제 일정',
        date: DateTime(2026, 12, 20),
        time: '09:00',
        prepMinutesBefore: 30,
        isDeleted: true,
      );
      final allDay = Schedule(
        id: 's_all_day',
        title: '종일 일정',
        date: DateTime(2026, 12, 20),
        time: '00:00',
        prepMinutesBefore: 30,
        isAllDay: true,
      );
      final autoRecord = Schedule(
        id: 's_auto',
        title: '자동 기록',
        date: DateTime(2026, 12, 20),
        time: '12:00',
        prepMinutesBefore: 15,
        isAutoRecord: true,
      );

      expect(
        NotificationService.computeScheduleNotificationDays(past, now: now),
        isEmpty,
      );
      expect(
        NotificationService.computeScheduleNotificationDays(deleted, now: now),
        isEmpty,
      );
      expect(
        NotificationService.computeScheduleNotificationDays(allDay, now: now),
        isEmpty,
      );
      expect(
        NotificationService.computeScheduleNotificationDays(
          autoRecord,
          now: now,
        ),
        isEmpty,
      );
    });

    test('returns future occurrences for repeating daily schedule within horizon', () {
      final daily = Schedule(
        id: 's_daily',
        title: '매일 운동',
        date: DateTime(2026, 12, 19),
        time: '09:00',
        prepMinutesBefore: 30,
        repeatType: ScheduleRepeatType.daily,
      );

      final days = NotificationService.computeScheduleNotificationDays(
        daily,
        now: now,
        horizonDays: 14,
      );

      // Today (Dec 19 08:30) is before now (10:00), so Dec 20 .. Jan 1 (13 days)
      expect(days, hasLength(13));
      expect(days.first, DateTime(2026, 12, 20));
      expect(days.last, DateTime(2027, 1, 1));
    });
  });
}

