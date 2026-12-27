package com.example.projectbygo

import android.app.UiModeManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.content.res.Resources
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val THEME_CHANNEL = "com.bygo.app/theme"
        private const val THEME_PREFS_NAME = "bygo_native_theme_prefs"
        private const val KEY_LAST_APP_THEME_MODE = "last_app_theme_mode"
        private const val DARK_ALIAS_SUFFIX = ".MainActivityDark"
        private const val LIGHT_ALIAS_SUFFIX = ".MainActivityLight"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, THEME_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "setAppThemeMode") {
                    val mode = call.arguments as? String ?: "system"
                    result.success(applyAppThemeMode(mode))
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) {
            syncLauncherIconToDeviceTheme()
        }
    }

    private fun applyAppThemeMode(mode: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return false
        }
        val normalizedMode = when (mode) {
            "light", "dark" -> mode
            else -> "system"
        }
        return try {
            val prefs = getSharedPreferences(THEME_PREFS_NAME, Context.MODE_PRIVATE)
            if (prefs.getString(KEY_LAST_APP_THEME_MODE, null) == normalizedMode) {
                return false
            }
            val uiModeManager =
                getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager ?: return false
            val nightMode = when (normalizedMode) {
                "light" -> UiModeManager.MODE_NIGHT_NO
                "dark" -> UiModeManager.MODE_NIGHT_YES
                else -> UiModeManager.MODE_NIGHT_AUTO
            }
            uiModeManager.setApplicationNightMode(nightMode)
            prefs.edit().putString(KEY_LAST_APP_THEME_MODE, normalizedMode).apply()
            true
        } catch (_: Throwable) {
            false
        }
    }

    /**
     * Detects the OS/device Light/Dark setting rather than any app-level override
     * set via [UiModeManager.setApplicationNightMode].
     */
    private fun isDeviceDarkMode(): Boolean {
        val uiModeManager = getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
        when (uiModeManager?.nightMode) {
            UiModeManager.MODE_NIGHT_YES -> return true
            UiModeManager.MODE_NIGHT_NO -> return false
        }
        val systemNight = Resources.getSystem().configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        when (systemNight) {
            Configuration.UI_MODE_NIGHT_YES -> return true
            Configuration.UI_MODE_NIGHT_NO -> return false
        }
        return (applicationContext.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
    }

    private fun isAliasEnabled(
        pm: PackageManager,
        component: ComponentName,
        defaultEnabled: Boolean,
    ): Boolean {
        return when (pm.getComponentEnabledSetting(component)) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
            else -> defaultEnabled
        }
    }

    private fun syncLauncherIconToDeviceTheme() {
        try {
            val pm = packageManager
            val darkAlias = ComponentName(packageName, "$packageName$DARK_ALIAS_SUFFIX")
            val lightAlias = ComponentName(packageName, "$packageName$LIGHT_ALIAS_SUFFIX")

            val shouldUseDark = isDeviceDarkMode()
            val darkEnabled = isAliasEnabled(pm, darkAlias, defaultEnabled = true)
            val lightEnabled = isAliasEnabled(pm, lightAlias, defaultEnabled = false)

            if (darkEnabled == shouldUseDark && lightEnabled == !shouldUseDark) {
                return
            }

            val enableAlias = if (shouldUseDark) darkAlias else lightAlias
            val disableAlias = if (shouldUseDark) lightAlias else darkAlias

            // Enable target alias first so there is never zero enabled launcher entries.
            pm.setComponentEnabledSetting(
                enableAlias,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            pm.setComponentEnabledSetting(
                disableAlias,
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        } catch (_: Throwable) {
            // Guard against OEM PackageManager quirks during onStop.
        }
    }
}
