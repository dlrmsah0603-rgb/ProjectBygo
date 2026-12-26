import 'package:flutter/material.dart';

/// Project Bygo — Apple Airy Editorial 디자인 토큰 확장 (라이트/다크 공통)
class BygoPalette extends ThemeExtension<BygoPalette> {
  final Color canvas;
  final Color subtleSurface;
  final Color cardSurface;
  final Color hairline;
  final Color subtleHairline;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color inkMuted;
  final Color holidayRed;
  final Color holidayBg;
  final Color todoAccent;
  final Color todoBg;
  final Color fabBackground;
  final Color fabForeground;

  const BygoPalette({
    required this.canvas,
    required this.subtleSurface,
    required this.cardSurface,
    required this.hairline,
    required this.subtleHairline,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.inkMuted,
    required this.holidayRed,
    required this.holidayBg,
    required this.todoAccent,
    required this.todoBg,
    required this.fabBackground,
    required this.fabForeground,
  });

  static const BygoPalette light = BygoPalette(
    canvas: Color(0xFFFFFFFF),
    subtleSurface: Color(0xFFF5F6F8),
    cardSurface: Color(0xFFF8F9FA),
    hairline: Color(0xFFECEEF2),
    subtleHairline: Color(0xFFF2F4F6),
    inkPrimary: Color(0xFF191F28),
    inkSecondary: Color(0xFF4E5968),
    inkMuted: Color(0xFF8B95A1),
    holidayRed: Color(0xFFD32F2F),
    holidayBg: Color(0xFFFFF0F0),
    todoAccent: Color(0xFF047857),
    todoBg: Color(0xFFECFDF5),
    fabBackground: Color(0xFF191F28),
    fabForeground: Color(0xFFFFFFFF),
  );

  static const BygoPalette dark = BygoPalette(
    canvas: Color(0xFF0F1115),
    subtleSurface: Color(0xFF181B22),
    cardSurface: Color(0xFF1B1F27),
    hairline: Color(0xFF262B36),
    subtleHairline: Color(0xFF1F242E),
    inkPrimary: Color(0xFFF3F5F8),
    inkSecondary: Color(0xFFA8B2C1),
    inkMuted: Color(0xFF788292),
    holidayRed: Color(0xFFFF6B6B),
    holidayBg: Color(0xFF3A1F24),
    todoAccent: Color(0xFF34D399),
    todoBg: Color(0xFF132E26),
    fabBackground: Color(0xFFF3F5F8),
    fabForeground: Color(0xFF191F28),
  );

  @override
  BygoPalette copyWith({
    Color? canvas,
    Color? subtleSurface,
    Color? cardSurface,
    Color? hairline,
    Color? subtleHairline,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? inkMuted,
    Color? holidayRed,
    Color? holidayBg,
    Color? todoAccent,
    Color? todoBg,
    Color? fabBackground,
    Color? fabForeground,
  }) {
    return BygoPalette(
      canvas: canvas ?? this.canvas,
      subtleSurface: subtleSurface ?? this.subtleSurface,
      cardSurface: cardSurface ?? this.cardSurface,
      hairline: hairline ?? this.hairline,
      subtleHairline: subtleHairline ?? this.subtleHairline,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      holidayRed: holidayRed ?? this.holidayRed,
      holidayBg: holidayBg ?? this.holidayBg,
      todoAccent: todoAccent ?? this.todoAccent,
      todoBg: todoBg ?? this.todoBg,
      fabBackground: fabBackground ?? this.fabBackground,
      fabForeground: fabForeground ?? this.fabForeground,
    );
  }

  @override
  BygoPalette lerp(ThemeExtension<BygoPalette>? other, double t) {
    if (other is! BygoPalette) return this;
    return BygoPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      subtleSurface: Color.lerp(subtleSurface, other.subtleSurface, t)!,
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      subtleHairline: Color.lerp(subtleHairline, other.subtleHairline, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      holidayRed: Color.lerp(holidayRed, other.holidayRed, t)!,
      holidayBg: Color.lerp(holidayBg, other.holidayBg, t)!,
      todoAccent: Color.lerp(todoAccent, other.todoAccent, t)!,
      todoBg: Color.lerp(todoBg, other.todoBg, t)!,
      fabBackground: Color.lerp(fabBackground, other.fabBackground, t)!,
      fabForeground: Color.lerp(fabForeground, other.fabForeground, t)!,
    );
  }
}

