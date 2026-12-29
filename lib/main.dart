import 'services/notification_service.dart';
// ignore_for_file: unused_field

import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/refresh_task_model.dart';
import 'models/schedule_model.dart';
import 'models/situation_model.dart';
import 'models/todo_model.dart';
import 'screens/calendar_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/situation_screen.dart';
import 'screens/todo_screen.dart';
import 'services/app_diagnostic_logger.dart';
import 'services/google_sync_service.dart';
import 'services/native_theme_service.dart';
import 'services/storage_service.dart';
import 'theme/app_theme.dart';
import 'widgets/bygo_onboarding_screen.dart';
import 'widgets/bygo_splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final previousFlutterOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    AppDiagnosticLogger.instance.record(
      'FlutterError',
      details.exception,
      stackTrace: details.stack,
    );
    if (previousFlutterOnError != null) {
      previousFlutterOnError(details);
    } else {
      FlutterError.presentError(details);
    }
  };
  final previousPlatformOnError = PlatformDispatcher.instance.onError;
  PlatformDispatcher.instance.onError = (error, stack) {
    AppDiagnosticLogger.instance.record(
      'PlatformDispatcher',
      error,
      stackTrace: stack,
    );
    if (previousPlatformOnError != null) {
      return previousPlatformOnError(error, stack);
    }
    return false;
  };
  final storage = StorageService();
  runApp(
    BygoApp(
      storageService: storage,
      showOnboardingOnFirstLaunch: true,
    ),
  );
}

@visibleForTesting
Future<StartupThemePrefs> loadBootstrapThemePrefs({
  StorageService? storage,
  Duration timeout = const Duration(milliseconds: 500),
}) async {
  try {
    return await (storage ?? StorageService())
        .loadStartupThemePrefs(timeout: timeout);
  } catch (e, st) {
    AppDiagnosticLogger.instance.record(
      'main.loadBootstrapThemePrefs',
      e,
      stackTrace: st,
    );
    return StartupThemePrefs(
      themeMode: ThemeMode.system,
      seedColorValue: Colors.indigo.toARGB32(),
      timedOutOrFailed: true,
    );
  }
}

/// 준비시간 ~ 일정 시간 내에 동일한 상황(또는 태그)을 공유하는 상황 및 일정 묶음
class ActivePrepGroup {
  final Situation situation;
  final List<Schedule> schedules;

  const ActivePrepGroup({
    required this.situation,
    required this.schedules,
  });
}

class BygoApp extends StatefulWidget {
  final ThemeMode initialThemeMode;
  final int? initialSeedColorValue;
  final StorageService? storageService;
  final Future<bool> Function()? initNotificationsOverride;
  final Duration startupLoadTimeout;
  final bool showOnboardingOnFirstLaunch;

  const BygoApp({
    super.key,
    this.initialThemeMode = ThemeMode.system,
    this.initialSeedColorValue,
    this.storageService,
    this.initNotificationsOverride,
    this.startupLoadTimeout = const Duration(seconds: 4),
    this.showOnboardingOnFirstLaunch = false,
  });

  @override
  State<BygoApp> createState() => _BygoAppState();
}

class _BygoAppState extends State<BygoApp> with WidgetsBindingObserver {
  //static const String _prefGoogleCalSync = 'bygo_google_calendar_sync_enabled';
  //static const String _prefGoogleTaskSync = 'bygo_google_tasks_sync_enabled';
  //static const String _prefGoogleEmail = 'bygo_google_connected_email';

  late final StorageService _storage;
  final PageController _pageController = PageController();
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  List<Schedule> _schedules = [];
  List<Situation> _situations = [];
  List<TodoItem> _todos = [];
  List<RefreshTask> _refreshTasks = [];
  ThemeMode _themeMode = ThemeMode.system;
  int _seedColorValue = Colors.indigo.toARGB32();
  bool _showTips = true;
  bool _showKoreanHolidays = true;
  bool _autoResetOnScheduleTime = true;
  bool _autoResetDaily = true;
  String _dailyResetTime = '00:00';
  String? _lastDailyResetKey;
  bool _showHomeWidgetPanel = false;
  int _currentIndex = 0;
  int? _programmaticTargetPage;
  String? _lastHomeWidgetDigest;
  bool _isLoaded = false;
  bool _onboardingCompleted = true;
  bool _storageLoadFailed = false;
  bool _hasRequestedStartupNotifPermissions = false;
  int _loadGeneration = 0;

  // Initial calendar view prefs loaded with startup snapshot (avoids double-build)
  String? _calendarHeightStage;
  List<String> _calendarSelectedTags = const <String>[];
  bool _calendarShowTodos = true;
  bool _hasCalendarViewState = false;

  // Coalesced disk write & notification sync timers (eliminates per-tap IPC/JSON spikes)
  static const Duration _saveCoalesceDuration = Duration(milliseconds: 180);
  static const Duration _notifSyncDebounceDuration = Duration(milliseconds: 300);
  Timer? _saveSchedulesTimer;
  Timer? _saveSituationsTimer;
  Timer? _saveTodosTimer;
  Timer? _saveRefreshTasksTimer;
  bool _pendingSaveSchedules = false;
  bool _pendingSaveSituations = false;
  bool _pendingSaveTodos = false;
  bool _pendingSaveRefreshTasks = false;
  Timer? _scheduleNotifSyncTimer;
  Timer? _todoNotifSyncTimer;

  // --- 구글 캘린더 / 태스크 양방향 동기화 상태 ---
  bool _isGoogleCalendarSynced = false;
  bool _isGoogleTasksSynced = false;
  bool _isSyncingCalendar = false;
  bool _isSyncingTasks = false;
  String? _googleConnectedEmail;

  // 동기화 버튼 5초 쓰로틀링(쿨다운) 및 백그라운드 2초 디바운스
  DateTime? _lastCalendarSyncCompletedTime;
  DateTime? _lastTasksSyncCompletedTime;
  static const Duration _syncThrottleDuration = Duration(seconds: 5);
  static const Duration _autoSyncDebounceDuration = Duration(seconds: 2);
  Timer? _calendarDebounceTimer;
  Timer? _tasksDebounceTimer;

  // 자동 포커싱 및 일정 시간 초기화 상태 관리
  String? _selectedSituationId;
  Set<String> _resetExecutedKeys = <String>{};
  final Set<String> _autoFocusedWindowKeys = <String>{};
  Timer? _lifecycleTimer;
  DateTime? _lastBackPressedAt;

