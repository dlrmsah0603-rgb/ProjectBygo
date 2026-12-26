import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'app_diagnostic_logger.dart';
import 'storage_service.dart';

enum BugReportSendStatus {
  openedEmailClient,
  sharedViaSheet,
  copiedFallback,
  failed,
}

class BugReportDraft {
  final String recipient;
  final String subject;
  final String body;
  final String diagnosticJson;
  final List<String> diagnosticSummaryLines;
  final bool includeBackupData;
  final String? backupJson;
  final DateTime generatedAt;

  const BugReportDraft({
    required this.recipient,
    required this.subject,
    required this.body,
    required this.diagnosticJson,
    required this.diagnosticSummaryLines,
    required this.includeBackupData,
    required this.backupJson,
    required this.generatedAt,
  });

  String get formattedClipboardText =>
      '받는 사람: $recipient\n제목: $subject\n\n$body';
}

class BugReportSendResult {
  final BugReportSendStatus status;
  final String message;
  final List<String> attachmentPaths;

  const BugReportSendResult({
    required this.status,
    required this.message,
    this.attachmentPaths = const [],
  });
}

class BugReportService {
  static const String defaultRecipient = 'dlrmsah0603@gmail.com';
  static const String _tempSubdirName = 'bygo_bug_reports';

  final StorageService _storage;
  final Future<Map<String, dynamic>> Function() _appInfoProvider;
  final Future<Map<String, dynamic>> Function() _deviceInfoProvider;
  final Future<Directory> Function() _tempDirProvider;
  final Future<void> Function(Email email)? emailSender;
  final Future<void> Function(
    List<String> filePaths,
    String subject,
    String text,
  ) _fileSharer;
  final Future<void> Function(String text) _clipboardWriter;
  final String recipient;

  BugReportService({
    StorageService? storage,
    Future<Map<String, dynamic>> Function()? appInfoProvider,
    Future<Map<String, dynamic>> Function()? deviceInfoProvider,
    Future<Directory> Function()? tempDirProvider,
    this.emailSender,
    Future<void> Function(
      List<String> filePaths,
      String subject,
      String text,
    )? fileSharer,
    Future<void> Function(String text)? clipboardWriter,
    this.recipient = defaultRecipient,
  })  : _storage = storage ?? StorageService(),
        _appInfoProvider = appInfoProvider ?? _defaultAppInfoProvider,
        _deviceInfoProvider = deviceInfoProvider ?? _defaultDeviceInfoProvider,
        _tempDirProvider = tempDirProvider ?? getTemporaryDirectory,
        _fileSharer = fileSharer ?? _defaultFileSharer,
        _clipboardWriter = clipboardWriter ?? _defaultClipboardWriter;

