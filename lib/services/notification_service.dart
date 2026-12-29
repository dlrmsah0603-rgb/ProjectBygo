import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_10y.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../models/schedule_model.dart';
import '../models/situation_model.dart';
import '../models/todo_model.dart';
import 'app_diagnostic_logger.dart';

class NotificationService {
  NotificationService._()
      : _platformTimeout = defaultPlatformTimeout,
        _initializeTimeZonesOverride = null,
        _localTimezoneGetter = null,
        _initializePluginOverride = null,
        _createChannelOverride = null,
        _prefsProviderOverride = null,
        _requestPermissionsOverride = null,
        _pendingNotificationsOverride = null,
        _cancelNotificationOverride = null,
        _cancelAllOverride = null,
        _zonedScheduleOverride = null;

  @visibleForTesting
  NotificationService.forTesting({
    this._platformTimeout = defaultPlatformTimeout,
    this._initializeTimeZonesOverride,
    this._localTimezoneGetter,
    this._initializePluginOverride,
    this._createChannelOverride,
    this._prefsProviderOverride,
    this._requestPermissionsOverride,
    this._pendingNotificationsOverride,
    this._cancelNotificationOverride,
    this._cancelAllOverride,
    this._zonedScheduleOverride,
  });

  static final NotificationService instance = NotificationService._();

  static const Duration defaultPlatformTimeout = Duration(seconds: 3);
  static bool _tzDatabaseInitialized = false;

  static const String channelId = 'bygo_alerts_channel';
  static const String channelName = '일정 및 할 일 알림';
  static const String channelDescription = '일정 사전 준비시간 및 할 일 사전 알림을 제공합니다.';

  static const String prefKeyScheduleNotifs = 'pref_schedule_notifications_enabled';
  static const String prefKeyTodoNotifs = 'pref_todo_notifications_enabled';

  final Duration _platformTimeout;
  final void Function()? _initializeTimeZonesOverride;
  final Future<String> Function()? _localTimezoneGetter;
  final Future<bool?> Function(
    InitializationSettings settings,
    DidReceiveNotificationResponseCallback onResponse,
  )? _initializePluginOverride;
  final Future<void> Function()? _createChannelOverride;
  final Future<SharedPreferences> Function()? _prefsProviderOverride;
  final Future<bool> Function()? _requestPermissionsOverride;
  final Future<List<PendingNotificationRequest>> Function()?
      _pendingNotificationsOverride;
  final Future<void> Function(int id)? _cancelNotificationOverride;
  final Future<void> Function()? _cancelAllOverride;
  final Future<void> Function({
    required int id,
    required String? title,
    required String? body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails details,
    required String payload,
  })? _zonedScheduleOverride;

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  final ValueNotifier<String?> onNotificationPayload = ValueNotifier<String?>(null);

  bool _isInitialized = false;
  Future<bool>? _initFuture;
  bool _scheduleNotificationsEnabled = true;
  bool _todoNotificationsEnabled = true;
  String? _lastScheduleSyncDigest;
  String? _lastTodoSyncDigest;

  bool get isInitialized => _isInitialized;
  bool get scheduleNotificationsEnabled => _scheduleNotificationsEnabled;
  bool get todoNotificationsEnabled => _todoNotificationsEnabled;

  Future<bool> init() {
    if (_isInitialized) return Future<bool>.value(true);
    final inFlight = _initFuture;
    if (inFlight != null) return inFlight;

    final future = _performInit();
    _initFuture = future;
    future.then((ok) {
      if (!ok && identical(_initFuture, future)) {
        _initFuture = null;
      }
    }).catchError((_) {
      if (identical(_initFuture, future)) {
        _initFuture = null;
      }
    });
    return future;
  }

