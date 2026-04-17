//
//  NotificationOptions.swift
//  flutter_foreground_task
//
//  Created by Woo Jin Hwang on 8/2/24.
//

import Foundation

struct NotificationOptions {
  let showNotification: Bool
  let playSound: Bool
  let continuedProcessingTask: ContinuedProcessingTaskOptions?
  
  static func getData() -> NotificationOptions {
    let prefs = ForegroundTaskStorageProvider.current
    
    let showNotification = prefs.bool(forKey: SHOW_NOTIFICATION)
    let playSound = prefs.bool(forKey: PLAY_SOUND)
    let continuedProcessingTask = ContinuedProcessingTaskOptions.getData()
    
    return NotificationOptions(
      showNotification: showNotification,
      playSound: playSound,
      continuedProcessingTask: continuedProcessingTask
    )
  }
  
  static func setData(args: Dictionary<String, Any>) {
    let prefs = ForegroundTaskStorageProvider.current
    
    let showNotification = args[SHOW_NOTIFICATION] as? Bool ?? false
    let playSound = args[PLAY_SOUND] as? Bool ?? false

    prefs.set(showNotification, forKey: SHOW_NOTIFICATION)
    prefs.set(playSound, forKey: PLAY_SOUND)
    
    ContinuedProcessingTaskOptions.setData(args: args)
  }
  
  static func clearData() {
    let prefs = ForegroundTaskStorageProvider.current
    prefs.removeObject(forKey: SHOW_NOTIFICATION)
    prefs.removeObject(forKey: PLAY_SOUND)
    
    ContinuedProcessingTaskOptions.clearData()
  }
}

/// Options for an iOS 26+ `BGContinuedProcessingTask` submitted alongside the
/// foreground service.
struct ContinuedProcessingTaskOptions {
  let identifier: String
  let title: String
  let subtitle: String?
  let submissionStrategy: String

  static func getData() -> ContinuedProcessingTaskOptions? {
    let prefs = ForegroundTaskStorageProvider.current
    guard
      let dict = prefs.dictionary(forKey: CONTINUED_PROCESSING_TASK),
      let identifier = dict[CONTINUED_PROCESSING_TASK_IDENTIFIER] as? String,
      let title = dict[CONTINUED_PROCESSING_TASK_TITLE] as? String
    else {
      return nil
    }
    let subtitle = dict[CONTINUED_PROCESSING_TASK_SUBTITLE] as? String
    let strategy = dict[CONTINUED_PROCESSING_TASK_SUBMISSION_STRATEGY] as? String ?? "queue"
    return ContinuedProcessingTaskOptions(
      identifier: identifier,
      title: title,
      subtitle: subtitle,
      submissionStrategy: strategy
    )
  }

  static func setData(args: Dictionary<String, Any>) {
    let prefs = ForegroundTaskStorageProvider.current
    if let taskArgs = args[CONTINUED_PROCESSING_TASK] as? Dictionary<String, Any> {
      var persisted: [String: Any] = [:]
      if let identifier = taskArgs[CONTINUED_PROCESSING_TASK_IDENTIFIER] as? String {
        persisted[CONTINUED_PROCESSING_TASK_IDENTIFIER] = identifier
      }
      if let title = taskArgs[CONTINUED_PROCESSING_TASK_TITLE] as? String {
        persisted[CONTINUED_PROCESSING_TASK_TITLE] = title
      }
      if let subtitle = taskArgs[CONTINUED_PROCESSING_TASK_SUBTITLE] as? String {
        persisted[CONTINUED_PROCESSING_TASK_SUBTITLE] = subtitle
      }
      if let strategy = taskArgs[CONTINUED_PROCESSING_TASK_SUBMISSION_STRATEGY] as? String {
        persisted[CONTINUED_PROCESSING_TASK_SUBMISSION_STRATEGY] = strategy
      }
      prefs.set(persisted, forKey: CONTINUED_PROCESSING_TASK)
    } else {
      prefs.removeObject(forKey: CONTINUED_PROCESSING_TASK)
    }
  }

  static func clearData() {
    let prefs = ForegroundTaskStorageProvider.current
    prefs.removeObject(forKey: CONTINUED_PROCESSING_TASK)
  }
}
