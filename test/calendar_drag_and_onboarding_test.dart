import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/main.dart';
import 'package:projectbygo/screens/calendar_screen.dart';
import 'package:projectbygo/screens/settings_screen.dart';
import 'package:projectbygo/services/storage_service.dart';
import 'package:projectbygo/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SettingsScreen.resetSyncPrefsCacheForTesting();
  });

  testWidgets('캘린더 날짜 헤더를 가볍게 위아래로 드래그하면 2주·한달·확장 단계가 전환된다',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final targetDate = DateTime(2026, 12, 29);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(
          brightness: Brightness.light,
          seedColorValue: 0xFF3F51B5,
          blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
        ),
        home: CalendarScreen(
          schedules: const [],
          situations: const [],
          todos: const [],
          initialFocusedDay: targetDate,
          showTips: false,
          onSchedulesChanged: (_) {},
          onSituationsChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dateHeaderFinder = find.text('12월 29일 (화)');
    expect(dateHeaderFinder, findsOneWidget);

    // 한달 -> 위로 가볍게 드래그(-60px) -> 2주
    await tester.drag(dateHeaderFinder, const Offset(0, -60));
    await tester.pumpAndSettle();
    var prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('bygo_calendar_height_stage'), 'twoWeeks');

    // 2주 -> 아래로 가볍게 드래그(+60px) -> 한달
    await tester.drag(dateHeaderFinder, const Offset(0, 60));
    await tester.pumpAndSettle();
    prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('bygo_calendar_height_stage'), 'month');

    // 한달 -> 아래로 가볍게 드래그(+60px) -> 확장
    await tester.drag(dateHeaderFinder, const Offset(0, 60));
    await tester.pumpAndSettle();
    prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('bygo_calendar_height_stage'), 'expanded');
  });

  testWidgets('첫 실행 시 4단계 스와이프 온보딩이 표시되고 완료 후 저장된다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      BygoApp(
        storageService: StorageService(),
        initNotificationsOverride: () async => false,
        showOnboardingOnFirstLaunch: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 · 캘린더'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('2 · 할 일 & 리프레시'), findsOneWidget);
    expect(find.textContaining('5~30분 안에 가볍게 끝내는 틈새 할 일'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('3 · 상황 체크리스트'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding_next_button')));
    await tester.pumpAndSettle();
    expect(find.text('4 · 오프라인 우선'), findsOneWidget);
    expect(find.text('bygo 시작하기'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('onboarding_next_button')));
    await tester.pumpAndSettle();

    // 온보딩 종료 후 메인 캘린더 진입 및 완료 상태 영구 저장 확인
    expect(find.text('4 · 오프라인 우선'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('bygo_onboarding_completed'), isTrue);
  });

  testWidgets('설정 화면에서 사용 가이드(튜토리얼) 다시 보기를 열 수 있다', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(
          brightness: Brightness.light,
          seedColorValue: 0xFF3F51B5,
          blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
        ),
        home: Scaffold(
          body: SettingsScreen(
            onShowTipsChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tile = find.byKey(const ValueKey('settings_replay_onboarding_tile'));
    await tester.scrollUntilVisible(tile, 300);
    await tester.pumpAndSettle();
    expect(tile, findsOneWidget);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('1 · 캘린더'), findsOneWidget);
    expect(find.text('닫기'), findsOneWidget);
  });
}
