import 'dart:async';
import 'dart:isolate';

import 'package:flutter/widgets.dart';

import 'flutter_foreground_task_controller.dart';
import 'flutter_foreground_task_platform_interface.dart';
import 'models/foreground_service_types.dart';
import 'models/foreground_task_options.dart';
import 'models/notification_button.dart';
import 'models/notification_icon.dart';
import 'models/notification_options.dart';
import 'models/notification_permission.dart';
import 'models/service_request_result.dart';
import 'task_handler.dart';

export 'errors/service_already_started_exception.dart';
export 'errors/service_not_initialized_exception.dart';
export 'errors/service_not_started_exception.dart';
export 'errors/service_timeout_exception.dart';
export 'flutter_foreground_task_controller.dart';
export 'models/foreground_service_types.dart';
export 'models/foreground_task_event_action.dart';
export 'models/foreground_task_options.dart';
export 'models/notification_button.dart';
export 'models/notification_channel_importance.dart';
export 'models/notification_icon.dart';
export 'models/notification_options.dart';
export 'models/notification_permission.dart';
export 'models/notification_priority.dart';
export 'models/notification_visibility.dart';
export 'models/service_request_result.dart';
export 'models/task_execution_mode.dart';
export 'ui/with_foreground_task.dart';
export 'task_handler.dart';

typedef DataCallback = void Function(Object data);

/// A class that implements foreground task and provides useful utilities.
///
/// All service-related static methods delegate to the `"default"` instance
/// of [FlutterForegroundTaskController]. For multi-service usage, obtain a
/// controller with [FlutterForegroundTaskController.of].
class FlutterForegroundTask {
  // The default controller backing this static API.
  static FlutterForegroundTaskController get _default =>
      FlutterForegroundTaskController.of('default');

  /// Returns the service id of the foreground service running in the
  /// current isolate.
  ///
  /// Inside a [TaskHandler] this is set by the native side immediately
  /// after the isolate starts (via the background method channel), and
  /// reflects the service id passed to
  /// [FlutterForegroundTaskController.startService].
  ///
  /// Outside of a task isolate (i.e. from the UI isolate), this always
  /// returns `"default"` and should not be used.
  static String get currentServiceId =>
      FlutterForegroundTaskController.currentServiceId;

  // ====================== Service ======================

  @visibleForTesting
  static AndroidNotificationOptions? get androidNotificationOptions =>
      _default.androidNotificationOptions;

  @visibleForTesting
  static set androidNotificationOptions(AndroidNotificationOptions? v) =>
      _default.androidNotificationOptions = v;

  @visibleForTesting
  static IOSNotificationOptions? get iosNotificationOptions =>
      _default.iosNotificationOptions;

  @visibleForTesting
  static set iosNotificationOptions(IOSNotificationOptions? v) =>
      _default.iosNotificationOptions = v;

  @visibleForTesting
  static ForegroundTaskOptions? get foregroundTaskOptions =>
      _default.foregroundTaskOptions;

  @visibleForTesting
  static set foregroundTaskOptions(ForegroundTaskOptions? v) =>
      _default.foregroundTaskOptions = v;

  @visibleForTesting
  static bool get isInitialized => _default.isInitialized;

  @visibleForTesting
  static set isInitialized(bool v) => _default.isInitialized = v;

  @visibleForTesting
  static bool get skipServiceResponseCheck =>
      _default.skipServiceResponseCheck;

  @visibleForTesting
  static set skipServiceResponseCheck(bool v) =>
      _default.skipServiceResponseCheck = v;

  // platform instance: MethodChannelFlutterForegroundTask
  static FlutterForegroundTaskPlatform get _platform =>
      FlutterForegroundTaskPlatform.instance;

  /// Resets class's static values to allow for testing of service flow.
  @visibleForTesting
  static void resetStatic() {
    _default.resetState();
  }

  /// Initialize the [FlutterForegroundTask].
  static void init({
    required AndroidNotificationOptions androidNotificationOptions,
    required IOSNotificationOptions iosNotificationOptions,
    required ForegroundTaskOptions foregroundTaskOptions,
  }) {
    _default.init(
      androidNotificationOptions: androidNotificationOptions,
      iosNotificationOptions: iosNotificationOptions,
      foregroundTaskOptions: foregroundTaskOptions,
    );
  }

