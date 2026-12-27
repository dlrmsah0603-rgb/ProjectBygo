import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Syncs the in-app [ThemeMode] to native platform APIs (e.g. Android 12+
/// `UiModeManager.setApplicationNightMode`) so the native splash screen matches
/// the user's in-app theme preference.
class NativeThemeService {
  static const MethodChannel defaultChannel = MethodChannel('com.bygo.app/theme');
  static final NativeThemeService instance = NativeThemeService();

  final MethodChannel _channel;

  NativeThemeService({MethodChannel? channel})
      : _channel = channel ?? defaultChannel;

  Future<void> syncAppThemeMode(ThemeMode mode) async {
    final modeValue = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    try {
      await _channel.invokeMethod<bool>('setAppThemeMode', modeValue);
    } on MissingPluginException {
      // Ignored on platforms/tests without a native handler.
    } on PlatformException {
      // Never block theme changes or startup on native sync failures.
    }
  }
}
