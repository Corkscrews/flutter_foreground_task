package com.pravera.flutter_foreground_task.utils

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import com.pravera.flutter_foreground_task.models.TaskExecutionMode

/**
 * Detects whether the app has opted out of Flutter's merged
 * platform/UI-thread behavior via the `DisableMergedPlatformUIThread`
 * `<meta-data>` flag in `AndroidManifest.xml`.
 *
 * Starting with Flutter 3.29 (default on 3.32+) `FlutterEngine` multiplexes
 * its UI isolate onto the main platform thread. Apps opt out with:
 *
 * ```xml
 * <meta-data
 *     android:name="io.flutter.embedding.android.DisableMergedPlatformUIThread"
 *     android:value="true" />
 * ```
 *
 * The flag was removed / stopped being honored in Flutter 3.38. We cannot
 * reliably detect the runtime Flutter version from Kotlin, so the plugin
 * treats the flag as a hint: when the user asks for
 * [TaskExecutionMode.DEDICATED_ENGINE] but the flag is missing, we log a
 * one-shot warning and fall back to merged-thread behavior (which is what
 * actually happens inside the engine anyway).
 *
 * When the flag is present we still create the secondary engine the same
 * way; on Flutter ≤ 3.37 it will get its own OS thread, on Flutter 3.38+
 * it will be merged regardless. The warning path makes that visible to the
 * developer instead of silently degrading.
 */
object MergedThreadOptOutDetector {
    private const val TAG = "FlutterForegroundTask"
    private const val META_NAME =
        "io.flutter.embedding.android.DisableMergedPlatformUIThread"

    @Volatile
    private var hasWarnedDedicatedEngine = false

    /**
     * Returns `true` when the `DisableMergedPlatformUIThread` manifest
     * meta-data is present and set to `true`. Returns `false` on any read
     * error.
     */
    fun isDisableMergedThreadFlagSet(context: Context): Boolean {
        return try {
            val pm = context.packageManager
            val packageName = context.packageName
            val appInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getApplicationInfo(
                    packageName,
                    PackageManager.ApplicationInfoFlags.of(PackageManager.GET_META_DATA.toLong())
                )
            } else {
                @Suppress("DEPRECATION")
                pm.getApplicationInfo(packageName, PackageManager.GET_META_DATA)
            }

            appInfo.metaData?.let { bundle ->
                when (val value = bundle.get(META_NAME)) {
                    is Boolean -> value
                    is String -> value.equals("true", ignoreCase = true)
                    else -> false
                }
            } ?: false
        } catch (e: Exception) {
            Log.w(TAG, "Failed to read $META_NAME manifest meta-data: ${e.message}")
            false
        }
    }

    /**
     * Inspects the requested [mode] and returns the effective mode the
     * plugin should use. When the caller asks for
     * [TaskExecutionMode.DEDICATED_ENGINE] but the manifest flag is missing
     * we emit a one-shot warning and downgrade to
     * [TaskExecutionMode.MERGED_ENGINE].
     *
     * The warning is gated so repeated service starts do not spam the log.
     * The `hasWarnedDedicatedEngine` flag is intentionally process-wide:
     * once the developer sees the warning once per process, further noise
     * is unhelpful.
     */
    fun resolveEffectiveMode(
        context: Context,
        mode: TaskExecutionMode
    ): TaskExecutionMode {
        if (mode != TaskExecutionMode.DEDICATED_ENGINE) return mode

        if (isDisableMergedThreadFlagSet(context)) return mode

        if (!hasWarnedDedicatedEngine) {
            hasWarnedDedicatedEngine = true
            Log.w(
                TAG,
                "TaskExecutionMode.dedicatedEngine was requested but the " +
                    "`DisableMergedPlatformUIThread` AndroidManifest meta-data is " +
                    "not set. Flutter 3.29+ multiplexes every FlutterEngine onto " +
                    "the main platform thread, so the task will run on the same " +
                    "thread as the UI. Falling back to TaskExecutionMode.mergedEngine. " +
                    "See documentation/threading_model.md for guidance."
            )
        }
        return TaskExecutionMode.MERGED_ENGINE
    }
}
