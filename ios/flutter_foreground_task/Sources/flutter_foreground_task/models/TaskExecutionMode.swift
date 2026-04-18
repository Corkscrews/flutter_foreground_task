//
//  TaskExecutionMode.swift
//  flutter_foreground_task
//
//  Controls where the TaskHandler runs when the service starts.
//  See documentation/threading_model.md for full context.
//

import Foundation

enum TaskExecutionMode: String {
  /// Legacy behavior. A secondary FlutterEngine is created and, if
  /// supported by the runtime, opts out of the merged platform/UI thread
  /// via `FLTEnableMergedPlatformUIThread=false` in `Info.plist`. Falls
  /// back to `.mergedEngine` with a one-shot warning when the opt-out is
  /// missing (Flutter 3.38+ removed the honor behavior).
  case dedicatedEngine

  /// Secondary FlutterEngine multiplexed onto the main platform thread.
  /// Matches Flutter's own 3.29+ default. **Safe default.**
  case mergedEngine

  /// Reserved value. End-to-end support is planned for a follow-up
  /// release; today this downgrades to `.mergedEngine` with a one-shot
  /// log line. See Phase 2 in
  /// documentation/merged_platform_ui_thread_mitigation.md.
  case backgroundIsolate

  static func fromRawValue(_ value: String?) -> TaskExecutionMode {
    guard let value = value,
          let mode = TaskExecutionMode(rawValue: value) else {
      return .mergedEngine
    }
    return mode
  }
}
