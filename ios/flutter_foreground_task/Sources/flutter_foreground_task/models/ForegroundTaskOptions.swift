//
//  ForegroundTaskOptions.swift
//  flutter_foreground_task
//
//  Created by Woo Jin Hwang on 9/24/24.
//

import Foundation

struct ForegroundTaskOptions {
  let eventAction: ForegroundTaskEventAction
  let executionMode: TaskExecutionMode
  
  static func getData() -> ForegroundTaskOptions {
    let prefs = ForegroundTaskStorageProvider.current
    
    let eventActionJsonString = prefs.string(forKey: TASK_EVENT_ACTION)
    let eventAction: ForegroundTaskEventAction
    if eventActionJsonString != nil {
      eventAction = ForegroundTaskEventAction.fromJsonString(eventActionJsonString!)
    } else {
      // for deprecated api
      let oldIsOnceEvent = prefs.bool(forKey: IS_ONCE_EVENT)
      let oldInterval = prefs.integer(forKey: INTERVAL)
      if oldIsOnceEvent {
        eventAction = ForegroundTaskEventAction(type: .ONCE, interval: oldInterval)
      } else {
        eventAction = ForegroundTaskEventAction(type: .REPEAT, interval: oldInterval)
      }
    }

    let executionMode = TaskExecutionMode.fromRawValue(prefs.string(forKey: EXECUTION_MODE))
    
    return ForegroundTaskOptions(eventAction: eventAction, executionMode: executionMode)
  }
  
  static func setData(args: Dictionary<String, Any>) {
    let prefs = ForegroundTaskStorageProvider.current
    
    if let eventActionJson = args[TASK_EVENT_ACTION] as? Dictionary<String, Any> {
      if let eventActionJsonData = try? JSONSerialization.data(withJSONObject: eventActionJson, options: []) {
        if let eventActionJsonString = String(data: eventActionJsonData, encoding: .utf8) {
          prefs.set(eventActionJsonString, forKey: TASK_EVENT_ACTION)
        }
      }
    }

    let executionMode = args[EXECUTION_MODE] as? String ?? TaskExecutionMode.mergedEngine.rawValue
    prefs.set(executionMode, forKey: EXECUTION_MODE)
  }
  
  static func updateData(args: Dictionary<String, Any>) {
    let prefs = ForegroundTaskStorageProvider.current
    
    if let eventActionJson = args[TASK_EVENT_ACTION] as? Dictionary<String, Any> {
      if let eventActionJsonData = try? JSONSerialization.data(withJSONObject: eventActionJson, options: []) {
        if let eventActionJsonString = String(data: eventActionJsonData, encoding: .utf8) {
          prefs.set(eventActionJsonString, forKey: TASK_EVENT_ACTION)
        }
      }
    }

    if let executionMode = args[EXECUTION_MODE] as? String {
      prefs.set(executionMode, forKey: EXECUTION_MODE)
    }
  }
  
  static func clearData() {
    let prefs = ForegroundTaskStorageProvider.current
    prefs.removeObject(forKey: TASK_EVENT_ACTION) // new
    prefs.removeObject(forKey: INTERVAL) // deprecated
    prefs.removeObject(forKey: IS_ONCE_EVENT) // deprecated
    prefs.removeObject(forKey: EXECUTION_MODE)
  }
}
