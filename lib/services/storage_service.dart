import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/refresh_task_model.dart';
import '../models/schedule_model.dart';
import '../models/situation_model.dart';
import '../models/todo_model.dart';

class StorageLoadResult<T> {
  final List<T> items;
  final bool hasError;
  final int skippedItemCount;
  final String? errorMessage;
  final String? rawBackupKey;

  const StorageLoadResult({
    required this.items,
    this.hasError = false,
    this.skippedItemCount = 0,
    this.errorMessage,
    this.rawBackupKey,
  });

  bool get rawBackupSaved => rawBackupKey != null;
}

class StartupThemePrefs {
  final ThemeMode themeMode;
  final int seedColorValue;
  final bool timedOutOrFailed;

  const StartupThemePrefs({
    required this.themeMode,
    required this.seedColorValue,
    this.timedOutOrFailed = false,
  });
}

class StartupDataSnapshot {
  final SharedPreferences? prefs;
  final StorageLoadResult<Schedule> schedulesResult;
  final StorageLoadResult<Situation> situationsResult;
  final StorageLoadResult<TodoItem> todosResult;
  final StorageLoadResult<RefreshTask> refreshTasksResult;
  final ThemeMode themeMode;
  final int seedColorValue;
  final bool showTips;
  final bool showKoreanHolidays;
  final bool autoResetOnScheduleTime;
  final Set<String> resetExecutedKeys;
  final bool autoResetDaily;
  final String dailyResetTime;
  final String? lastDailyResetKey;
  final bool onboardingCompleted;
  final String? calendarHeightStage;
  final List<String> calendarSelectedTags;
  final bool calendarShowTodos;
  final bool storageUnavailable;

  const StartupDataSnapshot({
    required this.prefs,
    required this.schedulesResult,
    required this.situationsResult,
    required this.todosResult,
    this.refreshTasksResult = const StorageLoadResult<RefreshTask>(items: []),
    required this.themeMode,
    required this.seedColorValue,
    required this.showTips,
    required this.showKoreanHolidays,
    required this.autoResetOnScheduleTime,
    required this.resetExecutedKeys,
    required this.autoResetDaily,
    required this.dailyResetTime,
    required this.lastDailyResetKey,
    this.onboardingCompleted = true,
    this.calendarHeightStage,
    this.calendarSelectedTags = const <String>[],
    this.calendarShowTodos = true,
    this.storageUnavailable = false,
  });
}

class StorageService {
  final Future<SharedPreferences> Function() _prefsProvider;
  final Future<bool> Function(
    SharedPreferences prefs,
    String key,
    String value,
  )? _writeString;

  StorageService({
    Future<SharedPreferences> Function()? prefsProvider,
    @visibleForTesting
    Future<bool> Function(SharedPreferences prefs, String key, String value)?
        writeStringOverride,
  })  : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance,
        _writeString = writeStringOverride;

  Future<bool> _setString(SharedPreferences prefs, String key, String value) {
    if (_writeString != null) {
      return _writeString(prefs, key, value);
    }
    return prefs.setString(key, value);
  }

  Future<String?> _backupCorruptedRaw(
    SharedPreferences prefs,
    String key,
    String raw,
  ) async {
    final backupKey = '${key}_corrupted_backup';
    final timestampKey = '${key}_corrupted_at';
    try {
      final rawSaved = await _setString(prefs, backupKey, raw)
          .timeout(const Duration(seconds: 2));
      if (!rawSaved) {
        debugPrint(
          '[StorageService] Failed to backup corrupted raw data for $key (setString returned false).',
        );
        return null;
      }
      final tsSaved = await _setString(
        prefs,
        timestampKey,
        DateTime.now().toIso8601String(),
      ).timeout(const Duration(seconds: 2));
      if (!tsSaved) {
        debugPrint(
          '[StorageService] Failed to save corrupted backup timestamp for $key (setString returned false).',
        );
        return null;
      }
      return backupKey;
    } catch (e) {
      debugPrint('[StorageService] Failed to backup corrupted data for $key: $e');
      return null;
    }
  }

  String _formatCorruptedMessage({
    required String label,
    required String? backupKey,
    int? skippedCount,
    bool invalidStructure = false,
  }) {
    final backupSuffix =
        backupKey != null ? '원본을 백업했습니다.' : '원본 백업에 실패했습니다.';
    if (skippedCount != null) {
      return backupKey != null
          ? '$label $skippedCount건을 불러오지 못해 $backupSuffix'
          : '$label $skippedCount건을 불러오지 못했으며 $backupSuffix';
    }
    if (invalidStructure) {
      return backupKey != null
          ? '$label 데이터 구조가 올바르지 않아 $backupSuffix'
          : '$label 데이터 구조가 올바르지 않으며 $backupSuffix';
    }
    return backupKey != null
        ? '$label 데이터 형식이 손상되어 $backupSuffix'
        : '$label 데이터 형식이 손상되었으나 $backupSuffix';
  }

  Future<void> _restoreSnapshot(
    SharedPreferences prefs,
    Map<String, Object?> snapshot,
  ) async {
    for (final entry in snapshot.entries) {
      final key = entry.key;
      final value = entry.value;
      try {
        if (value == null) {
          await prefs.remove(key);
        } else if (value is String) {
          await prefs.setString(key, value);
        } else if (value is int) {
          await prefs.setInt(key, value);
        } else if (value is double) {
          await prefs.setDouble(key, value);
        } else if (value is bool) {
          await prefs.setBool(key, value);
        } else if (value is List<String>) {
          await prefs.setStringList(key, value);
        }
      } catch (e) {
        debugPrint('[StorageService] Rollback failed for $key: $e');
      }
    }
  }

  static const String _keySchedules = 'schedules';
  static const String _keySituations = 'situations';
  static const String _keyTodos = 'todos';
  static const String _keyThemeMode = 'theme_mode';
  static const String _keySeedColor = 'seed_color';
  static const String _keyShowTips = 'show_tips';
  static const String _keyAutoResetOnTime = 'auto_reset_on_schedule_time';
  static const String _keyResetExecutedKeys = 'bygo_reset_executed_keys';

  // 일일 기준 시각(기본 00:00) 상황 체크리스트 일괄 리셋 관련 키
  static const String _keyAutoResetDaily = 'bygo_auto_reset_daily';
  static const String _keyDailyResetTime = 'bygo_daily_reset_time';
  static const String _keyLastDailyResetKey = 'bygo_last_daily_reset_key';

  static const String _keyWidgetPayload = 'bygo_home_widget_payload';
  static const String _keyWidgetDisplayText = 'bygo_home_widget_text';