  Future<bool> _performInit() async {
    // 1. Timezone 초기화 (실패/타임아웃 시 Asia/Seoul → UTC 폴백)
    try {
      if (_initializeTimeZonesOverride != null) {
        _initializeTimeZonesOverride();
      } else if (!_tzDatabaseInitialized) {
        tz.initializeTimeZones();
        _tzDatabaseInitialized = true;
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.tzInit',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] Timezone DB init error: $e');
    }

    try {
      final getter = _localTimezoneGetter ?? FlutterTimezone.getLocalTimezone;
      final String timeZoneName = await getter().timeout(_platformTimeout);
      tz.setLocalLocation(tz.getLocation(timeZoneName));
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.localTimezone',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] Local timezone error: $e');
      try {
        tz.setLocalLocation(tz.getLocation('Asia/Seoul'));
      } catch (_) {
        // 기본 UTC 위치 유지
      }
    }

    // 2. 로컬 알림 플러그인 초기화
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const DarwinInitializationSettings iosSettings =
        DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const InitializationSettings initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    void onResponse(NotificationResponse response) {
      if (response.payload != null && response.payload!.isNotEmpty) {
        onNotificationPayload.value = response.payload;
      }
    }

    try {
      final bool? initialized = _initializePluginOverride != null
          ? await _initializePluginOverride(initSettings, onResponse)
              .timeout(_platformTimeout)
          : await _localNotifications
              .initialize(
                initSettings,
                onDidReceiveNotificationResponse: onResponse,
              )
              .timeout(_platformTimeout);
      if (initialized == false) {
        AppDiagnosticLogger.instance.record(
          'NotificationService.initialize',
          StateError('Notification plugin initialize returned false'),
        );
        return false;
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.initialize',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] initialize error: $e');
      return false;
    }

    // 3. Android 알림 채널 등록 (실패해도 초기화 계속 진행)
    try {
      if (_createChannelOverride != null) {
        await _createChannelOverride().timeout(_platformTimeout);
      } else {
        final androidPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>();
        if (androidPlugin != null) {
          await androidPlugin
              .createNotificationChannel(
                const AndroidNotificationChannel(
                  channelId,
                  channelName,
                  description: channelDescription,
                  importance: Importance.max,
                  playSound: true,
                  enableVibration: true,
                ),
              )
              .timeout(_platformTimeout);
        }
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.createChannel',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] createNotificationChannel error: $e');
    }

