import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/models/schedule_model.dart';
import 'package:projectbygo/models/todo_model.dart';
import 'package:projectbygo/screens/settings_screen.dart';
import 'package:projectbygo/services/app_diagnostic_logger.dart';
import 'package:projectbygo/services/bug_report_service.dart';
import 'package:projectbygo/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppDiagnosticLogger.instance.clear();
    tempDir = await Directory.systemTemp.createTemp('bygo_bug_report_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('AppDiagnosticLogger.sanitize', () {
    test('redacts email addresses and OAuth/Bearer tokens', () {
      const raw =
          'Error for user.test@example.com with Bearer abc.def_123 and ya29.a0AfH6SM_token and access_token=secret123';
      final sanitized = AppDiagnosticLogger.sanitize(raw);

      expect(sanitized, isNot(contains('user.test@example.com')));
      expect(sanitized, contains('[REDACTED_EMAIL]'));
      expect(sanitized, isNot(contains('abc.def_123')));
      expect(sanitized, isNot(contains('ya29.a0AfH6SM_token')));
      expect(sanitized, isNot(contains('secret123')));
      expect(sanitized, contains('[REDACTED_TOKEN]'));
    });

    test('ring buffer retains only the latest 50 entries', () {
      for (int i = 0; i < 60; i++) {
        AppDiagnosticLogger.instance.record('Test', 'error_$i');
      }
      final snap = AppDiagnosticLogger.instance.snapshot();
      expect(snap, hasLength(AppDiagnosticLogger.maxEntries));
      expect(snap.first['message'], 'error_10');
      expect(snap.last['message'], 'error_59');
    });
  });

  group('BugReportService', () {
    Future<BugReportService> createService({
      Future<void> Function(Email email)? emailSender,
      Future<void> Function(List<String>, String, String)? fileSharer,
      Future<void> Function(String)? clipboardWriter,
    }) async {
      final storage = StorageService();
      await storage.saveSchedules([
        Schedule(
          id: 's1',
          date: DateTime(2026, 12, 27),
          title: '비밀 일정 제목',
          time: '14:00',
        ),
      ]);
      await storage.saveTodos([
        TodoItem(id: 't1', title: '개인 할 일 제목'),
      ]);

      return BugReportService(
        storage: storage,
        appInfoProvider: () async => {
          'name': 'Bygo',
          'packageName': 'com.example.projectbygo',
          'version': '1.0.0',
          'buildNumber': '1',
        },
        deviceInfoProvider: () async => {
          'platform': 'android',
          'manufacturer': 'Samsung',
          'model': 'SM-S928N',
          'osVersion': 'Android 15 (SDK 35)',
        },
        tempDirProvider: () async => tempDir,
        emailSender: emailSender,
        fileSharer: fileSharer,
        clipboardWriter: clipboardWriter,
      );
    }

    test('buildDraft excludes private content and backup by default', () async {
      AppDiagnosticLogger.instance.record(
        'GoogleSync',
        'Auth failed for owner@example.com token=ya29.XYZ123',
      );
      final service = await createService();

      final draft = await service.buildDraft(
        title: '동기화 오류',
        description: '설정에서 동기화 버튼을 누르면 실패합니다.',
        includeBackupData: false,
        lastAuthError: 'owner@example.com Bearer tok12345',
      );

      expect(draft.recipient, 'dlrmsah0603@gmail.com');
      expect(draft.subject, '[Bygo 버그 리포트] 동기화 오류');
      expect(draft.backupJson, isNull);
      expect(draft.diagnosticJson, isNot(contains('비밀 일정 제목')));
      expect(draft.diagnosticJson, isNot(contains('개인 할 일 제목')));
      expect(draft.diagnosticJson, isNot(contains('owner@example.com')));
      expect(draft.diagnosticJson, isNot(contains('ya29.XYZ123')));
      expect(draft.diagnosticJson, isNot(contains('tok12345')));
      expect(draft.body, isNot(contains('비밀 일정 제목')));

      final diag = jsonDecode(draft.diagnosticJson) as Map<String, dynamic>;
      expect((diag['dataSummary'] as Map<String, dynamic>)['activeSchedules'], 1);
      expect((diag['dataSummary'] as Map<String, dynamic>)['activeTodos'], 1);

      final files = await service.writeAttachmentFiles(draft);
      expect(files, hasLength(1));
      expect(files.single, contains('bygo_diagnostic_'));
    });

    test('buildDraft with includeBackupData attaches both diagnostic and backup files', () async {
      final service = await createService();
      final draft = await service.buildDraft(includeBackupData: true);

      expect(draft.backupJson, isNotNull);
      expect(draft.backupJson, contains('비밀 일정 제목'));

      final files = await service.writeAttachmentFiles(draft);
      expect(files, hasLength(2));
      expect(files.any((p) => p.contains('bygo_diagnostic_')), isTrue);
      expect(files.any((p) => p.contains('bygo_backup_')), isTrue);
    });

    test('sendBugReport opens email client, falls back to share sheet, then clipboard', () async {
      Email? capturedEmail;
      final emailService = await createService(
        emailSender: (email) async => capturedEmail = email,
      );
      final draft = await emailService.buildDraft(title: '테스트');
      final emailResult = await emailService.sendBugReport(draft);

      expect(emailResult.status, BugReportSendStatus.openedEmailClient);
      expect(capturedEmail, isNotNull);
      expect(capturedEmail!.recipients, ['dlrmsah0603@gmail.com']);
      expect(capturedEmail!.attachmentPaths, hasLength(1));

      List<String>? sharedPaths;
      final shareService = await createService(
        emailSender: (_) async => throw PlatformException(code: 'not_available'),
        fileSharer: (paths, _, _) async => sharedPaths = paths,
      );
      final shareResult = await shareService.sendBugReport(draft);
      expect(shareResult.status, BugReportSendStatus.sharedViaSheet);
      expect(sharedPaths, hasLength(1));

      String? copiedText;
      final clipboardService = await createService(
        emailSender: (_) async => throw PlatformException(code: 'not_available'),
        fileSharer: (_, _, _) async => throw Exception('share unavailable'),
        clipboardWriter: (text) async => copiedText = text,
      );
      final clipResult = await clipboardService.sendBugReport(draft);
      expect(clipResult.status, BugReportSendStatus.copiedFallback);
      expect(copiedText, contains('dlrmsah0603@gmail.com'));
      expect(copiedText, contains('[Bygo 버그 리포트] 테스트'));
    });
  });

  group('SettingsScreen holiday toggle & bug report UI', () {
    testWidgets('toggles Korean holiday switch and opens bug report dialog', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      bool? toggledHolidayValue;
      Email? sentEmail;
      final mockService = BugReportService(
        storage: StorageService(),
        appInfoProvider: () async => {
          'name': 'Bygo',
          'packageName': 'com.example.projectbygo',
          'version': '1.0.0',
          'buildNumber': '1',
        },
        deviceInfoProvider: () async => {
          'platform': 'android',
          'model': 'Pixel 9',
          'osVersion': 'Android 15',
        },
        tempDirProvider: () async => tempDir,
        emailSender: (email) async => sentEmail = email,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsScreen(
              showKoreanHolidays: true,
              onShowTipsChanged: (_) {},
              onShowKoreanHolidaysChanged: (val) => toggledHolidayValue = val,
              bugReportService: mockService,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final holidaySwitch =
          find.byKey(const ValueKey('settings_korean_holidays_switch'));
      await tester.scrollUntilVisible(holidaySwitch, 300);
      await tester.tap(holidaySwitch);
      await tester.pumpAndSettle();
      expect(toggledHolidayValue, isFalse);

      final bugReportTile =
          find.byKey(const ValueKey('settings_bug_report_tile'));
      await tester.scrollUntilVisible(bugReportTile, 300);
      await tester.tap(bugReportTile);
      await tester.pumpAndSettle();

      expect(find.text('받는 사람: dlrmsah0603@gmail.com'), findsOneWidget);

      final backupCheckbox = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('bug_report_include_backup_checkbox')),
      );
      expect(backupCheckbox.value, isFalse);

      await tester.enterText(
        find.byKey(const ValueKey('bug_report_title_field')),
        '위젯 버튼 오류',
      );
      await tester.enterText(
        find.byKey(const ValueKey('bug_report_description_field')),
        '눌러도 반응이 없습니다.',
      );
      await tester.tap(find.byKey(const ValueKey('bug_report_send_button')));
      for (int i = 0; i < 40 && sentEmail == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();

      expect(sentEmail, isNotNull);
      expect(sentEmail!.recipients, ['dlrmsah0603@gmail.com']);
      expect(sentEmail!.subject, '[Bygo 버그 리포트] 위젯 버튼 오류');
      expect(sentEmail!.body, contains('눌러도 반응이 없습니다.'));
      expect(sentEmail!.attachmentPaths, hasLength(1));
    });
  });
}
