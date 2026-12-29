package com.nemo.bygo

import android.app.UiModeManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.content.res.Resources
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import android.view.ViewTreeObserver
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val TAG = "BygoMainActivity"
        private const val THEME_CHANNEL = "com.bygo.app/theme"
        private const val THEME_PREFS_NAME = "bygo_native_theme_prefs"
        private const val KEY_LAST_APP_THEME_MODE = "last_app_theme_mode"
        private const val DARK_ALIAS_SUFFIX = ".MainActivityDark"
        private const val LIGHT_ALIAS_SUFFIX = ".MainActivityLight"
        private const val SPLASH_WATCHDOG_TIMEOUT_MS = 1500L
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var isFirstFrameDisplayed = false
    private val splashWatchdog = Runnable { releaseStuckSplashPreDrawIfNeeded() }

    override fun getMetaData(): Bundle? {
        val meta = super.getMetaData()
        if (meta != null && meta.containsKey("io.flutter.embedding.android.NormalTheme")) {
            return meta
        }
        return try {
            val targetInfo = packageManager.getActivityInfo(
                ComponentName(packageName, MainActivity::class.java.name),
                PackageManager.GET_META_DATA,
            )
            targetInfo.metaData ?: meta
        } catch (_: Throwable) {
            meta
        }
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

    override fun onStart() {
        super.onStart()
        if (!isFirstFrameDisplayed) {
            mainHandler.removeCallbacks(splashWatchdog)
            mainHandler.postDelayed(splashWatchdog, SPLASH_WATCHDOG_TIMEOUT_MS)
        }
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        isFirstFrameDisplayed = true
        mainHandler.removeCallbacks(splashWatchdog)
    }

    override fun onStop() {
        mainHandler.removeCallbacks(splashWatchdog)
        super.onStop()
        if (!isChangingConfigurations) {
            syncLauncherIconToDeviceTheme()
        }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(splashWatchdog)
        super.onDestroy()
    }

    /**
     * Guards against FlutterActivityAndFragmentDelegate.delayFirstAndroidViewDraw()
     * holding the Android 12+ native splash screen indefinitely if the first
     * SurfaceView frame callback is delayed or dropped.
     */
    private fun releaseStuckSplashPreDrawIfNeeded() {
        if (isFirstFrameDisplayed || isFinishing || isDestroyed) {
            return
        }
        try {
            val currentDelegate = delegate ?: return
            val delegateClass = currentDelegate.javaClass
            val listenerField = delegateClass.getDeclaredField("activePreDrawListener")
            listenerField.isAccessible = true
            val viewField = delegateClass.getDeclaredField("flutterView")
            viewField.isAccessible = true

            val listener = listenerField.get(currentDelegate) as? ViewTreeObserver.OnPreDrawListener
            val flutterView = viewField.get(currentDelegate) as? View

            if (listener != null && flutterView != null) {
                val observer = flutterView.viewTreeObserver
                if (observer.isAlive) {
                    observer.removeOnPreDrawListener(listener)
                }
                listenerField.set(currentDelegate, null)
                flutterView.requestLayout()
                flutterView.invalidate()
                Log.w(
                    TAG,
                    "Released delayed splash OnPreDrawListener after ${SPLASH_WATCHDOG_TIMEOUT_MS}ms",
                )
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to release delayed splash OnPreDrawListener", t)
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
            if (prefs.getString(KEY_LAST_APP_THEME_MODE, "system") == normalizedMode) {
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