  static const String _keyCalendarHeightStage = 'bygo_calendar_height_stage';
  static const String _keyCalendarSelectedTags = 'bygo_calendar_selected_tags';
  static const String _keyCalendarShowTodos = 'bygo_calendar_show_todos';
  static const String _keyShowKoreanHolidays = 'bygo_show_korean_holidays';
  static const String _keyRefreshTasks = 'bygo_refresh_tasks';
  static const String _keyOnboardingCompleted = 'bygo_onboarding_completed';

  static const MethodChannel _widgetChannel =
      MethodChannel('com.bygo.app/widget');

  // --- 0. 앱 시작 부트스트랩 / 단일 prefs 안전 로딩 ---
  static ThemeMode _readThemeModeFromPrefs(SharedPreferences prefs) {
    try {
      final modeStr = prefs.getString(_keyThemeMode);
      switch (modeStr) {
        case 'light':
          return ThemeMode.light;
        case 'dark':
          return ThemeMode.dark;
        default:
          return ThemeMode.system;
      }
    } catch (_) {
      return ThemeMode.system;
    }
  }

  static int _readSeedColorFromPrefs(SharedPreferences prefs) {
    try {
      return prefs.getInt(_keySeedColor) ?? Colors.indigo.toARGB32();
    } catch (_) {
      return Colors.indigo.toARGB32();
    }
  }

  StartupDataSnapshot _unavailableStartupSnapshot() {
    return StartupDataSnapshot(
      prefs: null,
      schedulesResult: const StorageLoadResult<Schedule>(
        items: [],
        hasError: true,
        errorMessage: '저장소를 불러오지 못했습니다.',
      ),
      situationsResult: StorageLoadResult<Situation>(
        items: _defaultSituations(),
        hasError: true,
        errorMessage: '저장소를 불러오지 못했습니다.',
      ),
      todosResult: const StorageLoadResult<TodoItem>(
        items: [],
        hasError: true,
        errorMessage: '저장소를 불러오지 못했습니다.',
      ),
      refreshTasksResult: const StorageLoadResult<RefreshTask>(
        items: [],
        hasError: true,
        errorMessage: '저장소를 불러오지 못했습니다.',
      ),
      themeMode: ThemeMode.system,
      seedColorValue: Colors.indigo.toARGB32(),
      showTips: true,
      showKoreanHolidays: true,
      autoResetOnScheduleTime: true,
      resetExecutedKeys: <String>{},
      autoResetDaily: true,
      dailyResetTime: '00:00',
      lastDailyResetKey: null,
      storageUnavailable: true,
    );
  }

  Future<StartupThemePrefs> loadStartupThemePrefs({
    Duration timeout = const Duration(milliseconds: 500),
  }) async {
    try {
      final prefs = await _prefsProvider().timeout(timeout);
      return StartupThemePrefs(
        themeMode: _readThemeModeFromPrefs(prefs),
        seedColorValue: _readSeedColorFromPrefs(prefs),
      );
    } catch (e) {
      debugPrint('[StorageService] loadStartupThemePrefs fallback: $e');
      return StartupThemePrefs(
        themeMode: ThemeMode.system,
        seedColorValue: Colors.indigo.toARGB32(),
        timedOutOrFailed: true,
      );
    }
  }

  Future<SharedPreferences?> _obtainPrefsWithRetry({
    required Duration timeout,
    int maxAttempts = 2,
    Duration retryDelay = const Duration(milliseconds: 150),
  }) async {
    final stopwatch = Stopwatch()..start();
    final effectiveAttempts = maxAttempts < 1 ? 1 : maxAttempts;
    for (int attempt = 1; attempt <= effectiveAttempts; attempt++) {
      final remaining = timeout - stopwatch.elapsed;
      if (remaining <= Duration.zero) {
        return null;
      }
      try {
        return await _prefsProvider().timeout(remaining);
      } on TimeoutException catch (e) {
        debugPrint('[StorageService] _obtainPrefsWithRetry timeout: $e');
        return null;
      } catch (e) {
        debugPrint(
          '[StorageService] _obtainPrefsWithRetry attempt $attempt/$effectiveAttempts error: $e',
        );
        if (attempt >= effectiveAttempts) {
          return null;
        }
        final delayRemaining = timeout - stopwatch.elapsed;
        if (delayRemaining <= Duration.zero) {
          return null;
        }
        final sleep = retryDelay < delayRemaining ? retryDelay : delayRemaining;
        await Future<void>.delayed(sleep);
      }
    }
    return null;
  }

  Future<StartupDataSnapshot> loadStartupData({
    Duration timeout = const Duration(seconds: 4),
    int maxAttempts = 2,
    Duration retryDelay = const Duration(milliseconds: 150),
  }) async {
    try {
      final prefs = await _obtainPrefsWithRetry(
        timeout: timeout,
        maxAttempts: maxAttempts,
        retryDelay: retryDelay,
      );
      if (prefs == null) {
        return _unavailableStartupSnapshot();
      }

      final schedulesResult = await _loadSchedulesFromPrefs(prefs);
      final situationsResult = await _loadSituationsFromPrefs(prefs);
      final todosResult = await _loadTodosFromPrefs(prefs);
      final refreshTasksResult = await _loadRefreshTasksFromPrefs(prefs);

      bool showTips = true;
      bool showKoreanHolidays = true;
      bool autoResetOnScheduleTime = true;
      Set<String> resetExecutedKeys = <String>{};
      bool autoResetDaily = true;
      String dailyResetTime = '00:00';
      String? lastDailyResetKey;
      bool onboardingCompleted = false;
      String? calendarHeightStage;
      List<String> calendarSelectedTags = const <String>[];
      bool calendarShowTodos = true;

      try {
        showTips = prefs.getBool(_keyShowTips) ?? true;
      } catch (_) {}
      try {
        showKoreanHolidays = prefs.getBool(_keyShowKoreanHolidays) ?? true;
      } catch (_) {}
      try {
        autoResetOnScheduleTime = prefs.getBool(_keyAutoResetOnTime) ?? true;
      } catch (_) {}
      try {
        final list = prefs.getStringList(_keyResetExecutedKeys);
        if (list != null) resetExecutedKeys = list.toSet();
      } catch (_) {}
      try {
        autoResetDaily = prefs.getBool(_keyAutoResetDaily) ?? true;
      } catch (_) {}
      try {
        final saved = prefs.getString(_keyDailyResetTime);
        if (saved != null && saved.contains(':')) {
          dailyResetTime = saved;
        }
      } catch (_) {}
      try {
        lastDailyResetKey = prefs.getString(_keyLastDailyResetKey);
      } catch (_) {}
      try {
        onboardingCompleted = prefs.getBool(_keyOnboardingCompleted) ?? false;
      } catch (_) {}
      try {
        calendarHeightStage = prefs.getString(_keyCalendarHeightStage);
      } catch (_) {}
      try {
        calendarSelectedTags =
            prefs.getStringList(_keyCalendarSelectedTags) ?? const <String>[];
      } catch (_) {}
      try {
        calendarShowTodos = prefs.getBool(_keyCalendarShowTodos) ?? true;
      } catch (_) {}

      return StartupDataSnapshot(
        prefs: prefs,
        schedulesResult: schedulesResult,
        situationsResult: situationsResult,
        todosResult: todosResult,
        refreshTasksResult: refreshTasksResult,
        themeMode: _readThemeModeFromPrefs(prefs),
        seedColorValue: _readSeedColorFromPrefs(prefs),
        showTips: showTips,
        showKoreanHolidays: showKoreanHolidays,
        autoResetOnScheduleTime: autoResetOnScheduleTime,
        resetExecutedKeys: resetExecutedKeys,
        autoResetDaily: autoResetDaily,
        dailyResetTime: dailyResetTime,
        lastDailyResetKey: lastDailyResetKey,
        onboardingCompleted: onboardingCompleted,
        calendarHeightStage: calendarHeightStage,
        calendarSelectedTags: calendarSelectedTags,
        calendarShowTodos: calendarShowTodos,
        storageUnavailable: false,
      );
    } catch (e) {
      debugPrint('[StorageService] loadStartupData unexpected error: $e');
      return _unavailableStartupSnapshot();
    }
  }

