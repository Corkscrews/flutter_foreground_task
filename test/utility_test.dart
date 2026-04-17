import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_method_channel.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform/platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MethodChannelFlutterForegroundTask platformChannel;
  late UtilityMethodCallHandler methodCallHandler;

  setUp(() {
    platformChannel = MethodChannelFlutterForegroundTask();
    FlutterForegroundTaskPlatform.instance = platformChannel;
    FlutterForegroundTask.resetStatic();

    methodCallHandler =
        UtilityMethodCallHandler(() => platformChannel.platform);

    // method channel
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      platformChannel.mMDChannel,
      methodCallHandler.onMethodCall,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platformChannel.mMDChannel, null);
  });

  group('Android', () {
    const String platform = Platform.android;

    test('minimizeApp', () {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      FlutterForegroundTask.minimizeApp();
      expect(
        methodCallHandler.log.last,
        isMethodCall(UtilityMethod.minimizeApp, arguments: null),
      );
    });

    test('launchApp', () {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      FlutterForegroundTask.launchApp();
      expect(
        methodCallHandler.log.last,
        isMethodCall(UtilityMethod.launchApp, arguments: null),
      );

      FlutterForegroundTask.launchApp('/root');
      expect(
        methodCallHandler.log.last,
        isMethodCall(UtilityMethod.launchApp, arguments: '/root'),
      );
    });

    test('setOnLockScreenVisibility', () {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      FlutterForegroundTask.setOnLockScreenVisibility(true);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.setOnLockScreenVisibility,
          arguments: true,
        ),
      );

      FlutterForegroundTask.setOnLockScreenVisibility(false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.setOnLockScreenVisibility,
          arguments: false,
        ),
      );
    });

    test('isAppOnForeground', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result = await FlutterForegroundTask.isAppOnForeground;
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(UtilityMethod.isAppOnForeground, arguments: null),
      );
    });

    test('wakeUpScreen', () {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      FlutterForegroundTask.wakeUpScreen();
      expect(
        methodCallHandler.log.last,
        isMethodCall(UtilityMethod.wakeUpScreen, arguments: null),
      );
    });

    test('isIgnoringBatteryOptimizations', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.isIgnoringBatteryOptimizations;
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.isIgnoringBatteryOptimizations,
          arguments: null,
        ),
      );
    });

    test('openIgnoreBatteryOptimizationSettings', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.openIgnoreBatteryOptimizationSettings();
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.openIgnoreBatteryOptimizationSettings,
          arguments: null,
        ),
      );
    });

    test('requestIgnoreBatteryOptimization', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.requestIgnoreBatteryOptimization,
          arguments: null,
        ),
      );
    });

    test('canDrawOverlays', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result = await FlutterForegroundTask.canDrawOverlays;
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(UtilityMethod.canDrawOverlays, arguments: null),
      );
    });

    test('openSystemAlertWindowSettings', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.openSystemAlertWindowSettings();
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.openSystemAlertWindowSettings,
          arguments: null,
        ),
      );
    });

    test('checkNotificationPermission', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final NotificationPermission permission =
          await FlutterForegroundTask.checkNotificationPermission();
      expect(permission, NotificationPermission.granted);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.checkNotificationPermission,
          arguments: null,
        ),
      );
    });

    test('requestNotificationPermission', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final NotificationPermission permission =
          await FlutterForegroundTask.requestNotificationPermission();
      expect(permission, NotificationPermission.granted);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.requestNotificationPermission,
          arguments: null,
        ),
      );
    });

    test('canScheduleExactAlarms', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result = await FlutterForegroundTask.canScheduleExactAlarms;
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(UtilityMethod.canScheduleExactAlarms, arguments: null),
      );
    });

    test('openAlarmsAndRemindersSettings', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.openAlarmsAndRemindersSettings();
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.openAlarmsAndRemindersSettings,
          arguments: null,
        ),
      );
    });

    test('updateIOSContinuedProcessingTaskProgress (no-op on Android)',
        () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      await FlutterForegroundTask.updateIOSContinuedProcessingTaskProgress(
        progress: 0.5,
      );
      expect(methodCallHandler.log, isEmpty);
    });

    test('isIOSContinuedProcessingTaskSupported (always false on Android)',
        () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.isIOSContinuedProcessingTaskSupported;
      expect(result, false);
      expect(methodCallHandler.log, isEmpty);
    });
  });

  group('iOS', () {
    const String platform = Platform.iOS;

    test('minimizeApp', () {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      FlutterForegroundTask.minimizeApp();
      expect(
        methodCallHandler.log.last,
        isMethodCall(UtilityMethod.minimizeApp, arguments: null),
      );
    });

    test('launchApp', () {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      FlutterForegroundTask.launchApp();
      expect(methodCallHandler.log, isEmpty);

      FlutterForegroundTask.launchApp('/root');
      expect(methodCallHandler.log, isEmpty);
    });

    test('setOnLockScreenVisibility', () {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      FlutterForegroundTask.setOnLockScreenVisibility(true);
      expect(methodCallHandler.log, isEmpty);

      FlutterForegroundTask.setOnLockScreenVisibility(false);
      expect(methodCallHandler.log, isEmpty);
    });

    test('isAppOnForeground', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result = await FlutterForegroundTask.isAppOnForeground;
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(UtilityMethod.isAppOnForeground, arguments: null),
      );
    });

    test('wakeUpScreen', () {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      FlutterForegroundTask.wakeUpScreen();
      expect(methodCallHandler.log, isEmpty);
    });

    test('isIgnoringBatteryOptimizations', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.isIgnoringBatteryOptimizations;
      expect(result, true);
      expect(methodCallHandler.log, isEmpty);
    });

    test('openIgnoreBatteryOptimizationSettings', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.openIgnoreBatteryOptimizationSettings();
      expect(result, true);
      expect(methodCallHandler.log, isEmpty);
    });

    test('requestIgnoreBatteryOptimization', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.requestIgnoreBatteryOptimization();
      expect(result, true);
      expect(methodCallHandler.log, isEmpty);
    });

    test('canDrawOverlays', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result = await FlutterForegroundTask.canDrawOverlays;
      expect(result, true);
      expect(methodCallHandler.log, isEmpty);
    });

    test('openSystemAlertWindowSettings', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.openSystemAlertWindowSettings();
      expect(result, true);
      expect(methodCallHandler.log, isEmpty);
    });

    test('checkNotificationPermission', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final NotificationPermission permission =
          await FlutterForegroundTask.checkNotificationPermission();
      expect(permission, NotificationPermission.granted);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.checkNotificationPermission,
          arguments: null,
        ),
      );
    });

    test('requestNotificationPermission', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final NotificationPermission permission =
          await FlutterForegroundTask.requestNotificationPermission();
      expect(permission, NotificationPermission.granted);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.requestNotificationPermission,
          arguments: null,
        ),
      );
    });

    test('canScheduleExactAlarms', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result = await FlutterForegroundTask.canScheduleExactAlarms;
      expect(result, true);
      expect(methodCallHandler.log, isEmpty);
    });

    test('openAlarmsAndRemindersSettings', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.openAlarmsAndRemindersSettings();
      expect(result, true);
      expect(methodCallHandler.log, isEmpty);
    });

    test('updateIOSContinuedProcessingTaskProgress', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      await FlutterForegroundTask.updateIOSContinuedProcessingTaskProgress(
        progress: 0.25,
      );
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.updateIOSContinuedProcessingTaskProgress,
          arguments: {'progress': 0.25},
        ),
      );
    });

    test(
      'updateIOSContinuedProcessingTaskProgress clamps out-of-range values',
      () async {
        platformChannel.platform = FakePlatform(operatingSystem: platform);

        await FlutterForegroundTask.updateIOSContinuedProcessingTaskProgress(
          progress: -0.5,
        );
        expect(
          methodCallHandler.log.last,
          isMethodCall(
            UtilityMethod.updateIOSContinuedProcessingTaskProgress,
            arguments: {'progress': 0.0},
          ),
        );

        await FlutterForegroundTask.updateIOSContinuedProcessingTaskProgress(
          progress: 1.5,
        );
        expect(
          methodCallHandler.log.last,
          isMethodCall(
            UtilityMethod.updateIOSContinuedProcessingTaskProgress,
            arguments: {'progress': 1.0},
          ),
        );
      },
    );

    test('isIOSContinuedProcessingTaskSupported', () async {
      platformChannel.platform = FakePlatform(operatingSystem: platform);

      final bool result =
          await FlutterForegroundTask.isIOSContinuedProcessingTaskSupported;
      expect(result, false);
      expect(
        methodCallHandler.log.last,
        isMethodCall(
          UtilityMethod.isIOSContinuedProcessingTaskSupported,
          arguments: null,
        ),
      );
    });
  });

  group('IOSContinuedProcessingTaskOptions', () {
    test('toJson serializes all fields with defaults', () {
      const options = IOSContinuedProcessingTaskOptions(
        identifier: 'com.example.upload',
        title: 'Uploading',
      );

      expect(options.toJson(), {
        'identifier': 'com.example.upload',
        'title': 'Uploading',
        'subtitle': null,
        'submissionStrategy': 'queue',
      });
    });

    test('toJson serializes all fields with overrides', () {
      const options = IOSContinuedProcessingTaskOptions(
        identifier: 'com.example.upload',
        title: 'Uploading',
        subtitle: 'recording.m4a',
        submissionStrategy: IOSContinuedProcessingSubmissionStrategy.fail,
      );

      expect(options.toJson(), {
        'identifier': 'com.example.upload',
        'title': 'Uploading',
        'subtitle': 'recording.m4a',
        'submissionStrategy': 'fail',
      });
    });

    test('IOSNotificationOptions embeds continuedProcessingTask only when set',
        () {
      const withoutTask = IOSNotificationOptions();
      expect(withoutTask.toJson().containsKey('continuedProcessingTask'),
          isFalse);

      const withTask = IOSNotificationOptions(
        continuedProcessingTask: IOSContinuedProcessingTaskOptions(
          identifier: 'com.example.upload',
          title: 'Uploading',
        ),
      );
      final json = withTask.toJson();
      expect(json['continuedProcessingTask'], isA<Map<String, dynamic>>());
      expect(
        json['continuedProcessingTask']['identifier'],
        'com.example.upload',
      );
    });

    test('copyWith preserves existing values', () {
      const original = IOSContinuedProcessingTaskOptions(
        identifier: 'com.example.upload',
        title: 'Uploading',
        subtitle: 'recording.m4a',
        submissionStrategy: IOSContinuedProcessingSubmissionStrategy.fail,
      );

      final copy = original.copyWith(title: 'Syncing');
      expect(copy.identifier, original.identifier);
      expect(copy.title, 'Syncing');
      expect(copy.subtitle, original.subtitle);
      expect(copy.submissionStrategy, original.submissionStrategy);
    });
  });
}