  static Future<Map<String, dynamic>> _defaultAppInfoProvider() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return {
        'name': info.appName,
        'packageName': info.packageName,
        'version': info.version,
        'buildNumber': info.buildNumber,
      };
    } catch (_) {
      return {
        'name': 'Bygo',
        'packageName': 'unknown',
        'version': 'unknown',
        'buildNumber': 'unknown',
      };
    }
  }

  static Future<Map<String, dynamic>> _defaultDeviceInfoProvider() async {
    final plugin = DeviceInfoPlugin();
    try {
      if (kIsWeb) {
        final web = await plugin.webBrowserInfo;
        return {
          'platform': 'web',
          'browserName': web.browserName.name,
          'osVersion': web.platform ?? 'unknown',
          'model': web.vendor ?? 'unknown',
        };
      }
      if (Platform.isAndroid) {
        final android = await plugin.androidInfo;
        return {
          'platform': 'android',
          'manufacturer': android.manufacturer,
          'model': android.model,
          'osVersion': 'Android ${android.version.release} (SDK ${android.version.sdkInt})',
          'isPhysicalDevice': android.isPhysicalDevice,
        };
      }
      if (Platform.isIOS) {
        final ios = await plugin.iosInfo;
        return {
          'platform': 'ios',
          'manufacturer': 'Apple',
          'model': ios.utsname.machine,
          'osVersion': '${ios.systemName} ${ios.systemVersion}',
          'isPhysicalDevice': ios.isPhysicalDevice,
        };
      }
      if (Platform.isWindows) {
        final win = await plugin.windowsInfo;
        return {
          'platform': 'windows',
          'model': win.productName,
          'osVersion': '${win.majorVersion}.${win.minorVersion}.${win.buildNumber}',
        };
      }
      if (Platform.isMacOS) {
        final mac = await plugin.macOsInfo;
        return {
          'platform': 'macos',
          'manufacturer': 'Apple',
          'model': mac.model,
          'osVersion': mac.osRelease,
        };
      }
      if (Platform.isLinux) {
        final linux = await plugin.linuxInfo;
        return {
          'platform': 'linux',
          'model': linux.name,
          'osVersion': linux.prettyName,
        };
      }
    } catch (_) {}
    return {
      'platform': kIsWeb ? 'web' : Platform.operatingSystem,
      'osVersion': kIsWeb ? 'unknown' : Platform.operatingSystemVersion,
    };
  }

  static Future<void> _defaultFileSharer(
    List<String> filePaths,
    String subject,
    String text,
  ) async {
    await SharePlus.instance.share(
      ShareParams(
        files: filePaths.map((p) => XFile(p)).toList(),
        subject: subject,
        text: text,
      ),
    );
  }

  static Future<void> _defaultClipboardWriter(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
  }

  static String _formatStamp(DateTime dt) {
    return '${dt.year.toString().padLeft(4, '0')}'
        '${dt.month.toString().padLeft(2, '0')}'
        '${dt.day.toString().padLeft(2, '0')}_'
        '${dt.hour.toString().padLeft(2, '0')}'
        '${dt.minute.toString().padLeft(2, '0')}'
        '${dt.second.toString().padLeft(2, '0')}';
  }

  /// 민감 정보(이메일·토큰·일정/할 일 본문)를 제외한 진단 JSON과 메일 초안을 생성합니다.
  Future<BugReportDraft> buildDraft({
    String title = '',
    String description = '',
    bool includeBackupData = false,
    ThemeMode? themeMode,
    int? seedColorValue,
    bool? showTips,
    bool? showKoreanHolidays,
    bool? autoResetOnScheduleTime,
    bool? autoResetDaily,
    String? dailyResetTime,
    bool? scheduleNotificationsEnabled,
    bool? todoNotificationsEnabled,
    bool? isGoogleConnected,
    bool? isCalendarSyncEnabled,
    bool? isTasksSyncEnabled,
    bool? isDriveBackupEnabled,
    String? lastAuthError,
  }) async {
    final now = DateTime.now();
    final appInfo = await _appInfoProvider();
    final deviceInfo = await _deviceInfoProvider();

    final schedules = await _storage.loadSchedules();
    final situations = await _storage.loadSituations();
    final todos = await _storage.loadTodos();
    final corruptedFlags = await _storage.getCorruptedBackupFlags();
    final lastDriveBackupAt = await _storage.loadLastGoogleDriveBackupTime();

    final activeSchedules = schedules.where((s) => !s.isDeleted).length;
    final deletedSchedules = schedules.where((s) => s.isDeleted).length;
    final checklistItems =
        situations.fold<int>(0, (sum, s) => sum + s.items.length);
    final activeTodos =
        todos.where((t) => !t.isDeleted && !t.isCompleted).length;
    final completedTodos =
        todos.where((t) => !t.isDeleted && t.isCompleted).length;
    final deletedTodos = todos.where((t) => t.isDeleted).length;

    final resolvedThemeMode = themeMode ?? await _storage.loadThemeMode();
    final resolvedSeedColor = seedColorValue ?? await _storage.loadSeedColor();
    final resolvedShowTips = showTips ?? await _storage.loadShowTips();
    final resolvedShowHolidays =
        showKoreanHolidays ?? await _storage.loadShowKoreanHolidays();
    final resolvedAutoResetOnTime =
        autoResetOnScheduleTime ?? await _storage.loadAutoResetOnScheduleTime();
    final resolvedAutoResetDaily =
        autoResetDaily ?? await _storage.loadAutoResetDaily();
    final resolvedDailyResetTime =
        dailyResetTime ?? await _storage.loadDailyResetTime();

    final sanitizedLastAuthError =
        (lastAuthError != null && lastAuthError.trim().isNotEmpty)
            ? AppDiagnosticLogger.sanitize(lastAuthError.trim())
            : null;
    final recentErrors = AppDiagnosticLogger.instance.snapshot();

    final diagnosticMap = <String, dynamic>{
      'schemaVersion': 1,
      'generatedAt': now.toIso8601String(),
      'timezoneOffsetMinutes': now.timeZoneOffset.inMinutes,
      'app': appInfo,
      'device': deviceInfo,
      'settings': {
        'themeMode': resolvedThemeMode.name,
        'seedColor': '0x${resolvedSeedColor.toRadixString(16).toUpperCase()}',
        'showTips': resolvedShowTips,
        'showKoreanHolidays': resolvedShowHolidays,
        'autoResetOnScheduleTime': resolvedAutoResetOnTime,
        'autoResetDaily': resolvedAutoResetDaily,
        'dailyResetTime': resolvedDailyResetTime,
        'scheduleNotificationsEnabled': ?scheduleNotificationsEnabled,
        'todoNotificationsEnabled': ?todoNotificationsEnabled,
      },
      'dataSummary': {
        'activeSchedules': activeSchedules,
        'deletedSchedules': deletedSchedules,
        'situations': situations.length,
        'checklistItems': checklistItems,
        'activeTodos': activeTodos,
        'completedTodos': completedTodos,
        'deletedTodos': deletedTodos,
        'hasCorruptedBackups': corruptedFlags,
      },
      'googleSync': {
        'isAccountConnected': isGoogleConnected ?? false,
        'calendarSyncEnabled': isCalendarSyncEnabled ?? false,
        'tasksSyncEnabled': isTasksSyncEnabled ?? false,
        'driveBackupEnabled': isDriveBackupEnabled ?? false,
        'lastDriveBackupAt': lastDriveBackupAt?.toIso8601String(),
        'lastAuthErrorSanitized': sanitizedLastAuthError,
      },
      'recentErrors': recentErrors,
    };

    final diagnosticJson =
        const JsonEncoder.withIndent('  ').convert(diagnosticMap);

    final backupJson =
        includeBackupData ? await _storage.exportBackupJson() : null;

    final appVersion = '${appInfo['version'] ?? 'unknown'}+${appInfo['buildNumber'] ?? '0'}';
    final platformStr = '${deviceInfo['platform'] ?? 'unknown'}';
    final osVersionStr = '${deviceInfo['osVersion'] ?? 'unknown'}';
    final modelStr = [
      if (deviceInfo['manufacturer'] != null &&
          '${deviceInfo['manufacturer']}'.trim().isNotEmpty)
        '${deviceInfo['manufacturer']}',
      if (deviceInfo['model'] != null &&
          '${deviceInfo['model']}'.trim().isNotEmpty)
        '${deviceInfo['model']}',
    ].join(' ');

    final deviceLine = modelStr.isNotEmpty
        ? '$platformStr / $modelStr / $osVersionStr'
        : '$platformStr / $osVersionStr';

    final stamp = _formatStamp(now);
    final diagFileName = 'bygo_diagnostic_$stamp.json';
    final backupFileName = 'bygo_backup_$stamp.json';

    final summaryLines = <String>[
      '앱 버전: $appVersion',
      '기기/OS: $deviceLine',
      '데이터 건수: 일정 $activeSchedules건, 상황 ${situations.length}건(항목 $checklistItems개), 할 일 ${activeTodos + completedTodos}건',
      'Google 동기화: 캘린더 ${(isCalendarSyncEnabled ?? false) ? 'ON' : 'OFF'}, 태스크 ${(isTasksSyncEnabled ?? false) ? 'ON' : 'OFF'}, 드라이브 백업 ${(isDriveBackupEnabled ?? false) ? 'ON' : 'OFF'}',
      '최근 오류 로그: ${recentErrors.length}건',
    ];

    final cleanTitle = title.trim();
    final subject = cleanTitle.isEmpty
        ? '[Bygo 버그 리포트] 앱 오류 제보'
        : '[Bygo 버그 리포트] $cleanTitle';

    final cleanDesc = description.trim();
    final bodyBuffer = StringBuffer()
      ..writeln('[증상 및 재현 방법]')
      ..writeln(
        cleanDesc.isEmpty
            ? '- 발생한 문제를 간단히 적어 주세요.\n- 재현 순서가 있다면 함께 남겨 주세요.'
            : cleanDesc,
      )
      ..writeln()
      ..writeln('[앱 및 기기 정보]');
    for (final line in summaryLines) {
      bodyBuffer.writeln('- $line');
    }
    bodyBuffer
      ..writeln()
      ..writeln('[첨부 진단 파일]')
      ..writeln('- $diagFileName (이메일·인증 토큰·일정/할 일 본문 제외)');
    if (includeBackupData) {
      bodyBuffer.writeln('- $backupFileName (사용자 선택 첨부)');
    }

    return BugReportDraft(
      recipient: recipient,
      subject: subject,
      body: bodyBuffer.toString().trimRight(),
      diagnosticJson: diagnosticJson,
      diagnosticSummaryLines: summaryLines,
      includeBackupData: includeBackupData,
      backupJson: backupJson,
      generatedAt: now,
    );
  }

  /// 임시 폴더(`temp/bygo_bug_reports/`)를 정리한 뒤 첨부 JSON 파일들을 기록하고 경로 목록을 반환합니다.
  Future<List<String>> writeAttachmentFiles(BugReportDraft draft) async {
    final baseTempDir = await _tempDirProvider();
    final sep = Platform.pathSeparator;
    final cleanBase = baseTempDir.path.endsWith(sep)
        ? baseTempDir.path.substring(0, baseTempDir.path.length - 1)
        : baseTempDir.path;
    final reportDir = Directory('$cleanBase$sep$_tempSubdirName');

    if (await reportDir.exists()) {
      await for (final entity in reportDir.list()) {
        if (entity is File) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } else {
      await reportDir.create(recursive: true);
    }

    final stamp = _formatStamp(draft.generatedAt);
    final paths = <String>[];

    final diagFile = File('${reportDir.path}${sep}bygo_diagnostic_$stamp.json');
    await diagFile.writeAsString(draft.diagnosticJson, encoding: utf8, flush: true);
    paths.add(diagFile.path);

    if (draft.includeBackupData && draft.backupJson != null) {
      final backupFile = File('${reportDir.path}${sep}bygo_backup_$stamp.json');
      await backupFile.writeAsString(draft.backupJson!, encoding: utf8, flush: true);
      paths.add(backupFile.path);
    }

    return paths;
  }

  /// 진단 파일 첨부 후 메일 앱 → 시스템 공유 시트 → 클립보드 복사 순으로 전송을 시도합니다.
  Future<BugReportSendResult> sendBugReport(BugReportDraft draft) async {
    List<String> paths = const [];
    try {
      paths = await writeAttachmentFiles(draft);
    } catch (e, st) {
      AppDiagnosticLogger.instance.record('BugReport.writeFiles', e, stackTrace: st);
      return BugReportSendResult(
        status: BugReportSendStatus.failed,
        message: '진단 파일 생성에 실패했습니다. 다시 시도해 주세요.',
      );
    }

    final canTryEmailSender = emailSender != null ||
        (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

    if (canTryEmailSender) {
      try {
        final email = Email(
          recipients: [draft.recipient],
          subject: draft.subject,
          body: draft.body,
          attachmentPaths: paths,
          isHTML: false,
        );
        if (emailSender != null) {
          await emailSender!(email);
        } else {
          await FlutterEmailSender.send(email);
        }
        return BugReportSendResult(
          status: BugReportSendStatus.openedEmailClient,
          message: '메일 앱을 열었습니다. 내용을 확인한 뒤 전송해 주세요.',
          attachmentPaths: paths,
        );
      } catch (e) {
        if (e is! MissingPluginException && e is! PlatformException) {
          debugPrint('[BugReportService] emailSender fallback: $e');
        }
      }
    }

    try {
      await _fileSharer(
        paths,
        draft.subject,
        '받는 사람: ${draft.recipient}\n\n${draft.body}',
      );
      return BugReportSendResult(
        status: BugReportSendStatus.sharedViaSheet,
        message: '메일 앱을 바로 열 수 없어 공유 시트로 전환했습니다. 메일 앱을 선택해 전송해 주세요.',
        attachmentPaths: paths,
      );
    } catch (e) {
      debugPrint('[BugReportService] fileSharer fallback: $e');
    }

    try {
      await _clipboardWriter(draft.formattedClipboardText);
      final fileList = paths.join('\n');
      return BugReportSendResult(
        status: BugReportSendStatus.copiedFallback,
        message: '메일 양식을 클립보드에 복사했습니다. 진단 파일 경로:\n$fileList',
        attachmentPaths: paths,
      );
    } catch (e, st) {
      AppDiagnosticLogger.instance.record('BugReport.clipboard', e, stackTrace: st);
      return BugReportSendResult(
        status: BugReportSendStatus.failed,
        message: '버그 리포트 전송 준비에 실패했습니다.',
        attachmentPaths: paths,
      );
    }
  }
}
