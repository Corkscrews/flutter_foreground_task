//
//  ContinuedProcessingTaskManager.swift
//  flutter_foreground_task
//
//  Manages the lifecycle of an iOS 26+ `BGContinuedProcessingTask` submitted
//  alongside the foreground service.
//
//  Apple requires a `BGContinuedProcessingTaskRequest` to be submitted in
//  direct response to a user action and the task handler to be registered
//  before the request is submitted. Unlike `BGAppRefreshTask` /
//  `BGProcessingTask`, the launch handler does not need to be registered at
//  app launch — registration can happen at the point of submission (WWDC25
//  session 227). This file therefore lazily registers the handler the first
//  time the plugin is asked to submit a continued processing task and guards
//  against re-registration on subsequent starts with the same identifier.
//

import Foundation
import BackgroundTasks

#if compiler(>=6.2)

/// Thin wrapper around `BGContinuedProcessingTask` that exposes the
/// progress-reporting and completion API required by the foreground service.
@available(iOS 26.0, *)
final class ContinuedProcessingTaskManager {
  static let shared = ContinuedProcessingTaskManager()

  /// Invoked when the system expires or the user cancels the task. Set by the
  /// owner of the manager (typically `BackgroundService`) so it can stop the
  /// foreground service cleanly.
  var onExpire: (() -> Void)?

  private let lock = NSLock()

  /// Identifiers for which the launch handler has already been registered.
  /// `BGTaskScheduler.register(forTaskWithIdentifier:)` must not be called
  /// more than once per identifier per process.
  private var registeredIdentifiers: Set<String> = []

  /// The currently active task handle (if any) keyed by identifier. Updated
  /// by the launch handler once the system invokes it.
  private var activeTasks: [String: BGContinuedProcessingTask] = [:]

  /// The Foundation.Progress object attached to each active task. The
  /// foreground service updates `completedUnitCount` based on work progress
  /// reported from the Dart side.
  private var progressObjects: [String: Progress] = [:]

  /// The identifier of the task submitted for the currently running service,
  /// or nil if no task is active.
  private var currentIdentifier: String?

  private init() {}

  // MARK: - Public API

  /// Registers the launch handler (if not already registered) and submits a
  /// `BGContinuedProcessingTaskRequest` for the given options.
  ///
  /// Must be called from a user-initiated context (e.g. a method channel
  /// handler invoked from a button tap on the Dart side).
  ///
  /// - Parameter options: user-configured options from the Dart side.
  /// - Throws: rethrows errors from `BGTaskScheduler.submit` so the caller
  ///   can surface them to Flutter via `FlutterError`.
  @discardableResult
  func submit(options: ContinuedProcessingTaskOptions) throws -> Bool {
    let identifier = options.identifier
    guard isIdentifierPermitted(identifier) else {
      print("[flutter_foreground_task] BGContinuedProcessingTask identifier '\(identifier)' is not declared in BGTaskSchedulerPermittedIdentifiers. Task submission skipped.")
      return false
    }

    registerIfNeeded(identifier: identifier)

    let request = BGContinuedProcessingTaskRequest(
      identifier: identifier,
      title: options.title,
      subtitle: options.subtitle ?? ""
    )
    if let strategy = Self.submissionStrategy(rawValue: options.submissionStrategy) {
      request.strategy = strategy
    }

    // A Progress object is created up front so callers can push updates even
    // if the launch handler has not fired yet (the handler replaces
    // totalUnitCount/completedUnitCount on the task's own Progress once it
    // runs).
    syncUnderLock {
      self.currentIdentifier = identifier
      self.progressObjects[identifier] = Progress(totalUnitCount: 100)
    }

    do {
      try BGTaskScheduler.shared.submit(request)
    } catch {
      syncUnderLock {
        self.currentIdentifier = nil
        self.progressObjects.removeValue(forKey: identifier)
      }
      throw error
    }
    return true
  }

