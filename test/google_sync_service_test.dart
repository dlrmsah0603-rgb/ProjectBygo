import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/calendar/v3.dart' as cal;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/services/app_diagnostic_logger.dart';
import 'package:projectbygo/services/google_sync_service.dart';

http.Response _jsonResponse(Object body, {int statusCode = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    statusCode,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

http.Response _googleErrorResponse(int code, String message) {
  return _jsonResponse({
    'error': {
      'code': code,
      'message': message,
    },
  }, statusCode: code);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final service = GoogleSyncService.instance;

  group('GoogleSyncService Calendar safe delete & pagination', () {
    test('retains tombstone and skips re-import when remote delete returns 500', () async {
      final deletedLocal = Schedule(
        id: 'local_1',
        date: DateTime(2026, 12, 20),
        title: '삭제 예정 일정',
        time: '10:00',
        googleEventId: 'ev_1',
        isDeleted: true,
        lastEditedTime: DateTime(2026, 12, 19, 10, 0),
      );

      final mockClient = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.contains('/calendar/v3/calendars/primary/events')) {
          return _jsonResponse({
            'items': [
              {
                'id': 'ev_1',
                'summary': '삭제 예정 일정',
                'status': 'confirmed',
                'updated': '2026-12-19T00:00:00.000Z',
                'start': {'dateTime': '2026-12-20T01:00:00.000Z'},
                'end': {'dateTime': '2026-12-20T02:00:00.000Z'},
              },
            ],
          });
        }
        if (request.method == 'DELETE' && request.url.path.endsWith('/ev_1')) {
          return _googleErrorResponse(500, 'Internal error');
        }
        return _googleErrorResponse(404, 'Unexpected request: ${request.method} ${request.url}');
      });

      final result = await service.syncSchedules(
        localSchedules: [deletedLocal],
        situations: const [],
        clientOverride: mockClient,
        timeZoneOverride: 'Asia/Seoul',
      );

      expect(result.failedDeleteCount, 1);
      expect(result.deletedCount, 0);
      expect(result.downloadedCount, 0);
      expect(result.items, hasLength(1));
      expect(result.items.first.id, 'local_1');
      expect(result.items.first.isDeleted, isTrue);
      expect(result.message, contains('삭제 실패 1'));
    });

    test('drops tombstone when remote delete returns 404 or 410', () async {
      final deleted404 = Schedule(
        id: 'local_404',
        date: DateTime(2026, 12, 20),
        title: '이미 삭제 404',
        time: '10:00',
        googleEventId: 'ev_404',
        isDeleted: true,
      );
      final deleted410 = Schedule(
        id: 'local_410',
        date: DateTime(2026, 12, 20),
        title: '이미 삭제 410',
        time: '11:00',
        googleEventId: 'ev_410',
        isDeleted: true,
      );

      final mockClient = MockClient((request) async {
        if (request.method == 'GET') {
          return _jsonResponse({'items': []});
        }
        if (request.method == 'DELETE' && request.url.path.endsWith('/ev_404')) {
          return _googleErrorResponse(404, 'Not found');
        }
        if (request.method == 'DELETE' && request.url.path.endsWith('/ev_410')) {
          return _googleErrorResponse(410, 'Resource has been deleted');
        }
        return _googleErrorResponse(500, 'Unexpected');
      });

      final result = await service.syncSchedules(
        localSchedules: [deleted404, deleted410],
        situations: const [],
        clientOverride: mockClient,
        timeZoneOverride: 'Asia/Seoul',
      );

      expect(result.failedDeleteCount, 0);
      expect(result.deletedCount, 2);
      expect(result.items, isEmpty);
    });

    test('follows nextPageToken across multiple Calendar pages', () async {
      int getCount = 0;
      final mockClient = MockClient((request) async {
        if (request.method == 'GET') {
          getCount++;
          final pageToken = request.url.queryParameters['pageToken'];
          if (pageToken == null) {
            return _jsonResponse({
              'nextPageToken': 'page_2',
              'items': [
                {
                  'id': 'ev_page1',
                  'summary': '페이지 1 일정',
                  'status': 'confirmed',
                  'updated': '2026-12-19T00:00:00.000Z',
                  'start': {'dateTime': '2026-12-20T01:00:00.000Z'},
                  'end': {'dateTime': '2026-12-20T02:00:00.000Z'},
                },
              ],
            });
          }
          if (pageToken == 'page_2') {
            return _jsonResponse({
              'items': [
                {
                  'id': 'ev_page2',
                  'summary': '페이지 2 일정',
                  'status': 'confirmed',
                  'updated': '2026-12-19T00:00:00.000Z',
                  'start': {'dateTime': '2026-12-21T01:00:00.000Z'},
                  'end': {'dateTime': '2026-12-21T02:00:00.000Z'},
                },
              ],
            });
          }
        }
        return _googleErrorResponse(404, 'Unexpected');
      });

      final result = await service.syncSchedules(
        localSchedules: const [],
        situations: const [],
        clientOverride: mockClient,
        timeZoneOverride: 'Asia/Seoul',
      );

      expect(getCount, 2);
      expect(result.downloadedCount, 2);
      expect(
        result.items.map((e) => e.googleEventId).toSet(),
        {'ev_page1', 'ev_page2'},
      );
    });
  });

  group('GoogleSyncService Tasks safe delete & pagination', () {
    test('retains tombstone when remote task delete returns 500', () async {
      final deletedTodo = TodoItem(
        id: 't_local_1',
        title: '삭제 실패 할 일',
        googleTaskId: 'tk_1',
        isDeleted: true,
      );

      final mockClient = MockClient((request) async {
        if (request.method == 'GET' &&
            Uri.decodeComponent(request.url.path)
                .contains('/tasks/v1/lists/@default/tasks')) {
          return _jsonResponse({
            'items': [
              {
                'id': 'tk_1',
                'title': '삭제 실패 할 일',
                'status': 'needsAction',
                'updated': '2026-12-19T00:00:00.000Z',
              },
            ],
          });
        }
        if (request.method == 'DELETE' && request.url.path.endsWith('/tk_1')) {
          return _googleErrorResponse(500, 'Server error');
        }
        return _googleErrorResponse(404, 'Unexpected');
      });

      final result = await service.syncTodos(
        localTodos: [deletedTodo],
        clientOverride: mockClient,
      );

      expect(result.failedDeleteCount, 1);
      expect(result.deletedCount, 0);
      expect(result.downloadedCount, 0);
      expect(result.items, hasLength(1));
      expect(result.items.first.isDeleted, isTrue);
      expect(result.message, contains('삭제 실패 1'));
    });

    test('drops tombstone when remote task delete returns 404', () async {
      final deletedTodo = TodoItem(
        id: 't_local_404',
        title: '이미 삭제된 할 일',
        googleTaskId: 'tk_404',
        isDeleted: true,
      );

      final mockClient = MockClient((request) async {
        if (request.method == 'GET') {
          return _jsonResponse({'items': []});
        }
        if (request.method == 'DELETE' && request.url.path.endsWith('/tk_404')) {
          return _googleErrorResponse(404, 'Not found');
        }
        return _googleErrorResponse(500, 'Unexpected');
      });

      final result = await service.syncTodos(
        localTodos: [deletedTodo],
        clientOverride: mockClient,
      );

      expect(result.failedDeleteCount, 0);
      expect(result.deletedCount, 1);
      expect(result.items, isEmpty);
    });

    test('follows nextPageToken across multiple Tasks pages (>100 tasks)', () async {
      final page1Tasks = List.generate(
        100,
        (i) => {
          'id': 'tk_p1_$i',
          'title': 'Task $i',
          'status': 'needsAction',
          'updated': '2026-12-19T00:00:00.000Z',
        },
      );
      final page2Tasks = List.generate(
        5,
        (i) => {
          'id': 'tk_p2_$i',
          'title': 'Task extra $i',
          'status': 'needsAction',
          'updated': '2026-12-19T00:00:00.000Z',
        },
      );

      int getCount = 0;
      final mockClient = MockClient((request) async {
        if (request.method == 'GET') {
          getCount++;
          final pageToken = request.url.queryParameters['pageToken'];
          if (pageToken == null) {
            return _jsonResponse({
              'nextPageToken': 'tasks_page_2',
              'items': page1Tasks,
            });
          }
          if (pageToken == 'tasks_page_2') {
            return _jsonResponse({'items': page2Tasks});
          }
        }
        return _googleErrorResponse(404, 'Unexpected');
      });

      final result = await service.syncTodos(
        localTodos: const [],
        clientOverride: mockClient,
      );

      expect(getCount, 2);
      expect(result.downloadedCount, 105);
      expect(result.items, hasLength(105));
    });
  });

  group('GoogleSyncService Drive without auth', () {
    test('backupJsonToDrive returns null instead of mock id when unauthenticated', () async {
      final id = await service.backupJsonToDrive(jsonContent: '{}');
      expect(id, isNull);
    });

    test('listDriveBackups returns empty list instead of mock backup when unauthenticated', () async {
      final list = await service.listDriveBackups();
      expect(list, isEmpty);
    });
  });

  group('GoogleSyncService RRULE BYMONTHDAY=-1 handling', () {
    test('does not overflow short months and round-trips month-end flag', () {
      final base = Schedule(
        id: 'r_month_end',
        date: DateTime(2026, 2, 28),
        title: '월말 정산',
        time: '18:00',
      );

      final parsed = service.applyRRuleForTest(
        base,
        'RRULE:FREQ=MONTHLY;BYMONTHDAY=-1',
      );

      expect(parsed.date, DateTime(2026, 2, 28));
      expect(parsed.repeatType, ScheduleRepeatType.monthly);
      expect(parsed.repeatMonthEnd, isTrue);

      expect(parsed.occursOn(DateTime(2026, 2, 28)), isTrue);
      expect(parsed.occursOn(DateTime(2026, 3, 31)), isTrue);
      expect(parsed.occursOn(DateTime(2026, 4, 30)), isTrue);
      expect(parsed.occursOn(DateTime(2026, 5, 31)), isTrue);
      expect(parsed.occursOn(DateTime(2026, 3, 28)), isFalse);

      expect(
        service.scheduleToRRuleForTest(parsed),
        'RRULE:FREQ=MONTHLY;BYMONTHDAY=-1',
      );
    });
  });

  group('GoogleSyncService endTime mapping', () {
    test('round-trips explicit endTime, overnight endTime, and omits when unset', () {
      final explicit = Schedule(
        id: 's_end',
        date: DateTime(2026, 12, 22),
        title: '회의',
        time: '14:00',
        endTime: '16:30',
      );
      final explicitEvent = service.scheduleToGoogleEventForTest(
        explicit,
        const [],
        timeZone: 'Asia/Seoul',
      );
      expect(explicitEvent.start?.dateTime, DateTime(2026, 12, 22, 14, 0));
      expect(explicitEvent.end?.dateTime, DateTime(2026, 12, 22, 16, 30));
      expect(explicitEvent.extendedProperties?.private?['hasEndTime'], 'true');

      final explicitRestored =
          service.googleEventToScheduleForTest(explicitEvent);
      expect(explicitRestored.time, '14:00');
      expect(explicitRestored.endTime, '16:30');

      final overnight = Schedule(
        id: 's_night',
        date: DateTime(2026, 12, 22),
        title: '야간 작업',
        time: '23:00',
        endTime: '01:00',
      );
      final overnightEvent = service.scheduleToGoogleEventForTest(
        overnight,
        const [],
        timeZone: 'Asia/Seoul',
      );
      expect(overnightEvent.end?.dateTime, DateTime(2026, 12, 23, 1, 0));
      expect(
        service.googleEventToScheduleForTest(overnightEvent).endTime,
        '01:00',
      );

      final withoutEnd = Schedule(
        id: 's_no_end',
        date: DateTime(2026, 12, 22),
        title: '짧은 일정',
        time: '09:00',
      );
      final withoutEndEvent = service.scheduleToGoogleEventForTest(
        withoutEnd,
        const [],
        timeZone: 'Asia/Seoul',
      );
      expect(withoutEndEvent.end?.dateTime, DateTime(2026, 12, 22, 10, 0));
      expect(withoutEndEvent.extendedProperties?.private?['hasEndTime'], 'false');
      expect(
        service.googleEventToScheduleForTest(withoutEndEvent).endTime,
        isNull,
      );

      // External Google Calendar event without Bygo private props imports endTime
      final external = cal.Event(
        id: 'ext_1',
        summary: '외부 회의',
        start: cal.EventDateTime(dateTime: DateTime(2026, 12, 22, 13, 0)),
        end: cal.EventDateTime(dateTime: DateTime(2026, 12, 22, 15, 15)),
      );
      final imported = service.googleEventToScheduleForTest(external);
      expect(imported.time, '13:00');
      expect(imported.endTime, '15:15');
    });

    test('preserves local checkedItemIdsByDate when merging remote Google event update', () {
      final existingLocal = Schedule(
        id: 'sc_local',
        date: DateTime(2026, 12, 22),
        title: '기존 제목',
        time: '09:00',
        situationName: '출근',
        checkedItemIdsByDate: {
          '2026-12-22': ['w1', 'w2'],
        },
      );
      final remoteEvent = cal.Event(
        id: 'gcal_remote_1',
        summary: '수정된 제목',
        start: cal.EventDateTime(dateTime: DateTime(2026, 12, 22, 10, 0)),
        end: cal.EventDateTime(dateTime: DateTime(2026, 12, 22, 11, 30)),
      );

      final merged = service.googleEventToScheduleForTest(
        remoteEvent,
        existingLocal: existingLocal,
      );
      expect(merged.title, '수정된 제목');
      expect(merged.time, '10:00');
      expect(merged.endTime, '11:30');
      expect(merged.checkedItemIdsByDate, {
        '2026-12-22': ['w1', 'w2'],
      });
    });
  });

  group('GoogleSyncService diagnostic logging & anomaly guards', () {
    setUp(() {
      AppDiagnosticLogger.instance.clear();
    });

    test('records failing calendar upload in AppDiagnosticLogger with status, id, and title', () async {
      final local = Schedule(
        id: 'local_fail',
        date: DateTime(2026, 12, 27),
        title: '업로드 실패 테스트 일정',
        time: '10:00',
        googleEventId: 'ev_fail_1',
        lastEditedTime: DateTime(2026, 12, 27, 12, 0),
      );

      final mockClient = MockClient((request) async {
        if (request.method == 'GET') {
          return _jsonResponse({
            'items': [
              {
                'id': 'ev_fail_1',
                'summary': '업로드 실패 테스트 일정',
                'status': 'confirmed',
                'updated': '2026-12-26T00:00:00.000Z',
                'start': {'dateTime': '2026-12-27T01:00:00.000Z'},
                'end': {'dateTime': '2026-12-27T02:00:00.000Z'},
              },
            ],
          });
        }
        if (request.method == 'PUT' || request.method == 'PATCH') {
          return _googleErrorResponse(400, 'Bad Request');
        }
        return _googleErrorResponse(404, 'Unexpected');
      });

      final result = await service.syncSchedules(
        localSchedules: [local],
        situations: const [],
        clientOverride: mockClient,
        timeZoneOverride: 'Asia/Seoul',
      );

      expect(result.failedUploadCount, 1);
      final logs = AppDiagnosticLogger.instance.snapshot();
      expect(logs, hasLength(1));
      expect(logs.first['source'], 'GoogleSync.Calendar.patch');
      expect(logs.first['message'], contains('status=400'));
      expect(logs.first['message'], contains('id=ev_fail_1'));
      expect(logs.first['message'], contains('업로드 실패 테스트 일정'));
    });

    test('skips remote update/patch for read-only birthday events without failing upload', () async {
      bool writeAttempted = false;
      final local = Schedule(
        id: 'local_bday',
        date: DateTime(1965, 6, 3),
        title: '생일 축하합니다!',
        time: '09:00',
        repeatType: ScheduleRepeatType.yearly,
        googleEventId: 'n0i4clho56jlvsvp58pqmj7rts',
        lastEditedTime: DateTime(2026, 12, 27, 12, 0),
      );

      final mockClient = MockClient((request) async {
        if (request.method == 'GET') {
          return _jsonResponse({
            'items': [
              {
                'id': 'n0i4clho56jlvsvp58pqmj7rts',
                'summary': '생일 축하합니다!',
                'eventType': 'birthday',
                'status': 'confirmed',
                'updated': '2020-01-01T00:00:00.000Z',
                'start': {'date': '1965-06-03'},
                'end': {'date': '1965-06-04'},
                'recurrence': ['RRULE:FREQ=YEARLY'],
              },
            ],
          });
        }
        if (request.method == 'PUT' ||
            request.method == 'PATCH' ||
            request.method == 'DELETE') {
          writeAttempted = true;
          return _googleErrorResponse(403, 'Forbidden');
        }
        return _googleErrorResponse(404, 'Unexpected');
      });

      final result = await service.syncSchedules(
        localSchedules: [local],
        situations: const [],
        clientOverride: mockClient,
        timeZoneOverride: 'Asia/Seoul',
      );

      expect(writeAttempted, isFalse);
      expect(result.failedUploadCount, 0);
      expect(result.items, hasLength(1));
      expect(result.items.first.googleEventId, 'n0i4clho56jlvsvp58pqmj7rts');
      expect(AppDiagnosticLogger.instance.snapshot(), isEmpty);
    });

    test('does not reuse master bygoId for recurring exception instances', () {
      final exceptionEvent = cal.Event(
        id: 'master_id_20260429T073000Z',
        recurringEventId: 'master_id',
        summary: '오픈소스SW개론',
        start: cal.EventDateTime(dateTime: DateTime(2026, 4, 29, 16, 30)),
        end: cal.EventDateTime(dateTime: DateTime(2026, 4, 29, 18, 0)),
        extendedProperties: cal.EventExtendedProperties(
          private: {'bygoId': 'gcal_master_id'},
        ),
      );

      final imported = service.googleEventToScheduleForTest(exceptionEvent);
      expect(imported.id, 'gcal_master_id_20260429T073000Z');
      expect(imported.id, isNot('gcal_master_id'));
      expect(imported.googleEventId, 'master_id_20260429T073000Z');
    });

    test('Schedule.fromJson normalizes UTC Z date string to local calendar date', () {
      final parsed = Schedule.fromJson({
        'id': '1793864251564186',
        'date': '2026-12-04T00:00:00.000Z',
        'title': '알고리즘및실습',
        'time': '09:00',
        'lastEditedTime': '2026-12-04T01:00:00.000Z',
      });

      expect(parsed.date.isUtc, isFalse);
      expect(parsed.date, DateTime(2026, 12, 4));
      expect(parsed.toJson()['date'], '2026-12-04T00:00:00.000');
      expect(parsed.lastEditedTime.isUtc, isFalse);
    });
  });

  group('GoogleSyncService multi-day schedule mapping', () {
    test('round-trips all-day multi-day schedule using exclusive end.date', () {
      final trip = Schedule(
        id: 'trip_all_day',
        date: DateTime(2026, 12, 28),
        endDate: DateTime(2026, 12, 30),
        title: '겨울 여행',
        time: '00:00',
        isAllDay: true,
      );

      final event = service.scheduleToGoogleEventForTest(
        trip,
        const [],
        timeZone: 'Asia/Seoul',
      );
      expect(event.start?.date, DateTime(2026, 12, 28));
      expect(event.end?.date, DateTime(2026, 12, 31));
      expect(event.extendedProperties?.private?['hasEndDate'], 'true');
      expect(event.extendedProperties?.private?['endDate'], '2026-12-30');

      final restored = service.googleEventToScheduleForTest(event);
      expect(restored.isAllDay, isTrue);
      expect(restored.date, DateTime(2026, 12, 28));
      expect(restored.endDate, DateTime(2026, 12, 30));
      expect(restored.durationDays, 2);
    });

    test('round-trips timed multi-day schedule with and without endTime', () {
      final withEndTime = Schedule(
        id: 'conf_1',
        date: DateTime(2026, 12, 28),
        endDate: DateTime(2026, 12, 30),
        title: '학회',
        time: '14:00',
        endTime: '10:00',
      );

      final ev1 = service.scheduleToGoogleEventForTest(
        withEndTime,
        const [],
        timeZone: 'Asia/Seoul',
      );
      expect(ev1.start?.dateTime, DateTime(2026, 12, 28, 14, 0));
      expect(ev1.end?.dateTime, DateTime(2026, 12, 30, 10, 0));
      expect(ev1.extendedProperties?.private?['hasEndDate'], 'true');

      final restored1 = service.googleEventToScheduleForTest(ev1);
      expect(restored1.date, DateTime(2026, 12, 28));
      expect(restored1.endDate, DateTime(2026, 12, 30));
      expect(restored1.time, '14:00');
      expect(restored1.endTime, '10:00');

      final withoutEndTime = Schedule(
        id: 'conf_2',
        date: DateTime(2026, 12, 28),
        endDate: DateTime(2026, 12, 30),
        title: '워크숍',
        time: '09:00',
      );
      final ev2 = service.scheduleToGoogleEventForTest(
        withoutEndTime,
        const [],
        timeZone: 'Asia/Seoul',
      );
      expect(ev2.end?.dateTime, DateTime(2026, 12, 30, 23, 59));
      expect(ev2.extendedProperties?.private?['hasEndTime'], 'false');

      final restored2 = service.googleEventToScheduleForTest(ev2);
      expect(restored2.date, DateTime(2026, 12, 28));
      expect(restored2.endDate, DateTime(2026, 12, 30));
      expect(restored2.endTime, isNull);
    });

    test('imports external all-day (UTC date), timed multi-day, midnight-end, and extended edits', () {
      final externalAllDay = cal.Event(
        id: 'ext_all_day_multi',
        summary: '외부 연수',
        start: cal.EventDateTime(date: DateTime.utc(2026, 12, 28)),
        end: cal.EventDateTime(date: DateTime.utc(2026, 12, 31)),
      );
      final impAllDay = service.googleEventToScheduleForTest(externalAllDay);
      expect(impAllDay.isAllDay, isTrue);
      expect(impAllDay.date, DateTime(2026, 12, 28));
      expect(impAllDay.endDate, DateTime(2026, 12, 30));

      final externalMidnight = cal.Event(
        id: 'ext_midnight',
        summary: '자정 종료 행사',
        start: cal.EventDateTime(dateTime: DateTime(2026, 12, 28, 18, 0)),
        end: cal.EventDateTime(dateTime: DateTime(2026, 12, 29, 0, 0)),
      );
      final impMidnight =
          service.googleEventToScheduleForTest(externalMidnight);
      expect(impMidnight.date, DateTime(2026, 12, 28));
      expect(impMidnight.endDate, isNull);
      expect(impMidnight.isMultiDay, isFalse);

      final existingLocal = Schedule(
        id: 'local_single',
        date: DateTime(2026, 12, 28),
        title: '출장',
        time: '09:00',
      );
      final extendedRemote = cal.Event(
        id: 'gcal_ext',
        summary: '출장 연장',
        start: cal.EventDateTime(dateTime: DateTime(2026, 12, 28, 9, 0)),
        end: cal.EventDateTime(dateTime: DateTime(2026, 12, 30, 18, 0)),
        extendedProperties: cal.EventExtendedProperties(
          private: {'hasEndDate': 'false', 'hasEndTime': 'true'},
        ),
      );
      final merged = service.googleEventToScheduleForTest(
        extendedRemote,
        existingLocal: existingLocal,
      );
      expect(merged.date, DateTime(2026, 12, 28));
      expect(merged.endDate, DateTime(2026, 12, 30));
      expect(merged.endTime, '18:00');
    });

    test('keeps Bygo overnight single-day event (<24h) as single day on re-import', () {
      final overnight = Schedule(
        id: 's_night_2',
        date: DateTime(2026, 12, 22),
        title: '야간 배포',
        time: '23:00',
        endTime: '02:00',
      );
      final ev = service.scheduleToGoogleEventForTest(
        overnight,
        const [],
        timeZone: 'Asia/Seoul',
      );
      expect(ev.extendedProperties?.private?['hasEndDate'], 'false');
      expect(ev.end?.dateTime, DateTime(2026, 12, 23, 2, 0));

      final restored = service.googleEventToScheduleForTest(ev);
      expect(restored.date, DateTime(2026, 12, 22));
      expect(restored.endDate, isNull);
      expect(restored.endTime, '02:00');
    });
  });
}