    // 4. 알림 활성화 설정 로드 (실패 시 기본값 true 유지)
    try {
      final prefsProvider =
          _prefsProviderOverride ?? SharedPreferences.getInstance;
      final prefs = await prefsProvider().timeout(_platformTimeout);
      _scheduleNotificationsEnabled =
          prefs.getBool(prefKeyScheduleNotifs) ?? true;
      _todoNotificationsEnabled = prefs.getBool(prefKeyTodoNotifs) ?? true;
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.loadPrefs',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] loadPrefs error: $e');
    }

    _isInitialized = true;
    return true;
  }

  /// 최초 실행 시 시스템 권한 요청.
  /// [requestExactAlarms]가 true일 때만 Android 정확 알람 설정 화면 요청을 시도합니다.
  Future<bool> requestPermissions({bool requestExactAlarms = false}) async {
    if (!_isInitialized) {
      final ready = await init();
      if (!ready) return false;
    }

    try {
      if (_requestPermissionsOverride != null) {
        return await _requestPermissionsOverride().timeout(_platformTimeout);
      }

      bool granted = true;
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        final notifGranted = await androidPlugin
                .requestNotificationsPermission()
                .timeout(_platformTimeout) ??
            false;
        if (requestExactAlarms) {
          final canExact = await androidPlugin
                  .canScheduleExactNotifications()
                  .timeout(_platformTimeout) ??
              false;
          if (!canExact) {
            await androidPlugin
                .requestExactAlarmsPermission()
                .timeout(_platformTimeout);
          }
        }
        granted = notifGranted;
      }

      final iosPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>();
      if (iosPlugin != null) {
        final iosGranted = await iosPlugin.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
        granted = iosGranted;
      }
      return granted;
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.requestPermissions',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] requestPermissions error: $e');
      return false;
    }
  }

  Future<void> setScheduleNotificationsEnabled(
    bool enabled,
    List<Schedule> schedules, {
    Map<String, Situation>? situations,
  }) async {
    _scheduleNotificationsEnabled = enabled;
    _lastScheduleSyncDigest = null;
    try {
      final prefsProvider =
          _prefsProviderOverride ?? SharedPreferences.getInstance;
      final prefs = await prefsProvider().timeout(_platformTimeout);
      await prefs.setBool(prefKeyScheduleNotifs, enabled);
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.setScheduleEnabled',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] setScheduleNotificationsEnabled error: $e');
    }
    await syncScheduleNotifications(schedules, situations: situations);
  }

  Future<void> setTodoNotificationsEnabled(
    bool enabled,
    List<TodoItem> todos,
  ) async {
    _todoNotificationsEnabled = enabled;
    _lastTodoSyncDigest = null;
    try {
      final prefsProvider =
          _prefsProviderOverride ?? SharedPreferences.getInstance;
      final prefs = await prefsProvider().timeout(_platformTimeout);
      await prefs.setBool(prefKeyTodoNotifs, enabled);
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.setTodoEnabled',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] setTodoNotificationsEnabled error: $e');
    }
    await syncTodoNotifications(todos);
  }

  int _generateNotificationId(String key) {
    return key.hashCode & 0x7FFFFFFF;
  }

  NotificationDetails _notificationDetails({String? subText}) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        showWhen: true,
        icon: '@mipmap/ic_launcher',
        subText: subText,
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }

  Future<List<PendingNotificationRequest>> _getPendingNotifications() {
    if (_pendingNotificationsOverride != null) {
      return _pendingNotificationsOverride().timeout(_platformTimeout);
    }
    return _localNotifications
        .pendingNotificationRequests()
        .timeout(_platformTimeout);
  }

  Future<void> _cancelNotificationById(int id) async {
    try {
      if (_cancelNotificationOverride != null) {
        await _cancelNotificationOverride(id).timeout(_platformTimeout);
      } else {
        await _localNotifications.cancel(id).timeout(_platformTimeout);
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.cancel',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] cancel error (id=$id): $e');
    }
  }

  Future<void> _zonedSchedule({
    required int id,
    required String? title,
    required String? body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails details,
    required String payload,
  }) async {
    if (_zonedScheduleOverride != null) {
      await _zonedScheduleOverride(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        details: details,
        payload: payload,
      ).timeout(_platformTimeout);
      return;
    }
    await _localNotifications
        .zonedSchedule(
          id,
          title,
          body,
          scheduledDate,
          details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: payload,
        )
        .timeout(_platformTimeout);
  }

  /// 일정의 알림 예약 대상 날짜 목록 계산 (순수 함수)
  @visibleForTesting
  static List<DateTime> computeScheduleNotificationDays(
    Schedule schedule, {
    required DateTime now,
    DateTime? fromDate,
    int horizonDays = 14,
  }) {
    if (schedule.isDeleted ||
        schedule.isAutoRecord ||
        schedule.isAllDay ||
        !schedule.hasPrepTime) {
      return const [];
    }

    if (!schedule.isRepeating) {
      final singleDay = DateTime(
        schedule.date.year,
        schedule.date.month,
        schedule.date.day,
      );
      if (!schedule.startsOn(singleDay)) return const [];
      final prepDateTime = schedule.prepDateTimeForDay(singleDay);
      if (prepDateTime == null || !prepDateTime.isAfter(now)) {
        return const [];
      }
      return <DateTime>[singleDay];
    }

    final startDay = fromDate ?? DateTime(now.year, now.month, now.day);
    final result = <DateTime>[];
    for (int i = 0; i < horizonDays; i++) {
      final day = startDay.add(Duration(days: i));
      if (!schedule.startsOn(day)) continue;
      final prepDateTime = schedule.prepDateTimeForDay(day);
      if (prepDateTime == null || !prepDateTime.isAfter(now)) continue;
      result.add(day);
    }
    return result;
  }

  /// 단일 일정의 사전 준비시간 알림 예약 (단일 미래 일정 및 반복 일정 향후 14일)
  Future<void> scheduleForSchedule(
    Schedule schedule, {
    Situation? situation,
    DateTime? fromDate,
  }) async {
    if (!_isInitialized) {
      final ready = await init();
      if (!ready) return;
    }
    _lastScheduleSyncDigest = null;
    await _scheduleForScheduleInternal(
      schedule,
      situation: situation,
      fromDate: fromDate,
      skipCancel: false,
    );
  }

  Future<void> _scheduleForScheduleInternal(
    Schedule schedule, {
    Situation? situation,
    DateTime? fromDate,
    required bool skipCancel,
  }) async {
    // 이전 등록 알림 정리 (일괄 동기화에서는 pending 기반 취소로 대체)
    if (!skipCancel) {
      await cancelForSchedule(schedule.id, specificDate: schedule.date);
    }

    if (!_scheduleNotificationsEnabled ||
        schedule.isDeleted ||
        schedule.isAutoRecord ||
        schedule.isAllDay ||
        !schedule.hasPrepTime) {
      return;
    }

    final now = DateTime.now();
    final targetDays = computeScheduleNotificationDays(
      schedule,
      now: now,
      fromDate: fromDate,
    );

    for (final day in targetDays) {
      final prepDateTime = schedule.prepDateTimeForDay(day);
      if (prepDateTime == null || !prepDateTime.isAfter(now)) continue;

      final tzScheduled = tz.TZDateTime.from(prepDateTime, tz.local);
      final notifId = _generateNotificationId(
        'sc_${schedule.id}_${day.year}_${day.month}_${day.day}',
      );

      String body = '일정 시간: ${schedule.time}';
      if (situation != null && situation.name.isNotEmpty) {
        body += ' (${situation.name} 체크리스트 연결)';
      }

      final prepLabel = schedule.prepSummaryText ?? '준비시간';

      try {
        await _zonedSchedule(
          id: notifId,
          title: '[$prepLabel] ${schedule.title}',
          body: body,
          scheduledDate: tzScheduled,
          details: _notificationDetails(subText: '일정 준비'),
          payload: 'schedule:${schedule.id}',
        );
      } catch (e, st) {
        AppDiagnosticLogger.instance.record(
          'NotificationService.zonedSchedule.schedule',
          e,
          stackTrace: st,
        );
        debugPrint('[NotificationService] zonedSchedule error for schedule: $e');
      }
    }
  }

  /// 일정 알림 취소
  Future<void> cancelForSchedule(
    String scheduleId, {
    DateTime? specificDate,
  }) async {
    if (!_isInitialized) {
      final ready = await init();
      if (!ready) return;
    }
    _lastScheduleSyncDigest = null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // 앞뒤 30일 범위 ID 취소
    for (int i = -1; i <= 30; i++) {
      final day = today.add(Duration(days: i));
      final notifId = _generateNotificationId(
        'sc_${scheduleId}_${day.year}_${day.month}_${day.day}',
      );
      await _cancelNotificationById(notifId);
    }
    if (specificDate != null) {
      final specificId = _generateNotificationId(
        'sc_${scheduleId}_${specificDate.year}_${specificDate.month}_${specificDate.day}',
      );
      await _cancelNotificationById(specificId);
    }
  }

  /// 모든 일정 알림 일괄 동기화 (실제 pending 중인 schedule: 알림만 취소).
  /// 예약 대상 `(ID, 시각, 제목, 본문, payload)` 다이제스트가 직전과 동일하면 OS IPC를 생략합니다.
  Future<void> syncScheduleNotifications(
    List<Schedule> schedules, {
    Map<String, Situation>? situations,
  }) async {
    if (!_isInitialized) {
      final ready = await init();
      if (!ready) return;
    }

    final planned = <({
      int id,
      tz.TZDateTime scheduledDate,
      String title,
      String body,
      String payload,
    })>[];

    if (_scheduleNotificationsEnabled) {
      final now = DateTime.now();
      for (final schedule in schedules) {
        if (schedule.isDeleted ||
            schedule.isAutoRecord ||
            schedule.isAllDay ||
            !schedule.hasPrepTime) {
          continue;
        }
        Situation? sit;
        if (schedule.situationName != null && situations != null) {
          sit = situations[schedule.situationName];
        }
        final targetDays = computeScheduleNotificationDays(
          schedule,
          now: now,
        );
        for (final day in targetDays) {
          final prepDateTime = schedule.prepDateTimeForDay(day);
          if (prepDateTime == null || !prepDateTime.isAfter(now)) continue;

          final tzScheduled = tz.TZDateTime.from(prepDateTime, tz.local);
          final notifId = _generateNotificationId(
            'sc_${schedule.id}_${day.year}_${day.month}_${day.day}',
          );
          String body = '일정 시간: ${schedule.time}';
          if (sit != null && sit.name.isNotEmpty) {
            body += ' (${sit.name} 체크리스트 연결)';
          }
          final prepLabel = schedule.prepSummaryText ?? '준비시간';
          planned.add((
            id: notifId,
            scheduledDate: tzScheduled,
            title: '[$prepLabel] ${schedule.title}',
            body: body,
            payload: 'schedule:${schedule.id}',
          ));
        }
      }
    }

    final digestParts = planned
        .map(
          (e) =>
              '${e.id}|${e.scheduledDate.millisecondsSinceEpoch}|${e.title}|${e.body}|${e.payload}',
        )
        .toList()
      ..sort();
    final digest =
        'enabled:$_scheduleNotificationsEnabled|${digestParts.join(';')}';
    if (_lastScheduleSyncDigest != null && _lastScheduleSyncDigest == digest) {
      return;
    }

    try {
      final pending = await _getPendingNotifications();
      for (final req in pending) {
        if (req.payload != null && req.payload!.startsWith('schedule:')) {
          await _cancelNotificationById(req.id);
        }
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.syncSchedulePending',
        e,
        stackTrace: st,
      );
      debugPrint(
        '[NotificationService] pendingNotificationRequests error (schedule): $e',
      );
      return;
    }

    if (!_scheduleNotificationsEnabled) {
      _lastScheduleSyncDigest = digest;
      return;
    }

    final details = _notificationDetails(subText: '일정 준비');
    for (final entry in planned) {
      try {
        await _zonedSchedule(
          id: entry.id,
          title: entry.title,
          body: entry.body,
          scheduledDate: entry.scheduledDate,
          details: details,
          payload: entry.payload,
        );
      } catch (e, st) {
        AppDiagnosticLogger.instance.record(
          'NotificationService.zonedSchedule.schedule',
          e,
          stackTrace: st,
        );
        debugPrint('[NotificationService] zonedSchedule error for schedule: $e');
      }
    }
    _lastScheduleSyncDigest = digest;
  }

  /// 단일 투두의 알림 예약 (정시 알림 없이 '알림 시간' 시점에만 발송)
  Future<void> scheduleForTodo(TodoItem todo) async {
    if (!_isInitialized) {
      final ready = await init();
      if (!ready) return;
    }
    _lastTodoSyncDigest = null;
    await _scheduleForTodoInternal(todo, skipCancel: false);
  }

  Future<void> _scheduleForTodoInternal(
    TodoItem todo, {
    required bool skipCancel,
  }) async {
    if (!skipCancel) {
      await cancelForTodo(todo.id);
    }

    if (!_todoNotificationsEnabled ||
        todo.isDeleted ||
        todo.isCompleted ||
        !todo.hasReminder ||
        todo.dueDate == null ||
        todo.dueTime == null) {
      return;
    }

    final reminderDt = todo.reminderDateTime;
    final now = DateTime.now();
    if (reminderDt == null || !reminderDt.isAfter(now)) return;

    final tzScheduled = tz.TZDateTime.from(reminderDt, tz.local);
    final notifId = _generateNotificationId('todo_${todo.id}');

    final reminderLabel = todo.reminderSummaryText ?? '알림 시간';
    final body = '마감 시간: ${todo.dueTime} ($reminderLabel)';

    try {
      await _zonedSchedule(
        id: notifId,
        title: '[할 일 알림] ${todo.title}',
        body: body,
        scheduledDate: tzScheduled,
        details: _notificationDetails(subText: '할 일 마감 임박'),
        payload: 'todo:${todo.id}',
      );
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.zonedSchedule.todo',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] zonedSchedule error for todo: $e');
    }
  }

  /// 투두 알림 취소
  Future<void> cancelForTodo(String todoId) async {
    if (!_isInitialized) {
      final ready = await init();
      if (!ready) return;
    }
    _lastTodoSyncDigest = null;
    final notifId = _generateNotificationId('todo_$todoId');
    await _cancelNotificationById(notifId);
  }

  /// 모든 투두 알림 일괄 동기화 (실제 pending 중인 todo: 알림만 취소).
  /// 예약 대상 `(ID, 시각, 제목, 본문, payload)` 다이제스트가 직전과 동일하면 OS IPC를 생략합니다.
  Future<void> syncTodoNotifications(List<TodoItem> todos) async {
    if (!_isInitialized) {
      final ready = await init();
      if (!ready) return;
    }

    final planned = <({
      int id,
      tz.TZDateTime scheduledDate,
      String title,
      String body,
      String payload,
    })>[];

    if (_todoNotificationsEnabled) {
      final now = DateTime.now();
      for (final todo in todos) {
        if (todo.isDeleted ||
            todo.isCompleted ||
            !todo.hasReminder ||
            todo.dueDate == null ||
            todo.dueTime == null) {
          continue;
        }
        final reminderDt = todo.reminderDateTime;
        if (reminderDt == null || !reminderDt.isAfter(now)) continue;

        final tzScheduled = tz.TZDateTime.from(reminderDt, tz.local);
        final notifId = _generateNotificationId('todo_${todo.id}');
        final reminderLabel = todo.reminderSummaryText ?? '알림 시간';
        planned.add((
          id: notifId,
          scheduledDate: tzScheduled,
          title: '[할 일 알림] ${todo.title}',
          body: '마감 시간: ${todo.dueTime} ($reminderLabel)',
          payload: 'todo:${todo.id}',
        ));
      }
    }

    final digestParts = planned
        .map(
          (e) =>
              '${e.id}|${e.scheduledDate.millisecondsSinceEpoch}|${e.title}|${e.body}|${e.payload}',
        )
        .toList()
      ..sort();
    final digest =
        'enabled:$_todoNotificationsEnabled|${digestParts.join(';')}';
    if (_lastTodoSyncDigest != null && _lastTodoSyncDigest == digest) {
      return;
    }

    try {
      final pending = await _getPendingNotifications();
      for (final req in pending) {
        if (req.payload != null && req.payload!.startsWith('todo:')) {
          await _cancelNotificationById(req.id);
        }
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.syncTodoPending',
        e,
        stackTrace: st,
      );
      debugPrint(
        '[NotificationService] pendingNotificationRequests error (todo): $e',
      );
      return;
    }

    if (!_todoNotificationsEnabled) {
      _lastTodoSyncDigest = digest;
      return;
    }

    final details = _notificationDetails(subText: '할 일 마감 임박');
    for (final entry in planned) {
      try {
        await _zonedSchedule(
          id: entry.id,
          title: entry.title,
          body: entry.body,
          scheduledDate: entry.scheduledDate,
          details: details,
          payload: entry.payload,
        );
      } catch (e, st) {
        AppDiagnosticLogger.instance.record(
          'NotificationService.zonedSchedule.todo',
          e,
          stackTrace: st,
        );
        debugPrint('[NotificationService] zonedSchedule error for todo: $e');
      }
    }
    _lastTodoSyncDigest = digest;
  }

  /// 전체 알림 취소
  Future<void> cancelAll() async {
    if (!_isInitialized) {
      final ready = await init();
      if (!ready) return;
    }
    _lastScheduleSyncDigest = null;
    _lastTodoSyncDigest = null;
    try {
      if (_cancelAllOverride != null) {
        await _cancelAllOverride().timeout(_platformTimeout);
      } else {
        await _localNotifications.cancelAll().timeout(_platformTimeout);
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'NotificationService.cancelAll',
        e,
        stackTrace: st,
      );
      debugPrint('[NotificationService] cancelAll error: $e');
    }
  }
}
