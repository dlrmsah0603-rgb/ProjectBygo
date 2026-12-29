import '../services/notification_service.dart';
import '../models/schedule_model.dart';
import '../models/situation_model.dart';
import '../models/todo_model.dart';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/app_diagnostic_logger.dart';
import '../services/bug_report_service.dart';
import '../services/google_sync_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bygo_onboarding_screen.dart';

class SettingsScreen extends StatefulWidget {
  final ThemeMode themeMode;
  final int seedColorValue;
  final bool? isDarkMode;
  final int? themeColorValue;
  final List<Schedule> schedules;
  final List<Situation> situations;
  final List<TodoItem> todos;

  final bool showTips;
  final bool showKoreanHolidays;
  final bool autoResetOnScheduleTime;
  final bool autoResetDaily;
  final String dailyResetTime;
  final bool showHomeWidgetPanel;

  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final ValueChanged<bool>? onDarkModeChanged;
  final ValueChanged<int>? onSeedColorChanged;
  final ValueChanged<int>? onThemeColorChanged;
  final ValueChanged<bool> onShowTipsChanged;
  final ValueChanged<bool>? onShowKoreanHolidaysChanged;
  final ValueChanged<bool>? onAutoResetChanged;
  final ValueChanged<bool>? onAutoResetDailyChanged;
  final ValueChanged<String>? onDailyResetTimeChanged;
  final ValueChanged<bool>? onShowHomeWidgetPanelChanged;

  // 구글 개별 연동 상태 및 콜백 (선택적 전달 지원)
  final bool? isGoogleCalendarSynced;
  final ValueChanged<bool>? onGoogleCalendarSyncChanged;
  final bool? isGoogleTasksSynced;
  final ValueChanged<bool>? onGoogleTasksSyncChanged;
  final String? googleConnectedEmail;

  // 0인자 파일 백업 함수와 1인자 JSON 문자열 백업 함수를 모두 수용하도록 Function? 선언
  final Function? onExportBackup;
  final Function? onImportBackup;
  final VoidCallback? onResetData;
  final VoidCallback? onClearAllData;
  final VoidCallback? onShowOnboarding;
  final BugReportService? bugReportService;

  const SettingsScreen({
    super.key,
    this.themeMode = ThemeMode.system,
    this.seedColorValue = 0xFF3F51B5,
    this.isDarkMode,
    this.themeColorValue,
    this.schedules = const [],
    this.situations = const [],
    this.todos = const [],
    this.showTips = true,
    this.showKoreanHolidays = true,
    this.autoResetOnScheduleTime = true,
    this.autoResetDaily = true,
    this.dailyResetTime = '00:00',
    this.showHomeWidgetPanel = false,
    this.onThemeModeChanged,
    this.onDarkModeChanged,
    this.onSeedColorChanged,
    this.onThemeColorChanged,
    required this.onShowTipsChanged,
    this.onShowKoreanHolidaysChanged,
    this.onAutoResetChanged,
    this.onAutoResetDailyChanged,
    this.onDailyResetTimeChanged,
    this.onShowHomeWidgetPanelChanged,
    this.isGoogleCalendarSynced,
    this.onGoogleCalendarSyncChanged,
    this.isGoogleTasksSynced,
    this.onGoogleTasksSyncChanged,
    this.googleConnectedEmail,
    this.onExportBackup,
    this.onImportBackup,
    this.onResetData,
    this.onClearAllData,
    this.onShowOnboarding,
    this.bugReportService,
  });

  // 0xFF000000 = 블랙 앤 화이트 테마 식별 코드
  static const int blackAndWhiteColorValue = 0xFF000000;

  static const String prefKeyGoogleCalSync = 'bygo_google_calendar_sync_enabled';
  static const String prefKeyGoogleTaskSync = 'bygo_google_tasks_sync_enabled';
  static const String prefKeyGoogleDriveSync = 'bygo_google_drive_sync_enabled';
  static const String prefKeyGoogleEmail = 'bygo_google_connected_email';
  static const String prefKeyDailyResetTime = 'bygo_daily_reset_time';
  static const String prefKeyAutoResetDaily = 'bygo_auto_reset_daily';

  /// 캘린더 화면과 할 일 화면에서 동기화(🔄) 버튼 표시 여부를 실시간 구독하기 위한 Notifier
  static final ValueNotifier<bool> googleCalendarSyncNotifier =
      ValueNotifier<bool>(false);
  static final ValueNotifier<bool> googleTasksSyncNotifier =
      ValueNotifier<bool>(false);
  static final ValueNotifier<bool> googleDriveSyncNotifier =
      ValueNotifier<bool>(false);
  static final ValueNotifier<String?> googleEmailNotifier =
      ValueNotifier<String?>(null);

  static bool _prefsInitialized = false;
  static Future<void>? _prefsLoadFuture;

  @visibleForTesting
  static void resetSyncPrefsCacheForTesting() {
    _prefsInitialized = false;
    _prefsLoadFuture = null;
    googleEmailNotifier.value = null;
    googleCalendarSyncNotifier.value = false;
    googleTasksSyncNotifier.value = false;
    googleDriveSyncNotifier.value = false;
  }

  static Future<void> ensureSyncPrefsLoaded({
    SharedPreferences? prefs,
    Duration timeout = const Duration(seconds: 2),
    @visibleForTesting Future<SharedPreferences> Function()? prefsProvider,
  }) {
    if (_prefsInitialized) return Future<void>.value();
    final inFlight = _prefsLoadFuture;
    if (inFlight != null) return inFlight;

    final future = _performEnsureSyncPrefsLoaded(
      prefs: prefs,
      timeout: timeout,
      prefsProvider: prefsProvider,
    );
    _prefsLoadFuture = future;
    future.whenComplete(() {
      if (identical(_prefsLoadFuture, future)) {
        _prefsLoadFuture = null;
      }
    });
    return future;
  }