class UtilityMethod {
  static const String minimizeApp = 'minimizeApp';
  static const String launchApp = 'launchApp';
  static const String setOnLockScreenVisibility = 'setOnLockScreenVisibility';
  static const String isAppOnForeground = 'isAppOnForeground';
  static const String wakeUpScreen = 'wakeUpScreen';
  static const String isIgnoringBatteryOptimizations =
      'isIgnoringBatteryOptimizations';
  static const String openIgnoreBatteryOptimizationSettings =
      'openIgnoreBatteryOptimizationSettings';
  static const String requestIgnoreBatteryOptimization =
      'requestIgnoreBatteryOptimization';
  static const String canDrawOverlays = 'canDrawOverlays';
  static const String openSystemAlertWindowSettings =
      'openSystemAlertWindowSettings';
  static const String checkNotificationPermission =
      'checkNotificationPermission';
  static const String requestNotificationPermission =
      'requestNotificationPermission';
  static const String canScheduleExactAlarms = 'canScheduleExactAlarms';
  static const String openAlarmsAndRemindersSettings =
      'openAlarmsAndRemindersSettings';
  static const String updateIOSContinuedProcessingTaskProgress =
      'updateIOSContinuedProcessingTaskProgress';
  static const String isIOSContinuedProcessingTaskSupported =
      'isIOSContinuedProcessingTaskSupported';