  /// Updates the progress reported to the system for the currently active
  /// task, if any. Safe to call repeatedly.
  ///
  /// - Parameter fraction: a value in 0.0...1.0.
  func updateProgress(fraction: Double) {
    let clamped = max(0.0, min(1.0, fraction))
    let units = Int64((clamped * 100).rounded())
    syncUnderLock {
      guard let identifier = self.currentIdentifier else { return }
      if let task = self.activeTasks[identifier] {
        task.progress.completedUnitCount = units
      }
      self.progressObjects[identifier]?.completedUnitCount = units
    }
  }

  /// Marks the currently active task as completed and releases it. Safe to
  /// call multiple times; subsequent calls are no-ops.
  func complete(success: Bool) {
    var taskToComplete: BGContinuedProcessingTask?
    syncUnderLock {
      guard let identifier = self.currentIdentifier else { return }
      taskToComplete = self.activeTasks.removeValue(forKey: identifier)
      self.progressObjects.removeValue(forKey: identifier)
      self.currentIdentifier = nil
    }
    taskToComplete?.setTaskCompleted(success: success)
  }

  // MARK: - Private

  private func registerIfNeeded(identifier: String) {
    lock.lock()
    if registeredIdentifiers.contains(identifier) {
      lock.unlock()
      return
    }
    registeredIdentifiers.insert(identifier)
    lock.unlock()

    BGTaskScheduler.shared.register(
      forTaskWithIdentifier: identifier,
      using: nil
    ) { [weak self] bgTask in
      guard let self = self else { return }
      guard let task = bgTask as? BGContinuedProcessingTask else {
        bgTask.setTaskCompleted(success: false)
        return
      }
      self.handleLaunch(task: task)
    }
  }

  private func handleLaunch(task: BGContinuedProcessingTask) {
    let identifier = task.identifier

    // Seed the task's Progress object with any progress reported by the Dart
    // side between submission and the handler firing.
    var seededProgress: Int64 = 0
    syncUnderLock {
      self.activeTasks[identifier] = task
      seededProgress = self.progressObjects[identifier]?.completedUnitCount ?? 0
    }
    task.progress.totalUnitCount = 100
    if seededProgress > 0 {
      task.progress.completedUnitCount = seededProgress
    }

    task.expirationHandler = { [weak self] in
      guard let self = self else { return }
      // Clear the active task so progress updates don't try to touch it.
      self.syncUnderLock {
        self.activeTasks.removeValue(forKey: identifier)
      }
      // Let the service owner stop cleanly; the service's stop path will call
      // `complete(success:)` which is a no-op at this point.
      DispatchQueue.main.async {
        self.onExpire?()
      }
    }
  }

  private func isIdentifierPermitted(_ identifier: String) -> Bool {
    let permitted = Bundle.main.object(
      forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers"
    ) as? [String] ?? []

    for entry in permitted {
      if entry == identifier { return true }
      if entry.hasSuffix(".*") {
        let prefix = String(entry.dropLast(2))
        if identifier == prefix || identifier.hasPrefix(prefix + ".") {
          return true
        }
      } else if entry.hasSuffix("*") {
        let prefix = String(entry.dropLast())
        if identifier.hasPrefix(prefix) {
          return true
        }
      }
    }
    return false
  }

  private static func submissionStrategy(
    rawValue: String
  ) -> BGContinuedProcessingTaskRequest.SubmissionStrategy? {
    switch rawValue {
    case "fail":
      return .fail
    case "queue":
      return .queue
    default:
      return nil
    }
  }
}

@available(iOS 26.0, *)
private extension ContinuedProcessingTaskManager {
  func syncUnderLock(_ body: () -> Void) {
    lock.lock()
    defer { lock.unlock() }
    body()
  }
}

#endif // compiler(>=6.2)

/// Non-availability-gated helper so callers can probe support without writing
/// `#available(iOS 26.0, *)` themselves.
enum IOSContinuedProcessingTaskSupport {
  /// `true` when built with Xcode 26+ (Swift 6.2+) which ships the iOS 26 SDK.
  /// Always a compile-time constant — use this to distinguish "wrong Xcode"
  /// from "old iOS at runtime".
  #if compiler(>=6.2)
  static let isCompiledWithSupport = true
  #else
  static let isCompiledWithSupport = false
  #endif

  /// `true` only when compiled with support AND running on iOS 26+.
  static var isSupported: Bool {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      return true
    }
    #endif
    return false
  }
}
