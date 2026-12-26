import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectbygo/screens/calendar_screen.dart';
import 'package:projectbygo/screens/settings_screen.dart';
import 'package:projectbygo/screens/situation_screen.dart';
import 'package:projectbygo/screens/todo_screen.dart';
import 'package:projectbygo/theme/app_theme.dart';
import 'package:projectbygo/widgets/bygo_splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppTheme editorial palettes', () {
    test('builds light, dark, and black-and-white themes with BygoPalette extension', () {
      final light = AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: Colors.indigo.toARGB32(),
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );
      expect(light.scaffoldBackgroundColor, const Color(0xFFFFFFFF));
      expect(light.extension<BygoPalette>(), BygoPalette.light);
      expect(light.floatingActionButtonTheme.shape, isA<CircleBorder>());

      final dark = AppTheme.build(
        brightness: Brightness.dark,
        seedColorValue: Colors.indigo.toARGB32(),
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );
      expect(dark.scaffoldBackgroundColor, const Color(0xFF0F1115));
      expect(dark.extension<BygoPalette>(), BygoPalette.dark);

      final bw = AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: SettingsScreen.blackAndWhiteColorValue,
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );
      expect(bw.colorScheme.primary, BygoPalette.light.inkPrimary);
      expect(bw.extension<BygoPalette>(), BygoPalette.light);
    });

    test('memoizes ThemeData instances for identical inputs and separates distinct configs', () {
      final lightA = AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: Colors.indigo.toARGB32(),
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );
      final lightB = AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: Colors.indigo.toARGB32(),
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );
      final dark = AppTheme.build(
        brightness: Brightness.dark,
        seedColorValue: Colors.indigo.toARGB32(),
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );
      final teal = AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: Colors.teal.toARGB32(),
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );

      expect(identical(lightA, lightB), isTrue);
      expect(identical(lightA, dark), isFalse);
      expect(identical(lightA, teal), isFalse);
    });

    test('applies seed color prominently to primary controls while keeping B&W monochrome', () {
      final orange = AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: Colors.orange.toARGB32(),
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );
      final teal = AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: Colors.teal.toARGB32(),
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );
      final bw = AppTheme.build(
        brightness: Brightness.light,
        seedColorValue: SettingsScreen.blackAndWhiteColorValue,
        blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
      );

      expect(orange.floatingActionButtonTheme.backgroundColor, orange.colorScheme.primary);
      expect(orange.floatingActionButtonTheme.foregroundColor, orange.colorScheme.onPrimary);
      expect(orange.chipTheme.selectedColor, orange.colorScheme.primary);
      expect(orange.progressIndicatorTheme.color, orange.colorScheme.primary);
      expect(orange.navigationBarTheme.indicatorColor, orange.colorScheme.primaryContainer);
      expect(
        orange.navigationBarTheme.iconTheme?.resolve({WidgetState.selected})?.color,
        orange.colorScheme.primary,
      );
      expect(
        orange.floatingActionButtonTheme.backgroundColor,
        isNot(teal.floatingActionButtonTheme.backgroundColor),
      );

      expect(bw.navigationBarTheme.indicatorColor, BygoPalette.light.subtleSurface);
      expect(
        bw.navigationBarTheme.iconTheme?.resolve({WidgetState.selected})?.color,
        BygoPalette.light.inkPrimary,
      );
    });
  });

  group('Circular plus-only FAB across primary tabs', () {
    ThemeData theme() => AppTheme.build(
          brightness: Brightness.light,
          seedColorValue: Colors.indigo.toARGB32(),
          blackAndWhiteColorValue: SettingsScreen.blackAndWhiteColorValue,
        );

    testWidgets('CalendarScreen renders circular + FAB without label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: CalendarScreen(
            schedules: const [],
            situations: const [],
            showTips: false,
            onSchedulesChanged: (_) {},
            onSituationsChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fab = tester.widget<FloatingActionButton>(find.byType(FloatingActionButton));
      expect(fab.shape, isA<CircleBorder>());
      expect(find.text('일정 추가'), findsNothing);
    });

    testWidgets('TodoScreen renders circular + FAB without label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: TodoScreen(
            todos: const [],
            showTips: false,
            onTodosChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fab = tester.widget<FloatingActionButton>(find.byType(FloatingActionButton));
      expect(fab.shape, isA<CircleBorder>());
      expect(find.text('할 일 추가'), findsNothing);
    });

    testWidgets('SituationScreen renders circular + FAB without label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: SituationScreen(
            situations: const [],
            showTips: false,
            onSituationsChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fab = tester.widget<FloatingActionButton>(find.byType(FloatingActionButton));
      expect(fab.shape, isA<CircleBorder>());
      expect(find.text('새 상황 추가'), findsNothing);
    });
  });

  testWidgets('BygoSplashScreen displays transparent mark, bygo title, and tagline', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BygoSplashScreen(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('bygo'), findsOneWidget);
    expect(find.text('일정과 출발 준비를 한 번에'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
  });
}
