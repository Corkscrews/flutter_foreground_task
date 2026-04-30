//
//  MergedThreadOptOutDetector.swift
//  flutter_foreground_task
//
//  Detects whether the app has opted out of Flutter's merged platform/UI
//  thread behavior via `FLTEnableMergedPlatformUIThread=false` in
//  `Info.plist`. See documentation/merged_platform_ui_thread_mitigation.md.
//

import Foundation

enum MergedThreadOptOutDetector {
  private static let infoPlistKey = "FLTEnableMergedPlatformUIThread"
  private static var hasWarnedDedicatedEngine = false
  private static let warnLock = NSLock()

  /// Returns `true` when `FLTEnableMergedPlatformUIThread` is set to `false`
  /// in `Info.plist`, i.e. the app has asked Flutter to keep the UI isolate
  /// on its own thread.
  ///
  /// The flag was removed / stopped being honored in Flutter 3.38. We
  /// cannot detect the runtime Flutter version from Swift, so the plugin
  /// treats the flag as a hint: when the caller asks for a dedicated
  /// engine but the flag is missing, we log a warning and fall back.
  static var isOptedOutOfMergedThread: Bool {
    guard let value = Bundle.main.object(forInfoDictionaryKey: infoPlistKey) else {
      return false
    }
    if let bool = value as? Bool {
      return !bool
    }
    if let string = value as? String {
      return string.lowercased() == "false" || string == "NO"
    }
    if let number = value as? NSNumber {
      return !number.boolValue
    }
    return false
  }

  /// Inspects the requested `mode` and returns the effective mode the
  /// plugin should use. Emits a one-shot warning (per process) when
  /// `.dedicatedEngine` is requested without the matching Info.plist key.
  static func resolveEffectiveMode(_ mode: TaskExecutionMode) -> TaskExecutionMode {
    guard mode == .dedicatedEngine else { return mode }
    if isOptedOutOfMergedThread { return mode }

    warnLock.lock()
    defer { warnLock.unlock() }
    if !hasWarnedDedicatedEngine {
      hasWarnedDedicatedEngine = true
      print(
        "[flutter_foreground_task] TaskExecutionMode.dedicatedEngine was requested but " +
        "`FLTEnableMergedPlatformUIThread` is not set to false in Info.plist. " +
        "Flutter 3.29+ multiplexes every FlutterEngine onto the main platform thread, " +
        "so the task will run on the same thread as the UI. Falling back to " +
        "TaskExecutionMode.mergedEngine. See documentation/threading_model.md."
      )
    }
    return .mergedEngine
  }
}