  // --- 1. 일정(Schedules) 저장 및 불러오기 ---
  Future<StorageLoadResult<Schedule>> _loadSchedulesFromPrefs(
    SharedPreferences prefs,
  ) async {
    try {
      final raw = prefs.getString(_keySchedules);
      if (raw == null || raw.isEmpty) {
        return const StorageLoadResult<Schedule>(items: []);
      }

      final dynamic decoded;
      try {
        decoded = jsonDecode(raw);
      } catch (e) {
        final backupKey = await _backupCorruptedRaw(prefs, _keySchedules, raw);
        debugPrint('[StorageService] loadSchedules JSON decode error: $e');
        return StorageLoadResult<Schedule>(
          items: const [],
          hasError: true,
          errorMessage: _formatCorruptedMessage(
            label: '일정',
            backupKey: backupKey,
          ),
          rawBackupKey: backupKey,
        );
      }

      if (decoded is! List) {
        final backupKey = await _backupCorruptedRaw(prefs, _keySchedules, raw);
        debugPrint('[StorageService] loadSchedules expected List, got ${decoded.runtimeType}');
        return StorageLoadResult<Schedule>(
          items: const [],
          hasError: true,
          errorMessage: _formatCorruptedMessage(
            label: '일정',
            backupKey: backupKey,
            invalidStructure: true,
          ),
          rawBackupKey: backupKey,
        );
      }

      final items = <Schedule>[];
      int skipped = 0;
      for (final item in decoded) {
        try {
          if (item is! Map) {
            throw const FormatException('Schedule item is not a Map');
          }
          items.add(Schedule.fromJson(Map<String, dynamic>.from(item)));
        } catch (e) {
          skipped++;
          debugPrint('[StorageService] Skipped corrupted schedule item: $e');
        }
      }

      if (skipped > 0) {
        final backupKey = await _backupCorruptedRaw(prefs, _keySchedules, raw);
        return StorageLoadResult<Schedule>(
          items: items,
          hasError: true,
          skippedItemCount: skipped,
          errorMessage: _formatCorruptedMessage(
            label: '일정',
            backupKey: backupKey,
            skippedCount: skipped,
          ),
          rawBackupKey: backupKey,
        );
      }

      return StorageLoadResult<Schedule>(items: items);
    } catch (e) {
      debugPrint('[StorageService] loadSchedules unexpected error: $e');
      return const StorageLoadResult<Schedule>(
        items: [],
        hasError: true,
        errorMessage: '일정 데이터를 불러오는 중 오류가 발생했습니다.',
      );
    }
  }

  Future<StorageLoadResult<Schedule>> loadSchedulesWithStatus() async {
    try {
      final prefs = await _prefsProvider();
      return await _loadSchedulesFromPrefs(prefs);
    } catch (e) {
      debugPrint('[StorageService] loadSchedules unexpected error: $e');
      return const StorageLoadResult<Schedule>(
        items: [],
        hasError: true,
        errorMessage: '일정 데이터를 불러오는 중 오류가 발생했습니다.',
      );
    }
  }

  Future<List<Schedule>> loadSchedules() async {
    return (await loadSchedulesWithStatus()).items;
  }

  Future<bool> saveSchedules(List<Schedule> schedules) async {
    try {
      final prefs = await _prefsProvider();
      final encoded = jsonEncode(schedules.map((s) => s.toJson()).toList());
      return await _setString(prefs, _keySchedules, encoded);
    } catch (e) {
      debugPrint('[StorageService] saveSchedules error: $e');
      return false;
    }
  }