  /// Start the foreground service.
  static Future<ServiceRequestResult> startService({
    int? serviceId,
    List<ForegroundServiceTypes>? serviceTypes,
    required String notificationTitle,
    required String notificationText,
    NotificationIcon? notificationIcon,
    List<NotificationButton>? notificationButtons,
    String? notificationInitialRoute,
    Function? callback,
  }) {
    return _default.startService(
      serviceId: serviceId,
      serviceTypes: serviceTypes,
      notificationTitle: notificationTitle,
      notificationText: notificationText,
      notificationIcon: notificationIcon,
      notificationButtons: notificationButtons,
      notificationInitialRoute: notificationInitialRoute,
      callback: callback,
    );
  }

  /// Restart the foreground service.
  static Future<ServiceRequestResult> restartService() {
    return _default.restartService();
  }

  /// Update the foreground service.
  static Future<ServiceRequestResult> updateService({
    ForegroundTaskOptions? foregroundTaskOptions,
    String? notificationTitle,
    String? notificationText,
    NotificationIcon? notificationIcon,
    List<NotificationButton>? notificationButtons,
    String? notificationInitialRoute,
    Function? callback,
  }) {
    return _default.updateService(
      foregroundTaskOptions: foregroundTaskOptions,
      notificationTitle: notificationTitle,
      notificationText: notificationText,
      notificationIcon: notificationIcon,
      notificationButtons: notificationButtons,
      notificationInitialRoute: notificationInitialRoute,
      callback: callback,
    );
  }

  /// Stop the foreground service.
  static Future<ServiceRequestResult> stopService() {
    return _default.stopService();
  }

  @visibleForTesting
  static Future<void> checkServiceStateChange({required bool target}) {
    return _default.checkServiceStateChange(target: target);
  }

  /// Returns whether the foreground service is running.
  static Future<bool> get isRunningService => _default.isRunningService;

  /// Set up the task handler and start the foreground task.
  ///
  /// It must always be called from a top-level function, otherwise foreground task will not work.
  static void setTaskHandler(TaskHandler handler) =>
      _platform.setTaskHandler(handler);

  // =================== Communication ===================

  @visibleForTesting
  static ReceivePort? get receivePort => _default.receivePort;

  @visibleForTesting
  static set receivePort(ReceivePort? v) => _default.receivePort = v;

  @visibleForTesting
  static StreamSubscription? get streamSubscription =>
      _default.streamSubscription;

  @visibleForTesting
  static set streamSubscription(StreamSubscription? v) =>
      _default.streamSubscription = v;

  @visibleForTesting
  static List<DataCallback> get dataCallbacks => _default.dataCallbacks;

  /// Initialize port for communication between TaskHandler and UI.
  static void initCommunicationPort() {
    _default.initCommunicationPort();
  }

  /// Add a callback to receive data sent from the [TaskHandler].
  static void addTaskDataCallback(DataCallback callback) {
    _default.addTaskDataCallback(callback);
  }

  /// Remove a callback to receive data sent from the [TaskHandler].
  static void removeTaskDataCallback(DataCallback callback) {
    _default.removeTaskDataCallback(callback);
  }

  /// Send data to [TaskHandler].
  static void sendDataToTask(Object data) => _default.sendDataToTask(data);

  /// Send data to the main isolate.
  ///
  /// When called from inside a [TaskHandler] this automatically routes to
  /// the controller whose service id matches the isolate's own service id,
  /// so multi-service setups work without any extra plumbing.
  static void sendDataToMain(Object data) {
    FlutterForegroundTaskController.of(currentServiceId).sendDataToMain(data);
  }

  // ====================== Storage ======================

  /// Get the stored data with [key].
  static Future<T?> getData<T>({required String key}) =>
      _default.getData<T>(key: key);

  /// Get all stored data.
  static Future<Map<String, Object>> getAllData() => _default.getAllData();

  /// Save data with [key].
  static Future<bool> saveData({
    required String key,
    required Object value,
  }) =>
      _default.saveData(key: key, value: value);

  /// Remove data with [key].
  static Future<bool> removeData({required String key}) =>
      _default.removeData(key: key);

  /// Clears all stored data.
  static Future<bool> clearAllData() => _default.clearAllData();

  // ====================== Utility ======================

  /// Minimize the app to the background.
  static void minimizeApp() => _platform.minimizeApp();

  /// Launch the app at [route] if it is not running otherwise open it.
  ///
  /// It is also possible to pass a route to this function but the route will only
  /// be loaded if the app is not already running.
  ///
  /// This function requires the "android.permission.SYSTEM\_ALERT\_WINDOW" permission and
  /// requires using the `openSystemAlertWindowSettings()` function to grant the permission.
  static void launchApp([String? route]) => _platform.launchApp(route);

  /// Toggles lockScreen visibility.
  static void setOnLockScreenVisibility(bool isVisible) =>
      _platform.setOnLockScreenVisibility(isVisible);

