import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:shared_preferences/shared_preferences.dart';

import 'flutter_foreground_task_platform_interface.dart';
import 'errors/service_already_started_exception.dart';
import 'errors/service_not_initialized_exception.dart';
import 'errors/service_not_started_exception.dart';
import 'errors/service_timeout_exception.dart';
import 'models/foreground_service_types.dart';
import 'models/foreground_task_options.dart';
import 'models/notification_button.dart';
import 'models/notification_icon.dart';
import 'models/notification_options.dart';
import 'models/service_request_result.dart';
import 'task_handler.dart';
import 'utils/utility.dart';

typedef DataCallback = void Function(Object data);

/// A controller for managing a single foreground service instance.
///
/// Use [FlutterForegroundTaskController.of] to obtain a controller for a
/// given service id. The controller caches instances so the same id always
/// returns the same controller.
///
/// The `"default"` id corresponds to the built-in [ForegroundService] and
/// is what [FlutterForegroundTask] uses under the hood for backward
/// compatibility.
class FlutterForegroundTaskController {
  FlutterForegroundTaskController._(this.id);

  /// The service identifier this controller manages.
  final String id;

  static final Map<String, FlutterForegroundTaskController> _instances = {};

  /// Returns the controller for the given [id], creating one if necessary.
  factory FlutterForegroundTaskController.of(String id) =>
      _instances.putIfAbsent(id, () => FlutterForegroundTaskController._(id));

  /// Returns the service id of the task isolate currently executing this
  /// code, or `"default"` when called from the UI isolate / before the
  /// service has finished starting.
  ///
  /// Set by the native side via the `onServiceIdSet` background channel
  /// call once the [ForegroundTask] starts.
  static String get currentServiceId => _currentServiceId;
  static String _currentServiceId = 'default';

  /// Internal: set by [MethodChannelFlutterForegroundTask.onBackgroundChannel]
  /// when the native side notifies this isolate of its service id.
  static void setCurrentServiceId(String id) {
    _currentServiceId = id;
  }

  // platform instance
  static FlutterForegroundTaskPlatform get _platform =>
      FlutterForegroundTaskPlatform.instance;

  // ====================== State ======================

  AndroidNotificationOptions? androidNotificationOptions;

  IOSNotificationOptions? iosNotificationOptions;

  ForegroundTaskOptions? foregroundTaskOptions;

  bool isInitialized = false;

  bool skipServiceResponseCheck = false;

  /// Resets this controller's state to allow for testing of service flow.
  void resetState() {
    androidNotificationOptions = null;
    iosNotificationOptions = null;
    foregroundTaskOptions = null;
    isInitialized = false;
    skipServiceResponseCheck = false;

    receivePort?.close();
    receivePort = null;
    streamSubscription?.cancel();
    streamSubscription = null;
    dataCallbacks.clear();

    // `currentServiceId` is shared process-wide; reset it to the default
    // so individual tests don't leak state across each other.
    _currentServiceId = 'default';
  }

  /// Initialize this controller's service configuration.
  void init({
    required AndroidNotificationOptions androidNotificationOptions,
    required IOSNotificationOptions iosNotificationOptions,
    required ForegroundTaskOptions foregroundTaskOptions,
  }) {
    this.androidNotificationOptions = androidNotificationOptions;
    this.iosNotificationOptions = iosNotificationOptions;
    this.foregroundTaskOptions = foregroundTaskOptions;
    isInitialized = true;
  }

  /// Start the foreground service.
  Future<ServiceRequestResult> startService({
    int? serviceId,
    List<ForegroundServiceTypes>? serviceTypes,
    required String notificationTitle,
    required String notificationText,
    NotificationIcon? notificationIcon,
    List<NotificationButton>? notificationButtons,
    String? notificationInitialRoute,
    Function? callback,
  }) async {
    try {
      if (!isInitialized) {
        throw ServiceNotInitializedException();
      }

      if (await isRunningService) {
        throw ServiceAlreadyStartedException();
      }

      await _platform.startService(
        serviceId: id,
        androidNotificationOptions: androidNotificationOptions!,
        iosNotificationOptions: iosNotificationOptions!,
        foregroundTaskOptions: foregroundTaskOptions!,
        notificationId: serviceId,
        serviceTypes: serviceTypes,
        notificationTitle: notificationTitle,
        notificationText: notificationText,
        notificationIcon: notificationIcon,
        notificationButtons: notificationButtons,
        notificationInitialRoute: notificationInitialRoute,
        callback: callback,
      );

      if (!skipServiceResponseCheck) {
        await checkServiceStateChange(target: true);
      }

      return const ServiceRequestSuccess();
    } catch (error) {
      return ServiceRequestFailure(error: error);
    }
  }

  /// Restart the foreground service.
  Future<ServiceRequestResult> restartService() async {
    try {
      if (!(await isRunningService)) {
        throw ServiceNotStartedException();
      }

      await _platform.restartService(serviceId: id);

      return const ServiceRequestSuccess();
    } catch (error) {
      return ServiceRequestFailure(error: error);
    }
  }

