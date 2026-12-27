import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/main.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/screens/settings_screen.dart';
import 'package:projectbygo/services/app_diagnostic_logger.dart';
import 'package:projectbygo/services/notification_service.dart';
import 'package:projectbygo/services/storage_service.dart';
import 'package:projectbygo/widgets/bygo_splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class _RecordingSharedPreferences implements SharedPreferences {
  final Map<String, Object> data;
  final List<String> writeLog = <String>[];

  _RecordingSharedPreferences(Map<String, Object> initial)
      : data = Map<String, Object>.from(initial);

  @override
  bool containsKey(String key) => data.containsKey(key);

  @override
  Object? get(String key) => data[key];

  @override
  bool? getBool(String key) => data[key] as bool?;

  @override
  String? getString(String key) => data[key] as String?;

  @override
  Future<bool> remove(String key) async {
    writeLog.add('remove:$key');
    data.remove(key);
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    writeLog.add('setBool:$key=$value');
    data[key] = value;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SettingsScreen.resetSyncPrefsCacheForTesting();
    AppDiagnosticLogger.instance.clear();
  });

  tearDown(() {
    NotificationService.instance.onNotificationPayload.value = null;
  });

  group('loadBootstrapThemePrefs', () {
    test('loads saved theme mode and seed color', () async {
      SharedPreferences.setMockInitialValues({
        'theme_mode': 'dark',
        'seed_color': Colors.teal.toARGB32(),
      });
      final storage = StorageService();

      final result = await loadBootstrapThemePrefs(storage: storage);

      expect(result.timedOutOrFailed, isFalse);
      expect(result.themeMode, ThemeMode.dark);
      expect(result.seedColorValue, Colors.teal.toARGB32());
    });

    test('returns defaults without throwing when prefsProvider throws', () async {
      final storage = StorageService(
        prefsProvider: () => Future<SharedPreferences>.error(
          StateError('prefs unavailable'),
        ),
      );

      final result = await loadBootstrapThemePrefs(storage: storage);

      expect(result.timedOutOrFailed, isTrue);
      expect(result.themeMode, ThemeMode.system);
      expect(result.seedColorValue, Colors.indigo.toARGB32());
    });

    test('returns defaults within timeout when prefsProvider never completes', () async {
      final never = Completer<SharedPreferences>();
      final storage = StorageService(
        prefsProvider: () => never.future,
      );

      final sw = Stopwatch()..start();
      final result = await loadBootstrapThemePrefs(
        storage: storage,
        timeout: const Duration(milliseconds: 50),
      );
      sw.stop();

      expect(result.timedOutOrFailed, isTrue);
      expect(result.themeMode, ThemeMode.system);
      expect(result.seedColorValue, Colors.indigo.toARGB32());
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });
  });

  group('StorageService.loadStartupData', () {
    test('retries transient failure once and succeeds', () async {
      SharedPreferences.setMockInitialValues({
        'schedules': jsonEncode([
          Schedule(
            id: 's_retry',
            date: DateTime(2026, 12, 27),
            title: '복구된 일정',
            time: '10:00',
          ).toJson(),
        ]),
      });
      final realPrefs = await SharedPreferences.getInstance();

      int attempts = 0;
      final storage = StorageService(
        prefsProvider: () async {
          attempts++;
          if (attempts == 1) {
            throw StateError('transient plugin race');
          }
          return realPrefs;
        },
      );

      final snapshot = await storage.loadStartupData(
        timeout: const Duration(seconds: 2),
        maxAttempts: 2,
        retryDelay: const Duration(milliseconds: 10),
      );

      expect(attempts, 2);
      expect(snapshot.storageUnavailable, isFalse);
      expect(snapshot.schedulesResult.items, hasLength(1));
      expect(snapshot.schedulesResult.items.first.title, '복구된 일정');
    });

    test('returns storageUnavailable=true without hanging on timeout', () async {
      final never = Completer<SharedPreferences>();
      final storage = StorageService(
        prefsProvider: () => never.future,
      );

      final snapshot = await storage.loadStartupData(
        timeout: const Duration(milliseconds: 60),
      );

      expect(snapshot.storageUnavailable, isTrue);
      expect(snapshot.prefs, isNull);
      expect(snapshot.schedulesResult.items, isEmpty);
      expect(snapshot.situationsResult.items, isNotEmpty);
    });
  });

  group('SettingsScreen.ensureSyncPrefsLoaded', () {
    test('performs zero writes when unlinked and prefs are clean', () async {
      final recordingPrefs = _RecordingSharedPreferences({});

      await SettingsScreen.ensureSyncPrefsLoaded(prefs: recordingPrefs);

      expect(recordingPrefs.writeLog, isEmpty);
      expect(SettingsScreen.googleEmailNotifier.value, isNull);
      expect(SettingsScreen.googleCalendarSyncNotifier.value, isFalse);
      expect(SettingsScreen.googleTasksSyncNotifier.value, isFalse);
      expect(SettingsScreen.googleDriveSyncNotifier.value, isFalse);
    });

    test('cleans legacy mock email and resets notifiers only when present', () async {
      final recordingPrefs = _RecordingSharedPreferences({
        SettingsScreen.prefKeyGoogleEmail: 'bygo.local.sync@gmail.com',
        SettingsScreen.prefKeyGoogleCalSync: true,
        SettingsScreen.prefKeyGoogleTaskSync: false,
        SettingsScreen.prefKeyGoogleDriveSync: true,
      });

      await SettingsScreen.ensureSyncPrefsLoaded(prefs: recordingPrefs);

      expect(
        recordingPrefs.writeLog,
        containsAll([
          'remove:${SettingsScreen.prefKeyGoogleEmail}',
          'setBool:${SettingsScreen.prefKeyGoogleCalSync}=false',
          'setBool:${SettingsScreen.prefKeyGoogleDriveSync}=false',
        ]),
      );
      expect(
        recordingPrefs.writeLog,
        isNot(contains('setBool:${SettingsScreen.prefKeyGoogleTaskSync}=false')),
      );
      expect(SettingsScreen.googleEmailNotifier.value, isNull);
      expect(SettingsScreen.googleCalendarSyncNotifier.value, isFalse);
      expect(SettingsScreen.googleDriveSyncNotifier.value, isFalse);
    });

    test('coalesces concurrent calls and allows retry after error', () async {
      int getAllCalls = 0;
      bool shouldFail = true;
      final successPrefs = _RecordingSharedPreferences({
        SettingsScreen.prefKeyGoogleEmail: 'user@example.com',
        SettingsScreen.prefKeyGoogleCalSync: true,
      });

      Future<SharedPreferences> fakeProvider() async {
        getAllCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (shouldFail) {
          throw StateError('boom');
        }
        return successPrefs;
      }

      await Future.wait([
        SettingsScreen.ensureSyncPrefsLoaded(prefsProvider: fakeProvider),
        SettingsScreen.ensureSyncPrefsLoaded(prefsProvider: fakeProvider),
      ]);
      expect(getAllCalls, 1);
      expect(SettingsScreen.googleEmailNotifier.value, isNull);

      shouldFail = false;
      await SettingsScreen.ensureSyncPrefsLoaded(prefsProvider: fakeProvider);
      expect(getAllCalls, 2);
      expect(SettingsScreen.googleEmailNotifier.value, 'user@example.com');
      expect(SettingsScreen.googleCalendarSyncNotifier.value, isTrue);
    });
  });

  group('NotificationService hardening', () {
    test('init survives timezone, channel, and prefs failures', () async {
      final service = NotificationService.forTesting(
        platformTimeout: const Duration(milliseconds: 50),
        initializeTimeZonesOverride: () => tz.initializeTimeZones(),
        localTimezoneGetter: () => Future<String>.error('tz fail'),
        initializePluginOverride: (_, _) async => true,
        createChannelOverride: () => Future<void>.error('channel fail'),
        prefsProviderOverride: () => Future<SharedPreferences>.error('prefs fail'),
      );

      final ok = await service.init();

      expect(ok, isTrue);
      expect(service.isInitialized, isTrue);
      expect(service.scheduleNotificationsEnabled, isTrue);
      expect(service.todoNotificationsEnabled, isTrue);
    });

    test('init returns false on initialize timeout/failure, coalesces calls, and retries', () async {
      int initCalls = 0;
      bool hang = true;
      final never = Completer<bool?>();
      final prefs = await SharedPreferences.getInstance();

      final service = NotificationService.forTesting(
        platformTimeout: const Duration(milliseconds: 50),
        initializeTimeZonesOverride: () => tz.initializeTimeZones(),
        localTimezoneGetter: () async => 'Asia/Seoul',
        initializePluginOverride: (_, _) {
          initCalls++;
          if (hang) return never.future;
          return Future<bool?>.value(true);
        },
        createChannelOverride: () async {},
        prefsProviderOverride: () async => prefs,
      );

      final results = await Future.wait([service.init(), service.init()]);
      expect(initCalls, 1);
      expect(results, [false, false]);
      expect(service.isInitialized, isFalse);

      hang = false;
      final retryOk = await service.init();
      expect(initCalls, 2);
      expect(retryOk, isTrue);
      expect(service.isInitialized, isTrue);
    });

    test('syncScheduleNotifications cancels only pending schedule notifications', () async {
      final cancelledIds = <int>[];
      final scheduledPayloads = <String>[];
      final prefs = await SharedPreferences.getInstance();
      tz.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('Asia/Seoul'));

      final service = NotificationService.forTesting(
        initializeTimeZonesOverride: () {},
        localTimezoneGetter: () async => 'Asia/Seoul',
        initializePluginOverride: (_, _) async => true,
        createChannelOverride: () async {},
        prefsProviderOverride: () async => prefs,
        pendingNotificationsOverride: () async => const [
          PendingNotificationRequest(101, 'old sched', 'body', 'schedule:old'),
          PendingNotificationRequest(202, 'todo', 'body', 'todo:keep'),
          PendingNotificationRequest(303, 'other sched', 'body', 'schedule:other'),
        ],
        cancelNotificationOverride: (id) async => cancelledIds.add(id),
        zonedScheduleOverride: ({
          required int id,
          required String? title,
          required String? body,
          required tz.TZDateTime scheduledDate,
          required NotificationDetails details,
          required String payload,
        }) async {
          scheduledPayloads.add(payload);
        },
      );

      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final futureSchedule = Schedule(
        id: 's_future',
        date: DateTime(tomorrow.year, tomorrow.month, tomorrow.day),
        title: '내일 일정',
        time: '15:00',
        prepMinutesBefore: 30,
      );
      final noPrepSchedule = Schedule(
        id: 's_noprep',
        date: DateTime(tomorrow.year, tomorrow.month, tomorrow.day),
        title: '준비시간 없음',
        time: '16:00',
      );
      final deletedSchedule = Schedule(
        id: 's_deleted',
        date: DateTime(tomorrow.year, tomorrow.month, tomorrow.day),
        title: '삭제 일정',
        time: '17:00',
        prepMinutesBefore: 15,
        isDeleted: true,
      );

      await service.syncScheduleNotifications([
        futureSchedule,
        noPrepSchedule,
        deletedSchedule,
      ]);

      expect(cancelledIds, [101, 303]);
      expect(scheduledPayloads, ['schedule:s_future']);
    });
  });

  group('BygoApp startup resilience', () {
    void usePhoneViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('transitions from BygoSplashScreen to main screen normally', (tester) async {
      usePhoneViewport(tester);
      final prefsCompleter = Completer<SharedPreferences>();
      SharedPreferences.setMockInitialValues({});
      final realPrefs = await SharedPreferences.getInstance();
      final storage = StorageService(
        prefsProvider: () => prefsCompleter.future,
      );

      await tester.pumpWidget(
        BygoApp(
          storageService: storage,
          initNotificationsOverride: () async => false,
        ),
      );

      expect(find.byType(BygoSplashScreen), findsOneWidget);

      prefsCompleter.complete(realPrefs);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(BygoSplashScreen), findsNothing);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('캘린더')),
        findsOneWidget,
      );
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('enters main screen even when notification init hangs or throws', (tester) async {
      usePhoneViewport(tester);
      SharedPreferences.setMockInitialValues({});
      final neverNotif = Completer<bool>();

      await tester.pumpWidget(
        BygoApp(
          storageService: StorageService(),
          initNotificationsOverride: () => neverNotif.future,
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(BygoSplashScreen), findsNothing);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('캘린더')),
        findsOneWidget,
      );
      expect(find.byType(NavigationBar), findsOneWidget);

      await tester.pumpWidget(
        BygoApp(
          key: UniqueKey(),
          storageService: StorageService(),
          initNotificationsOverride: () => Future<bool>.error(StateError('notif boom')),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(BygoSplashScreen), findsNothing);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('캘린더')),
        findsOneWidget,
      );
    });

    testWidgets('exits splash on storage timeout, shows retry banner, and recovers on tap', (tester) async {
      usePhoneViewport(tester);
      final today = DateTime.now();
      SharedPreferences.setMockInitialValues({
        'schedules': jsonEncode([
          Schedule(
            id: 's_recovered',
            date: DateTime(today.year, today.month, today.day),
            title: '복구 확인 일정',
            time: '11:30',
          ).toJson(),
        ]),
      });
      final realPrefs = await SharedPreferences.getInstance();

      bool hangStorage = true;
      final neverPrefs = Completer<SharedPreferences>();
      final storage = StorageService(
        prefsProvider: () =>
            hangStorage ? neverPrefs.future : Future<SharedPreferences>.value(realPrefs),
      );

      await tester.pumpWidget(
        BygoApp(
          storageService: storage,
          initNotificationsOverride: () async => false,
          startupLoadTimeout: const Duration(milliseconds: 120),
        ),
      );

      expect(find.byType(BygoSplashScreen), findsOneWidget);

      // Advance past both inner and outer startup timeouts.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(BygoSplashScreen), findsNothing);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('캘린더')),
        findsOneWidget,
      );
      expect(find.text('다시 불러오기'), findsOneWidget);

      hangStorage = false;
      await tester.tap(find.text('다시 불러오기'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('다시 불러오기'), findsNothing);
      expect(find.textContaining('복구 확인 일정'), findsWidgets);
    });
  });
}