  // --- 2. 외출 상황 및 체크리스트(Situations) 저장 및 불러오기 ---
  Future<StorageLoadResult<Situation>> _loadSituationsFromPrefs(
    SharedPreferences prefs,
  ) async {
    try {
      final raw = prefs.getString(_keySituations);
      if (raw == null || raw.isEmpty) {
        return StorageLoadResult<Situation>(items: _defaultSituations());
      }

      final dynamic decoded;
      try {
        decoded = jsonDecode(raw);
      } catch (e) {
        final backupKey = await _backupCorruptedRaw(prefs, _keySituations, raw);
        debugPrint('[StorageService] loadSituations JSON decode error: $e');
        return StorageLoadResult<Situation>(
          items: _defaultSituations(),
          hasError: true,
          errorMessage: _formatCorruptedMessage(
            label: '상황',
            backupKey: backupKey,
          ),
          rawBackupKey: backupKey,
        );
      }

      if (decoded is! List) {
        final backupKey = await _backupCorruptedRaw(prefs, _keySituations, raw);
        debugPrint('[StorageService] loadSituations expected List, got ${decoded.runtimeType}');
        return StorageLoadResult<Situation>(
          items: _defaultSituations(),
          hasError: true,
          errorMessage: _formatCorruptedMessage(
            label: '상황',
            backupKey: backupKey,
            invalidStructure: true,
          ),
          rawBackupKey: backupKey,
        );
      }

      final items = <Situation>[];
      int skipped = 0;
      for (final item in decoded) {
        try {
          if (item is! Map) {
            throw const FormatException('Situation item is not a Map');
          }
          items.add(Situation.fromJson(Map<String, dynamic>.from(item)));
        } catch (e) {
          skipped++;
          debugPrint('[StorageService] Skipped corrupted situation item: $e');
        }
      }

      if (skipped > 0) {
        final backupKey = await _backupCorruptedRaw(prefs, _keySituations, raw);
        return StorageLoadResult<Situation>(
          items: items.isNotEmpty ? items : _defaultSituations(),
          hasError: true,
          skippedItemCount: skipped,
          errorMessage: _formatCorruptedMessage(
            label: '상황',
            backupKey: backupKey,
            skippedCount: skipped,
          ),
          rawBackupKey: backupKey,
        );
      }

      return StorageLoadResult<Situation>(
        items: items.isNotEmpty ? items : _defaultSituations(),
      );
    } catch (e) {
      debugPrint('[StorageService] loadSituations unexpected error: $e');
      return StorageLoadResult<Situation>(
        items: _defaultSituations(),
        hasError: true,
        errorMessage: '상황 데이터를 불러오는 중 오류가 발생했습니다.',
      );
    }
  }

  Future<StorageLoadResult<Situation>> loadSituationsWithStatus() async {
    try {
      final prefs = await _prefsProvider();
      return await _loadSituationsFromPrefs(prefs);
    } catch (e) {
      debugPrint('[StorageService] loadSituations unexpected error: $e');
      return StorageLoadResult<Situation>(
        items: _defaultSituations(),
        hasError: true,
        errorMessage: '상황 데이터를 불러오는 중 오류가 발생했습니다.',
      );
    }
  }

  Future<List<Situation>> loadSituations() async {
    return (await loadSituationsWithStatus()).items;
  }

  Future<bool> saveSituations(List<Situation> situations) async {
    try {
      final prefs = await _prefsProvider();
      final encoded = jsonEncode(situations.map((s) => s.toJson()).toList());
      return await _setString(prefs, _keySituations, encoded);
    } catch (e) {
      debugPrint('[StorageService] saveSituations error: $e');
      return false;
    }
  }

  List<Situation> _defaultSituations() {
    return [
      Situation(
        id: 'default_work',
        name: '출근',
        iconCodePoint: Icons.work.codePoint,
        colorValue: Colors.blue.toARGB32(),
        items: [
          ChecklistItem(id: 'w1', name: '사원증 / 카드키'),
          ChecklistItem(id: 'w2', name: '지갑'),
          ChecklistItem(id: 'w3', name: '스마트폰 / 충전기'),
          ChecklistItem(id: 'w4', name: '무선 이어폰'),
        ],
      ),
      Situation(
        id: 'default_gym',
        name: '운동',
        iconCodePoint: Icons.fitness_center.codePoint,
        colorValue: Colors.orange.toARGB32(),
        items: [
          ChecklistItem(id: 'g1', name: '운동복'),
          ChecklistItem(id: 'g2', name: '운동화'),
          ChecklistItem(id: 'g3', name: '물통 (텀블러)'),
          ChecklistItem(id: 'g4', name: '수건'),
        ],
      ),
    ];
  }

  // --- 3. 할 일(Todos) 저장 및 불러오기 ---
  Future<StorageLoadResult<TodoItem>> _loadTodosFromPrefs(
    SharedPreferences prefs,
  ) async {
    try {
      final raw = prefs.getString(_keyTodos);
      if (raw == null || raw.isEmpty) {
        return const StorageLoadResult<TodoItem>(items: []);
      }

      final dynamic decoded;
      try {
        decoded = jsonDecode(raw);
      } catch (e) {
        final backupKey = await _backupCorruptedRaw(prefs, _keyTodos, raw);
        debugPrint('[StorageService] loadTodos JSON decode error: $e');
        return StorageLoadResult<TodoItem>(
          items: const [],
          hasError: true,
          errorMessage: _formatCorruptedMessage(
            label: '할 일',
            backupKey: backupKey,
          ),
          rawBackupKey: backupKey,
        );
      }

      if (decoded is! List) {
        final backupKey = await _backupCorruptedRaw(prefs, _keyTodos, raw);
        debugPrint('[StorageService] loadTodos expected List, got ${decoded.runtimeType}');
        return StorageLoadResult<TodoItem>(
          items: const [],
          hasError: true,
          errorMessage: _formatCorruptedMessage(
            label: '할 일',
            backupKey: backupKey,
            invalidStructure: true,
          ),
          rawBackupKey: backupKey,
        );
      }

      final items = <TodoItem>[];
      int skipped = 0;
      for (final item in decoded) {
        try {
          if (item is! Map) {
            throw const FormatException('TodoItem is not a Map');
          }
          items.add(TodoItem.fromJson(Map<String, dynamic>.from(item)));
        } catch (e) {
          skipped++;
          debugPrint('[StorageService] Skipped corrupted todo item: $e');
        }
      }

      if (skipped > 0) {
        final backupKey = await _backupCorruptedRaw(prefs, _keyTodos, raw);
        return StorageLoadResult<TodoItem>(
          items: items,
          hasError: true,
          skippedItemCount: skipped,
          errorMessage: _formatCorruptedMessage(
            label: '할 일',
            backupKey: backupKey,
            skippedCount: skipped,
          ),
          rawBackupKey: backupKey,
        );
      }

      return StorageLoadResult<TodoItem>(items: items);
    } catch (e) {
      debugPrint('[StorageService] loadTodos unexpected error: $e');
      return const StorageLoadResult<TodoItem>(
        items: [],
        hasError: true,
        errorMessage: '할 일 데이터를 불러오는 중 오류가 발생했습니다.',
      );
    }
  }

  Future<StorageLoadResult<TodoItem>> loadTodosWithStatus() async {
    try {
      final prefs = await _prefsProvider();
      return await _loadTodosFromPrefs(prefs);
    } catch (e) {
      debugPrint('[StorageService] loadTodos unexpected error: $e');
      return const StorageLoadResult<TodoItem>(
        items: [],
        hasError: true,
        errorMessage: '할 일 데이터를 불러오는 중 오류가 발생했습니다.',
      );
    }
  }

  Future<List<TodoItem>> loadTodos() async {
    return (await loadTodosWithStatus()).items;
  }

