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

  /// The foreground service creates a secondary `FlutterEngine` as today
  /// (so plugins stay registered and the process is kept alive by the
  /// service notification), and inside that engine's Dart bootstrap an
  /// `Isolate.spawn` creates the real task isolate that hosts
  /// `TaskHandler`. This runs on Dart's VM thread pool and is therefore on
  /// a different OS thread than the UI isolate, regardless of whether
  /// Flutter merged the platform/UI threads.
  ///
  /// `MethodChannel.invokeMethod` works normally via
  /// `BackgroundIsolateBinaryMessenger.ensureInitialized(rootIsolateToken)`
  /// using the secondary engine's token. Incoming callbacks normally
  /// delivered through `MethodChannel.setMessageHandler` are relayed into
  /// the task isolate through a `NativeCallable.listener`-based FFI
  /// trampoline shipped by this plugin; plugin authors (or app authors)
  /// wire their native side into the relay to have their events reach the
  /// task isolate.
  ///
  /// Plugins that have not adopted the relay will not deliver incoming
  /// callbacks in this mode — stay on [mergedEngine] or [dedicatedEngine]
  /// if your task depends on channel-callback plugins that you can't
  /// extend. `dart:ui` is not available in this mode.
  ///
  /// > **Note (v9.3.0):** end-to-end support (the nested isolate
  /// > dispatcher and the `NativeCallable.listener` relay) ships in a
  /// > follow-up release. Selecting this mode today logs a one-shot
  /// > warning and falls back to [mergedEngine]. The enum value is
  /// > reserved so apps can be prepared for the migration.
  ///
  /// See [the threading model doc](https://github.com/Dev-hwang/flutter_foreground_task/blob/master/documentation/threading_model.md)
  /// and
  /// [merged_platform_ui_thread_mitigation.md §2.5](https://github.com/Dev-hwang/flutter_foreground_task/blob/master/documentation/merged_platform_ui_thread_mitigation.md#25-design-revisions-adopted-from-issue-352-maintainer-feedback)
  /// for the underlying design.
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
