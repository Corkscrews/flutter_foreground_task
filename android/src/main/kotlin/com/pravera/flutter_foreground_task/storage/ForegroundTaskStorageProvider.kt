package com.pravera.flutter_foreground_task.storage

import android.content.Context
import android.content.SharedPreferences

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
     * Returns a [SharedPreferences] instance for the given logical [name].
     * The actual file name is `prefix + name`.
     */
    fun getPreferences(context: Context, name: String): SharedPreferences {
        return context.getSharedPreferences(prefix + name, Context.MODE_PRIVATE)
    }
}