  Future<bool> saveTodos(List<TodoItem> todos) async {
    try {
      final prefs = await _prefsProvider();
      final encoded = jsonEncode(todos.map((t) => t.toJson()).toList());
      return await _setString(prefs, _keyTodos, encoded);
    } catch (e) {
      debugPrint('[StorageService] saveTodos error: $e');
      return false;
    }
  }

  // --- 3-B. 리프레시 태스크(RefreshTasks) 저장 및 불러오기 ---
  Future<StorageLoadResult<RefreshTask>> _loadRefreshTasksFromPrefs(
    SharedPreferences prefs,
  ) async {
    try {
      final raw = prefs.getString(_keyRefreshTasks);
      if (raw == null || raw.isEmpty) {
        return const StorageLoadResult<RefreshTask>(items: []);
      }

      final dynamic decoded;
      try {
        decoded = jsonDecode(raw);
      } catch (e) {
        final backupKey =
            await _backupCorruptedRaw(prefs, _keyRefreshTasks, raw);
        debugPrint('[StorageService] loadRefreshTasks JSON decode error: $e');
        return StorageLoadResult<RefreshTask>(
          items: const [],
          hasError: true,
          errorMessage: _formatCorruptedMessage(
            label: '리프레시 태스크',
            backupKey: backupKey,
          ),
          rawBackupKey: backupKey,
        );
      }

      if (decoded is! List) {
        final backupKey =
            await _backupCorruptedRaw(prefs, _keyRefreshTasks, raw);
        debugPrint(
          '[StorageService] loadRefreshTasks expected List, got ${decoded.runtimeType}',
        );
        return StorageLoadResult<RefreshTask>(
          items: const [],
          hasError: true,
          errorMessage: _formatCorruptedMessage(
            label: '리프레시 태스크',
            backupKey: backupKey,
            invalidStructure: true,
          ),
          rawBackupKey: backupKey,
        );
      }

      final items = <RefreshTask>[];
      int skipped = 0;
      for (final item in decoded) {
        try {
          if (item is! Map) {
            throw const FormatException('RefreshTask is not a Map');
          }
          items.add(RefreshTask.fromJson(Map<String, dynamic>.from(item)));
        } catch (e) {
          skipped++;
          debugPrint('[StorageService] Skipped corrupted refresh task: $e');
        }
      }

      if (skipped > 0) {
        final backupKey =
            await _backupCorruptedRaw(prefs, _keyRefreshTasks, raw);
        return StorageLoadResult<RefreshTask>(
          items: items,
          hasError: true,
          skippedItemCount: skipped,
          errorMessage: _formatCorruptedMessage(
            label: '리프레시 태스크',
            backupKey: backupKey,
            skippedCount: skipped,
          ),
          rawBackupKey: backupKey,
        );
      }

      return StorageLoadResult<RefreshTask>(items: items);
    } catch (e) {
      debugPrint('[StorageService] loadRefreshTasks unexpected error: $e');
      return const StorageLoadResult<RefreshTask>(
        items: [],
        hasError: true,
        errorMessage: '리프레시 태스크 데이터를 불러오는 중 오류가 발생했습니다.',
      );
    }
  }

  Future<StorageLoadResult<RefreshTask>> loadRefreshTasksWithStatus() async {
    try {
      final prefs = await _prefsProvider();
      return await _loadRefreshTasksFromPrefs(prefs);
    } catch (e) {
      debugPrint('[StorageService] loadRefreshTasks unexpected error: $e');
      return const StorageLoadResult<RefreshTask>(
        items: [],
        hasError: true,
        errorMessage: '리프레시 태스크 데이터를 불러오는 중 오류가 발생했습니다.',
      );
    }
  }

  Future<List<RefreshTask>> loadRefreshTasks() async {
    return (await loadRefreshTasksWithStatus()).items;
  }

  Future<bool> saveRefreshTasks(List<RefreshTask> tasks) async {
    try {
      final prefs = await _prefsProvider();
      final encoded = jsonEncode(tasks.map((t) => t.toJson()).toList());
      return await _setString(prefs, _keyRefreshTasks, encoded);
    } catch (e) {
      debugPrint('[StorageService] saveRefreshTasks error: $e');
      return false;
    }
  }

  // --- 4. 테마 모드(ThemeMode) 설정 ---
  Future<ThemeMode> loadThemeMode() async {
    try {
      final prefs = await _prefsProvider();
      final modeStr = prefs.getString(_keyThemeMode);
      switch (modeStr) {
        case 'light':
          return ThemeMode.light;
        case 'dark':
          return ThemeMode.dark;
        default:
          return ThemeMode.system;
      }
    } catch (_) {
      return ThemeMode.system;
    }
  }

  Future<bool> saveThemeMode(ThemeMode mode) async {
    try {
      final prefs = await _prefsProvider();
      String modeStr = 'system';
      if (mode == ThemeMode.light) modeStr = 'light';
      if (mode == ThemeMode.dark) modeStr = 'dark';
      return await _setString(prefs, _keyThemeMode, modeStr);
    } catch (e) {
      debugPrint('[StorageService] saveThemeMode error: $e');
      return false;
    }
  }

