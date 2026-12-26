import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/models/situation_model.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StorageService corruption handling', () {
    test('corrupt JSON in schedules sets hasError and preserves raw backup', () async {
      const brokenRaw = '{not-valid-json';
      SharedPreferences.setMockInitialValues({'schedules': brokenRaw});
      final storage = StorageService();

      final result = await storage.loadSchedulesWithStatus();
      final prefs = await SharedPreferences.getInstance();

      expect(result.hasError, isTrue);
      expect(result.items, isEmpty);
      expect(result.rawBackupKey, 'schedules_corrupted_backup');
      expect(prefs.getString('schedules_corrupted_backup'), brokenRaw);
      expect(prefs.getString('schedules_corrupted_at'), isNotNull);
    });

    test('corrupt JSON in todos sets hasError and preserves raw backup', () async {
      const brokenRaw = '{"unexpected":"object"}';
      SharedPreferences.setMockInitialValues({'todos': brokenRaw});
      final storage = StorageService();

      final result = await storage.loadTodosWithStatus();
      final prefs = await SharedPreferences.getInstance();

      expect(result.hasError, isTrue);
      expect(result.items, isEmpty);
      expect(result.rawBackupKey, 'todos_corrupted_backup');
      expect(prefs.getString('todos_corrupted_backup'), brokenRaw);
    });

    test('corrupt JSON in situations sets hasError, backs up raw, returns defaults', () async {
      const brokenRaw = '[invalid';
      SharedPreferences.setMockInitialValues({'situations': brokenRaw});
      final storage = StorageService();

      final result = await storage.loadSituationsWithStatus();
      final prefs = await SharedPreferences.getInstance();

      expect(result.hasError, isTrue);
      expect(result.items, isNotEmpty);
      expect(result.rawBackupKey, 'situations_corrupted_backup');
      expect(prefs.getString('situations_corrupted_backup'), brokenRaw);
    });

    test('partially corrupt schedule list keeps valid items and reports skipped count', () async {
      final validSchedule = Schedule(
        id: 's_valid',
        date: DateTime(2026, 12, 20),
        title: '정상 일정',
        time: '09:00',
      );
      final mixedRaw = jsonEncode([validSchedule.toJson(), 'corrupt_entry']);
      SharedPreferences.setMockInitialValues({'schedules': mixedRaw});
      final storage = StorageService();

      final result = await storage.loadSchedulesWithStatus();
      final prefs = await SharedPreferences.getInstance();

      expect(result.hasError, isTrue);
      expect(result.skippedItemCount, 1);
      expect(result.items, hasLength(1));
      expect(result.items.first.id, 's_valid');
      expect(result.rawBackupSaved, isTrue);
      expect(prefs.getString('schedules_corrupted_backup'), mixedRaw);
    });

    test('returns null rawBackupKey when corrupted raw setString returns false', () async {
      const brokenRaw = '{corrupt-raw';
      SharedPreferences.setMockInitialValues({'schedules': brokenRaw});
      final storage = StorageService(
        writeStringOverride: (prefs, key, value) {
          if (key == 'schedules_corrupted_backup') {
            return Future<bool>.value(false);
          }
          return prefs.setString(key, value);
        },
      );

      final result = await storage.loadSchedulesWithStatus();
      final prefs = await SharedPreferences.getInstance();

      expect(result.hasError, isTrue);
      expect(result.rawBackupKey, isNull);
      expect(result.rawBackupSaved, isFalse);
      expect(result.errorMessage, contains('원본 백업에 실패'));
      expect(prefs.getString('schedules_corrupted_backup'), isNull);
      expect(prefs.getString('schedules_corrupted_at'), isNull);
    });

    test('returns null rawBackupKey when corrupted timestamp setString returns false', () async {
      const brokenRaw = '{"unexpected":"object"}';
      SharedPreferences.setMockInitialValues({'todos': brokenRaw});
      final storage = StorageService(
        writeStringOverride: (prefs, key, value) {
          if (key == 'todos_corrupted_at') {
            return Future<bool>.value(false);
          }
          return prefs.setString(key, value);
        },
      );

      final result = await storage.loadTodosWithStatus();

      expect(result.hasError, isTrue);
      expect(result.rawBackupKey, isNull);
      expect(result.rawBackupSaved, isFalse);
      expect(result.errorMessage, contains('원본 백업에 실패'));
    });

    test('returns defaults and rawBackupSaved=false when situations backup write fails', () async {
      const brokenRaw = '[broken';
      SharedPreferences.setMockInitialValues({'situations': brokenRaw});
      final storage = StorageService(
        writeStringOverride: (prefs, key, value) {
          if (key == 'situations_corrupted_backup') {
            return Future<bool>.value(false);
          }
          return prefs.setString(key, value);
        },
      );

      final result = await storage.loadSituationsWithStatus();

      expect(result.hasError, isTrue);
      expect(result.items, isNotEmpty);
      expect(result.rawBackupKey, isNull);
      expect(result.rawBackupSaved, isFalse);
      expect(result.errorMessage, contains('원본 백업에 실패'));
    });
  });

  group('StorageService atomic backup restore & unified version', () {
    test('importBackupJson rejects malformed later section without overwriting earlier section', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();

      final existingSchedule = Schedule(
        id: 's_existing',
        date: DateTime(2026, 12, 1),
        title: '기존 일정',
        time: '10:00',
      );
      await storage.saveSchedules([existingSchedule]);

      final badBackup = jsonEncode({
        'version': 3,
        'schedules': [
          Schedule(
            id: 's_new',
            date: DateTime(2026, 12, 2),
            title: '새 일정',
            time: '11:00',
          ).toJson(),
        ],
        'todos': ['invalid_todo_entry'],
      });

      final ok = await storage.importBackupJson(badBackup);
      final loaded = await storage.loadSchedules();

      expect(ok, isFalse);
      expect(loaded, hasLength(1));
      expect(loaded.first.id, 's_existing');
      expect(loaded.first.title, '기존 일정');
    });

    test('importBackupJson rolls back already-written keys when a later save fails', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService(
        writeStringOverride: (prefs, key, value) {
          if (key == 'todos') {
            return Future<bool>.value(false);
          }
          return prefs.setString(key, value);
        },
      );

      final originalSchedule = Schedule(
        id: 's_orig',
        date: DateTime(2026, 12, 1),
        title: '원본 일정',
        time: '08:00',
      );
      final originalTodo = TodoItem(
        id: 't_orig',
        title: '원본 할 일',
      );
      await storage.saveSchedules([originalSchedule]);

      // Store original todo directly via prefs because writeStringOverride fails on 'todos'
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('todos', jsonEncode([originalTodo.toJson()]));

      final backupJson = jsonEncode({
        'version': 3,
        'schedules': [
          Schedule(
            id: 's_new',
            date: DateTime(2026, 12, 5),
            title: '복원 시도 일정',
            time: '14:00',
          ).toJson(),
        ],
        'todos': [
          TodoItem(id: 't_new', title: '복원 시도 할 일').toJson(),
        ],
      });

      final ok = await storage.importBackupJson(backupJson);
      final schedulesAfter = await storage.loadSchedules();
      final todosAfter = await storage.loadTodos();

      expect(ok, isFalse);
      expect(schedulesAfter, hasLength(1));
      expect(schedulesAfter.first.id, 's_orig');
      expect(todosAfter, hasLength(1));
      expect(todosAfter.first.id, 't_orig');
    });

    test('exportBackupJson and buildBackupJsonString both emit version 3 and round-trip', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();

      await storage.saveSchedules([
        Schedule(
          id: 's1',
          date: DateTime(2026, 2, 28),
          title: '말일 점검',
          time: '09:30',
          repeatType: ScheduleRepeatType.monthly,
          repeatMonthEnd: true,
        ),
      ]);
      await storage.saveSituations([
        Situation(
          id: 'sit1',
          name: '테스트',
          iconCodePoint: 0xe88a,
          colorValue: 0xFF2196F3,
          items: [ChecklistItem(id: 'c1', name: '항목1')],
        ),
      ]);
      await storage.saveTodos([
        TodoItem(id: 't1', title: '테스트 할 일'),
      ]);

      final exported = await storage.exportBackupJson();
      final built = await storage.buildBackupJsonString();

      final exportedMap = jsonDecode(exported) as Map<String, dynamic>;
      final builtMap = jsonDecode(built) as Map<String, dynamic>;

      expect(exportedMap['version'], 3);
      expect(builtMap['version'], 3);

      await storage.resetAllData();
      final ok = await storage.importBackupJson(built);
      expect(ok, isTrue);

      final schedules = await storage.loadSchedules();
      expect(schedules, hasLength(1));
      expect(schedules.first.repeatMonthEnd, isTrue);
      expect((await storage.loadTodos()).single.id, 't1');
    });
  });

  group('Schedule.endTime & calendar view state persistence', () {
    test('Schedule endTime serialization, display text, and overnight endDateTimeForDay', () {
      final day = DateTime(2026, 12, 22);
      final normal = Schedule(
        id: 'e1',
        date: day,
        title: '스터디',
        time: '14:00',
        endTime: '16:30',
      );
      expect(normal.hasEndTime, isTrue);
      expect(normal.timeDisplayText, '14:00 ~ 16:30');
      expect(normal.endDateTimeForDay(day), DateTime(2026, 12, 22, 16, 30));

      final restored = Schedule.fromJson(normal.toJson());
      expect(restored.endTime, '16:30');
      expect(restored.copyWith(clearEndTime: true).endTime, isNull);

      final overnight = normal.copyWith(time: '23:00', endTime: '01:00');
      expect(overnight.endDateTimeForDay(day), DateTime(2026, 12, 23, 1, 0));

      final sameTime = normal.copyWith(time: '10:00', endTime: '10:00');
      expect(sameTime.endDateTimeForDay(day), DateTime(2026, 12, 22, 11, 0));

      final allDay = normal.copyWith(isAllDay: true);
      expect(allDay.hasEndTime, isFalse);
      expect(allDay.timeDisplayText, '종일');
      expect(allDay.endDateTimeForDay(day), isNull);
    });

    test('StorageService saves and loads calendar height stage, tags, and showTodos', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();

      expect(await storage.loadCalendarHeightStage(), isNull);
      expect(await storage.loadCalendarSelectedTags(), isEmpty);
      expect(await storage.loadCalendarShowTodos(), isTrue);

      expect(await storage.saveCalendarHeightStage('expanded'), isTrue);
      expect(await storage.saveCalendarSelectedTags(['업무', '개인']), isTrue);
      expect(await storage.saveCalendarShowTodos(false), isTrue);

      expect(await storage.loadCalendarHeightStage(), 'expanded');
      expect(await storage.loadCalendarSelectedTags(), ['업무', '개인']);
      expect(await storage.loadCalendarShowTodos(), isFalse);
    });
  });

  group('Schedule per-date checklist isolation', () {
    test('tracks checked item IDs independently per date, ignores deleted IDs, and deep copies', () {
      final dayA = DateTime(2026, 12, 22);
      final dayB = DateTime(2026, 12, 23);
      final schedule = Schedule(
        id: 'sc_iso',
        date: dayA,
        title: '출근',
        time: '09:00',
        repeatType: ScheduleRepeatType.daily,
        situationName: '출근',
      );

      schedule.setChecklistItemChecked(dayA, 'i1', true);
      schedule.setChecklistItemChecked(dayA, 'deleted_item', true);

      expect(schedule.isChecklistItemChecked(dayA, 'i1'), isTrue);
      expect(schedule.isChecklistItemChecked(dayB, 'i1'), isFalse);
      expect(schedule.checkedCountForDate(dayA, ['i1', 'i2']), 1);
      expect(schedule.checklistProgressForDate(dayA, ['i1', 'i2']), 0.5);
      expect(schedule.isChecklistCompleteForDate(dayA, ['i1', 'i2']), isFalse);

      schedule.setAllChecklistItemsChecked(dayA, ['i1', 'i2'], true);
      expect(schedule.isChecklistCompleteForDate(dayA, ['i1', 'i2']), isTrue);
      expect(schedule.isChecklistCompleteForDate(dayB, ['i1', 'i2']), isFalse);

      final copied = schedule.copyWith();
      copied.setChecklistItemChecked(dayA, 'i1', false);
      expect(schedule.isChecklistItemChecked(dayA, 'i1'), isTrue);
      expect(copied.isChecklistItemChecked(dayA, 'i1'), isFalse);

      schedule.setAllChecklistItemsChecked(dayA, ['i1', 'i2'], false);
      expect(schedule.checkedItemIdsByDate.containsKey('2026-12-22'), isFalse);
    });

    test('persists checkedItemIdsByDate through JSON backup export and import', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      final dayA = DateTime(2026, 12, 22);
      final dayB = DateTime(2026, 12, 23);

      final sc = Schedule(
        id: 'sc_backup_iso',
        date: dayA,
        title: '운동',
        time: '19:00',
        situationName: '운동',
        checkedItemIdsByDate: {
          Schedule.dateKey(dayA): ['g1', 'g2'],
          Schedule.dateKey(dayB): ['g1'],
        },
      );
      await storage.saveSchedules([sc]);
      final backupJson = await storage.exportBackupJson();
      await storage.resetAllData();

      expect(await storage.importBackupJson(backupJson), isTrue);
      final loaded = (await storage.loadSchedules()).single;
      expect(loaded.checkedItemIdsForDate(dayA), {'g1', 'g2'});
      expect(loaded.checkedItemIdsForDate(dayB), {'g1'});
    });
  });

  group('StorageService Korean holidays preference', () {
    test('defaults to true, saves false, and round-trips through backup JSON (version 3)', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();

      expect(await storage.loadShowKoreanHolidays(), isTrue);
      expect(await storage.saveShowKoreanHolidays(false), isTrue);
      expect(await storage.loadShowKoreanHolidays(), isFalse);

      final backupJson = await storage.exportBackupJson();
      final decoded = jsonDecode(backupJson) as Map<String, dynamic>;
      expect(decoded['version'], 3);
      expect(decoded['showKoreanHolidays'], isFalse);

      await storage.saveShowKoreanHolidays(true);
      expect(await storage.loadShowKoreanHolidays(), isTrue);

      expect(await storage.importBackupJson(backupJson), isTrue);
      expect(await storage.loadShowKoreanHolidays(), isFalse);
    });
  });
}
