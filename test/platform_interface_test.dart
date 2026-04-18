import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_method_channel.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FlutterForegroundTaskPlatform defaults', () {
    late _UnimplementedPlatform platform;

    setUp(() {
      platform = _UnimplementedPlatform();
    });

    test('startService throws UnimplementedError', () {
      expect(
        () => platform.startService(
          androidNotificationOptions: AndroidNotificationOptions(
            channelId: 'c',
            channelName: 'n',
          ),
          iosNotificationOptions: const IOSNotificationOptions(),
          foregroundTaskOptions: ForegroundTaskOptions(
            eventAction: ForegroundTaskEventAction.nothing(),
          ),
          notificationTitle: 'title',
          notificationText: 'text',
        ),
        throwsUnimplementedError,
      );
    });

    test('restartService throws UnimplementedError', () {
      expect(
        () => platform.restartService(),
        throwsUnimplementedError,
      );
    });

    test('updateService throws UnimplementedError', () {
      expect(
        () => platform.updateService(),
        throwsUnimplementedError,
      );
    });

    test('stopService throws UnimplementedError', () {
      expect(
        () => platform.stopService(),
        throwsUnimplementedError,
      );
    });

    test('isRunningService throws UnimplementedError', () {
      expect(
        () => platform.isRunningService(),
        throwsUnimplementedError,
      );
    });

    test('attachedActivity throws UnimplementedError', () {
      expect(
        () => platform.attachedActivity,
        throwsUnimplementedError,
      );
    });

    test('setTaskHandler throws UnimplementedError', () {
      expect(
        () => platform.setTaskHandler(_DummyTaskHandler()),
        throwsUnimplementedError,
      );
    });

    test('sendDataToTask throws UnimplementedError', () {
      expect(
        () => platform.sendDataToTask('data'),
        throwsUnimplementedError,
      );
    });

    test('minimizeApp throws UnimplementedError', () {
      expect(
        () => platform.minimizeApp(),
        throwsUnimplementedError,
      );
    });

    test('launchApp throws UnimplementedError', () {
      expect(
        () => platform.launchApp(),
        throwsUnimplementedError,
      );
    });

    test('setOnLockScreenVisibility throws UnimplementedError', () {
      expect(
        () => platform.setOnLockScreenVisibility(true),
        throwsUnimplementedError,
      );
    });

    test('isAppOnForeground throws UnimplementedError', () {
      expect(
        () => platform.isAppOnForeground,
        throwsUnimplementedError,
      );
    });

    test('wakeUpScreen throws UnimplementedError', () {
      expect(
        () => platform.wakeUpScreen(),
        throwsUnimplementedError,
      );
    });

    test('isIgnoringBatteryOptimizations throws UnimplementedError', () {
      expect(
        () => platform.isIgnoringBatteryOptimizations,
        throwsUnimplementedError,
      );
    });

    test('openIgnoreBatteryOptimizationSettings throws UnimplementedError',
        () {
      expect(
        () => platform.openIgnoreBatteryOptimizationSettings(),
        throwsUnimplementedError,
      );
    });

    test('requestIgnoreBatteryOptimization throws UnimplementedError', () {
      expect(
        () => platform.requestIgnoreBatteryOptimization(),
        throwsUnimplementedError,
      );
    });

    test('canDrawOverlays throws UnimplementedError', () {
      expect(
        () => platform.canDrawOverlays,
        throwsUnimplementedError,
      );
    });

    test('openSystemAlertWindowSettings throws UnimplementedError', () {
      expect(
        () => platform.openSystemAlertWindowSettings(),
        throwsUnimplementedError,
      );
    });

    test('checkNotificationPermission throws UnimplementedError', () {
      expect(
        () => platform.checkNotificationPermission(),
        throwsUnimplementedError,
      );
    });

    test('requestNotificationPermission throws UnimplementedError', () {
      expect(
        () => platform.requestNotificationPermission(),
        throwsUnimplementedError,
      );
    });

    test('canScheduleExactAlarms throws UnimplementedError', () {
      expect(
        () => platform.canScheduleExactAlarms,
        throwsUnimplementedError,
      );
    });

    test('openAlarmsAndRemindersSettings throws UnimplementedError', () {
      expect(
        () => platform.openAlarmsAndRemindersSettings(),
        throwsUnimplementedError,
      );
    });

    test(
        'updateIOSContinuedProcessingTaskProgress throws UnimplementedError',
        () {
      expect(
        () => platform.updateIOSContinuedProcessingTaskProgress(
          progress: 0.5,
        ),
        throwsUnimplementedError,
      );
    });

    test('isIOSContinuedProcessingTaskSupported throws UnimplementedError',
        () {
      expect(
        () => platform.isIOSContinuedProcessingTaskSupported,
        throwsUnimplementedError,
      );
    });

    test('debugThreadId throws UnimplementedError', () {
      expect(
        () => platform.debugThreadId(),
        throwsUnimplementedError,
      );
    });
  });

  group('FlutterForegroundTaskPlatform instance', () {
    test('default instance is MethodChannelFlutterForegroundTask', () {
      expect(
        FlutterForegroundTaskPlatform.instance,
        isA<MethodChannelFlutterForegroundTask>(),
      );
    });

    test('can set and get instance', () {
      final original = FlutterForegroundTaskPlatform.instance;
      final custom = MethodChannelFlutterForegroundTask();
      FlutterForegroundTaskPlatform.instance = custom;
      expect(FlutterForegroundTaskPlatform.instance, same(custom));
      FlutterForegroundTaskPlatform.instance = original;
    });
  });
}

/// A subclass that does NOT override any methods, so all calls hit
/// the default `throw UnimplementedError()` bodies.
class _UnimplementedPlatform extends FlutterForegroundTaskPlatform {}

class _DummyTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}