  // --- 5. 테마 대표 색상(Seed Color) 설정 ---
  Future<int> loadSeedColor() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getInt(_keySeedColor) ?? Colors.indigo.toARGB32();
    } catch (_) {
      return Colors.indigo.toARGB32();
    }
  }

  Future<bool> saveSeedColor(int colorValue) async {
    try {
      final prefs = await _prefsProvider();
      return await prefs.setInt(_keySeedColor, colorValue);
    } catch (e) {
      debugPrint('[StorageService] saveSeedColor error: $e');
      return false;
    }
  }

  // --- 6. 사용 팁 표시 여부 설정 ---
  Future<bool> loadShowTips() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getBool(_keyShowTips) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> saveShowTips(bool show) async {
    try {
      final prefs = await _prefsProvider();
      return await prefs.setBool(_keyShowTips, show);
    } catch (e) {
      debugPrint('[StorageService] saveShowTips error: $e');
      return false;
    }
  }

  Future<bool> loadOnboardingCompleted() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getBool(_keyOnboardingCompleted) ?? false;
    } catch (_) {
      return true;
    }
  }

  Future<bool> saveOnboardingCompleted(bool completed) async {
    try {
      final prefs = await _prefsProvider();
      return await prefs.setBool(_keyOnboardingCompleted, completed);
    } catch (e) {
      debugPrint('[StorageService] saveOnboardingCompleted error: $e');
      return false;
    }
  }

  // --- 7. 일정 시간 정각 체크리스트 자동 초기화 설정 및 이력 ---
  Future<bool> loadAutoResetOnScheduleTime() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getBool(_keyAutoResetOnTime) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> saveAutoResetOnScheduleTime(bool enabled) async {
    try {
      final prefs = await _prefsProvider();
      return await prefs.setBool(_keyAutoResetOnTime, enabled);
    } catch (e) {
      debugPrint('[StorageService] saveAutoResetOnScheduleTime error: $e');
      return false;
    }
  }

  Future<Set<String>> loadResetExecutedKeys() async {
    try {
      final prefs = await _prefsProvider();
      final list = prefs.getStringList(_keyResetExecutedKeys);
      if (list != null) return list.toSet();
    } catch (_) {}
    return <String>{};
  }

  Future<bool> saveResetExecutedKeys(Set<String> keys) async {
    try {
      final prefs = await _prefsProvider();
      final list = keys.toList();
      final trimmed =
          list.length > 300 ? list.sublist(list.length - 300) : list;
      return await prefs.setStringList(_keyResetExecutedKeys, trimmed);
    } catch (e) {
      debugPrint('[StorageService] saveResetExecutedKeys error: $e');
      return false;
    }
  }

  // --- 8. 일일 기준 시각(자정 등) 상황 체크리스트 일괄 리셋 설정 및 이력 ---
  Future<bool> loadAutoResetDaily() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getBool(_keyAutoResetDaily) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> saveAutoResetDaily(bool enabled) async {
    try {
      final prefs = await _prefsProvider();
      return await prefs.setBool(_keyAutoResetDaily, enabled);
    } catch (e) {
      debugPrint('[StorageService] saveAutoResetDaily error: $e');
      return false;
    }
  }

  Future<String> loadDailyResetTime() async {
    try {
      final prefs = await _prefsProvider();
      final saved = prefs.getString(_keyDailyResetTime);
      if (saved != null && saved.contains(':')) {
        return saved;
      }
    } catch (_) {}
    return '00:00';
  }

  Future<bool> saveDailyResetTime(String timeStr) async {
    try {
      final prefs = await _prefsProvider();
      return await _setString(prefs, _keyDailyResetTime, timeStr);
    } catch (e) {
      debugPrint('[StorageService] saveDailyResetTime error: $e');
      return false;
    }
  }

  Future<String?> loadLastDailyResetKey() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getString(_keyLastDailyResetKey);
    } catch (_) {
      return null;
    }
  }

  Future<bool> saveLastDailyResetKey(String resetKey) async {
    try {
      final prefs = await _prefsProvider();
      return await _setString(prefs, _keyLastDailyResetKey, resetKey);
    } catch (e) {
      debugPrint('[StorageService] saveLastDailyResetKey error: $e');
      return false;
    }
  }

  // --- 9. 홈 화면 위젯 상태 동기화 ---
  Future<void> syncHomeWidgetData({
    required bool hasActivePrepSchedule,
    required String summaryText,
    required List<Map<String, dynamic>> activeGroupsJson,
  }) async {
    try {
      final prefs = await _prefsProvider();
      final payload = jsonEncode({
        'hasActive': hasActivePrepSchedule,
        'emptyMessage': '예정된 일정이 없습니다.',
        'summaryText': summaryText,
        'groups': activeGroupsJson,
        'updatedAt': DateTime.now().toIso8601String(),
      });
      await _setString(prefs, _keyWidgetPayload, payload);
      await _setString(
        prefs,
        _keyWidgetDisplayText,
        hasActivePrepSchedule ? summaryText : '예정된 일정이 없습니다.',
      );

      try {
        await _widgetChannel.invokeMethod('updateHomeWidget', {
          'payload': payload,
        });
      } on MissingPluginException catch (_) {
      } on PlatformException catch (_) {}
    } catch (_) {}
  }

  // --- 10. 백업(JSON 파일 저장) 및 불러오기(JSON 파일 선택 복원) ---
  Future<Map<String, dynamic>> _buildBackupDataMap() async {
    final schedules = await loadSchedules();
    final situations = await loadSituations();
    final todos = await loadTodos();
    final refreshTasks = await loadRefreshTasks();
    final themeMode = await loadThemeMode();
    final seedColor = await loadSeedColor();
    final showTips = await loadShowTips();
    final autoReset = await loadAutoResetOnScheduleTime();
    final autoResetDaily = await loadAutoResetDaily();
    final dailyResetTime = await loadDailyResetTime();
    final showKoreanHolidays = await loadShowKoreanHolidays();

    return {
      'version': 3,
      'exportedAt': DateTime.now().toIso8601String(),
      'schedules': schedules.map((s) => s.toJson()).toList(),
      'situations': situations.map((s) => s.toJson()).toList(),
      'todos': todos.map((t) => t.toJson()).toList(),
      'refreshTasks': refreshTasks.map((r) => r.toJson()).toList(),
      'themeMode': themeMode == ThemeMode.light
          ? 'light'
          : (themeMode == ThemeMode.dark ? 'dark' : 'system'),
      'seedColor': seedColor,
      'showTips': showTips,
      'showKoreanHolidays': showKoreanHolidays,
      'autoResetOnScheduleTime': autoReset,
      'autoResetDaily': autoResetDaily,
      'dailyResetTime': dailyResetTime,
    };
  }

  Future<String> exportBackupJson() async {
    final backupData = await _buildBackupDataMap();
    return const JsonEncoder.withIndent('  ').convert(backupData);
  }

  /// 기기의 기본 다운로드 폴더를 찾아 백업 JSON 파일을 즉시 저장하고 저장된 파일 경로를 반환
  Future<String> exportBackupToDownloadFolder() async {
    final jsonString = await exportBackupJson();
    final bytes = utf8.encode(jsonString);

    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final fileName = 'bygo_backup_$stamp.json';

    Directory? targetDir;

    if (Platform.isAndroid) {
      final androidDownload = Directory('/storage/emulated/0/Download');
      if (await androidDownload.exists()) {
        targetDir = androidDownload;
      }
    }

    if (targetDir == null) {
      try {
        targetDir = await getDownloadsDirectory();
      } catch (_) {}
    }

    targetDir ??= await getApplicationDocumentsDirectory();

    final sep = Platform.pathSeparator;
    final cleanDirPath = targetDir.path.endsWith(sep)
        ? targetDir.path.substring(0, targetDir.path.length - 1)
        : targetDir.path;
    final fullPath = '$cleanDirPath$sep$fileName';

    try {
      final file = File(fullPath);
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      // Android 11+ Scoped Storage 권한 제약 등으로 직접 쓰기 실패 시 시스템 저장 다이얼로그로 폴백
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: '백업 파일 저장',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: Uint8List.fromList(bytes),
      );
      if (savedPath == null) {
        throw Exception('백업 파일 저장이 취소되었습니다.');
      }
      if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        final f = File(savedPath);
        await f.writeAsBytes(bytes, flush: true);
      }
      return savedPath;
    }
  }

  /// 파일 탐색기(FilePicker)에서 백업 JSON 파일을 선택하여 데이터 복원
  /// 반환값: true(성공), false(데이터 형식 오류), null(사용자가 파일 선택 취소)
  Future<bool?> importBackupFromFilePicker() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: '복원할 Bygo 백업 JSON 파일 선택',
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );

    if (result == null || result.files.isEmpty) {
      return null; // 사용자가 취소함
    }

    final picked = result.files.single;
    String rawJson;

    if (picked.path != null) {
      final file = File(picked.path!);
      rawJson = await file.readAsString(encoding: utf8);
    } else if (picked.bytes != null) {
      rawJson = utf8.decode(picked.bytes!);
    } else {
      return false;
    }

    return await importBackupJson(rawJson);
  }

  Future<bool> importBackupJson(String rawJson) async {
    try {
      final decoded = jsonDecode(rawJson.trim());
      if (decoded is! Map<String, dynamic>) return false;

      if ((decoded.containsKey('schedules') &&
              decoded['schedules'] != null &&
              decoded['schedules'] is! List) ||
          (decoded.containsKey('situations') &&
              decoded['situations'] != null &&
              decoded['situations'] is! List) ||
          (decoded.containsKey('todos') &&
              decoded['todos'] != null &&
              decoded['todos'] is! List) ||
          (decoded.containsKey('refreshTasks') &&
              decoded['refreshTasks'] != null &&
              decoded['refreshTasks'] is! List)) {
        return false;
      }

      final hasSchedules = decoded['schedules'] is List;
      final hasSituations = decoded['situations'] is List;
      final hasTodos = decoded['todos'] is List;
      final hasRefreshTasks = decoded['refreshTasks'] is List;
      if (!hasSchedules && !hasSituations && !hasTodos && !hasRefreshTasks) {
        return false;
      }

      // 1단계: 모든 섹션을 임시 모델로 먼저 완전히 파싱/검증 (부분 덮어쓰기 방지)
      List<Schedule>? parsedSchedules;
      if (hasSchedules) {
        parsedSchedules = (decoded['schedules'] as List).map((e) {
          if (e is! Map) {
            throw const FormatException('Schedule entry must be a Map');
          }
          return Schedule.fromJson(Map<String, dynamic>.from(e));
        }).toList();
      }

      List<Situation>? parsedSituations;
      if (hasSituations) {
        parsedSituations = (decoded['situations'] as List).map((e) {
          if (e is! Map) {
            throw const FormatException('Situation entry must be a Map');
          }
          return Situation.fromJson(Map<String, dynamic>.from(e));
        }).toList();
      }

      List<TodoItem>? parsedTodos;
      if (hasTodos) {
        parsedTodos = (decoded['todos'] as List).map((e) {
          if (e is! Map) {
            throw const FormatException('TodoItem entry must be a Map');
          }
          return TodoItem.fromJson(Map<String, dynamic>.from(e));
        }).toList();
      }

      List<RefreshTask>? parsedRefreshTasks;
      if (hasRefreshTasks) {
        parsedRefreshTasks = (decoded['refreshTasks'] as List).map((e) {
          if (e is! Map) {
            throw const FormatException('RefreshTask entry must be a Map');
          }
          return RefreshTask.fromJson(Map<String, dynamic>.from(e));
        }).toList();
      }

      ThemeMode? parsedThemeMode;
      if (decoded['themeMode'] is String) {
        final modeStr = decoded['themeMode'] as String;
        parsedThemeMode = modeStr == 'light'
            ? ThemeMode.light
            : (modeStr == 'dark' ? ThemeMode.dark : ThemeMode.system);
      }

      final int? parsedSeedColor = decoded['seedColor'] is num
          ? (decoded['seedColor'] as num).toInt()
          : null;
      final bool? parsedShowTips =
          decoded['showTips'] is bool ? decoded['showTips'] as bool : null;
      final bool? parsedShowKoreanHolidays =
          decoded['showKoreanHolidays'] is bool
              ? decoded['showKoreanHolidays'] as bool
              : null;
      final bool? parsedAutoReset = decoded['autoResetOnScheduleTime'] is bool
          ? decoded['autoResetOnScheduleTime'] as bool
          : null;
      final bool? parsedAutoResetDaily = decoded['autoResetDaily'] is bool
          ? decoded['autoResetDaily'] as bool
          : null;
      final String? parsedDailyResetTime =
          (decoded['dailyResetTime'] is String &&
                  (decoded['dailyResetTime'] as String).contains(':'))
              ? decoded['dailyResetTime'] as String
              : null;

      // 2단계: 쓰기 대상 키의 기존 값 스냅샷 확보
      final prefs = await _prefsProvider();
      final snapshot = <String, Object?>{
        if (parsedSchedules != null) _keySchedules: prefs.get(_keySchedules),
        if (parsedSituations != null)
          _keySituations: prefs.get(_keySituations),
        if (parsedTodos != null) _keyTodos: prefs.get(_keyTodos),
        if (parsedRefreshTasks != null)
          _keyRefreshTasks: prefs.get(_keyRefreshTasks),
        if (parsedThemeMode != null) _keyThemeMode: prefs.get(_keyThemeMode),
        if (parsedSeedColor != null) _keySeedColor: prefs.get(_keySeedColor),
        if (parsedShowTips != null) _keyShowTips: prefs.get(_keyShowTips),
        if (parsedShowKoreanHolidays != null)
          _keyShowKoreanHolidays: prefs.get(_keyShowKoreanHolidays),
        if (parsedAutoReset != null)
          _keyAutoResetOnTime: prefs.get(_keyAutoResetOnTime),
        if (parsedAutoResetDaily != null)
          _keyAutoResetDaily: prefs.get(_keyAutoResetDaily),
        if (parsedDailyResetTime != null)
          _keyDailyResetTime: prefs.get(_keyDailyResetTime),
      };

      // 3단계: 저장 수행 및 실패 시 즉시 롤백
      bool allSaved = true;
      try {
        if (parsedSchedules != null) {
          allSaved = allSaved && await saveSchedules(parsedSchedules);
        }
        if (allSaved && parsedSituations != null) {
          allSaved = allSaved && await saveSituations(parsedSituations);
        }
        if (allSaved && parsedTodos != null) {
          allSaved = allSaved && await saveTodos(parsedTodos);
        }
        if (allSaved && parsedRefreshTasks != null) {
          allSaved = allSaved && await saveRefreshTasks(parsedRefreshTasks);
        }
        if (allSaved && parsedThemeMode != null) {
          allSaved = allSaved && await saveThemeMode(parsedThemeMode);
        }
        if (allSaved && parsedSeedColor != null) {
          allSaved = allSaved && await saveSeedColor(parsedSeedColor);
        }
        if (allSaved && parsedShowTips != null) {
          allSaved = allSaved && await saveShowTips(parsedShowTips);
        }
        if (allSaved && parsedShowKoreanHolidays != null) {
          allSaved = allSaved &&
              await saveShowKoreanHolidays(parsedShowKoreanHolidays);
        }
        if (allSaved && parsedAutoReset != null) {
          allSaved =
              allSaved && await saveAutoResetOnScheduleTime(parsedAutoReset);
        }
        if (allSaved && parsedAutoResetDaily != null) {
          allSaved =
              allSaved && await saveAutoResetDaily(parsedAutoResetDaily);
        }
        if (allSaved && parsedDailyResetTime != null) {
          allSaved =
              allSaved && await saveDailyResetTime(parsedDailyResetTime);
        }
      } catch (e) {
        debugPrint('[StorageService] importBackupJson write error: $e');
        allSaved = false;
      }

      if (!allSaved) {
        await _restoreSnapshot(prefs, snapshot);
        return false;
      }

      return true;
    } catch (e) {
      debugPrint('[StorageService] importBackupJson error: $e');
      return false;
    }
  }

  // --- 11. 전체 데이터 초기화 ---
  Future<void> resetAllData() async {
    try {
      final prefs = await _prefsProvider();
      await prefs.remove(_keySchedules);
      await prefs.remove(_keySituations);
      await prefs.remove(_keyTodos);
      await prefs.remove(_keyRefreshTasks);
      await prefs.remove(_keyResetExecutedKeys);
      await prefs.remove(_keyLastDailyResetKey);
    } catch (e) {
      debugPrint('[StorageService] resetAllData error: $e');
    }
  }

  // --- 12. 구글 드라이브 주기적 백업 지원 ---
  static const String keyGoogleDriveBackupEnabled = 'bygo_google_drive_backup_enabled';
  static const String keyLastGoogleDriveBackupTime = 'bygo_last_google_drive_backup_time';

  Future<bool> loadGoogleDriveBackupEnabled() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getBool(keyGoogleDriveBackupEnabled) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> saveGoogleDriveBackupEnabled(bool enabled) async {
    try {
      final prefs = await _prefsProvider();
      return await prefs.setBool(keyGoogleDriveBackupEnabled, enabled);
    } catch (e) {
      debugPrint('[StorageService] saveGoogleDriveBackupEnabled error: $e');
      return false;
    }
  }

  Future<DateTime?> loadLastGoogleDriveBackupTime() async {
    try {
      final prefs = await _prefsProvider();
      final str = prefs.getString(keyLastGoogleDriveBackupTime);
      return str != null ? DateTime.tryParse(str) : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> saveLastGoogleDriveBackupTime(DateTime time) async {
    try {
      final prefs = await _prefsProvider();
      return await _setString(
        prefs,
        keyLastGoogleDriveBackupTime,
        time.toIso8601String(),
      );
    } catch (e) {
      debugPrint('[StorageService] saveLastGoogleDriveBackupTime error: $e');
      return false;
    }
  }

  /// 전체 데이터를 백업용 JSON 문자열로 빌드
  Future<String> buildBackupJsonString() async {
    final data = await _buildBackupDataMap();
    return jsonEncode(data);
  }

  // --- 13. 캘린더 뷰 상태(높이 단계 및 필터) 영구 저장 ---
  Future<String?> loadCalendarHeightStage() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getString(_keyCalendarHeightStage);
    } catch (_) {
      return null;
    }
  }

  Future<bool> saveCalendarHeightStage(String stage) async {
    try {
      final prefs = await _prefsProvider();
      return await _setString(prefs, _keyCalendarHeightStage, stage);
    } catch (e) {
      debugPrint('[StorageService] saveCalendarHeightStage error: $e');
      return false;
    }
  }

  Future<List<String>> loadCalendarSelectedTags() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getStringList(_keyCalendarSelectedTags) ?? <String>[];
    } catch (_) {
      return <String>[];
    }
  }

  Future<bool> saveCalendarSelectedTags(List<String> tags) async {
    try {
      final prefs = await _prefsProvider();
      return await prefs.setStringList(_keyCalendarSelectedTags, tags);
    } catch (e) {
      debugPrint('[StorageService] saveCalendarSelectedTags error: $e');
      return false;
    }
  }

  Future<bool> loadCalendarShowTodos() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getBool(_keyCalendarShowTodos) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> saveCalendarShowTodos(bool show) async {
    try {
      final prefs = await _prefsProvider();
      return await prefs.setBool(_keyCalendarShowTodos, show);
    } catch (e) {
      debugPrint('[StorageService] saveCalendarShowTodos error: $e');
      return false;
    }
  }

  // --- 14. 대한민국 공휴일 표시 설정 ---
  Future<bool> loadShowKoreanHolidays() async {
    try {
      final prefs = await _prefsProvider();
      return prefs.getBool(_keyShowKoreanHolidays) ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> saveShowKoreanHolidays(bool show) async {
    try {
      final prefs = await _prefsProvider();
      return await prefs.setBool(_keyShowKoreanHolidays, show);
    } catch (e) {
      debugPrint('[StorageService] saveShowKoreanHolidays error: $e');
      return false;
    }
  }

  // --- 15. 손상 데이터 백업 존재 여부 진단 플래그 (원본 내용 미노출) ---
  Future<Map<String, bool>> getCorruptedBackupFlags() async {
    try {
      final prefs = await _prefsProvider();
      return {
        'schedules': prefs.containsKey('${_keySchedules}_corrupted_backup'),
        'situations': prefs.containsKey('${_keySituations}_corrupted_backup'),
        'todos': prefs.containsKey('${_keyTodos}_corrupted_backup'),
        'refreshTasks':
            prefs.containsKey('${_keyRefreshTasks}_corrupted_backup'),
      };
    } catch (_) {
      return const {
        'schedules': false,
        'situations': false,
        'todos': false,
        'refreshTasks': false,
      };
    }
  }
}
