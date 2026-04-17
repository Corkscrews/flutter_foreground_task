//
//  ForegroundTaskData.swift
//  flutter_foreground_task
//
//  Created by Woo Jin Hwang on 9/24/24.
//

import Foundation

struct ForegroundTaskData {
  let callbackHandle: Int64?
  
  static func getData() -> ForegroundTaskData {
    let prefs = ForegroundTaskStorageProvider.current
    
    let callbackHandle = prefs.object(forKey: CALLBACK_HANDLE) as? Int64
    
    return ForegroundTaskData(callbackHandle: callbackHandle)
  }
  
  static func setData(args: Dictionary<String, Any>) {
    let prefs = ForegroundTaskStorageProvider.current
    
    prefs.removeObject(forKey: CALLBACK_HANDLE)
    if let callbackHandle = args[CALLBACK_HANDLE] as? Int64 {
      prefs.set(callbackHandle, forKey: CALLBACK_HANDLE)
    }
  }
  
  static func updateData(args: Dictionary<String, Any>) {
    let prefs = ForegroundTaskStorageProvider.current
    
    if let callbackHandle = args[CALLBACK_HANDLE] as? Int64 {
      prefs.set(callbackHandle, forKey: CALLBACK_HANDLE)
    }
  }
  
  static func clearData() {
    let prefs = ForegroundTaskStorageProvider.current
    prefs.removeObject(forKey: CALLBACK_HANDLE)
  }
}
