import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:platform/platform.dart';

import 'flutter_foreground_task_controller.dart';
import 'flutter_foreground_task_platform_interface.dart';
import 'models/foreground_service_types.dart';
import 'models/foreground_task_options.dart';
import 'models/notification_button.dart';
import 'models/notification_icon.dart';
import 'models/notification_options.dart';
import 'models/notification_permission.dart';
import 'models/service_options.dart';
import 'task_handler.dart';
import 'utils/background_isolate_bootstrap.dart';
import 'utils/thread_id_probe.dart';

/// An implementation of [FlutterForegroundTaskPlatform] that uses method channels.
class MethodChannelFlutterForegroundTask extends FlutterForegroundTaskPlatform {
  @visibleForTesting
  final MethodChannel mMDChannel =
      const MethodChannel('flutter_foreground_task/methods');

  @visibleForTesting
  final MethodChannel mBGChannel =
      const MethodChannel('flutter_foreground_task/background');

  @visibleForTesting
  Platform platform = const LocalPlatform();

  // ====================== Service ======================

  @override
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
  }) async {
    final Map<String, dynamic> optionsJson = ServiceStartOptions(
      serviceId: serviceId,
      notificationId: notificationId,
      serviceTypes: serviceTypes,
      androidNotificationOptions: androidNotificationOptions,
      iosNotificationOptions: iosNotificationOptions,
      foregroundTaskOptions: foregroundTaskOptions,
      notificationContentTitle: notificationTitle,
      notificationContentText: notificationText,
      notificationIcon: notificationIcon,
      notificationButtons: notificationButtons,
      notificationInitialRoute: notificationInitialRoute,
      callback: callback,
    ).toJson(platform);

    await mMDChannel.invokeMethod('startService', optionsJson);
  }

  @override
  Future<void> restartService({String serviceId = 'default'}) async {
    await mMDChannel.invokeMethod('restartService', {'serviceId': serviceId});
  }

  @override
  Future<void> updateService({
    String serviceId = 'default',
    ForegroundTaskOptions? foregroundTaskOptions,
    String? notificationTitle,
    String? notificationText,
    NotificationIcon? notificationIcon,
    List<NotificationButton>? notificationButtons,
    String? notificationInitialRoute,
    Function? callback,
  }) async {
    final Map<String, dynamic> optionsJson = ServiceUpdateOptions(
      serviceId: serviceId,
      foregroundTaskOptions: foregroundTaskOptions,
      notificationContentTitle: notificationTitle,
      notificationContentText: notificationText,
      notificationIcon: notificationIcon,
      notificationButtons: notificationButtons,
      notificationInitialRoute: notificationInitialRoute,
      callback: callback,
    ).toJson(platform);

    await mMDChannel.invokeMethod('updateService', optionsJson);
  }

  @override
  Future<void> stopService({String serviceId = 'default'}) async {
    await mMDChannel.invokeMethod('stopService', {'serviceId': serviceId});
  }

  @override
  Future<bool> isRunningService({String serviceId = 'default'}) async {
    return await mMDChannel
        .invokeMethod('isRunningService', {'serviceId': serviceId});
  }

  @override
  Future<bool> get attachedActivity async {
    if (platform.isAndroid) {
      return await mMDChannel.invokeMethod('attachedActivity');
    }
    return true;
  }

  @override
  void setTaskHandler(TaskHandler handler) {
    // Binding the framework to the flutter engine.
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();

    // In backgroundIsolate mode the user's callback runs inside a nested
    // Dart isolate spawned by `foregroundTaskBackgroundIsolateBootstrap`.
    // That isolate does not own the secondary engine's background
    // method channel, so installing a handler via
    // `mBGChannel.setMethodCallHandler` would be a no-op: the
    // MethodChannel's messenger is bound to the bootstrap isolate, not
    // this one. Instead, the dispatcher translates SendPort messages
    // into TaskHandler method calls; we attach the handler to it.
    if (isInBackgroundTaskIsolate) {
      final BackgroundTaskDispatcher? dispatcher =
          activeBackgroundTaskDispatcher;
      if (dispatcher == null) {
        throw StateError(
          'setTaskHandler was called inside a background task isolate but '
          'no dispatcher is registered. This indicates the isolate was '
          'started outside of foregroundTaskBackgroundIsolateBootstrap, '
          'which is a plugin bug.',
        );
      }
      dispatcher.attachTaskHandler(handler);
      return;
    }

    // Set the method call handler for the background channel.
    mBGChannel.setMethodCallHandler((call) async {
      await onBackgroundChannel(call, handler);
    });

    mBGChannel.invokeMethod('start');
  }

  @visibleForTesting
  Future<void> onBackgroundChannel(MethodCall call, TaskHandler handler) async {
    final DateTime timestamp = DateTime.timestamp();

    switch (call.method) {
      case 'onServiceIdSet':
        final Object? arg = call.arguments;
        if (arg is String) {
          FlutterForegroundTaskController.setCurrentServiceId(arg);
        }
        break;
      case 'onStart':
        final TaskStarter starter = TaskStarter.fromIndex(call.arguments);
        await handler.onStart(timestamp, starter);
        break;
      case 'onRepeatEvent':
        handler.onRepeatEvent(timestamp);
        break;
      case 'onDestroy':
        final bool isTimeout = call.arguments ?? false;
        await handler.onDestroy(timestamp, isTimeout);
        break;
      case 'onReceiveData':
        dynamic data = call.arguments;
        if (data is List || data is Map || data is Set) {
          try {
            data = jsonDecode(jsonEncode(data));
          } catch (e, s) {
            dev.log('onReceiveData error: $e\n$s');
          }
        }
        handler.onReceiveData(data);
        break;
      case 'onNotificationButtonPressed':
        final String id = call.arguments.toString();
        handler.onNotificationButtonPressed(id);
        break;
      case 'onNotificationDismissed':
        handler.onNotificationDismissed();
        break;
      case 'onNotificationPressed':
        handler.onNotificationPressed();
        break;
    }
  }

  // =================== Communication ===================

  @override
  void sendDataToTask(Object data, {String serviceId = 'default'}) {
    mMDChannel.invokeMethod('sendData', {
      'serviceId': serviceId,
      'data': data,
    });
  }

  // ====================== Utility ======================

  @override
  void minimizeApp() {
    mMDChannel.invokeMethod('minimizeApp');
  }

  @override
  void launchApp([String? route]) {
    if (platform.isAndroid) {
      mMDChannel.invokeMethod('launchApp', route);
    }
  }

  @override
  void setOnLockScreenVisibility(bool isVisible) {
    if (platform.isAndroid) {
      mMDChannel.invokeMethod('setOnLockScreenVisibility', isVisible);
    }
  }

  @override
  Future<bool> get isAppOnForeground async {
    return await mMDChannel.invokeMethod('isAppOnForeground');
  }

  @override
  void wakeUpScreen() {
    if (platform.isAndroid) {
      mMDChannel.invokeMethod('wakeUpScreen');
    }
  }

  @override
  Future<bool> get isIgnoringBatteryOptimizations async {
    if (platform.isAndroid) {
      return await mMDChannel.invokeMethod('isIgnoringBatteryOptimizations');
    }
    return true;
  }

  @override
  Future<bool> openIgnoreBatteryOptimizationSettings() async {
    if (platform.isAndroid) {
      return await mMDChannel
          .invokeMethod('openIgnoreBatteryOptimizationSettings');
    }
    return true;
  }

  @override
  Future<bool> requestIgnoreBatteryOptimization() async {
    if (platform.isAndroid) {
      return await mMDChannel.invokeMethod('requestIgnoreBatteryOptimization');
    }
    return true;
  }

  @override
  Future<bool> get canDrawOverlays async {
    if (platform.isAndroid) {
      return await mMDChannel.invokeMethod('canDrawOverlays');
    }
    return true;
  }

  @override
  Future<bool> openSystemAlertWindowSettings() async {
    if (platform.isAndroid) {
      return await mMDChannel.invokeMethod('openSystemAlertWindowSettings');
    }
    return true;
  }

  @override
  Future<NotificationPermission> checkNotificationPermission() async {
    final int result =
        await mMDChannel.invokeMethod('checkNotificationPermission');
    return NotificationPermission.fromIndex(result);
  }

  @override
  Future<NotificationPermission> requestNotificationPermission() async {
    final int result =
        await mMDChannel.invokeMethod('requestNotificationPermission');
    return NotificationPermission.fromIndex(result);
  }

  @override
  Future<bool> get canScheduleExactAlarms async {
    if (platform.isAndroid) {
      return await mMDChannel.invokeMethod('canScheduleExactAlarms');
    }
    return true;
  }

  @override
  Future<bool> openAlarmsAndRemindersSettings() async {
    if (platform.isAndroid) {
      return await mMDChannel.invokeMethod('openAlarmsAndRemindersSettings');
    }
    return true;
  }

  // ======= iOS BGContinuedProcessingTask (iOS 26+) =======

  @override
  Future<void> updateIOSContinuedProcessingTaskProgress({
    required double progress,
  }) async {
    if (!platform.isIOS) {
      return;
    }
    final double clamped = progress.isNaN
        ? 0.0
        : (progress < 0.0 ? 0.0 : (progress > 1.0 ? 1.0 : progress));
    await mMDChannel.invokeMethod(
      'updateIOSContinuedProcessingTaskProgress',
      {'progress': clamped},
    );
  }

  @override
  Future<bool> get isIOSContinuedProcessingTaskSupported async {
    if (!platform.isIOS) {
      return false;
    }
    return await mMDChannel
            .invokeMethod<bool>('isIOSContinuedProcessingTaskSupported') ??
        false;
  }

  @override
  Future<int?> debugThreadId() async {
    // Runs inside the calling Dart isolate via `package:universal_ffi/ffi.dart`,
    // so it reports the OS thread currently owning that isolate regardless of
    // whether the task engine's UI thread is merged with the platform thread.
    //
    // The previous implementation round-tripped through a `MethodChannel`,
    // which always runs its handler on the target engine's platform task
    // runner -- the main thread on Android and iOS -- and therefore could not
    // distinguish `mergedEngine` from `dedicatedEngine`. See Bug #1 in
    // `documentation/merged_platform_ui_thread_mitigation.md`.
    return nativeThreadId();
  }
}
