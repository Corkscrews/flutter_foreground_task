package com.pravera.flutter_foreground_task.models

/**
 * Controls where the TaskHandler runs when the foreground service starts.
 *
 * See `documentation/threading_model.md` for full context. The short
 * version:
 *
 * - [DEDICATED_ENGINE]: old pre-3.29 behavior. The plugin creates a
 *   secondary `FlutterEngine` and relies on the
 *   `DisableMergedPlatformUIThread` AndroidManifest meta-data being set so
 *   the engine's UI isolate gets its own OS thread. If the flag is missing
 *   or ineffective (Flutter 3.38+) the plugin logs a one-shot warning and
 *   behaves as [MERGED_ENGINE].
 *
 * - [MERGED_ENGINE]: secondary `FlutterEngine` multiplexed onto the main
 *   platform thread. Matches Flutter's own 3.29+ default. **Safe default.**
 *
 * - [BACKGROUND_ISOLATE]: reserved enum value. End-to-end support is
 *   implemented in a follow-up release. Today the service falls back to
 *   [MERGED_ENGINE] with a one-shot log line so apps can prepare for the
 *   migration.
 */
enum class TaskExecutionMode(val rawValue: String) {
    DEDICATED_ENGINE("dedicatedEngine"),
    MERGED_ENGINE("mergedEngine"),
    BACKGROUND_ISOLATE("backgroundIsolate");

    companion object {
        /**
         * Parses the raw string shipped by the Dart side. Unknown values
         * fall back to [MERGED_ENGINE].
         */
        fun fromRawValue(value: String?): TaskExecutionMode {
            return entries.firstOrNull { it.rawValue == value } ?: MERGED_ENGINE
        }
    }
}
