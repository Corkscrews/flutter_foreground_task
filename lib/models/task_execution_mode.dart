/// Controls where the `TaskHandler` runs when the foreground service starts.
///
/// Starting with Flutter 3.29 (and by default on iOS/Android in 3.32) every
/// `FlutterEngine` in a process multiplexes its UI (Dart) isolate onto the
/// main platform thread. The global merge opt-out flags
/// (`DisableMergedPlatformUIThread` on Android, `FLTEnableMergedPlatformUIThread`
/// on iOS) stopped being honored in Flutter 3.38.
///
/// This enum lets the plugin surface that trade-off explicitly. See
/// `documentation/threading_model.md` for a full decision guide.
enum TaskExecutionMode {
  /// Legacy behavior (pre-3.29). A secondary `FlutterEngine` is created and,
  /// if the platform supports it, the global merge opt-out flag is expected
  /// to be set so that the engine's isolate runs on its own OS thread.
  ///
  /// The plugin detects the flag at runtime. If it is missing or no longer
  /// effective (Flutter 3.38+) the plugin logs a one-shot warning and falls
  /// back to [mergedEngine].
  ///
  /// Use this on Flutter ≤ 3.37 with `DisableMergedPlatformUIThread=true` /
  /// `FLTEnableMergedPlatformUIThread=false` when your task uses plugins that
  /// rely on `MethodChannel.setMessageHandler` callbacks *and* you need a
  /// dedicated thread.
  dedicatedEngine,

  /// A secondary `FlutterEngine` is created but is multiplexed onto the main
  /// platform thread. Matches Flutter's own 3.29+ default.
  ///
  /// Plugin API remains fully available, including method-channel callbacks.
  /// Heavy work inside the `TaskHandler` will jank the main UI and vice
  /// versa; use `compute`, FFI, or native threads to offload CPU-bound work.
  ///
  /// **Safe default** across every Flutter version.
  mergedEngine,

  /// A pure Dart `Isolate` is spawned from the main engine's UI isolate.
  ///
  /// Plugins that only invoke methods from Dart still work via
  /// `BackgroundIsolateBinaryMessenger`, but plugins that deliver events via
  /// `MethodChannel.setMessageHandler` do **not** — use [mergedEngine] or
  /// [dedicatedEngine] if your task relies on callback-driven plugins.
  ///
  /// > **Note (v9.3.0):** end-to-end support is implemented in a follow-up
  /// > release. Selecting this mode today logs a one-shot warning and falls
  /// > back to [mergedEngine]. The enum value is reserved so apps can be
  /// > prepared for the migration.
  ///
  /// See [the threading model doc](https://github.com/Dev-hwang/flutter_foreground_task/blob/master/documentation/threading_model.md)
  /// for guidance.
  backgroundIsolate;

  /// Stable string identifier shipped over the method channel to native.
  String get rawValue {
    switch (this) {
      case TaskExecutionMode.dedicatedEngine:
        return 'dedicatedEngine';
      case TaskExecutionMode.mergedEngine:
        return 'mergedEngine';
      case TaskExecutionMode.backgroundIsolate:
        return 'backgroundIsolate';
    }
  }

  /// Parses the raw string written by [rawValue]. Unknown values fall back
  /// to [mergedEngine] to match the safe default on the native side.
  static TaskExecutionMode fromRawValue(String? value) {
    switch (value) {
      case 'dedicatedEngine':
        return TaskExecutionMode.dedicatedEngine;
      case 'mergedEngine':
        return TaskExecutionMode.mergedEngine;
      case 'backgroundIsolate':
        return TaskExecutionMode.backgroundIsolate;
      default:
        return TaskExecutionMode.mergedEngine;
    }
  }
}
