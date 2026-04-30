import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'flutter_foreground_task_method_channel.dart';
import 'models/foreground_service_types.dart';
import 'models/foreground_task_options.dart';
import 'models/notification_button.dart';
import 'models/notification_icon.dart';
import 'models/notification_options.dart';
import 'models/notification_permission.dart';
import 'task_handler.dart';

abstract class FlutterForegroundTaskPlatform extends PlatformInterface {
  /// Constructs a FlutterForegroundTaskPlatform.
  FlutterForegroundTaskPlatform() : super(token: _token);

  static final Object _token = Object();

  static FlutterForegroundTaskPlatform _instance =
      MethodChannelFlutterForegroundTask();

  /// The default instance of [FlutterForegroundTaskPlatform] to use.
  ///
  /// Defaults to [MethodChannelFlutterForegroundTask].
  static FlutterForegroundTaskPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [FlutterForegroundTaskPlatform] when
  /// they register themselves.
  static set instance(FlutterForegroundTaskPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  // ====================== Service ======================

  Future<void> startService({
    required AndroidNotificationOptions androidNotificationOptions,
    required IOSNotificationOptions iosNotificationOptions,
    required ForegroundTaskOptions foregroundTaskOptions,
    String serviceId = 'default',
    int? notificationId,
    List<ForegroundServiceTypes>? serviceTypes,
    required String notificationTitle,
    required String notificationText,
    NotificationIcon? notificationIcon,
    List<NotificationButton>? notificationButtons,
    String? notificationInitialRoute,
    Function? callback,
  }) {
    throw UnimplementedError('startService() has not been implemented.');
  }

  Future<void> restartService({String serviceId = 'default'}) {
    throw UnimplementedError('restartService() has not been implemented.');
  }

  Future<void> updateService({
    String serviceId = 'default',
    ForegroundTaskOptions? foregroundTaskOptions,
    String? notificationTitle,
    String? notificationText,
    NotificationIcon? notificationIcon,
    List<NotificationButton>? notificationButtons,
    String? notificationInitialRoute,
    Function? callback,
  }) {
    throw UnimplementedError('updateService() has not been implemented.');
  }

  Future<void> stopService({String serviceId = 'default'}) {
    throw UnimplementedError('stopService() has not been implemented.');
  }

  Future<bool> isRunningService({String serviceId = 'default'}) {
    throw UnimplementedError('isRunningService has not been implemented.');
  }

  Future<bool> get attachedActivity {
    throw UnimplementedError('attachedActivity has not been implemented.');
  }

  void setTaskHandler(TaskHandler handler) {
    throw UnimplementedError('setTaskHandler() has not been implemented.');
  }

  // =================== Communication ===================

  void sendDataToTask(Object data, {String serviceId = 'default'}) {
    throw UnimplementedError('sendDataToTask() has not been implemented.');
  }

  // ====================== Utility ======================

  void minimizeApp() {
    throw UnimplementedError('minimizeApp() has not been implemented.');
  }

  void launchApp([String? route]) {
    throw UnimplementedError('launchApp() has not been implemented.');
  }

  void setOnLockScreenVisibility(bool isVisible) {
    throw UnimplementedError(
        'setOnLockScreenVisibility() has not been implemented.');
  }

  Future<bool> get isAppOnForeground {
    throw UnimplementedError('isAppOnForeground has not been implemented.');
  }

  void wakeUpScreen() {
    throw UnimplementedError('wakeUpScreen() has not been implemented.');
  }

  Future<bool> get isIgnoringBatteryOptimizations {
    throw UnimplementedError(
        'isIgnoringBatteryOptimizations has not been implemented.');
  }

  Future<bool> openIgnoreBatteryOptimizationSettings() {
    throw UnimplementedError(
        'openIgnoreBatteryOptimizationSettings() has not been implemented.');
  }

  Future<bool> requestIgnoreBatteryOptimization() {
    throw UnimplementedError(
        'requestIgnoreBatteryOptimization() has not been implemented.');
  }

  Future<bool> get canDrawOverlays {
    throw UnimplementedError('canDrawOverlays has not been implemented.');
  }

  Future<bool> openSystemAlertWindowSettings() {
    throw UnimplementedError(
        'openSystemAlertWindowSettings() has not been implemented.');
  }

  Future<NotificationPermission> checkNotificationPermission() {
    throw UnimplementedError(
        'checkNotificationPermission() has not been implemented.');
  }

  Future<NotificationPermission> requestNotificationPermission() {
    throw UnimplementedError(
        'requestNotificationPermission() has not been implemented.');
  }

  Future<bool> get canScheduleExactAlarms {
    throw UnimplementedError(
        'canScheduleExactAlarms has not been implemented.');
  }

  Future<bool> openAlarmsAndRemindersSettings() {
    throw UnimplementedError(
        'openAlarmsAndRemindersSettings() has not been implemented.');
  }

  // ======= iOS BGContinuedProcessingTask (iOS 26+) =======

  Future<void> updateIOSContinuedProcessingTaskProgress({
    required double progress,
  }) {
    throw UnimplementedError(
        'updateIOSContinuedProcessingTaskProgress() has not been implemented.');
  }

  Future<bool> get isIOSContinuedProcessingTaskSupported {
    throw UnimplementedError(
        'isIOSContinuedProcessingTaskSupported has not been implemented.');
  }

  // ======= Debug helpers =======

  /// Returns the OS thread id of the Dart isolate that invoked this call.
  ///
  /// Implemented via `package:universal_ffi/ffi.dart` so the probe runs inside
  /// the calling isolate (no platform-channel round-trip):
  ///
  ///  * Android: `gettid()` from `libc.so`.
  ///  * iOS / macOS: `pthread_mach_thread_np(pthread_self())`.
  ///  * Other platforms: `null`.
  ///
  /// Use this from the UI isolate and from inside `TaskHandler.onStart` to
  /// verify which [TaskExecutionMode] is actually in effect: matching values
  /// means both isolates run on the same OS thread (merged), different
  /// values means they are on separate threads. See
  /// `documentation/threading_model.md` for examples and
  /// `documentation/merged_platform_ui_thread_mitigation.md` (Bug #1) for
  /// why a `MethodChannel`-based probe would give the wrong answer here.
  Future<int?> debugThreadId() {
    throw UnimplementedError('debugThreadId() has not been implemented.');
  }
}