  static Future<void> _performEnsureSyncPrefsLoaded({
    SharedPreferences? prefs,
    required Duration timeout,
    Future<SharedPreferences> Function()? prefsProvider,
  }) async {
    try {
      final resolvedPrefs = prefs ??
          await (prefsProvider ?? SharedPreferences.getInstance)()
              .timeout(timeout);
      final savedEmail = resolvedPrefs.getString(prefKeyGoogleEmail);
      // 과거 모의 이메일(bygo.local.sync@gmail.com)이나 이메일 없는 상태 정리
      if (savedEmail == null ||
          savedEmail.trim().isEmpty ||
          savedEmail == 'bygo.local.sync@gmail.com') {
        googleEmailNotifier.value = null;
        googleCalendarSyncNotifier.value = false;
        googleTasksSyncNotifier.value = false;
        googleDriveSyncNotifier.value = false;

        final hasEmailKey = resolvedPrefs.containsKey(prefKeyGoogleEmail);
        final hasCalTrue = resolvedPrefs.getBool(prefKeyGoogleCalSync) == true;
        final hasTaskTrue =
            resolvedPrefs.getBool(prefKeyGoogleTaskSync) == true;
        final hasDriveTrue =
            resolvedPrefs.getBool(prefKeyGoogleDriveSync) == true;

        if (hasEmailKey || hasCalTrue || hasTaskTrue || hasDriveTrue) {
          try {
            if (hasEmailKey) {
              await resolvedPrefs.remove(prefKeyGoogleEmail).timeout(timeout);
            }
            if (hasCalTrue) {
              await resolvedPrefs
                  .setBool(prefKeyGoogleCalSync, false)
                  .timeout(timeout);
            }
            if (hasTaskTrue) {
              await resolvedPrefs
                  .setBool(prefKeyGoogleTaskSync, false)
                  .timeout(timeout);
            }
            if (hasDriveTrue) {
              await resolvedPrefs
                  .setBool(prefKeyGoogleDriveSync, false)
                  .timeout(timeout);
            }
          } catch (e, st) {
            AppDiagnosticLogger.instance.record(
              'SettingsScreen.cleanupSyncPrefs',
              e,
              stackTrace: st,
            );
          }
        }
        _prefsInitialized = true;
        return;
      }
      googleEmailNotifier.value = savedEmail;
      googleCalendarSyncNotifier.value =
          resolvedPrefs.getBool(prefKeyGoogleCalSync) ?? false;
      googleTasksSyncNotifier.value =
          resolvedPrefs.getBool(prefKeyGoogleTaskSync) ?? false;
      googleDriveSyncNotifier.value =
          resolvedPrefs.getBool(prefKeyGoogleDriveSync) ?? false;
      _prefsInitialized = true;
    } catch (e, st) {
      _prefsInitialized = false;
      AppDiagnosticLogger.instance.record(
        'SettingsScreen.ensureSyncPrefsLoaded',
        e,
        stackTrace: st,
      );
    }
  }

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with AutomaticKeepAliveClientMixin<SettingsScreen> {
  @override
  bool get wantKeepAlive => true;
  // ignore: unused_field
  late bool _scheduleNotifsEnabled;
  late bool _todoNotifsEnabled;
  // ignore: unused_field
  late bool _localAutoResetDaily;
  late String _localDailyResetTime;
  bool _isAuthBusy = false;
  String _appVersionLabel = '1.0.0';

  static final List<MapEntry<String, int>> _themeColorOptions = [
    const MapEntry('블랙 앤 화이트', SettingsScreen.blackAndWhiteColorValue),
    MapEntry('인디고', Colors.indigo.toARGB32()),
    MapEntry('블루', Colors.blue.toARGB32()),
    MapEntry('그린', Colors.green.toARGB32()),
    MapEntry('오렌지', Colors.orange.toARGB32()),
    MapEntry('퍼플', Colors.purple.toARGB32()),
    MapEntry('틸', Colors.teal.toARGB32()),
    MapEntry('핑크', Colors.pink.toARGB32()),
  ];

  static final List<String> _hourOptions = List.generate(
    24,
    (h) => '${h.toString().padLeft(2, '0')}:00',
  );

  @override
  void initState() {
    super.initState();
    _scheduleNotifsEnabled = NotificationService.instance.scheduleNotificationsEnabled;
    _todoNotifsEnabled = NotificationService.instance.todoNotificationsEnabled;
    _localAutoResetDaily = widget.autoResetDaily;
    _localDailyResetTime = widget.dailyResetTime;
    _loadLocalPrefs();
    _loadAppVersion();
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.autoResetDaily != oldWidget.autoResetDaily) {
      _localAutoResetDaily = widget.autoResetDaily;
    }
    if (widget.dailyResetTime != oldWidget.dailyResetTime &&
        _hourOptions.contains(widget.dailyResetTime)) {
      _localDailyResetTime = widget.dailyResetTime;
    }
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted || info.version.isEmpty) return;
      final build = info.buildNumber.isNotEmpty ? '+${info.buildNumber}' : '';
      setState(() {
        _appVersionLabel = '${info.version}$build';
      });
    } catch (_) {}
  }

  Future<void> _loadLocalPrefs() async {
    await SettingsScreen.ensureSyncPrefsLoaded();
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedDaily = prefs.getBool(SettingsScreen.prefKeyAutoResetDaily);
      final savedTime = prefs.getString(SettingsScreen.prefKeyDailyResetTime);
      final savedScheduleNotifs =
          prefs.getBool(NotificationService.prefKeyScheduleNotifs);
      final savedTodoNotifs =
          prefs.getBool(NotificationService.prefKeyTodoNotifs);
      if (!mounted) return;
      setState(() {
        if (savedDaily != null) _localAutoResetDaily = savedDaily;
        if (savedTime != null && _hourOptions.contains(savedTime)) {
          _localDailyResetTime = savedTime;
        }
        if (savedScheduleNotifs != null) {
          _scheduleNotifsEnabled = savedScheduleNotifs;
        }
        if (savedTodoNotifs != null) {
          _todoNotifsEnabled = savedTodoNotifs;
        }
      });
    } catch (_) {}
  }

  Future<void> _handleGoogleSignIn() async {
    if (_isAuthBusy) return;
    HapticFeedback.selectionClick();

    setState(() => _isAuthBusy = true);
    try {
      final email = await GoogleSyncService.instance.signIn();
      if (email == null) {
        if (!mounted) return;
        final errorMsg =
            GoogleSyncService.instance.lastAuthError ?? '구글 로그인에 실패했습니다.';
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMsg),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(SettingsScreen.prefKeyGoogleEmail, email);
      SettingsScreen.googleEmailNotifier.value = email;

      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Google 계정($email)으로 로그인되었습니다. 원하는 연동 기능을 켜 주세요.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isAuthBusy = false);
    }
  }

  Future<void> _handleGoogleSignOut() async {
    if (_isAuthBusy) return;
    HapticFeedback.selectionClick();

    setState(() => _isAuthBusy = true);
    try {
      await GoogleSyncService.instance.signOut();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(SettingsScreen.prefKeyGoogleCalSync, false);
      await prefs.setBool(SettingsScreen.prefKeyGoogleTaskSync, false);
      await prefs.setBool(SettingsScreen.prefKeyGoogleDriveSync, false);
      await prefs.remove(SettingsScreen.prefKeyGoogleEmail);

      SettingsScreen.googleCalendarSyncNotifier.value = false;
      SettingsScreen.googleTasksSyncNotifier.value = false;
      SettingsScreen.googleDriveSyncNotifier.value = false;
      SettingsScreen.googleEmailNotifier.value = null;

      widget.onGoogleCalendarSyncChanged?.call(false);
      widget.onGoogleTasksSyncChanged?.call(false);

      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Google 계정에서 로그아웃되었습니다. (로컬 데이터 유지)'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isAuthBusy = false);
    }
  }

  Future<void> _handleCalendarSyncToggle(bool enabled) async {
    if (_isAuthBusy) return;
    HapticFeedback.selectionClick();

    setState(() => _isAuthBusy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (enabled) {
        final scopeOk = await GoogleSyncService.instance
            .ensureScope(GoogleSyncService.calendarScope);
        if (!scopeOk) {
          SettingsScreen.googleCalendarSyncNotifier.value = false;
          await prefs.setBool(SettingsScreen.prefKeyGoogleCalSync, false);
          if (!mounted) return;
          final err = GoogleSyncService.instance.lastAuthError ??
              '캘린더 접근 권한이 허용되지 않아 연동이 취소되었습니다.';
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(err),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        SettingsScreen.googleCalendarSyncNotifier.value = true;
        await prefs.setBool(SettingsScreen.prefKeyGoogleCalSync, true);
        widget.onGoogleCalendarSyncChanged?.call(true);

        if (!mounted) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Google 캘린더 연동이 활성화되었습니다.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        GoogleSyncService.instance.removeScope(GoogleSyncService.calendarScope);
        SettingsScreen.googleCalendarSyncNotifier.value = false;
        await prefs.setBool(SettingsScreen.prefKeyGoogleCalSync, false);
        widget.onGoogleCalendarSyncChanged?.call(false);

        if (!mounted) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Google 캘린더 연동이 해제되었습니다. (로컬 일정 유지)'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isAuthBusy = false);
    }
  }

  Future<void> _handleTasksSyncToggle(bool enabled) async {
    if (_isAuthBusy) return;
    HapticFeedback.selectionClick();

    setState(() => _isAuthBusy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (enabled) {
        final scopeOk = await GoogleSyncService.instance
            .ensureScope(GoogleSyncService.tasksScope);
        if (!scopeOk) {
          SettingsScreen.googleTasksSyncNotifier.value = false;
          await prefs.setBool(SettingsScreen.prefKeyGoogleTaskSync, false);
          if (!mounted) return;
          final err = GoogleSyncService.instance.lastAuthError ??
              '태스크 접근 권한이 허용되지 않아 연동이 취소되었습니다.';
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(err),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        SettingsScreen.googleTasksSyncNotifier.value = true;
        await prefs.setBool(SettingsScreen.prefKeyGoogleTaskSync, true);
        widget.onGoogleTasksSyncChanged?.call(true);

        if (!mounted) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Google 태스크 연동이 활성화되었습니다.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        GoogleSyncService.instance.removeScope(GoogleSyncService.tasksScope);
        SettingsScreen.googleTasksSyncNotifier.value = false;
        await prefs.setBool(SettingsScreen.prefKeyGoogleTaskSync, false);
        widget.onGoogleTasksSyncChanged?.call(false);

        if (!mounted) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Google 태스크 연동이 해제되었습니다. (로컬 할 일 유지)'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isAuthBusy = false);
    }
  }

  Future<void> _handleDriveBackupToggle(bool enabled) async {
    if (_isAuthBusy) return;
    HapticFeedback.selectionClick();

    setState(() => _isAuthBusy = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (enabled) {
        final scopeOk = await GoogleSyncService.instance
            .ensureScope(GoogleSyncService.driveAppDataScope);
        if (!scopeOk) {
          SettingsScreen.googleDriveSyncNotifier.value = false;
          await prefs.setBool(SettingsScreen.prefKeyGoogleDriveSync, false);
          if (!mounted) return;
          final err = GoogleSyncService.instance.lastAuthError ??
              '드라이브 앱데이터 접근 권한이 허용되지 않아 백업 활성화가 취소되었습니다.';
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(err),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        SettingsScreen.googleDriveSyncNotifier.value = true;
        await prefs.setBool(SettingsScreen.prefKeyGoogleDriveSync, true);

        if (!mounted) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Google 드라이브 자동 백업이 활성화되었습니다.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        GoogleSyncService.instance
            .removeScope(GoogleSyncService.driveAppDataScope);
        SettingsScreen.googleDriveSyncNotifier.value = false;
        await prefs.setBool(SettingsScreen.prefKeyGoogleDriveSync, false);

        if (!mounted) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Google 드라이브 자동 백업이 비활성화되었습니다.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isAuthBusy = false);
    }
  }

  Future<void> _handleManualDriveBackup() async {
    if (_isAuthBusy) return;
    HapticFeedback.selectionClick();
    setState(() => _isAuthBusy = true);

    try {
      final scopeOk = await GoogleSyncService.instance
          .ensureScope(GoogleSyncService.driveAppDataScope);
      if (!scopeOk) {
        if (!mounted) return;
        final err = GoogleSyncService.instance.lastAuthError ??
            '드라이브 접근 권한이 허용되지 않았습니다.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final backupJson = widget.onExportBackup != null
          ? await (widget.onExportBackup!() as Future<String>)
          : null;

      if (backupJson == null || backupJson.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('백업할 데이터가 없습니다.')),
        );
        return;
      }

      final fileId = await GoogleSyncService.instance.backupJsonToDrive(
        jsonContent: backupJson,
      );

      if (!mounted) return;
      if (fileId != null) {
        ScaffoldMessenger.of(context).clearSnackBars();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('🎉 Google 드라이브(앱데이터)에 안전하게 백업되었습니다.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('드라이브 백업 중 오류가 발생했습니다. 네트워크 및 권한을 확인해 주세요.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isAuthBusy = false);
    }
  }

  Future<void> _handleRestoreFromDriveDialog() async {
    if (_isAuthBusy) return;
    HapticFeedback.selectionClick();
    setState(() => _isAuthBusy = true);

    List<DriveBackupInfo> backups = [];
    try {
      final scopeOk = await GoogleSyncService.instance
          .ensureScope(GoogleSyncService.driveAppDataScope);
      if (!scopeOk) {
        if (!mounted) return;
        final err = GoogleSyncService.instance.lastAuthError ??
            '드라이브 접근 권한이 허용되지 않았습니다.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      backups = await GoogleSyncService.instance.listDriveBackups();
    } finally {
      if (mounted) setState(() => _isAuthBusy = false);
    }

    if (!mounted) return;
    if (backups.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Google 드라이브에 저장된 백업 파일이 없습니다.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.cloud_download_outlined),
            SizedBox(width: 8),
            Text('드라이브 백업 복원'),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('복원할 백업 버전을 선택해 주세요 (최대 5개 보관):'),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: backups.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final item = backups[i];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.history),
                      title: Text(item.formattedDate,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                          '${item.fileName} (${(item.sizeBytes / 1024).toStringAsFixed(1)} KB)'),
                      onTap: () async {
                        Navigator.pop(dialogCtx);
                        await _performRestoreFromDrive(item.id);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('취소'),
          ),
        ],
      ),
    );
  }

  Future<void> _performRestoreFromDrive(String fileId) async {
    setState(() => _isAuthBusy = true);
    try {
      final jsonStr = await GoogleSyncService.instance.downloadDriveBackupJson(fileId);
      if (jsonStr == null || jsonStr.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('백업 데이터를 다운로드하지 못했습니다.')),
        );
        return;
      }

      if (widget.onImportBackup != null) {
        final success = await widget.onImportBackup!(jsonStr);
        if (!mounted) return;
        if (success == true) {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('🎉 Google 드라이브 백업에서 성공적으로 복원되었습니다.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('백업 파일 형식이 올바르지 않습니다.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isAuthBusy = false);
    }
  }

  Future<String> _writeJsonToDownloads(String jsonText) async {
    final bytes = utf8.encode(jsonText);
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final fileName = 'bygo_backup_$stamp.json';

    Directory? dir;
    try {
      if (Platform.isAndroid) {
        final androidDown = Directory('/storage/emulated/0/Download');
        if (await androidDown.exists()) dir = androidDown;
      }
      dir ??= await getDownloadsDirectory();
    } catch (_) {}
    dir ??= await getApplicationDocumentsDirectory();

    final sep = Platform.pathSeparator;
    final file = File('${dir.path}$sep$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  Future<void> _handleExportBackupTap(BuildContext context) async {
    if (widget.onExportBackup == null) return;
    HapticFeedback.selectionClick();

    try {
      final result = await Function.apply(widget.onExportBackup!, const []);
      if (!context.mounted) return;

      if (result is String && result.trim().isNotEmpty) {
        final trimmed = result.trim();
        // 반환값이 JSON 문자열인 경우 다운로드 폴더에 파일로 자동 저장
        if (trimmed.startsWith('{')) {
          final savedPath = await _writeJsonToDownloads(trimmed);
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('백업 파일이 다운로드 폴더에 저장되었습니다:\n$savedPath'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('백업 파일이 저장되었습니다:\n$trimmed'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('백업 중 오류가 발생했습니다: $e'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleImportBackupTap(BuildContext context) async {
    if (widget.onImportBackup == null) return;
    HapticFeedback.selectionClick();

    try {
      bool? success;
      final fn = widget.onImportBackup!;

      // 1인자 함수(JSON 문자열을 받는 경우)를 먼저 판별해 선택적 인자([rawJson])가 0인자로 오판되지 않도록 보장
      final acceptsJsonArg = fn is Future<bool?> Function(String) ||
          fn is Future<bool> Function(String) ||
          fn is bool? Function(String) ||
          fn is bool Function(String) ||
          fn is Future<void> Function(String) ||
          fn is void Function(String);

      if (acceptsJsonArg) {
        final picked = await FilePicker.platform.pickFiles(
          dialogTitle: '복원할 Bygo 백업(.json) 파일 선택',
          type: FileType.custom,
          allowedExtensions: ['json'],
          withData: true,
        );
        if (picked == null || picked.files.isEmpty) return;

        final file = picked.files.single;
        String rawJson;
        if (file.path != null) {
          rawJson = await File(file.path!).readAsString(encoding: utf8);
        } else if (file.bytes != null) {
          rawJson = utf8.decode(file.bytes!);
        } else {
          return;
        }
        final res = await Function.apply(fn, [rawJson]);
        success = res is bool ? res : (res != null);
      } else {
        final res = await Function.apply(fn, const []);
        if (res == null && fn is! void Function()) return;
        success = res is bool ? res : true;
      }

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      if (success) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('백업 데이터를 성공적으로 불러왔습니다! 🎉'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('백업 복원이 취소되었거나 올바른 파일 형식이 아닙니다.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('복원 중 오류가 발생했습니다: $e'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _confirmResetDialog(BuildContext context) {
    final resetCallback = widget.onResetData ?? widget.onClearAllData;
    if (resetCallback == null) return;
    HapticFeedback.mediumImpact();

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('전체 데이터 초기화'),
        content: const Text(
          '저장된 모든 일정, 할 일, 외출 상황·체크리스트를 초기 기본 상태로 되돌리시겠습니까?\n(필요한 경우 먼저 데이터 백업을 진행해 주세요.)',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              resetCallback();
              ScaffoldMessenger.of(context).clearSnackBars();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('전체 데이터가 초기 상태로 초기화되었습니다.'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            child: const Text('초기화'),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionGroup({
    required BuildContext context,
    required String title,
    required List<Widget> children,
  }) {
    final palette = context.bygoPalette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: palette.inkMuted,
            ),
          ),
        ),
        Material(
          color: palette.cardSurface,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final effectiveColorValue = widget.themeColorValue ?? widget.seedColorValue;
    final palette = context.bygoPalette;

    return ValueListenableBuilder<bool>(
      valueListenable: SettingsScreen.googleCalendarSyncNotifier,
      builder: (context, notifierCalSynced, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: SettingsScreen.googleTasksSyncNotifier,
          builder: (context, notifierTaskSynced, _) {
            return ValueListenableBuilder<String?>(
              valueListenable: SettingsScreen.googleEmailNotifier,
              builder: (context, notifierEmail, _) {
                // ignore: unused_local_variable
                final calSynced =
                    widget.isGoogleCalendarSynced ?? notifierCalSynced;
                // ignore: unused_local_variable
                final taskSynced =
                    widget.isGoogleTasksSynced ?? notifierTaskSynced;
                // ignore: unused_local_variable
                final connectedEmail = widget.googleConnectedEmail ??
                    notifierEmail ??
                    GoogleSyncService.instance.connectedEmail;

                return ListView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    16,
                    20,
                    32 + MediaQuery.paddingOf(context).bottom,
                  ),
                  children: [
                    // --- 1. GOOGLE 연동 ---
                    _buildSectionGroup(
                      context: context,
                      title: 'GOOGLE 연동',
                      children: [
                        if (connectedEmail == null) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.cloud_sync_outlined,
                                  size: 20,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '캘린더 · 태스크 · 드라이브 백업',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: palette.inkPrimary,
                                    ),
                                  ),
                                ),
                                if (_isAuthBusy)
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              'Google 계정으로 로그인하면 캘린더·태스크 양방향 동기화 및 드라이브 자동 백업 기능을 사용할 수 있습니다.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: palette.inkSecondary,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                            child: SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                icon: const Icon(Icons.login_rounded, size: 18),
                                label: const Text(
                                  'Google 계정으로 로그인',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                                onPressed:
                                    _isAuthBusy ? null : _handleGoogleSignIn,
                              ),
                            ),
                          ),
                        ] else ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        connectedEmail,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: palette.inkPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '캘린더 · 태스크 · 드라이브 자동 백업',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: palette.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: palette.todoBg,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '연동됨',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: palette.todoAccent,
                                    ),
                                  ),
                                ),
                                if (_isAuthBusy) ...[
                                  const SizedBox(width: 8),
                                  const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ],
                                TextButton(
                                  onPressed:
                                      _isAuthBusy ? null : _handleGoogleSignOut,
                                  child: const Text(
                                    '로그아웃',
                                    style: TextStyle(
                                      color: Colors.redAccent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: palette.hairline),
                          SwitchListTile(
                            secondary:
                                const Icon(Icons.calendar_month_outlined),
                            title: const Text(
                              'Google 캘린더 연동',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: const Text(
                              '일정·반복(RRULE)·상황/태그 메타데이터 양방향 동기화',
                              style: TextStyle(fontSize: 11.5),
                            ),
                            value: calSynced,
                            onChanged: _isAuthBusy
                                ? null
                                : _handleCalendarSyncToggle,
                          ),
                          Divider(height: 1, color: palette.hairline),
                          SwitchListTile(
                            secondary: const Icon(Icons.task_alt_outlined),
                            title: const Text(
                              'Google 태스크 연동',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: const Text(
                              '기본 할 일 목록(@default)과 시간·세부항목 양방향 동기화',
                              style: TextStyle(fontSize: 11.5),
                            ),
                            value: taskSynced,
                            onChanged:
                                _isAuthBusy ? null : _handleTasksSyncToggle,
                          ),
                          Divider(height: 1, color: palette.hairline),
                          ValueListenableBuilder<bool>(
                            valueListenable:
                                SettingsScreen.googleDriveSyncNotifier,
                            builder: (ctx, driveSynced, _) => Column(
                              children: [
                                SwitchListTile(
                                  secondary: const Icon(
                                      Icons.add_to_drive_outlined),
                                  title: const Text(
                                    'Google 드라이브 자동 백업',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: const Text(
                                    '드라이브 숨김 앱폴더에 매일 1회 자동 백업 (최신 5개)',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
                                  value: driveSynced,
                                  onChanged: _isAuthBusy
                                      ? null
                                      : _handleDriveBackupToggle,
                                ),
                                if (driveSynced)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 4, 16, 12),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton.icon(
                                            icon: const Icon(
                                                Icons.cloud_upload_outlined,
                                                size: 18),
                                            label:
                                                const Text('지금 드라이브에 백업'),
                                            onPressed: _isAuthBusy
                                                ? null
                                                : _handleManualDriveBackup,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: OutlinedButton.icon(
                                            icon: const Icon(
                                                Icons.history_outlined,
                                                size: 18),
                                            label: const Text('드라이브에서 복원'),
                                            onPressed: _isAuthBusy
                                                ? null
                                                : _handleRestoreFromDriveDialog,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),

                    const SizedBox(height: 20),

                    // --- 2. 화면 및 테마 ---
                    _buildSectionGroup(
                      context: context,
                      title: '화면 및 테마',
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '화면 모드',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: palette.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: SegmentedButton<ThemeMode>(
                                  segments: const [
                                    ButtonSegment(
                                      value: ThemeMode.system,
                                      icon: Icon(Icons.brightness_auto, size: 16),
                                      label: Text('시스템'),
                                    ),
                                    ButtonSegment(
                                      value: ThemeMode.light,
                                      icon: Icon(Icons.light_mode, size: 16),
                                      label: Text('라이트'),
                                    ),
                                    ButtonSegment(
                                      value: ThemeMode.dark,
                                      icon: Icon(Icons.dark_mode, size: 16),
                                      label: Text('다크'),
                                    ),
                                  ],
                                  selected: {widget.themeMode},
                                  onSelectionChanged: (selection) {
                                    HapticFeedback.selectionClick();
                                    final mode = selection.first;
                                    widget.onThemeModeChanged?.call(mode);
                                    widget.onDarkModeChanged
                                        ?.call(mode == ThemeMode.dark);
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: palette.hairline),
                        Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '포인트 색상',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: palette.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: _themeColorOptions.map((entry) {
                                  final label = entry.key;
                                  final colorVal = entry.value;
                                  final isSelected =
                                      effectiveColorValue == colorVal;
                                  final isBW = colorVal ==
                                      SettingsScreen.blackAndWhiteColorValue;
                                  final scheme = Theme.of(context).colorScheme;

                                  return ChoiceChip(
                                    showCheckmark: false,
                                    side: BorderSide.none,
                                    shape: const StadiumBorder(),
                                    backgroundColor: palette.subtleSurface,
                                    selectedColor: scheme.primary,
                                    labelStyle: TextStyle(
                                      fontSize: 12,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: isSelected
                                          ? scheme.onPrimary
                                          : palette.inkSecondary,
                                    ),
                                    avatar: isBW
                                        ? Container(
                                            width: 16,
                                            height: 16,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: isSelected
                                                    ? scheme.onPrimary
                                                    : Colors.grey,
                                              ),
                                              gradient: const LinearGradient(
                                                colors: [
                                                  Colors.black,
                                                  Colors.white
                                                ],
                                                stops: [0.5, 0.5],
                                              ),
                                            ),
                                          )
                                        : isSelected
                                            ? Container(
                                                width: 16,
                                                height: 16,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: Color(colorVal),
                                                  border: Border.all(
                                                    color: scheme.onPrimary,
                                                    width: 1.5,
                                                  ),
                                                ),
                                              )
                                            : CircleAvatar(
                                                backgroundColor:
                                                    Color(colorVal),
                                                radius: 8,
                                              ),
                                    label: Text(label),
                                    selected: isSelected,
                                    onSelected: (_) {
                                      HapticFeedback.selectionClick();
                                      widget.onSeedColorChanged?.call(colorVal);
                                      widget.onThemeColorChanged
                                          ?.call(colorVal);
                                    },
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),

                    // --- 3. 캘린더 · 일반 ---
                    _buildSectionGroup(
                      context: context,
                      title: '캘린더 · 일반',
                      children: [
                        ListTile(
                          title: const Text(
                            '하루 시작 시간',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '매일 상황 체크리스트 일괄 리셋 및 반복 할 일 재활성화 기준 시각',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          trailing: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _hourOptions.contains(_localDailyResetTime)
                                  ? _localDailyResetTime
                                  : '00:00',
                              onChanged: (val) async {
                                if (val == null) return;
                                HapticFeedback.selectionClick();
                                setState(() => _localDailyResetTime = val);
                                widget.onDailyResetTimeChanged?.call(val);
                                try {
                                  final prefs =
                                      await SharedPreferences.getInstance();
                                  await prefs.setString(
                                      SettingsScreen.prefKeyDailyResetTime,
                                      val);
                                } catch (_) {}
                              },
                              items: _hourOptions
                                  .map((h) => DropdownMenuItem(
                                        value: h,
                                        child: Text(h),
                                      ))
                                  .toList(),
                            ),
                          ),
                        ),
                        Divider(height: 1, color: palette.hairline),
                        SwitchListTile(
                          title: const Text(
                            '화면 상단 사용 팁 표시',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '캘린더 및 체크리스트 화면 상단의 조작 안내 팁 표시',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          value: widget.showTips,
                          onChanged: (val) {
                            HapticFeedback.selectionClick();
                            widget.onShowTipsChanged(val);
                          },
                        ),
                        Divider(height: 1, color: palette.hairline),
                        SwitchListTile(
                          key: const ValueKey(
                              'settings_korean_holidays_switch'),
                          title: const Text(
                            '대한민국 공휴일 표시',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '법정공휴일 및 대체공휴일을 빨간색으로 표시',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          value: widget.showKoreanHolidays,
                          onChanged: (val) {
                            HapticFeedback.selectionClick();
                            widget.onShowKoreanHolidaysChanged?.call(val);
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),

                    // --- 4. 알림 ---
                    _buildSectionGroup(
                      context: context,
                      title: '알림',
                      children: [
                        SwitchListTile(
                          title: const Text(
                            '일정 준비시간 알림',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '설정된 준비시간에 맞춰 푸시 알림 수신',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          value: _scheduleNotifsEnabled,
                          onChanged: (val) async {
                            HapticFeedback.selectionClick();
                            if (val) {
                              final granted = await NotificationService.instance
                                  .requestPermissions(requestExactAlarms: true);
                              if (!granted && context.mounted) {
                                ScaffoldMessenger.of(context).clearSnackBars();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      '알림 권한이 허용되지 않았습니다. 휴대폰 설정에서 알림 권한을 확인해 주세요.',
                                    ),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            }
                            setState(() => _scheduleNotifsEnabled = val);
                            await NotificationService.instance
                                .setScheduleNotificationsEnabled(
                              val,
                              widget.schedules,
                              situations: {
                                for (var s in widget.situations) s.name: s
                              },
                            );
                          },
                        ),
                        Divider(height: 1, color: palette.hairline),
                        SwitchListTile(
                          title: const Text(
                            '할 일(Todo) 알림',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '마감 전 설정된 알림 시간에 맞춰 푸시 알림 수신',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          value: _todoNotifsEnabled,
                          onChanged: (val) async {
                            HapticFeedback.selectionClick();
                            if (val) {
                              final granted = await NotificationService.instance
                                  .requestPermissions(requestExactAlarms: true);
                              if (!granted && context.mounted) {
                                ScaffoldMessenger.of(context).clearSnackBars();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      '알림 권한이 허용되지 않았습니다. 휴대폰 설정에서 알림 권한을 확인해 주세요.',
                                    ),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            }
                            setState(() => _todoNotifsEnabled = val);
                            await NotificationService.instance
                                .setTodoNotificationsEnabled(
                              val,
                              widget.todos,
                            );
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 20),

                    // --- 5. 데이터 백업 및 관리 ---
                    _buildSectionGroup(
                      context: context,
                      title: '데이터 백업 및 관리',
                      children: [
                        if (widget.onExportBackup != null)
                          ListTile(
                            leading: Icon(
                              Icons.download_outlined,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            title: const Text(
                              '백업 파일 저장 (내보내기)',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: const Text(
                              'bygo_backup_YYYYMMDD_HHmmss.json으로 저장',
                              style: TextStyle(fontSize: 11.5),
                            ),
                            trailing: Icon(
                              Icons.chevron_right,
                              color: palette.inkMuted,
                            ),
                            onTap: () => _handleExportBackupTap(context),
                          ),
                        if (widget.onImportBackup != null) ...[
                          Divider(height: 1, color: palette.hairline),
                          ListTile(
                            leading: Icon(
                              Icons.folder_open_outlined,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            title: const Text(
                              '백업 파일 불러오기 (복원)',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: const Text(
                              '저장해 둔 .json 백업 파일을 선택하여 복구',
                              style: TextStyle(fontSize: 11.5),
                            ),
                            trailing: Icon(
                              Icons.chevron_right,
                              color: palette.inkMuted,
                            ),
                            onTap: () => _handleImportBackupTap(context),
                          ),
                        ],
                        if (widget.onResetData != null ||
                            widget.onClearAllData != null) ...[
                          Divider(height: 1, color: palette.hairline),
                          ListTile(
                            leading: const Icon(
                              Icons.restore_outlined,
                              color: Colors.redAccent,
                            ),
                            title: const Text(
                              '전체 일정·할 일·체크리스트 초기화',
                              style: TextStyle(
                                fontSize: 14,
                                color: Colors.redAccent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: const Text(
                              '초기 기본 데이터 상태로 되돌립니다.',
                              style: TextStyle(fontSize: 11.5),
                            ),
                            onTap: () => _confirmResetDialog(context),
                          ),
                        ],
                      ],
                    ),

                    const SizedBox(height: 20),

                    // --- 6. 지원 및 앱 정보 ---
                    _buildSectionGroup(
                      context: context,
                      title: '지원 및 앱 정보',
                      children: [
                        ListTile(
                          key: const ValueKey('settings_replay_onboarding_tile'),
                          leading: Icon(
                            Icons.auto_awesome_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          title: const Text(
                            '사용 가이드 (튜토리얼) 다시 보기',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '캘린더 드래그 · 리프레시 · 상황 체크리스트 안내',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          trailing: Icon(
                            Icons.chevron_right,
                            color: palette.inkMuted,
                          ),
                          onTap: () {
                            if (widget.onShowOnboarding != null) {
                              widget.onShowOnboarding!.call();
                            } else {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (routeContext) =>
                                      BygoOnboardingScreen(
                                    isReplay: true,
                                    onFinish: () =>
                                        Navigator.of(routeContext).pop(),
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                        Divider(height: 1, color: palette.hairline),
                        ListTile(
                          key: const ValueKey('settings_bug_report_tile'),
                          leading: Icon(
                            Icons.bug_report_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          title: const Text(
                            '버그 리포트 보내기',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '진단 정보 파일 자동 첨부 · 메일 양식 작성',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          trailing: Icon(
                            Icons.chevron_right,
                            color: palette.inkMuted,
                          ),
                          onTap: () => _showBugReportDialog(context),
                        ),
                        Divider(height: 1, color: palette.hairline),
                        ListTile(
                          key: const ValueKey('settings_privacy_policy_tile'),
                          leading: Icon(
                            Icons.privacy_tip_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          title: const Text(
                            '개인정보처리방침',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '로컬 저장 및 Google 계정 연동 데이터 안내',
                            style: TextStyle(fontSize: 11.5),
                          ),
                          trailing: Icon(
                            Icons.chevron_right,
                            color: palette.inkMuted,
                          ),
                          onTap: () => _showPrivacyPolicyDialog(context),
                        ),
                        Divider(height: 1, color: palette.hairline),
                        ListTile(
                          key: const ValueKey('settings_licenses_tile'),
                          leading: Icon(
                            Icons.description_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          title: const Text(
                            '오픈소스 라이선스',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: Icon(
                            Icons.chevron_right,
                            color: palette.inkMuted,
                          ),
                          onTap: () => showLicensePage(
                            context: context,
                            applicationName: 'bygo',
                            applicationVersion: _appVersionLabel,
                          ),
                        ),
                        Divider(height: 1, color: palette.hairline),
                        ListTile(
                          leading: Icon(
                            Icons.info_outline,
                            color: palette.inkMuted,
                          ),
                          title: const Text(
                            '앱 버전',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: Text(
                            'v$_appVersionLabel',
                            style: TextStyle(
                              fontSize: 13,
                              color: palette.inkMuted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _showPrivacyPolicyDialog(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.privacy_tip_outlined),
            SizedBox(width: 8),
            Text('개인정보처리방침'),
          ],
        ),
        content: const SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: SelectableText(
              '시행일: 2026년 12월 29일\n\n'
              'Bygo(이하 "앱")는 오프라인 우선(Offline-first) 방식으로 동작하며, '
              '별도의 개발자 서버에 사용자의 개인정보를 수집·저장하지 않습니다.\n\n'
              '1. 수집 및 처리하는 정보\n'
              '• 기기 내 로컬 저장 데이터: 일정, 할 일, 리프레시 태스크, 외출 체크리스트, '
              '테마 및 알림 설정은 사용자 기기 내부에만 저장됩니다.\n'
              '• Google 계정 연동(선택): 사용자가 직접 연동한 경우 Google Calendar(일정 동기화), '
              'Google Tasks(할 일 동기화), Google Drive(drive.appdata 앱 전용 백업/복원) '
              '범위에 한해 접근합니다.\n'
              '• 버그 리포트(선택): 사용자가 직접 문의 메일을 보낼 때 앱 버전·OS·기기 모델명이 '
              '본문에 포함될 수 있으며 사용자 전송 시에만 전달됩니다.\n\n'
              '2. 제3자 제공 및 Google API 정책 준수\n'
              '• 사용자 데이터를 제3자에게 판매·제공하지 않으며 광고 SDK나 추적 도구를 사용하지 않습니다.\n'
              '• Google API를 통해 수신한 정보의 사용은 제한적 사용(Limited Use) 요구사항을 포함하여 '
              'Google API Services User Data Policy를 준수합니다.\n\n'
              '3. 데이터 보관 및 삭제\n'
              '• 앱 삭제 시 로컬 데이터가 삭제되며, 앱 내 연동 해제 또는 Google 계정 설정에서 '
              '권한 철회 및 드라이브 앱 백업 데이터를 삭제할 수 있습니다.\n\n'
              '4. 문의처\n'
              '• 개발자 이메일: dlrmsah0603@gmail.com',
              style: TextStyle(fontSize: 13, height: 1.55),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }

  Future<void> _showBugReportDialog(BuildContext context) async {
    final service = widget.bugReportService ?? BugReportService();
    final messenger = ScaffoldMessenger.maybeOf(context);

    await showDialog<void>(
      context: context,
      builder: (_) => _BugReportDialog(
        service: service,
        messenger: messenger,
        buildDraft: ({
          required String title,
          required String description,
          required bool includeBackupData,
        }) {
          return service.buildDraft(
            title: title,
            description: description,
            includeBackupData: includeBackupData,
            themeMode: widget.themeMode,
            seedColorValue: widget.themeColorValue ?? widget.seedColorValue,
            showTips: widget.showTips,
            showKoreanHolidays: widget.showKoreanHolidays,
            autoResetOnScheduleTime: widget.autoResetOnScheduleTime,
            autoResetDaily: _localAutoResetDaily,
            dailyResetTime: _localDailyResetTime,
            scheduleNotificationsEnabled: _scheduleNotifsEnabled,
            todoNotificationsEnabled: _todoNotifsEnabled,
            isGoogleConnected: (SettingsScreen.googleEmailNotifier.value ?? '')
                .trim()
                .isNotEmpty,
            isCalendarSyncEnabled:
                SettingsScreen.googleCalendarSyncNotifier.value,
            isTasksSyncEnabled: SettingsScreen.googleTasksSyncNotifier.value,
            isDriveBackupEnabled: SettingsScreen.googleDriveSyncNotifier.value,
            lastAuthError: GoogleSyncService.instance.lastAuthError,
          );
        },
      ),
    );
  }
}

class _BugReportDialog extends StatefulWidget {
  final BugReportService service;
  final ScaffoldMessengerState? messenger;
  final Future<BugReportDraft> Function({
    required String title,
    required String description,
    required bool includeBackupData,
  }) buildDraft;

  const _BugReportDialog({
    required this.service,
    required this.messenger,
    required this.buildDraft,
  });

  @override
  State<_BugReportDialog> createState() => _BugReportDialogState();
}

class _BugReportDialogState extends State<_BugReportDialog> {
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  bool _includeBackupData = false;
  bool _isSending = false;
  BugReportDraft? _previewDraft;

  @override
  void initState() {
    super.initState();
    widget
        .buildDraft(
          title: '',
          description: '',
          includeBackupData: false,
        )
        .then((draft) {
      if (!mounted) return;
      setState(() => _previewDraft = draft);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.bug_report_outlined),
          SizedBox(width: 8),
          Text('버그 리포트 보내기'),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '받는 사람: ${widget.service.recipient}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('bug_report_title_field'),
                controller: _titleController,
                enabled: !_isSending,
                decoration: const InputDecoration(
                  labelText: '제목 요약 (선택)',
                  hintText: '예: 캘린더 동기화 시 오류 발생',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('bug_report_description_field'),
                controller: _descriptionController,
                enabled: !_isSending,
                maxLines: 4,
                minLines: 3,
                decoration: const InputDecoration(
                  labelText: '증상 및 재현 방법',
                  hintText: '발생한 문제와 재현 순서를 적어 주세요.',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '자동 첨부 진단 정보',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (_previewDraft == null)
                      const Text(
                        '기기 및 앱 정보를 불러오는 중...',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      )
                    else
                      ..._previewDraft!.diagnosticSummaryLines.map(
                        (line) => Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            '• $line',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      '※ 이메일·인증 토큰 등 민감 정보는 제외됩니다.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                key: const ValueKey('bug_report_include_backup_checkbox'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _includeBackupData,
                onChanged: _isSending
                    ? null
                    : (val) {
                        setState(() => _includeBackupData = val ?? false);
                      },
                title: const Text(
                  '일정·할 일·상황 백업 파일(.json) 함께 첨부',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: const Text(
                  '개인 일정과 할 일 내용이 포함됩니다. 데이터 재현이 필요할 때만 선택해 주세요.',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSending ? null : () => Navigator.pop(context),
          child: const Text('취소'),
        ),
        TextButton(
          onPressed: _isSending
              ? null
              : () async {
                  final draft = await widget.buildDraft(
                    title: _titleController.text,
                    description: _descriptionController.text,
                    includeBackupData: _includeBackupData,
                  );
                  await Clipboard.setData(
                    ClipboardData(text: draft.formattedClipboardText),
                  );
                  widget.messenger?.clearSnackBars();
                  widget.messenger?.showSnackBar(
                    const SnackBar(
                      content: Text('버그 리포트 양식을 클립보드에 복사했습니다.'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
          child: const Text('양식 복사'),
        ),
        FilledButton.icon(
          key: const ValueKey('bug_report_send_button'),
          onPressed: _isSending
              ? null
              : () async {
                  setState(() => _isSending = true);
                  final navigator = Navigator.of(context);
                  bool popped = false;
                  try {
                    final draft = await widget.buildDraft(
                      title: _titleController.text,
                      description: _descriptionController.text,
                      includeBackupData: _includeBackupData,
                    );
                    final result = await widget.service.sendBugReport(draft);
                    if (mounted &&
                        result.status != BugReportSendStatus.failed) {
                      popped = true;
                      navigator.pop();
                    }
                    widget.messenger?.clearSnackBars();
                    widget.messenger?.showSnackBar(
                      SnackBar(
                        content: Text(result.message),
                        backgroundColor:
                            result.status == BugReportSendStatus.failed
                                ? Colors.redAccent
                                : null,
                        behavior: SnackBarBehavior.floating,
                        duration: const Duration(seconds: 4),
                      ),
                    );
                  } finally {
                    if (!popped && mounted) {
                      setState(() => _isSending = false);
                    }
                  }
                },
          icon: _isSending
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.mail_outline, size: 18),
          label: const Text('메일 앱으로 보내기'),
        ),
      ],
    );
  }
}