  /// Update the foreground service.
  Future<ServiceRequestResult> updateService({
    ForegroundTaskOptions? foregroundTaskOptions,
    String? notificationTitle,
    String? notificationText,
    NotificationIcon? notificationIcon,
    List<NotificationButton>? notificationButtons,
    String? notificationInitialRoute,
    Function? callback,
  }) async {
    try {
      if (!(await isRunningService)) {
        throw ServiceNotStartedException();
      }

      await _platform.updateService(
        serviceId: id,
        foregroundTaskOptions: foregroundTaskOptions,
        notificationText: notificationText,
        notificationTitle: notificationTitle,
        notificationIcon: notificationIcon,
        notificationButtons: notificationButtons,
        notificationInitialRoute: notificationInitialRoute,
        callback: callback,
      );

      return const ServiceRequestSuccess();
    } catch (error) {
      return ServiceRequestFailure(error: error);
    }
  }

  /// Stop the foreground service.
  Future<ServiceRequestResult> stopService() async {
    try {
      if (!(await isRunningService)) {
        throw ServiceNotStartedException();
      }

      await _platform.stopService(serviceId: id);

      if (!skipServiceResponseCheck) {
        await checkServiceStateChange(target: false);
      }

      return const ServiceRequestSuccess();
    } catch (error) {
      return ServiceRequestFailure(error: error);
    }
  }

  Future<void> checkServiceStateChange({required bool target}) async {
    final bool isCompleted = await Utility.instance.completedWithinDeadline(
      deadline: const Duration(seconds: 5),
      future: () async {
        return target == await isRunningService;
      },
    );

    if (!isCompleted) {
      throw ServiceTimeoutException();
    }
  }

  /// Returns whether this controller's foreground service is running.
  Future<bool> get isRunningService =>
      _platform.isRunningService(serviceId: id);

  /// Set up the task handler and start the foreground task.
  ///
  /// It must always be called from a top-level function, otherwise
  /// foreground task will not work.
  void setTaskHandler(TaskHandler handler) =>
      _platform.setTaskHandler(handler);

  // =================== Communication ===================

  ReceivePort? receivePort;

  StreamSubscription? streamSubscription;

  final List<DataCallback> dataCallbacks = [];

  String get _portName => 'flutter_foreground_task/isolateComPort/$id';

  /// Initialize port for communication between TaskHandler and UI.
  void initCommunicationPort() {
    final ReceivePort newReceivePort = ReceivePort();
    final SendPort newSendPort = newReceivePort.sendPort;

    IsolateNameServer.removePortNameMapping(_portName);
    if (IsolateNameServer.registerPortWithName(newSendPort, _portName)) {
      streamSubscription?.cancel();
      receivePort?.close();

      receivePort = newReceivePort;
      streamSubscription = receivePort?.listen((data) {
        for (final DataCallback callback in dataCallbacks.toList()) {
          callback.call(data);
        }
      });
    }
  }

  /// Add a callback to receive data sent from the [TaskHandler].
  void addTaskDataCallback(DataCallback callback) {
    if (!dataCallbacks.contains(callback)) {
      dataCallbacks.add(callback);
    }
  }

  /// Remove a callback to receive data sent from the [TaskHandler].
  void removeTaskDataCallback(DataCallback callback) {
    dataCallbacks.remove(callback);
  }

  /// Send data to [TaskHandler].
  void sendDataToTask(Object data) =>
      _platform.sendDataToTask(data, serviceId: id);

  /// Send data to main isolate.
  void sendDataToMain(Object data) {
    final SendPort? sendPort =
        IsolateNameServer.lookupPortByName(_portName);
    sendPort?.send(data);
  }

  // ====================== Storage ======================

  static const String _kPrefsKeyPrefix =
      'com.pravera.flutter_foreground_task.prefs.';

  /// Get the stored data with [key].
  Future<T?> getData<T>({required String key}) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final Object? data = prefs.get(_kPrefsKeyPrefix + key);

    return (data is T) ? data : null;
  }

  /// Get all stored data.
  Future<Map<String, Object>> getAllData() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final Map<String, Object> dataList = {};
    for (final String prefsKey in prefs.getKeys()) {
      if (prefsKey.contains(_kPrefsKeyPrefix)) {
        final Object? data = prefs.get(prefsKey);
        if (data != null) {
          final String originKey = prefsKey.replaceAll(_kPrefsKeyPrefix, '');
          dataList[originKey] = data;
        }
      }
    }

    return dataList;
  }

  /// Save data with [key].
  Future<bool> saveData({
    required String key,
    required Object value,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    final String prefsKey = _kPrefsKeyPrefix + key;
    if (value is int) {
      return prefs.setInt(prefsKey, value);
    } else if (value is double) {
      return prefs.setDouble(prefsKey, value);
    } else if (value is String) {
      return prefs.setString(prefsKey, value);
    } else if (value is bool) {
      return prefs.setBool(prefsKey, value);
    } else {
      return false;
    }
  }

  /// Remove data with [key].
  Future<bool> removeData({required String key}) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    return prefs.remove(_kPrefsKeyPrefix + key);
  }

  /// Clears all stored data.
  Future<bool> clearAllData() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.reload();

    for (final String prefsKey in prefs.getKeys()) {
      if (prefsKey.contains(_kPrefsKeyPrefix)) {
        await prefs.remove(prefsKey);
      }
    }

    return true;
  }
}