  // 통합 AppBar 인라인 검색 및 설정 화면 실시간 동기화 상태
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<int> _settingsVersion = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _storage = widget.storageService ?? StorageService();
    _themeMode = widget.initialThemeMode;
    if (widget.initialSeedColorValue != null) {
      _seedColorValue = widget.initialSeedColorValue!;
    }
    WidgetsBinding.instance.addObserver(this);
    NotificationService.instance.onNotificationPayload.addListener(_handleNotificationPayload);
    _loadInitialData(isStartup: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.instance.onNotificationPayload.removeListener(_handleNotificationPayload);
    _flushPendingSaves();
    _lifecycleTimer?.cancel();
    _calendarDebounceTimer?.cancel();
    _tasksDebounceTimer?.cancel();
    _scheduleNotifSyncTimer?.cancel();
    _todoNotifSyncTimer?.cancel();
    _pageController.dispose();
    _searchController.dispose();
    _settingsVersion.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_storageLoadFailed) {
        _loadInitialData(isStartup: false);
        return;
      }
      _evaluateScheduleLifecycle();
      _scheduleNextLifecycleTick();
      _triggerBackgroundAutoSync();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _flushPendingSaves();
    }
  }

  void _cancelPendingSaveTimers() {
    _saveSchedulesTimer?.cancel();
    _saveSchedulesTimer = null;
    _saveSituationsTimer?.cancel();
    _saveSituationsTimer = null;
    _saveTodosTimer?.cancel();
    _saveTodosTimer = null;
    _saveRefreshTasksTimer?.cancel();
    _saveRefreshTasksTimer = null;
    _pendingSaveSchedules = false;
    _pendingSaveSituations = false;
    _pendingSaveTodos = false;
    _pendingSaveRefreshTasks = false;
  }

  void _queueSaveSchedules() {
    _pendingSaveSchedules = true;
    _saveSchedulesTimer?.cancel();
    _saveSchedulesTimer = Timer(_saveCoalesceDuration, () {
      _saveSchedulesTimer = null;
      if (!_pendingSaveSchedules || _storageLoadFailed) return;
      _pendingSaveSchedules = false;
      unawaited(_storage.saveSchedules(_schedules));
    });
  }

  void _queueSaveSituations() {
    _pendingSaveSituations = true;
    _saveSituationsTimer?.cancel();
    _saveSituationsTimer = Timer(_saveCoalesceDuration, () {
      _saveSituationsTimer = null;
      if (!_pendingSaveSituations || _storageLoadFailed) return;
      _pendingSaveSituations = false;
      unawaited(_storage.saveSituations(_situations));
    });
  }

  void _queueSaveTodos() {
    _pendingSaveTodos = true;
    _saveTodosTimer?.cancel();
    _saveTodosTimer = Timer(_saveCoalesceDuration, () {
      _saveTodosTimer = null;
      if (!_pendingSaveTodos || _storageLoadFailed) return;
      _pendingSaveTodos = false;
      unawaited(_storage.saveTodos(_todos));
    });
  }

  void _queueSaveRefreshTasks() {
    _pendingSaveRefreshTasks = true;
    _saveRefreshTasksTimer?.cancel();
    _saveRefreshTasksTimer = Timer(_saveCoalesceDuration, () {
      _saveRefreshTasksTimer = null;
      if (!_pendingSaveRefreshTasks || _storageLoadFailed) return;
      _pendingSaveRefreshTasks = false;
      unawaited(_storage.saveRefreshTasks(_refreshTasks));
    });
  }

  void _flushPendingSaves() {
    final saveSched = _pendingSaveSchedules;
    final saveSit = _pendingSaveSituations;
    final saveTodos = _pendingSaveTodos;
    final saveRefresh = _pendingSaveRefreshTasks;
    _cancelPendingSaveTimers();
    if (_storageLoadFailed || !_isLoaded) return;
    if (saveSched) unawaited(_storage.saveSchedules(_schedules));
    if (saveSit) unawaited(_storage.saveSituations(_situations));
    if (saveTodos) unawaited(_storage.saveTodos(_todos));
    if (saveRefresh) unawaited(_storage.saveRefreshTasks(_refreshTasks));
  }

  void _queueScheduleNotifSync() {
    _scheduleNotifSyncTimer?.cancel();
    _scheduleNotifSyncTimer = Timer(_notifSyncDebounceDuration, () {
      _scheduleNotifSyncTimer = null;
      if (!mounted || _storageLoadFailed) return;
      final sitMap = {for (var s in _situations) s.name: s};
      unawaited(
        NotificationService.instance.syncScheduleNotifications(
          _schedules,
          situations: sitMap,
        ),
      );
    });
  }

  void _queueTodoNotifSync() {
    _todoNotifSyncTimer?.cancel();
    _todoNotifSyncTimer = Timer(_notifSyncDebounceDuration, () {
      _todoNotifSyncTimer = null;
      if (!mounted || _storageLoadFailed) return;
      unawaited(NotificationService.instance.syncTodoNotifications(_todos));
    });
  }

  void _bumpSettingsVersion() => _settingsVersion.value++;

  void _clearSearchFields() {
    _isSearching = false;
    _searchQuery = '';
    _searchController.clear();
  }

  void _closeSearch() {
    if (!_isSearching && _searchQuery.isEmpty) return;
    setState(_clearSearchFields);
  }

  void _dismissTips() {
    setState(() => _showTips = false);
    _bumpSettingsVersion();
    _storage.saveShowTips(false);
  }

  String _searchHintForTab(int index) {
    switch (index) {
      case 0:
        return '일정 이름·태그·상황·시간 검색...';
      case 1:
        return '할 일·세부 사항·리프레시 검색...';
      case 2:
        return '상황·체크리스트 항목 검색...';
      default:
        return '검색...';
    }
  }

  void _openSettingsPage(BuildContext navContext) {
    HapticFeedback.selectionClick();
    Navigator.of(navContext).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => ValueListenableBuilder<int>(
          valueListenable: _settingsVersion,
          builder: (ctx, _, _) => Scaffold(
            appBar: AppBar(
              title: const Text(
                '설정',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              centerTitle: false,
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: ctx.bygoPalette.hairline,
                ),
              ),
            ),
            body: SettingsScreen(
              themeMode: _themeMode,
              seedColorValue: _seedColorValue,
              schedules: _schedules,
              situations: _situations,
              todos: _todos,
              showTips: _showTips,
              showKoreanHolidays: _showKoreanHolidays,
              autoResetOnScheduleTime: _autoResetOnScheduleTime,
              autoResetDaily: _autoResetDaily,
              dailyResetTime: _dailyResetTime,
              showHomeWidgetPanel: _showHomeWidgetPanel,
              onThemeModeChanged: (mode) {
                setState(() => _themeMode = mode);
                _bumpSettingsVersion();
                _storage.saveThemeMode(mode);
                unawaited(NativeThemeService.instance.syncAppThemeMode(mode));
              },
              onSeedColorChanged: (colorVal) {
                setState(() => _seedColorValue = colorVal);
                _bumpSettingsVersion();
                _storage.saveSeedColor(colorVal);
              },
              onShowTipsChanged: (val) {
                setState(() => _showTips = val);
                _bumpSettingsVersion();
                _storage.saveShowTips(val);
              },
              onShowKoreanHolidaysChanged: (val) {
                setState(() => _showKoreanHolidays = val);
                _bumpSettingsVersion();
                _storage.saveShowKoreanHolidays(val);
              },
              onAutoResetChanged: (val) {
                setState(() => _autoResetOnScheduleTime = val);
                _bumpSettingsVersion();
                _storage.saveAutoResetOnScheduleTime(val);
              },
              onDailyResetTimeChanged: (val) {
                setState(() => _dailyResetTime = val);
                _bumpSettingsVersion();
                _storage.saveDailyResetTime(val);
              },
              onShowHomeWidgetPanelChanged: (val) {
                setState(() => _showHomeWidgetPanel = val);
                _bumpSettingsVersion();
              },
              onGoogleCalendarSyncChanged: (enabled) {
                setState(() => _isGoogleCalendarSynced = enabled);
                _bumpSettingsVersion();
                if (enabled) {
                  _syncGoogleCalendar(silent: false);
                }
              },
              onGoogleTasksSyncChanged: (enabled) {
                setState(() => _isGoogleTasksSynced = enabled);
                _bumpSettingsVersion();
                if (enabled) {
                  _syncGoogleTasks(silent: false);
                }
              },
              onExportBackup: () => _storage.exportBackupJson(),
              onImportBackup: (String rawJson) async {
                final ok = await _storage.importBackupJson(rawJson);
                if (ok) {
                  await _loadInitialData();
                }
                return ok;
              },
              onResetData: () async {
                await _storage.resetAllData();
                await _loadInitialData();
              },
            ),
          ),
        ),
      ),
    );
  }

  void _handleNotificationPayload() {
    if (!_isLoaded) return;
    final payload = NotificationService.instance.onNotificationPayload.value;
    if (payload == null || payload.isEmpty) return;
    NotificationService.instance.onNotificationPayload.value = null;

    void navigateTo(int targetPage) {
      if (!mounted) return;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(targetPage);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pageController.hasClients) {
            _pageController.jumpToPage(targetPage);
          }
        });
      }
    }

    if (payload.startsWith('schedule:')) {
      final scheduleId = payload.replaceFirst('schedule:', '');
      final sc = _schedules
          .where((s) => !s.isDeleted && s.id == scheduleId)
          .firstOrNull;
      if (sc != null && sc.situationName != null) {
        final sit = _situations.where((s) => s.name == sc.situationName).firstOrNull;
        if (sit != null) {
          setState(() {
            _selectedSituationId = sit.id;
            _currentIndex = 2;
            _clearSearchFields();
          });
          navigateTo(2);
          return;
        }
      }
      setState(() {
        _currentIndex = 0;
        _clearSearchFields();
      });
      navigateTo(0);
    } else if (payload.startsWith('todo:')) {
      setState(() {
        _currentIndex = 1;
        _clearSearchFields();
      });
      navigateTo(1);
    }
  }

  Future<void> _loadInitialData({bool isStartup = false}) async {
    final generation = ++_loadGeneration;
    StartupDataSnapshot? snapshot;
    bool loadSucceeded = false;

    try {
      snapshot = await _storage
          .loadStartupData(timeout: widget.startupLoadTimeout)
          .timeout(widget.startupLoadTimeout + const Duration(milliseconds: 500));
      if (!mounted || generation != _loadGeneration) return;

      if (!snapshot.storageUnavailable) {
        await SettingsScreen.ensureSyncPrefsLoaded(
          prefs: snapshot.prefs,
          timeout: const Duration(seconds: 2),
        );
        loadSucceeded = true;
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'BygoApp.loadInitialData',
        e,
        stackTrace: st,
      );
      loadSucceeded = false;
    } finally {
      if (mounted && generation == _loadGeneration) {
        if (loadSucceeded && snapshot != null) {
          final loadedSnapshot = snapshot;
          final schedules = loadedSnapshot.schedulesResult.items;
          final situations = loadedSnapshot.situationsResult.items;
          final todos = loadedSnapshot.todosResult.items;
          final refreshTasks = loadedSnapshot.refreshTasksResult.items;
          _cancelPendingSaveTimers();
          setState(() {
            // 동기화 시 오프라인 삭제(tombstone)가 유실되지 않도록 isDeleted 항목을 메모리에 유지
            _schedules = schedules;
            _situations = situations;
            _todos = todos;
            _refreshTasks = refreshTasks;
            _themeMode = loadedSnapshot.themeMode;
            _seedColorValue = loadedSnapshot.seedColorValue;
            _showTips = loadedSnapshot.showTips;
            _showKoreanHolidays = loadedSnapshot.showKoreanHolidays;
            _autoResetOnScheduleTime = loadedSnapshot.autoResetOnScheduleTime;
            _autoResetDaily = loadedSnapshot.autoResetDaily;
            _dailyResetTime = loadedSnapshot.dailyResetTime;
            _lastDailyResetKey = loadedSnapshot.lastDailyResetKey;
            _resetExecutedKeys = loadedSnapshot.resetExecutedKeys;
            _calendarHeightStage = loadedSnapshot.calendarHeightStage;
            _calendarSelectedTags =
                List<String>.from(loadedSnapshot.calendarSelectedTags);
            _calendarShowTodos = loadedSnapshot.calendarShowTodos;
            _hasCalendarViewState = true;
            _isGoogleCalendarSynced =
                SettingsScreen.googleCalendarSyncNotifier.value;
            _isGoogleTasksSynced = SettingsScreen.googleTasksSyncNotifier.value;
            _googleConnectedEmail = SettingsScreen.googleEmailNotifier.value;
            _selectedSituationId ??=
                situations.isNotEmpty ? situations.first.id : null;
            _onboardingCompleted = loadedSnapshot.onboardingCompleted;
            _storageLoadFailed = false;
            _isLoaded = true;
          });
          _bumpSettingsVersion();
          final resolvedThemeMode = loadedSnapshot.themeMode;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            unawaited(
              NativeThemeService.instance.syncAppThemeMode(resolvedThemeMode),
            );
          });
        } else {
          setState(() {
            if (!_isLoaded && _situations.isEmpty && snapshot != null) {
              _situations = snapshot.situationsResult.items;
              _selectedSituationId ??=
                  _situations.isNotEmpty ? _situations.first.id : null;
            }
            _storageLoadFailed = true;
            _isLoaded = true;
          });
          _bumpSettingsVersion();
        }
      }
    }

    if (!mounted || generation != _loadGeneration) return;

    if (!loadSucceeded || snapshot == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _messengerKey.currentState?.clearSnackBars();
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(
            content: Text(
              '저장 데이터를 불러오지 못했습니다. 상단의 다시 불러오기로 재시도해 주세요.',
            ),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 4),
          ),
        );
      });
      return;
    }

    final failedResults = <StorageLoadResult<dynamic>>[
      if (snapshot.schedulesResult.hasError) snapshot.schedulesResult,
      if (snapshot.situationsResult.hasError) snapshot.situationsResult,
      if (snapshot.todosResult.hasError) snapshot.todosResult,
      if (snapshot.refreshTasksResult.hasError) snapshot.refreshTasksResult,
    ];
    if (failedResults.isNotEmpty) {
      final allBackedUp = failedResults.every((r) => r.rawBackupSaved);
      final noticeText = allBackedUp
          ? '일부 저장 데이터 형식이 손상되어 원본을 백업해 두었습니다. 필요한 경우 설정에서 백업을 복원해 주세요.'
          : '일부 저장 데이터 형식이 손상되었으나 원본 백업 저장에 실패했습니다. 설정에서 기존 백업 파일 복원을 확인해 주세요.';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(noticeText),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 5),
          ),
        );
      });
    } else if (!isStartup) {
      _messengerKey.currentState?.hideCurrentSnackBar();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _handleNotificationPayload();
    });

    _startLifecycleTimer();
    _triggerBackgroundAutoSync();

    final shouldRequestPermissions =
        isStartup || !_hasRequestedStartupNotifPermissions;
    if (shouldRequestPermissions) {
      _hasRequestedStartupNotifPermissions = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Timer.run(() {
        if (!mounted) return;
        unawaited(
          _initializeNotificationsAndSync(
            requestPermissions: shouldRequestPermissions,
          ),
        );
      });
    });
  }

  Future<void> _initializeNotificationsAndSync({
    required bool requestPermissions,
  }) async {
    try {
      final ready = widget.initNotificationsOverride != null
          ? await widget.initNotificationsOverride!()
          : await NotificationService.instance.init();
      if (!ready || !mounted || _storageLoadFailed) return;

      if (requestPermissions) {
        await NotificationService.instance.requestPermissions();
      }
      if (!mounted || _storageLoadFailed) return;

      final sitMap = {for (var s in _situations) s.name: s};
      await NotificationService.instance.syncScheduleNotifications(
        _schedules,
        situations: sitMap,
      );
      if (!mounted || _storageLoadFailed) return;
      await NotificationService.instance.syncTodoNotifications(_todos);
    } catch (e, st) {
      AppDiagnosticLogger.instance.record(
        'BygoApp.initNotifications',
        e,
        stackTrace: st,
      );
    }
  }

  void _startLifecycleTimer() {
    _scheduleNextLifecycleTick();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _evaluateScheduleLifecycle();
    });
  }

  /// 다음 분 정각(60초 경계)에 맞춰 한 번씩만 라이프사이클 평가를 수행합니다.
  void _scheduleNextLifecycleTick() {
    _lifecycleTimer?.cancel();
    final now = DateTime.now();
    final msUntilNextMinute = (60 - now.second) * 1000 - now.millisecond + 50;
    final delay = Duration(milliseconds: msUntilNextMinute.clamp(500, 60050));
    _lifecycleTimer = Timer(delay, () {
      if (!mounted) return;
      _evaluateScheduleLifecycle();
      _scheduleNextLifecycleTick();
    });
  }

  // ===========================================================================
  // 구글 캘린더 / 태스크 양방향 동기화 제어
  // ===========================================================================
  Future<void> _triggerBackgroundAutoSync() async {
    if (_storageLoadFailed) return;
    final savedEmail = SettingsScreen.googleEmailNotifier.value;
    if (savedEmail == null || savedEmail.trim().isEmpty) {
      return;
    }

    final calSynced = SettingsScreen.googleCalendarSyncNotifier.value;
    final taskSynced = SettingsScreen.googleTasksSyncNotifier.value;
    final driveSynced = SettingsScreen.googleDriveSyncNotifier.value;

    if (!GoogleSyncService.instance.isSignedIn) {
      final expectedScopes = <String>[
        if (calSynced) GoogleSyncService.calendarScope,
        if (taskSynced) GoogleSyncService.tasksScope,
        if (driveSynced) GoogleSyncService.driveAppDataScope,
      ];
      final restored = await GoogleSyncService.instance.restoreSessionSilently(
        expectedScopes: expectedScopes,
      );
      if (restored == null) {
        return;
      }
    }

    if (calSynced) {
      await _syncGoogleCalendar(silent: true);
    }
    if (taskSynced) {
      await _syncGoogleTasks(silent: true);
    }
    if (driveSynced) {
      await _checkAndPerformDailyDriveBackup();
    }
  }

  Future<void> _checkAndPerformDailyDriveBackup() async {
    try {
      final lastBackup = await _storage.loadLastGoogleDriveBackupTime();
      final now = DateTime.now();
      if (lastBackup == null || now.difference(lastBackup).inHours >= 24) {
        final jsonStr = await _storage.buildBackupJsonString();
        final fileId = await GoogleSyncService.instance.backupJsonToDrive(
          jsonContent: jsonStr,
        );
        if (fileId != null) {
          await _storage.saveLastGoogleDriveBackupTime(now);
        }
      }
    } catch (_) {}
  }

  void _scheduleCalendarAutoSync() {
    if (!_isGoogleCalendarSynced) return;
    _calendarDebounceTimer?.cancel();
    _calendarDebounceTimer = Timer(_autoSyncDebounceDuration, () {
      if (mounted && _isGoogleCalendarSynced) {
        _syncGoogleCalendar(silent: true);
      }
    });
  }

  void _scheduleTasksAutoSync() {
    if (!_isGoogleTasksSynced) return;
    _tasksDebounceTimer?.cancel();
    _tasksDebounceTimer = Timer(_autoSyncDebounceDuration, () {
      if (mounted && _isGoogleTasksSynced) {
        _syncGoogleTasks(silent: true);
      }
    });
  }

  Future<void> _syncGoogleCalendar({bool silent = false}) async {
    if (_isSyncingCalendar) return;

    if (!silent && _lastCalendarSyncCompletedTime != null) {
      final elapsed = DateTime.now().difference(_lastCalendarSyncCompletedTime!);
      if (elapsed < _syncThrottleDuration) {
        HapticFeedback.lightImpact();
        _messengerKey.currentState?.clearSnackBars();
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(
            content: Text('방금 동기화되었습니다. 잠시 후 다시 시도해 주세요.'),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
          ),
        );
        return;
      }
    }

    setState(() => _isSyncingCalendar = true);

    try {
      final result = await GoogleSyncService.instance.syncSchedules(
        localSchedules: _schedules,
        situations: _situations,
      );
      if (!mounted) return;
      setState(() {
        _schedules = result.items;
        _isSyncingCalendar = false;
      });
      await _storage.saveSchedules(_schedules);
      _evaluateScheduleLifecycle();
      final sitMap = {for (var s in _situations) s.name: s};
      NotificationService.instance.syncScheduleNotifications(_schedules, situations: sitMap);

      if (!silent) {
        _messengerKey.currentState?.clearSnackBars();
        _messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(result.message),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance
          .record('GoogleSync.Calendar', e, stackTrace: st);
      if (!mounted) return;
      setState(() => _isSyncingCalendar = false);
      if (!silent) {
        _messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              GoogleSyncService.formatSyncError(e, featureName: '구글 캘린더'),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (!silent) {
        _lastCalendarSyncCompletedTime = DateTime.now();
      }
    }
  }

  Future<void> _syncGoogleTasks({bool silent = false}) async {
    if (_isSyncingTasks) return;

    if (!silent && _lastTasksSyncCompletedTime != null) {
      final elapsed = DateTime.now().difference(_lastTasksSyncCompletedTime!);
      if (elapsed < _syncThrottleDuration) {
        HapticFeedback.lightImpact();
        _messengerKey.currentState?.clearSnackBars();
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(
            content: Text('방금 동기화되었습니다. 잠시 후 다시 시도해 주세요.'),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
          ),
        );
        return;
      }
    }

    setState(() => _isSyncingTasks = true);

    try {
      final result = await GoogleSyncService.instance.syncTodos(
        localTodos: _todos,
      );
      if (!mounted) return;
      setState(() {
        _todos = result.items;
        _isSyncingTasks = false;
      });
      await _storage.saveTodos(_todos);
      NotificationService.instance.syncTodoNotifications(_todos);

      if (!silent) {
        _messengerKey.currentState?.clearSnackBars();
        _messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(result.message),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e, st) {
      AppDiagnosticLogger.instance
          .record('GoogleSync.Tasks', e, stackTrace: st);
      if (!mounted) return;
      setState(() => _isSyncingTasks = false);
      if (!silent) {
        _messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              GoogleSyncService.formatSyncError(e, featureName: '구글 할 일'),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (!silent) {
        _lastTasksSyncCompletedTime = DateTime.now();
      }
    }
  }

  // ignore: unused_element
  Future<void> _toggleGoogleCalendarSync(bool enabled) async {
    if (enabled) {
      final email = await GoogleSyncService.instance.signIn();
      if (email == null) {
        final err = GoogleSyncService.instance.lastAuthError ?? 'Google 계정 연동에 실패했습니다.';
        _messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(err), backgroundColor: Colors.redAccent, behavior: SnackBarBehavior.floating),
        );
        return;
      }
      final scopeOk = await GoogleSyncService.instance.ensureScope(GoogleSyncService.calendarScope);
      if (!scopeOk) {
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('Google 캘린더 접근 권한이 허용되지 않았습니다.'), backgroundColor: Colors.redAccent, behavior: SnackBarBehavior.floating),
        );
        return;
      }
      setState(() {
        _isGoogleCalendarSynced = true;
        _googleConnectedEmail = email;
      });
      await _syncGoogleCalendar(silent: false);
    } else {
      setState(() => _isGoogleCalendarSynced = false);
      if (!_isGoogleTasksSynced) {
        await GoogleSyncService.instance.signOut();
        setState(() => _googleConnectedEmail = null);
      }
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(
          content: Text('Google 캘린더 연동이 해제되었습니다. (로컬 일정 유지)'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // ignore: unused_element
  Future<void> _toggleGoogleTasksSync(bool enabled) async {
    if (enabled) {
      final email = await GoogleSyncService.instance.signIn();
      if (email == null) {
        final err = GoogleSyncService.instance.lastAuthError ?? 'Google 계정 연동에 실패했습니다.';
        _messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(err), backgroundColor: Colors.redAccent, behavior: SnackBarBehavior.floating),
        );
        return;
      }
      final scopeOk = await GoogleSyncService.instance.ensureScope(GoogleSyncService.tasksScope);
      if (!scopeOk) {
        _messengerKey.currentState?.showSnackBar(
          const SnackBar(content: Text('Google 태스크 접근 권한이 허용되지 않았습니다.'), backgroundColor: Colors.redAccent, behavior: SnackBarBehavior.floating),
        );
        return;
      }
      setState(() {
        _isGoogleTasksSynced = true;
        _googleConnectedEmail = email;
      });
      await _syncGoogleTasks(silent: false);
    } else {
      setState(() => _isGoogleTasksSynced = false);
      if (!_isGoogleCalendarSynced) {
        await GoogleSyncService.instance.signOut();
        setState(() => _googleConnectedEmail = null);
      }
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(
          content: Text('Google 태스크 연동이 해제되었습니다. (로컬 할 일 유지)'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

/*
  void _showGoogleSyncSettingsDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.cloud_sync_outlined),
              SizedBox(width: 8),
              Text('Google 캘린더 / 태스크 연동'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_googleConnectedEmail != null &&
                  (_isGoogleCalendarSynced || _isGoogleTasksSynced))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Chip(
                    avatar: const Icon(Icons.account_circle, size: 18),
                    label: Text(_googleConnectedEmail!),
                  ),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Google 캘린더 양방향 연동'),
                subtitle: const Text('일정·반복(RRULE)·상황/태그 메타데이터 보존'),
                value: _isGoogleCalendarSynced,
                onChanged: (val) async {
                  await _toggleGoogleCalendarSync(val);
                  if (ctx.mounted) setDialogState(() {});
                },
              ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Google 태스크 양방향 연동'),
                subtitle: const Text('할 일(@default)·시간 및 세부항목(Notes) 연동'),
                value: _isGoogleTasksSynced,
                onChanged: (val) async {
                  await _toggleGoogleTasksSync(val);
                  if (ctx.mounted) setDialogState(() {});
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('닫기'),
            ),
          ],
        ),
      ),
    );
  }
  */

  // ===========================================================================
  // 외출 준비 라이프사이클 엔진 (일일 리셋 + 반복 할 일 복귀 + 준비시간 포커싱 + 정각 리셋)
  // ===========================================================================
  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  ({Map<String, Situation> byName, Map<String, Situation> byTag})
      _buildSituationIndex() {
    final byName = <String, Situation>{};
    final byTag = <String, Situation>{};
    for (final s in _situations) {
      byName.putIfAbsent(s.name.trim(), () => s);
      byTag.putIfAbsent(s.tag.trim(), () => s);
    }
    return (byName: byName, byTag: byTag);
  }

  Situation? _findSituationForSchedule(
    Schedule sc, [
    ({Map<String, Situation> byName, Map<String, Situation> byTag})? index,
  ]) {
    if (index != null) {
      final sitName = (sc.situationName ?? '').trim();
      if (sitName.isNotEmpty) {
        final matched = index.byName[sitName];
        if (matched != null) return matched;
      }
      final cleanTag = sc.tag.trim();
      if (cleanTag.isNotEmpty) {
        return index.byName[cleanTag] ?? index.byTag[cleanTag];
      }
      return null;
    }
    final sitName = (sc.situationName ?? '').trim();
    if (sitName.isNotEmpty) {
      for (final s in _situations) {
        if (s.name.trim() == sitName) return s;
      }
    }
    final cleanTag = sc.tag.trim();
    if (cleanTag.isNotEmpty) {
      for (final s in _situations) {
        if (s.name.trim() == cleanTag || s.tag.trim() == cleanTag) return s;
      }
    }
    return null;
  }

  List<ActivePrepGroup> _getActivePrepGroups(
    DateTime now, [
    ({Map<String, Situation> byName, Map<String, Situation> byTag})? sitIndex,
  ]) {
    final index = sitIndex ?? _buildSituationIndex();
    final Map<String, List<Schedule>> schedulesBySitId = {};

    for (final sc in _schedules) {
      if (sc.isDeleted || sc.isAutoRecord) continue;
      if (!sc.isInPrepWindowAt(now)) continue;

      final sit = _findSituationForSchedule(sc, index);
      if (sit == null) continue;
      schedulesBySitId.putIfAbsent(sit.id, () => []).add(sc);
    }

    final List<ActivePrepGroup> groups = [];
    for (final sit in _situations) {
      final matchedSchedules = schedulesBySitId[sit.id];
      if (matchedSchedules != null && matchedSchedules.isNotEmpty) {
        matchedSchedules.sort((a, b) => a.time.compareTo(b.time));
        groups.add(
          ActivePrepGroup(
            situation: sit,
            schedules: matchedSchedules,
          ),
        );
      }
    }
    return groups;
  }

  void _handleScheduleSavedOrUpdated(Schedule sc) {
    final now = DateTime.now();
    final today = _dateOnly(now);
    if (sc.startsOn(today)) {
      final schedDt = sc.scheduleDateTimeForDay(today);
      final resetKey = '${sc.id}_${Schedule.dateKey(today)}_${sc.time}';
      if (!now.isBefore(schedDt)) {
        _resetExecutedKeys.add(resetKey);
        _storage.saveResetExecutedKeys(_resetExecutedKeys);
      } else {
        _resetExecutedKeys.remove(resetKey);
      }
    }
    _evaluateScheduleLifecycle();
    if (_isGoogleCalendarSynced) {
      _scheduleCalendarAutoSync();
    }
  }

  DateTime _getLatestDailyResetThreshold(DateTime now) {
    final parts = _dailyResetTime.split(':');
    final resetH = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 0) : 0;
    final resetM = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;

    final todayThreshold =
        DateTime(now.year, now.month, now.day, resetH, resetM);
    if (now.isBefore(todayThreshold)) {
      return todayThreshold.subtract(const Duration(days: 1));
    }
    return todayThreshold;
  }

  void _evaluateScheduleLifecycle() {
    if (!mounted || !_isLoaded || _storageLoadFailed) return;
    final now = DateTime.now();
    final today = _dateOnly(now);
    final todayKey = Schedule.dateKey(today);

    bool situationsModified = false;
    bool resetKeysModified = false;
    bool todosModified = false;
    final List<String> resetNoticeMessages = [];

    // 0-A. 하루 시작 시간(_dailyResetTime) 기준 상황 체크리스트 일괄 초기화
    if (_autoResetDaily) {
      final threshold = _getLatestDailyResetThreshold(now);
      final thresholdKey =
          '${Schedule.dateKey(threshold)}_${threshold.hour.toString().padLeft(2, '0')}:${threshold.minute.toString().padLeft(2, '0')}';

      if (_lastDailyResetKey == null) {
        _lastDailyResetKey = thresholdKey;
        try {
          _storage.saveLastDailyResetKey(thresholdKey);
        } catch (_) {}
      } else if (_lastDailyResetKey != thresholdKey) {
        _lastDailyResetKey = thresholdKey;
        try {
          _storage.saveLastDailyResetKey(thresholdKey);
        } catch (_) {}

        for (final sit in _situations) {
          for (final item in sit.items) {
            if (item.isChecked) {
              item.isChecked = false;
              situationsModified = true;
            }
          }
        }
      }
    }

    // 0-B. 완료된 반복 할 일이 다음 주기 날짜(하루 시작 시간 기준)에 도달했으면 다시 진행 중으로 전환
    for (final todo in _todos) {
      if (todo.checkAndReactivateIfDue(now, dailyResetTime: _dailyResetTime)) {
        todosModified = true;
      }
    }
    if (todosModified) {
      setState(() {});
      _storage.saveTodos(_todos);
      if (_isGoogleTasksSynced) {
        _scheduleTasksAutoSync();
      }
    }

    // 0-C. 완료된 반복 리프레시 태스크가 다음 주기(하루 시작 시간 기준)에 도달했으면 자동 복귀
    bool refreshTasksModified = false;
    for (final task in _refreshTasks) {
      if (task.checkAndReactivateIfDue(now, dailyResetTime: _dailyResetTime)) {
        refreshTasksModified = true;
      }
    }
    if (refreshTasksModified) {
      setState(() {});
      _storage.saveRefreshTasks(_refreshTasks);
    }

    // 1. 일정 정각 도달 시 연결된 상황 체크리스트 자동 초기화
    final situationIndex = _buildSituationIndex();
    if (_autoResetOnScheduleTime) {
      for (final sc in _schedules) {
        if (sc.isDeleted || sc.isAutoRecord) continue;
        if (!sc.startsOn(today)) continue;

        final schedDt = sc.scheduleDateTimeForDay(today);
        final resetKey = '${sc.id}_${todayKey}_${sc.time}';

        if (!now.isBefore(schedDt) && !_resetExecutedKeys.contains(resetKey)) {
          _resetExecutedKeys.add(resetKey);
          resetKeysModified = true;

          final sit = _findSituationForSchedule(sc, situationIndex);
          if (sit != null && sit.items.isNotEmpty) {
            for (final item in sit.items) {
              item.isChecked = false;
            }
            situationsModified = true;
            resetNoticeMessages.add(
              "⏰ '${sc.title}' 일정 시간(${sc.time})이 되어 '${sit.name}' 체크리스트가 초기화되었습니다.",
            );
          }
        }
      }
    }

    if (resetKeysModified) {
      _storage.saveResetExecutedKeys(_resetExecutedKeys);
    }

    if (situationsModified) {
      setState(() {});
      _storage.saveSituations(_situations);
      if (resetNoticeMessages.isNotEmpty) {
        HapticFeedback.mediumImpact();
        _messengerKey.currentState?.clearSnackBars();
        _messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(resetNoticeMessages.last),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }

    // 2. 준비시간 진입 그룹 확인, 상단 배너 표시 및 미완료 상황 자동 포커싱
    final activeGroups = _getActivePrepGroups(now, situationIndex);

    for (final group in activeGroups) {
      final sit = group.situation;
      final isIncomplete = sit.items.isNotEmpty && !sit.isAllChecked;

      for (final sc in group.schedules) {

        final focusWindowKey =
            'focus_${sit.id}_${sc.id}_${todayKey}_${sc.time}';
        if (isIncomplete && !_autoFocusedWindowKeys.contains(focusWindowKey)) {
          _autoFocusedWindowKeys.add(focusWindowKey);
          if (_selectedSituationId != sit.id) {
            setState(() {
              _selectedSituationId = sit.id;
            });
          }
        }
      }
    }

    final firstIncompleteGroup = activeGroups
        .where((g) => g.situation.items.isNotEmpty && !g.situation.isAllChecked)
        .firstOrNull;
    if (firstIncompleteGroup != null) {
      final currentSelectedSit = _situations
          .where((s) => s.id == _selectedSituationId)
          .firstOrNull;
      final isCurrentAlsoIncompleteActive = currentSelectedSit != null &&
          activeGroups.any(
            (g) =>
                g.situation.id == currentSelectedSit.id &&
                !g.situation.isAllChecked,
          );
      if (!isCurrentAlsoIncompleteActive &&
          _selectedSituationId != firstIncompleteGroup.situation.id) {
        setState(() {
          _selectedSituationId = firstIncompleteGroup.situation.id;
        });
      }
    }

    _syncHomeWidget(activeGroups);
  }


  void _syncHomeWidget(List<ActivePrepGroup> activeGroups) {
    if (activeGroups.isEmpty) {
      const emptyDigest = '{"hasActive":false}';
      if (_lastHomeWidgetDigest == emptyDigest) return;
      _lastHomeWidgetDigest = emptyDigest;
      _storage.syncHomeWidgetData(
        hasActivePrepSchedule: false,
        summaryText: '예정된 일정이 없습니다.',
        activeGroupsJson: const [],
      );
      return;
    }

    final summaryParts = activeGroups.map((g) {
      final schedNames =
          g.schedules.map((s) => '${s.title}(${s.time})').join(', ');
      return '[${g.situation.name}] $schedNames - ${g.situation.checkedCount}/${g.situation.items.length}';
    }).toList();

    final summaryText = summaryParts.join(' | ');
    final groupsJson = activeGroups.map((g) {
      return <String, dynamic>{
        'situationId': g.situation.id,
        'situationName': g.situation.name,
        'tag': g.situation.tag,
        'schedules': g.schedules
            .map(
              (s) => <String, dynamic>{
                'id': s.id,
                'title': s.title,
                'time': s.time,
                'prepTime': s.prepTimeString,
              },
            )
            .toList(),
        'items': g.situation.items
            .map(
              (item) => <String, dynamic>{
                'id': item.id,
                'name': item.name,
                'isChecked': item.isChecked,
              },
            )
            .toList(),
      };
    }).toList();

    final digest = jsonEncode({
      'hasActive': true,
      'summaryText': summaryText,
      'groups': groupsJson,
    });
    if (_lastHomeWidgetDigest == digest) return;
    _lastHomeWidgetDigest = digest;

    _storage.syncHomeWidgetData(
      hasActivePrepSchedule: true,
      summaryText: summaryText,
      activeGroupsJson: groupsJson,
    );
  }

  void _registerCompletedChecklistFromWidget(Situation situation) {
    final now = DateTime.now();
    final today = _dateOnly(now);
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final currentTimeStr = '$hh:$mm';
    final recordTitle = '${situation.name} 체크리스트 완료';

    Schedule? existingRecord;
    for (final sc in _schedules) {
      if (!sc.isDeleted &&
          sc.isAutoRecord &&
          (sc.situationName == situation.name ||
              sc.tag.trim() == situation.tag.trim()) &&
          sc.date.year == today.year &&
          sc.date.month == today.month &&
          sc.date.day == today.day) {
        existingRecord = sc;
        break;
      }
    }

    final allItemIds = situation.items.map((e) => e.id).toList();
    setState(() {
      if (existingRecord != null) {
        existingRecord.time = currentTimeStr;
        existingRecord.title = recordTitle;
        existingRecord.setAllChecklistItemsChecked(today, allItemIds, true);
        existingRecord.markUpdated();
      } else {
        _schedules.add(
          Schedule(
            id: 'record_${now.microsecondsSinceEpoch}',
            date: today,
            title: recordTitle,
            time: currentTimeStr,
            tag: situation.tag,
            situationName: situation.name,
            isAutoRecord: true,
            checkedItemIdsByDate: allItemIds.isEmpty
                ? null
                : <String, List<String>>{
                    Schedule.dateKey(today): allItemIds,
                  },
            lastEditedTime: now,
          ),
        );
      }
    });
    _storage.saveSchedules(_schedules);

    _messengerKey.currentState?.clearSnackBars();
    _messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(
          "🎉 '${situation.name}' 체크리스트 완료! 캘린더에 기록이 자동 추가되었습니다.",
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _buildHomeScreenWidgetCard(List<ActivePrepGroup> activeGroups) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: activeGroups.isNotEmpty
              ? scheme.primary.withValues(alpha: 0.5)
              : Colors.grey.withValues(alpha: 0.3),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                Icons.widgets_rounded,
                size: 16,
                color: scheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                'Bygo 홈 화면 위젯',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: scheme.primary,
                ),
              ),
              const Spacer(),
              if (activeGroups.isNotEmpty)
                const Text(
                  '준비시간 ~ 일정시간 활성',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.deepOrange,
                  ),
                ),
              const SizedBox(width: 6),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _showHomeWidgetPanel = false);
                },
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close, size: 16),
                ),
              ),
            ],
          ),
          const Divider(height: 14),
          if (activeGroups.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text(
                  '예정된 일정이 없습니다.',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 210),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: activeGroups.map((group) {
                    final sit = group.situation;
                    final schedulesText = group.schedules
                        .map(
                          (s) =>
                              '${s.title} (${s.prepTimeString ?? ""}~${s.time})',
                        )
                        .join(', ');
                    final isComplete = sit.isAllChecked;
                    final accentColor = isComplete ? Colors.green : sit.color;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                isComplete ? Icons.verified : sit.iconData,
                                size: 16,
                                color: accentColor,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${sit.name} · $schedulesText',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Text(
                                '${sit.checkedCount}/${sit.items.length}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: accentColor,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (sit.items.isEmpty)
                            const Text(
                              '등록된 체크리스트 항목이 없습니다.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: sit.items.map((item) {
                                return FilterChip(
                                  visualDensity: VisualDensity.compact,
                                  selected: item.isChecked,
                                  selectedColor:
                                      accentColor.withValues(alpha: 0.2),
                                  checkmarkColor: accentColor,
                                  label: Text(
                                    item.name,
                                    style: TextStyle(
                                      fontSize: 12,
                                      decoration: item.isChecked
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  onSelected: (val) {
                                    final wasAllChecked = sit.isAllChecked;
                                    setState(() {
                                      item.isChecked = val;
                                    });
                                    if (sit.isAllChecked) {
                                      HapticFeedback.heavyImpact();
                                    } else {
                                      HapticFeedback.lightImpact();
                                    }
                                    _storage.saveSituations(_situations);
                                    if (!wasAllChecked && sit.isAllChecked) {
                                      _registerCompletedChecklistFromWidget(
                                        sit,
                                      );
                                    }
                                    _evaluateScheduleLifecycle();
                                  },
                                );
                              }).toList(),
                            ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  ThemeData _buildTheme(Brightness brightness) => AppTheme.build(
        brightness: brightness,
        seedColorValue: _seedColorValue,
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'bygo',
      scaffoldMessengerKey: _messengerKey,
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      home: !_isLoaded
          ? const BygoSplashScreen()
          : (widget.showOnboardingOnFirstLaunch && !_onboardingCompleted)
              ? BygoOnboardingScreen(
                  onFinish: () {
                    setState(() => _onboardingCompleted = true);
                    unawaited(_storage.saveOnboardingCompleted(true));
                  },
                )
              : Builder(
              builder: (innerContext) => PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, result) {
                  if (didPop) return;
                  if (_isSearching) {
                    _closeSearch();
                    return;
                  }
                  final now = DateTime.now();
                  if (_lastBackPressedAt != null &&
                      now.difference(_lastBackPressedAt!) <
                          const Duration(seconds: 2)) {
                    SystemNavigator.pop();
                    return;
                  }
                  _lastBackPressedAt = now;
                  HapticFeedback.lightImpact();
                  _messengerKey.currentState?.clearSnackBars();
                  _messengerKey.currentState?.showSnackBar(
                    const SnackBar(
                      content: Text('뒤로 버튼을 한 번 더 누르면 종료됩니다.'),
                      behavior: SnackBarBehavior.floating,
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
                child: Scaffold(
                  resizeToAvoidBottomInset: false,
                  appBar: AppBar(
                    leading: _isSearching
                        ? IconButton(
                            key: const ValueKey('appbar_search_back_button'),
                            tooltip: '검색 닫기',
                            icon: const Icon(Icons.arrow_back),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              _closeSearch();
                            },
                          )
                        : null,
                    title: _isSearching
                        ? TextField(
                            key: const ValueKey('appbar_search_field'),
                            controller: _searchController,
                            autofocus: true,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              hintText: _searchHintForTab(_currentIndex),
                              border: InputBorder.none,
                              isDense: true,
                              hintStyle: TextStyle(
                                color: innerContext.bygoPalette.inkMuted,
                                fontSize: 15,
                              ),
                            ),
                            style: TextStyle(
                              color: innerContext.bygoPalette.inkPrimary,
                              fontSize: 15,
                            ),
                            onChanged: (val) =>
                                setState(() => _searchQuery = val),
                          )
                        : Text(
                            const [
                              '캘린더',
                              '할 일',
                              '상황 · 체크리스트',
                            ][_currentIndex],
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                            ),
                          ),
                    centerTitle: false,
                    bottom: PreferredSize(
                      preferredSize: const Size.fromHeight(1),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: innerContext.bygoPalette.hairline,
                      ),
                    ),
                    actions: _isSearching
                        ? [
                            if (_searchQuery.isNotEmpty)
                              IconButton(
                                key: const ValueKey('appbar_search_clear_button'),
                                tooltip: '검색어 지우기',
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _searchQuery = '';
                                    _searchController.clear();
                                  });
                                },
                              ),
                          ]
                        : [
                            if (_currentIndex == 0)
                              ValueListenableBuilder<bool>(
                                valueListenable:
                                    SettingsScreen.googleCalendarSyncNotifier,
                                builder: (ctx, calSynced, _) {
                                  if (!calSynced) return const SizedBox.shrink();
                                  return IconButton(
                                    key: const ValueKey(
                                      'appbar_sync_calendar_button',
                                    ),
                                    tooltip: 'Google 캘린더 동기화',
                                    onPressed: _isSyncingCalendar
                                        ? null
                                        : () =>
                                            _syncGoogleCalendar(silent: false),
                                    icon: _isSyncingCalendar
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.sync),
                                  );
                                },
                              ),
                            if (_currentIndex == 1)
                              ValueListenableBuilder<bool>(
                                valueListenable:
                                    SettingsScreen.googleTasksSyncNotifier,
                                builder: (ctx, tasksSynced, _) {
                                  if (!tasksSynced) {
                                    return const SizedBox.shrink();
                                  }
                                  return IconButton(
                                    key: const ValueKey(
                                      'appbar_sync_tasks_button',
                                    ),
                                    tooltip: 'Google 태스크 동기화',
                                    onPressed: _isSyncingTasks
                                        ? null
                                        : () => _syncGoogleTasks(silent: false),
                                    icon: _isSyncingTasks
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.sync),
                                  );
                                },
                              ),
                            IconButton(
                              key: const ValueKey('appbar_search_button'),
                              tooltip: '검색',
                              icon: const Icon(Icons.search),
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                setState(() => _isSearching = true);
                              },
                            ),
                            IconButton(
                              key: const ValueKey('appbar_settings_button'),
                              tooltip: '설정',
                              icon: const Icon(Icons.settings_outlined),
                              onPressed: () => _openSettingsPage(innerContext),
                            ),
                          ],
                  ),
                  body: Column(
                    children: [
                      if (_storageLoadFailed)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          color:
                              Theme.of(innerContext).colorScheme.errorContainer,
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 18,
                                color: Theme.of(innerContext)
                                    .colorScheme
                                    .onErrorContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '저장 데이터를 불러오지 못했습니다.',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: Theme.of(innerContext)
                                        .colorScheme
                                        .onErrorContainer,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    _loadInitialData(isStartup: false),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                ),
                                child: const Text('다시 불러오기'),
                              ),
                            ],
                          ),
                        ),
                      if (_showHomeWidgetPanel)
                        _buildHomeScreenWidgetCard(
                          _getActivePrepGroups(DateTime.now()),
                        ),
                      Expanded(
                        child: PageView(
                          controller: _pageController,
                          onPageChanged: (idx) {
                            if (_programmaticTargetPage != null &&
                                idx != _programmaticTargetPage) {
                              return;
                            }
                            if (_currentIndex != idx ||
                                _isSearching ||
                                _searchQuery.isNotEmpty) {
                              setState(() {
                                _currentIndex = idx;
                                _clearSearchFields();
                              });
                            }
                            if (idx == 1 || idx == 2) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                _evaluateScheduleLifecycle();
                              });
                            }
                          },
                          children: [
                            // 0: 캘린더 탭
                            CalendarScreen(
                              schedules: _schedules,
                              situations: _situations,
                              todos: _todos,
                              showTips: _showTips,
                              showHolidays: _showKoreanHolidays,
                              initialHeightStage: _calendarHeightStage,
                              initialSelectedTags: _calendarSelectedTags,
                              initialShowTodos: _calendarShowTodos,
                              hasInitialViewState: _hasCalendarViewState,
                              searchQuery: (_isSearching && _currentIndex == 0)
                                  ? _searchQuery
                                  : '',
                              onCloseSearch: _closeSearch,
                              onDismissTips: _dismissTips,
                              onSyncGoogleCalendar: () =>
                                  _syncGoogleCalendar(silent: false),
                              onScheduleSavedOrUpdated:
                                  _handleScheduleSavedOrUpdated,
                              onSchedulesChanged: (updated) {
                                setState(() => _schedules = List.from(updated));
                                _queueSaveSchedules();
                                _evaluateScheduleLifecycle();
                                _queueScheduleNotifSync();
                                if (_isGoogleCalendarSynced) {
                                  _scheduleCalendarAutoSync();
                                }
                              },
                              onSituationsChanged: (updated) {
                                setState(
                                    () => _situations = List.from(updated));
                                _queueSaveSituations();
                                _evaluateScheduleLifecycle();
                              },
                              onTodosChanged: (updated) {
                                setState(() => _todos = List.from(updated));
                                _queueSaveTodos();
                                _queueTodoNotifSync();
                                if (_isGoogleTasksSynced) {
                                  _scheduleTasksAutoSync();
                                }
                              },
                            ),
                            // 1: 할 일 탭
                            TodoScreen(
                              todos: _todos,
                              refreshTasks: _refreshTasks,
                              dailyResetTime: _dailyResetTime,
                              showTips: _showTips,
                              searchQuery: (_isSearching && _currentIndex == 1)
                                  ? _searchQuery
                                  : '',
                              onDismissTips: _dismissTips,
                              onSyncGoogleTasks: () =>
                                  _syncGoogleTasks(silent: false),
                              onTodosChanged: (updated) {
                                setState(() => _todos = List.from(updated));
                                _queueSaveTodos();
                                _queueTodoNotifSync();
                                if (_isGoogleTasksSynced) {
                                  _scheduleTasksAutoSync();
                                }
                              },
                              onRefreshTasksChanged: (updated) {
                                setState(
                                  () => _refreshTasks = List.from(updated),
                                );
                                _queueSaveRefreshTasks();
                              },
                            ),
                            // 2: 상황·체크리스트 탭
                            SituationScreen(
                              situations: _situations,
                              schedules: _schedules,
                              showTips: _showTips,
                              searchQuery: (_isSearching && _currentIndex == 2)
                                  ? _searchQuery
                                  : '',
                              onDismissTips: _dismissTips,
                              selectedSituationId: _selectedSituationId,
                              onSelectedSituationChanged: (id) {
                                setState(() => _selectedSituationId = id);
                              },
                              onSituationsChanged: (updated) {
                                setState(
                                    () => _situations = List.from(updated));
                                _queueSaveSituations();
                                _evaluateScheduleLifecycle();
                              },
                              onSchedulesChanged: (updated) {
                                setState(() => _schedules = List.from(updated));
                                _queueSaveSchedules();
                                _evaluateScheduleLifecycle();
                                if (_isGoogleCalendarSynced) {
                                  _scheduleCalendarAutoSync();
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  bottomNavigationBar: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: innerContext.bygoPalette.hairline,
                          width: 1,
                        ),
                      ),
                    ),
                    child: NavigationBar(
                      selectedIndex: _currentIndex,
                      onDestinationSelected: (idx) {
                        if (idx == _currentIndex) return;
                        HapticFeedback.selectionClick();
                        final distance = (idx - _currentIndex).abs();
                        setState(() {
                          _currentIndex = idx;
                          _clearSearchFields();
                        });
                        if (idx == 1 || idx == 2) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            _evaluateScheduleLifecycle();
                          });
                        }
                        if (distance > 1) {
                          _programmaticTargetPage = null;
                          _pageController.jumpToPage(idx);
                        } else {
                          _programmaticTargetPage = idx;
                          _pageController
                              .animateToPage(
                                idx,
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.easeOutCubic,
                              )
                              .whenComplete(() {
                            if (_programmaticTargetPage == idx) {
                              _programmaticTargetPage = null;
                            }
                          });
                        }
                      },
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.calendar_month_outlined),
                          selectedIcon: Icon(Icons.calendar_month),
                          label: '캘린더',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.task_alt_outlined),
                          selectedIcon: Icon(Icons.task_alt),
                          label: '할 일',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.checklist_rtl_outlined),
                          selectedIcon: Icon(Icons.checklist_rtl),
                          label: '상황',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