  static Set<String> getImplementation(Platform platform) {
    if (platform.isAndroid) {
      return {
        minimizeApp,
        launchApp,
        setOnLockScreenVisibility,
        isAppOnForeground,
        wakeUpScreen,
        isIgnoringBatteryOptimizations,
        openIgnoreBatteryOptimizationSettings,
        requestIgnoreBatteryOptimization,
        canDrawOverlays,
        openSystemAlertWindowSettings,
        checkNotificationPermission,
        requestNotificationPermission,
        canScheduleExactAlarms,
        openAlarmsAndRemindersSettings,
      };
    } else if (platform.isIOS) {
      return {
        minimizeApp,
        isAppOnForeground,
        checkNotificationPermission,
        requestNotificationPermission,
        updateIOSContinuedProcessingTaskProgress,
        isIOSContinuedProcessingTaskSupported,
      };
    }

    return {};
  }
}

class UtilityMethodCallHandler {
  UtilityMethodCallHandler(this._platformGetter);

  final ValueGetter<Platform> _platformGetter;

  final List<MethodCall> log = [];

  // unimplemented: throw UnimplementedError
  void _checkImplementation(String method) {
    final Platform platform = _platformGetter();
    if (!UtilityMethod.getImplementation(platform).contains(method)) {
      throw UnimplementedError(
          'Unimplemented method on ${platform.operatingSystem}: $method');
    }
  }