  /// Returns whether the app is in the foreground.
  static Future<bool> get isAppOnForeground => _platform.isAppOnForeground;

  /// Wake up the screen of a device that is turned off.
  static void wakeUpScreen() => _platform.wakeUpScreen();

  /// Returns whether the app has been excluded from battery optimization.
  static Future<bool> get isIgnoringBatteryOptimizations =>
      _platform.isIgnoringBatteryOptimizations;

  /// Open the settings page where you can set ignore battery optimization.
  static Future<bool> openIgnoreBatteryOptimizationSettings() =>
      _platform.openIgnoreBatteryOptimizationSettings();

  /// Request to ignore battery optimization.
  ///
  /// This function requires the "android.permission.REQUEST\_IGNORE\_BATTERY\_OPTIMIZATIONS" permission.
  static Future<bool> requestIgnoreBatteryOptimization() =>
      _platform.requestIgnoreBatteryOptimization();

  /// Returns whether the "android.permission.SYSTEM\_ALERT\_WINDOW" permission is granted.
  static Future<bool> get canDrawOverlays => _platform.canDrawOverlays;

  /// Open the settings page where you can allow/deny the "android.permission.SYSTEM\_ALERT\_WINDOW" permission.
  static Future<bool> openSystemAlertWindowSettings() =>
      _platform.openSystemAlertWindowSettings();

  /// Returns notification permission status.
  static Future<NotificationPermission> checkNotificationPermission() =>
      _platform.checkNotificationPermission();

  /// Request notification permission.
  static Future<NotificationPermission> requestNotificationPermission() =>
      _platform.requestNotificationPermission();

  /// Returns whether the "android.permission.SCHEDULE\_EXACT\_ALARM" permission is granted.
  static Future<bool> get canScheduleExactAlarms =>
      _platform.canScheduleExactAlarms;

  /// Open the alarms & reminders settings page.
  ///
  /// Use this utility only if you provide services that require long-term survival,
  /// such as exact alarm service, healthcare service, or Bluetooth communication.
  ///
  /// This utility requires the "android.permission.SCHEDULE\_EXACT\_ALARM" permission.
  /// Using this permission may make app distribution difficult due to Google policy.
  static Future<bool> openAlarmsAndRemindersSettings() =>
      _platform.openAlarmsAndRemindersSettings();

  // ======= iOS BGContinuedProcessingTask (iOS 26+) =======

  /// Updates the progress reported to the iOS `BGContinuedProcessingTask`
  /// submitted when the service started.
  ///
  /// [progress] must be in the range `0.0` (just started) to `1.0` (done) and
  /// is clamped automatically. Call this method at least once per reporting
  /// interval -- the system will expire a continued processing task that stops
  /// reporting progress.
  ///
  /// This is a no-op on Android and on iOS versions prior to 26, as well as
  /// when the service was started without
  /// [IOSContinuedProcessingTaskOptions].
  static Future<void> updateIOSContinuedProcessingTaskProgress({
    required double progress,
  }) =>
      _platform.updateIOSContinuedProcessingTaskProgress(progress: progress);

  /// Returns whether the current iOS version supports
  /// `BGContinuedProcessingTask` (iOS 26+).
  ///
  /// Always returns `false` on Android and on iOS versions prior to 26.
  static Future<bool> get isIOSContinuedProcessingTaskSupported =>
      _platform.isIOSContinuedProcessingTaskSupported;

  // ============== Debug helpers ==============

  /// Returns the OS thread id of the Dart isolate that invoked this call.
  ///
  /// The probe runs in-process via `package:universal_ffi/ffi.dart`, so when
  /// called from the UI
  /// isolate it reports the UI isolate's OS thread, and when called from
  /// inside a `TaskHandler` it reports the task isolate's OS thread.
  ///
  /// Use this to diagnose which [TaskExecutionMode] is actually in effect:
  ///
  /// ```dart
  /// final uiTid = await FlutterForegroundTask.debugThreadId();
  /// // Inside TaskHandler.onStart:
  /// final taskTid = await FlutterForegroundTask.debugThreadId();
  /// // uiTid == taskTid  -> merged (same OS thread)
  /// // uiTid != taskTid  -> dedicated OS thread
  /// ```
  ///
  /// On Android this returns `gettid()`, on iOS / macOS the `mach_port_t`
  /// from `pthread_mach_thread_np(pthread_self())`, and `null` on platforms
  /// where the probe is not implemented (Linux/Windows desktop, web).
  static Future<int?> debugThreadId() => _platform.debugThreadId();
}
