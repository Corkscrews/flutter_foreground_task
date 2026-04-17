package com.pravera.flutter_foreground_task.storage

import android.content.Context
import android.content.SharedPreferences
import com.pravera.flutter_foreground_task.service.FlutterForegroundServiceRegistry

/**
 * Provides [SharedPreferences] instances for the library's named preference
 * files. All model companions obtain their preferences through this provider
 * instead of calling [Context.getSharedPreferences] directly, making the
 * storage backend configurable and testable.
 *
 * By default the library uses named files prefixed with
 * `com.pravera.flutter_foreground_task.prefs.` and never touches the app's
 * default preferences.
 */
object ForegroundTaskStorageProvider {
    private const val DEFAULT_PREFIX = "com.pravera.flutter_foreground_task.prefs."

    var prefix: String = DEFAULT_PREFIX
        private set

    /**
     * Reconfigure the prefix used for all preference file names.
     * Pass `null` to reset to the library's default.
     */
    fun configure(prefix: String?) {
        this.prefix = prefix ?: DEFAULT_PREFIX
    }

    /**
     * Returns a [SharedPreferences] instance for the given logical [name],
     * scoped to the given [serviceId].
     *
     * For the default service id the on-disk file name is unchanged from the
     * legacy single-service layout (`prefix + name`). For any other id it
     * becomes `prefix + serviceId + "." + name`, giving each service fully
     * isolated storage.
     */
    fun getPreferences(context: Context, serviceId: String, name: String): SharedPreferences {
        val scoped = if (serviceId == FlutterForegroundServiceRegistry.DEFAULT_ID) name
                     else "$serviceId.$name"
        return context.getSharedPreferences(prefix + scoped, Context.MODE_PRIVATE)
    }

    /**
     * Legacy overload that targets the default service id.
     * Kept for backward compatibility with callers that don't need multi-service support.
     */
    fun getPreferences(context: Context, name: String): SharedPreferences {
        return getPreferences(context, FlutterForegroundServiceRegistry.DEFAULT_ID, name)
    }
}
