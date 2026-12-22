import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/calendar/v3.dart' as cal;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/models/todo_model.dart';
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
}