extension BygoThemeX on BuildContext {
  /// 독립 위젯 테스트처럼 AppTheme이 없는 환경에서도 안전하게 팔레트를 반환합니다.
  BygoPalette get bygoPalette {
    final ext = Theme.of(this).extension<BygoPalette>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.dark
        ? BygoPalette.dark
        : BygoPalette.light;
  }
}

/// 앱 전역 Material 3 + Apple Airy Editorial 테마 빌더
class AppTheme {
  const AppTheme._();

  static final Map<(Brightness, int, int), ThemeData> _cache = {};

  static ThemeData build({
    required Brightness brightness,
    required int seedColorValue,
    required int blackAndWhiteColorValue,
  }) {
    return _cache.putIfAbsent(
      (brightness, seedColorValue, blackAndWhiteColorValue),
      () => _buildUncached(
        brightness: brightness,
        seedColorValue: seedColorValue,
        blackAndWhiteColorValue: blackAndWhiteColorValue,
      ),
    );
  }

  static ThemeData _buildUncached({
    required Brightness brightness,
    required int seedColorValue,
    required int blackAndWhiteColorValue,
  }) {
    final isDark = brightness == Brightness.dark;
    final palette = isDark ? BygoPalette.dark : BygoPalette.light;
    final isBlackAndWhite = seedColorValue == blackAndWhiteColorValue;

    final ColorScheme scheme = isBlackAndWhite
        ? (isDark
            ? ColorScheme.dark(
                primary: palette.inkPrimary,
                onPrimary: palette.canvas,
                primaryContainer: palette.subtleSurface,
                onPrimaryContainer: palette.inkPrimary,
                secondary: palette.inkSecondary,
                onSecondary: palette.canvas,
                surface: palette.canvas,
                surfaceContainerLowest: palette.canvas,
                surfaceContainerLow: palette.cardSurface,
                surfaceContainer: palette.subtleSurface,
                surfaceContainerHighest: palette.hairline,
                onSurface: palette.inkPrimary,
                onSurfaceVariant: palette.inkSecondary,
                outlineVariant: palette.hairline,
              )
            : ColorScheme.light(
                primary: palette.inkPrimary,
                onPrimary: palette.canvas,
                primaryContainer: palette.subtleSurface,
                onPrimaryContainer: palette.inkPrimary,
                secondary: palette.inkSecondary,
                onSecondary: palette.canvas,
                surface: palette.canvas,
                surfaceContainerLowest: palette.canvas,
                surfaceContainerLow: palette.cardSurface,
                surfaceContainer: palette.subtleSurface,
                surfaceContainerHighest: palette.hairline,
                onSurface: palette.inkPrimary,
                onSurfaceVariant: palette.inkSecondary,
                outlineVariant: palette.hairline,
              ))
        : ColorScheme.fromSeed(
            seedColor: Color(seedColorValue),
            brightness: brightness,
          ).copyWith(
            surface: palette.canvas,
            surfaceContainerLowest: palette.canvas,
            surfaceContainerLow: palette.cardSurface,
            surfaceContainer: palette.subtleSurface,
            surfaceContainerHighest: palette.hairline,
            outlineVariant: palette.hairline,
            onSurface: palette.inkPrimary,
            onSurfaceVariant: palette.inkSecondary,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: palette.canvas,
      appBarTheme: AppBarTheme(
        backgroundColor: palette.canvas,
        foregroundColor: palette.inkPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: palette.inkPrimary,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 66,
        indicatorColor:
            isBlackAndWhite ? palette.subtleSurface : scheme.primaryContainer,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(
              color: isBlackAndWhite ? palette.inkPrimary : scheme.primary,
              size: 23,
            );
          }
          return IconThemeData(color: palette.inkMuted, size: 23);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isBlackAndWhite ? palette.inkPrimary : scheme.primary,
            );
          }
          return TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: palette.inkMuted,
          );
        }),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        shape: const CircleBorder(),
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 3,
        highlightElevation: 5,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: palette.cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.hairline,
        thickness: 1,
        space: 1,
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        showCheckmark: false,
        side: BorderSide.none,
        backgroundColor: palette.subtleSurface,
        selectedColor: scheme.primary,
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: palette.inkSecondary,
        ),
        secondaryLabelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: scheme.onPrimary,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.canvas,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.canvas,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: palette.subtleSurface,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return null;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return null;
        }),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return isBlackAndWhite
                  ? palette.subtleSurface
                  : scheme.primaryContainer;
            }
            return null;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return isBlackAndWhite ? palette.inkPrimary : scheme.primary;
            }
            return palette.inkSecondary;
          }),
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return null;
        }),
        checkColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return null;
        }),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5),
        ),
      ),
      extensions: [palette],
    );
  }
}
