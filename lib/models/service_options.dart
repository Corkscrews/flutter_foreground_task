import 'dart:ui';

import 'package:platform/platform.dart';

import '../utils/background_isolate_bootstrap.dart';
import 'foreground_service_types.dart';
import 'foreground_task_options.dart';
import 'notification_button.dart';
import 'notification_icon.dart';
import 'notification_options.dart';
import 'task_execution_mode.dart';

class ServiceStartOptions {
  const ServiceStartOptions({
    this.serviceId = 'default',
    this.notificationId,
    this.serviceTypes,
    required this.androidNotificationOptions,
    required this.iosNotificationOptions,
    required this.foregroundTaskOptions,
    required this.notificationContentTitle,
    required this.notificationContentText,
    this.notificationIcon,
    this.notificationButtons,
    this.notificationInitialRoute,
    this.callback,
  });

  final String serviceId;
  final int? notificationId;
  final List<ForegroundServiceTypes>? serviceTypes;
  final AndroidNotificationOptions androidNotificationOptions;
  final IOSNotificationOptions iosNotificationOptions;
  final ForegroundTaskOptions foregroundTaskOptions;
  final String notificationContentTitle;
  final String notificationContentText;
  final NotificationIcon? notificationIcon;
  final List<NotificationButton>? notificationButtons;
  final String? notificationInitialRoute;
  final Function? callback;

  Map<String, dynamic> toJson(Platform platform) {
    final Map<String, dynamic> json = {
      'serviceId': serviceId,
      'serviceTypes': serviceTypes?.map((e) => e.rawValue).toList(),
      ...foregroundTaskOptions.toJson(),
      'notificationContentTitle': notificationContentTitle,
      'notificationContentText': notificationContentText,
      'icon': notificationIcon?.toJson(),
      'buttons': notificationButtons?.map((e) => e.toJson()).toList(),
      'initialRoute': notificationInitialRoute,
    };

    if (notificationId != null) {
      json['notificationId'] = notificationId;
    }

    if (platform.isAndroid) {
      json.addAll(androidNotificationOptions.toJson());
    } else if (platform.isIOS) {
      json.addAll(iosNotificationOptions.toJson());
    }

    if (callback != null) {
      json['callbackHandle'] =
          PluginUtilities.getCallbackHandle(callback!)?.toRawHandle();
    }

    // When running in backgroundIsolate mode, the native side must
    // launch OUR bootstrap entrypoint inside the secondary FlutterEngine
    // instead of the user's callback. It still needs the user's handle
    // (passed above as `callbackHandle`) so the bootstrap can hand it
    // to the nested task isolate, but it also needs the bootstrap's
    // own handle as the function to invoke. We compute it here so the
    // native side does not have to hard-code a library URI.
    //
    // NOTE: the Android / iOS native plumbing that actually uses
    // `bootstrapCallbackHandle` is not yet in place -- native still
    // downgrades backgroundIsolate to mergedEngine with a warning.
    // This field is wired in advance so the Phase 2 native patches can
    // land without a coordinated Dart change.
    if (foregroundTaskOptions.executionMode ==
        TaskExecutionMode.backgroundIsolate) {
      final int? bootstrapHandle =
          PluginUtilities.getCallbackHandle(
                  foregroundTaskBackgroundIsolateBootstrap)
              ?.toRawHandle();
      if (bootstrapHandle != null) {
        json['bootstrapCallbackHandle'] = bootstrapHandle;
      }
    }

    return json;
  }
}

class ServiceUpdateOptions {
  const ServiceUpdateOptions({
    this.serviceId = 'default',
    required this.foregroundTaskOptions,
    required this.notificationContentTitle,
    required this.notificationContentText,
    this.notificationIcon,
    this.notificationButtons,
    this.notificationInitialRoute,
    this.callback,
  });

  final String serviceId;
  final ForegroundTaskOptions? foregroundTaskOptions;
  final String? notificationContentTitle;
  final String? notificationContentText;
  final NotificationIcon? notificationIcon;
  final List<NotificationButton>? notificationButtons;
  final String? notificationInitialRoute;
  final Function? callback;

  Map<String, dynamic> toJson(Platform platform) {
    final Map<String, dynamic> json = {
      'serviceId': serviceId,
      'notificationContentTitle': notificationContentTitle,
      'notificationContentText': notificationContentText,
      'icon': notificationIcon?.toJson(),
      'buttons': notificationButtons?.map((e) => e.toJson()).toList(),
      'initialRoute': notificationInitialRoute,
    };

    if (foregroundTaskOptions != null) {
      json.addAll(foregroundTaskOptions!.toJson());
    }

    if (callback != null) {
      json['callbackHandle'] =
          PluginUtilities.getCallbackHandle(callback!)?.toRawHandle();
    }

    final TaskExecutionMode? mode = foregroundTaskOptions?.executionMode;
    if (mode == TaskExecutionMode.backgroundIsolate) {
      final int? bootstrapHandle =
          PluginUtilities.getCallbackHandle(
                  foregroundTaskBackgroundIsolateBootstrap)
              ?.toRawHandle();
      if (bootstrapHandle != null) {
        json['bootstrapCallbackHandle'] = bootstrapHandle;
      }
    }

    return json;
  }
}
