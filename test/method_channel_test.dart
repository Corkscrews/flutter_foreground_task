import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_method_channel.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform/platform.dart';

const LocalPlatform hostPlatform = LocalPlatform();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MethodChannelFlutterForegroundTask platformChannel;
  late _MethodCallHandler methodCallHandler;

  setUp(() {
    platformChannel = MethodChannelFlutterForegroundTask();
    FlutterForegroundTaskPlatform.instance = platformChannel;
    FlutterForegroundTask.resetStatic();

    methodCallHandler = _MethodCallHandler();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      platformChannel.mMDChannel,
      methodCallHandler.onMethodCall,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platformChannel.mMDChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platformChannel.mBGChannel, null);
  });

  group('onBackgroundChannel', () {
    late _TestTaskHandler taskHandler;

    setUp(() {
      taskHandler = _TestTaskHandler();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        platformChannel.mBGChannel,
        (MethodCall methodCall) {
          return platformChannel.onBackgroundChannel(
              methodCall, taskHandler);
        },
      );
    });

    test('onServiceIdSet sets currentServiceId', () async {
      await platformChannel.mBGChannel
          .invokeMethod('onServiceIdSet', 'my_service');
      expect(FlutterForegroundTaskController.currentServiceId, 'my_service');
    });

    test('onServiceIdSet ignores non-string argument', () async {
      FlutterForegroundTaskController.setCurrentServiceId('original');
      await platformChannel.mBGChannel.invokeMethod('onServiceIdSet', 42);
      expect(
        FlutterForegroundTaskController.currentServiceId,
        'original',
      );
    });

    test('onDestroy defaults isTimeout to false when null', () async {
      await platformChannel.mBGChannel.invokeMethod('onDestroy', null);
      expect(taskHandler.destroyTimeoutValues.last, false);
    });

    test('onDestroy passes isTimeout true', () async {
      await platformChannel.mBGChannel.invokeMethod('onDestroy', true);
      expect(taskHandler.destroyTimeoutValues.last, true);
    });
  });

  group('attachedActivity', () {
    test('returns true on Android when channel returns true', () async {
      platformChannel.platform =
          FakePlatform(operatingSystem: Platform.android);

      final result = await platformChannel.attachedActivity;
      expect(result, true);
    });

    test('returns true on iOS without calling channel', () async {
      platformChannel.platform =
          FakePlatform(operatingSystem: Platform.iOS);

      final result = await platformChannel.attachedActivity;
      expect(result, true);
      expect(
        methodCallHandler.log
            .where((c) => c.method == 'attachedActivity')
            .isEmpty,
        true,
      );
    });
  });

  group('debugThreadId', () {
    // The probe is now implemented via `package:universal_ffi/ffi.dart`
    // inside the calling isolate (see `lib/utils/thread_id_probe.dart`).
    // These tests assert on the
    // shape of the result: on hosts where we resolve the symbol we expect
    // a positive tid, on everything else we expect `null` rather than a
    // bogus value.

    test('does not hit either method channel', () async {
      // Fail loudly if something starts routing `debugThreadId` through the
      // plugin's MethodChannels again -- the whole point of the FFI rewrite
      // is that the call stays in-process.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        platformChannel.mBGChannel,
        (MethodCall call) async {
          if (call.method == 'debugThreadId') {
            fail('debugThreadId must not invoke the background channel.');
          }
          return null;
        },
      );
      methodCallHandler.debugTidOverride = null;
      methodCallHandler.failIfDebugThreadIdCalled = true;

      await platformChannel.debugThreadId();
    });

    test('returns a positive tid on supported hosts, null elsewhere',
        () async {
      final tid = await platformChannel.debugThreadId();
      if (hostPlatform.isAndroid ||
          hostPlatform.isIOS ||
          hostPlatform.isMacOS) {
        expect(tid, isNotNull);
        expect(tid!, greaterThan(0));
      } else {
        expect(tid, isNull);
      }
    });

    test('returns the same tid across calls on the same isolate', () async {
      final first = await platformChannel.debugThreadId();
      final second = await platformChannel.debugThreadId();
      expect(first, equals(second));
    });
  });

  group('sendDataToTask', () {
    test('invokes sendData with serviceId', () {
      platformChannel.platform =
          FakePlatform(operatingSystem: Platform.android);

      platformChannel.sendDataToTask('hello', serviceId: 'svc1');
      expect(methodCallHandler.log.last.method, 'sendData');
      final args =
          methodCallHandler.log.last.arguments as Map<dynamic, dynamic>;
      expect(args['serviceId'], 'svc1');
      expect(args['data'], 'hello');
    });
  });

  group('FlutterForegroundTaskController', () {
    test('of returns same instance for same id', () {
      final a = FlutterForegroundTaskController.of('test_id');
      final b = FlutterForegroundTaskController.of('test_id');
      expect(identical(a, b), true);
    });

    test('of returns different instance for different id', () {
      final a = FlutterForegroundTaskController.of('id_a');
      final b = FlutterForegroundTaskController.of('id_b');
      expect(identical(a, b), false);
    });

    test('setCurrentServiceId and getter', () {
      FlutterForegroundTaskController.setCurrentServiceId('custom_svc');
      expect(
        FlutterForegroundTaskController.currentServiceId,
        'custom_svc',
      );
    });

    test('resetState clears all fields', () {
      final ctrl = FlutterForegroundTaskController.of('reset_test');
      ctrl.init(
        androidNotificationOptions: AndroidNotificationOptions(
          channelId: 'c',
          channelName: 'n',
        ),
        iosNotificationOptions: const IOSNotificationOptions(),
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
        ),
      );
      expect(ctrl.isInitialized, true);

      ctrl.resetState();
      expect(ctrl.isInitialized, false);
      expect(ctrl.androidNotificationOptions, isNull);
      expect(ctrl.iosNotificationOptions, isNull);
      expect(ctrl.foregroundTaskOptions, isNull);
      expect(ctrl.skipServiceResponseCheck, false);
    });

    test('sendDataToMain delivers via IsolateNameServer', () async {
      final ctrl = FlutterForegroundTaskController.of('send_main_test');
      ctrl.initCommunicationPort();

      final received = <Object>[];
      ctrl.addTaskDataCallback((data) => received.add(data));

      ctrl.sendDataToMain('hello from task');

      // Give the message time to arrive through the port.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(received, contains('hello from task'));

      ctrl.resetState();
    });

    test('sendDataToMain is a no-op when no port is registered', () {
      final ctrl = FlutterForegroundTaskController.of('no_port_test');
      // No initCommunicationPort() called, so no SendPort is registered.
      // Should not throw.
      ctrl.sendDataToMain('ignored');
      ctrl.resetState();
    });
  });

  group('FlutterForegroundTask static API coverage', () {
    test('currentServiceId returns controller value', () {
      FlutterForegroundTaskController.setCurrentServiceId('static_test');
      expect(FlutterForegroundTask.currentServiceId, 'static_test');
    });

    test('androidNotificationOptions setter and getter', () {
      expect(FlutterForegroundTask.androidNotificationOptions, isNull);

      final opts = AndroidNotificationOptions(
        channelId: 'ch',
        channelName: 'name',
      );
      FlutterForegroundTask.androidNotificationOptions = opts;
      expect(FlutterForegroundTask.androidNotificationOptions, same(opts));
    });

    test('iosNotificationOptions setter and getter', () {
      expect(FlutterForegroundTask.iosNotificationOptions, isNull);

      const opts = IOSNotificationOptions(showNotification: false);
      FlutterForegroundTask.iosNotificationOptions = opts;
      expect(FlutterForegroundTask.iosNotificationOptions, same(opts));
    });

    test('foregroundTaskOptions setter and getter', () {
      expect(FlutterForegroundTask.foregroundTaskOptions, isNull);

      final opts = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      );
      FlutterForegroundTask.foregroundTaskOptions = opts;
      expect(FlutterForegroundTask.foregroundTaskOptions, same(opts));
    });

    test('isInitialized setter', () {
      expect(FlutterForegroundTask.isInitialized, false);
      FlutterForegroundTask.isInitialized = true;
      expect(FlutterForegroundTask.isInitialized, true);
    });

    test('skipServiceResponseCheck getter', () {
      expect(FlutterForegroundTask.skipServiceResponseCheck, false);
      FlutterForegroundTask.skipServiceResponseCheck = true;
      expect(FlutterForegroundTask.skipServiceResponseCheck, true);
    });

    test('receivePort setter', () {
      final port = ReceivePort();
      FlutterForegroundTask.receivePort = port;
      expect(FlutterForegroundTask.receivePort, same(port));
      port.close();
    });

    test('streamSubscription getter and setter', () {
      expect(FlutterForegroundTask.streamSubscription, isNull);
      FlutterForegroundTask.streamSubscription = null;
      expect(FlutterForegroundTask.streamSubscription, isNull);
    });

    test('checkServiceStateChange succeeds when already at target', () async {
      platformChannel.platform =
          FakePlatform(operatingSystem: Platform.android);

      // isRunningService returns false (from mock), target is false -> succeeds
      await FlutterForegroundTask.checkServiceStateChange(target: false);
    });

    test('sendDataToMain delivers data via controller', () async {
      FlutterForegroundTask.initCommunicationPort();

      final received = <Object>[];
      FlutterForegroundTask.addTaskDataCallback(
          (data) => received.add(data));

      FlutterForegroundTask.sendDataToMain('static_msg');

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(received, contains('static_msg'));
    });
  });
}

class _MethodCallHandler {
  _MethodCallHandler();

  final List<MethodCall> log = [];

  // Retained for signature compatibility with older tests; the FFI-based
  // `debugThreadId` no longer routes through any MethodChannel, so this
  // value is ignored.
  int? debugTidOverride;

  // Set by tests that want to assert the helper never hits the main
  // MethodChannel. The channel handler fails the test if it sees a
  // `debugThreadId` invocation.
  bool failIfDebugThreadIdCalled = false;

  Future<Object?>? onMethodCall(MethodCall methodCall) async {
    log.add(methodCall);

    switch (methodCall.method) {
      case 'attachedActivity':
        return true;
      case 'isRunningService':
        return false;
      case 'sendData':
        return null;
      case 'debugThreadId':
        if (failIfDebugThreadIdCalled) {
          fail('debugThreadId must not invoke the main method channel.');
        }
        return debugTidOverride;
      default:
        return null;
    }
  }
}

class _TestTaskHandler extends TaskHandler {
  final List<int> startStarterIndices = [];
  final List<bool> destroyTimeoutValues = [];

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    startStarterIndices.add(starter.index);
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    destroyTimeoutValues.add(isTimeout);
  }
}
