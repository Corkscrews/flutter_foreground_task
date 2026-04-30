//
//  BackgroundServicePrefsKey.swift
//  flutter_foreground_task
//
//  Created by WOO JIN HWANG on 2021/08/11.
//

// service status
let BACKGROUND_SERVICE_ACTION = "backgroundServiceAction"

// notification options
let SHOW_NOTIFICATION = "showNotification"
let PLAY_SOUND = "playSound"

// iOS BGContinuedProcessingTask options (iOS 26+)
let CONTINUED_PROCESSING_TASK = "continuedProcessingTask"
let CONTINUED_PROCESSING_TASK_IDENTIFIER = "identifier"
let CONTINUED_PROCESSING_TASK_TITLE = "title"
let CONTINUED_PROCESSING_TASK_SUBTITLE = "subtitle"
let CONTINUED_PROCESSING_TASK_SUBMISSION_STRATEGY = "submissionStrategy"

// notification content
let NOTIFICATION_CONTENT_TITLE = "notificationContentTitle"
let NOTIFICATION_CONTENT_TEXT = "notificationContentText"
let NOTIFICATION_CONTENT_BUTTONS = "buttons"

// task options
let TASK_EVENT_ACTION = "taskEventAction" // new
let INTERVAL = "interval" // deprecated
let IS_ONCE_EVENT = "isOnceEvent" // deprecated
let EXECUTION_MODE = "executionMode"

// task data
let CALLBACK_HANDLE = "callbackHandle"