  Future<Object?>? onMethodCall(MethodCall methodCall) async {
    final String method = methodCall.method;
    _checkImplementation(method);

    log.add(methodCall);

    final dynamic arguments = methodCall.arguments;
    if (method == UtilityMethod.minimizeApp) {
      return Future.value();
    } else if (method == UtilityMethod.launchApp) {
      return Future.value();
    } else if (method == UtilityMethod.setOnLockScreenVisibility) {
      if (arguments == null) {
        throw ArgumentError('The isVisible argument cannot be found.');
      }
      if (arguments is! bool) {
        throw ArgumentError('The isVisible argument is not of type boolean.');
      }
      return Future.value();
    } else if (method == UtilityMethod.isAppOnForeground) {
      return false;
    } else if (method == UtilityMethod.wakeUpScreen) {
      return Future.value();
    } else if (method == UtilityMethod.isIgnoringBatteryOptimizations) {
      return false;
    } else if (method == UtilityMethod.openIgnoreBatteryOptimizationSettings) {
      return false;
    } else if (method == UtilityMethod.requestIgnoreBatteryOptimization) {
      return false;
    } else if (method == UtilityMethod.canDrawOverlays) {
      return false;
    } else if (method == UtilityMethod.openSystemAlertWindowSettings) {
      return false;
    } else if (method == UtilityMethod.checkNotificationPermission) {
      return NotificationPermission.granted.index;
    } else if (method == UtilityMethod.requestNotificationPermission) {
      return NotificationPermission.granted.index;
    } else if (method == UtilityMethod.canScheduleExactAlarms) {
      return false;
    } else if (method == UtilityMethod.openAlarmsAndRemindersSettings) {
      return false;
    } else if (method ==
        UtilityMethod.updateIOSContinuedProcessingTaskProgress) {
      if (arguments is! Map) {
        throw ArgumentError('Expected a Map for progress argument.');
      }
      final progress = arguments['progress'];
      if (progress is! double) {
        throw ArgumentError('progress must be a double.');
      }
      if (progress < 0.0 || progress > 1.0) {
        throw ArgumentError('progress must be clamped to 0.0..1.0.');
      }
      return Future.value();
    } else if (method == UtilityMethod.isIOSContinuedProcessingTaskSupported) {
      return false;
    }

    throw UnimplementedError();
  }
}
