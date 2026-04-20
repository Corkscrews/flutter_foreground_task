import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_method_channel.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_platform_interface.dart';
import 'package:flutter_foreground_task/task_handler.dart';
import 'package:flutter_foreground_task/utils/background_isolate_bootstrap.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('setTaskHandler routing when running in a background task isolate',
      () {
    late MethodChannelFlutterForegroundTask platformChannel;
    late _RecordingTaskHandler handler;
    BackgroundTaskDispatcherTestHarness? harness;
    ReceivePort? bootstrapInbox;

    setUp(() {
      platformChannel = MethodChannelFlutterForegroundTask();
      FlutterForegroundTaskPlatform.instance = platformChannel;
      FlutterForegroundTask.resetStatic();
      handler = _RecordingTaskHandler();
    });

    tearDown(() {
      harness?.close();
      harness = null;
      bootstrapInbox?.close();
      bootstrapInbox = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platformChannel.mBGChannel, null);
    });

    test(
        'attaches handler to the active dispatcher and skips the background '
        'method channel', () async {
      bool bgChannelTouched = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platformChannel.mBGChannel,
              (MethodCall call) async {
        bgChannelTouched = true;
        return null;
      });

      bootstrapInbox = ReceivePort();
      harness = debugStartDispatcher(bootstrapPort: bootstrapInbox!.sendPort);

      // Drain the "dispatcher ready" handshake so the receive port
      // isn't left dangling.
      await bootstrapInbox!.first;
      bootstrapInbox = null;

      platformChannel.setTaskHandler(handler);

      // The routing branch must not have installed a MethodChannel
      // handler on the background channel. Invoking a method on the
      // channel should therefore not fan out to the user's handler.
      expect(bgChannelTouched, isFalse);
      expect(handler.startStarterIndices, isEmpty);

      // Delivery via the dispatcher is covered by the SendPort protocol
      // tests below; here we only assert the routing choice.
    });

    test(
        'throws StateError when called in a background isolate with no '
        'registered dispatcher', () {
      debugMarkAsBackgroundTaskIsolate();
      debugClearBackgroundTaskDispatcher();
      addTearDown(() => debugMarkAsBackgroundTaskIsolate(value: false));

      expect(
        () => platformChannel.setTaskHandler(handler),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('BackgroundTaskDispatcher SendPort protocol', () {
    late _RecordingTaskHandler handler;
    BackgroundTaskDispatcherTestHarness? harness;
    ReceivePort? bootstrapInbox;

    setUp(() async {
      handler = _RecordingTaskHandler();
      bootstrapInbox = ReceivePort();
      harness = debugStartDispatcher(bootstrapPort: bootstrapInbox!.sendPort);
      // Consume the handshake the dispatcher sends immediately on start.
      await bootstrapInbox!.first;
    });

    tearDown(() {
      harness?.close();
      harness = null;
      bootstrapInbox?.close();
      bootstrapInbox = null;
      FlutterForegroundTask.resetStatic();
    });

    test('queues early events until a handler is attached', () async {
      // Fire-and-wait-able onStart before attaching a handler. The
      // dispatcher buffers it and replays it once attachTaskHandler
      // is called.
      final Future<Object?> reply = harness!.debugInjectEnvelope(
        kind: 'onStart',
        argument: 0,
      );

      // Give the dispatcher a chance to enqueue.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(handler.startStarterIndices, isEmpty);

      // Attach and expect the queued event to be delivered + acked.
      harness!.attachTaskHandler(handler);
      final dynamic ack = await reply.timeout(const Duration(seconds: 2));
      expect(ack, isNull);
      expect(handler.startStarterIndices, equals(<int>[0]));
    });

    test(
        'forwards onRepeatEvent without expecting a reply and carries the '
        'bootstrap-supplied timestamp', () async {
      harness!.attachTaskHandler(handler);

      final DateTime frozenAt = DateTime.utc(2030, 1, 2, 3, 4, 5, 6, 7);
      await harness!.debugInjectEnvelope(
        kind: 'onRepeatEvent',
        timestamp: frozenAt,
        expectReply: false,
      );

      await _waitFor(() => handler.repeatTimestamps.isNotEmpty);
      expect(handler.repeatTimestamps.single, equals(frozenAt));
    });

    test('forwards onDestroy and propagates the isTimeout flag', () async {
      harness!.attachTaskHandler(handler);

      final Object? ack = await harness!
          .debugInjectEnvelope(kind: 'onDestroy', argument: true)
          .timeout(const Duration(seconds: 2));
      expect(ack, isNull);
      expect(handler.destroyTimeoutValues, equals(<bool>[true]));
    });

    test('forwards onServiceIdSet and updates the controller-wide id',
        () async {
      harness!.attachTaskHandler(handler);

      await harness!.debugInjectEnvelope(
        kind: 'onServiceIdSet',
        argument: 'custom_service',
        expectReply: false,
      );

      await _waitFor(() =>
          FlutterForegroundTask.currentServiceId == 'custom_service');
      expect(FlutterForegroundTask.currentServiceId, equals('custom_service'));
    });

    test(
        'surfaces handler exceptions as a DispatcherTestError so the '
        'bootstrap can rethrow them as PlatformException to the native '
        'caller', () async {
      final _RecordingTaskHandler faulty = _RecordingTaskHandler(
        failOnDestroy: true,
      );
      harness!.attachTaskHandler(faulty);

      final Object? reply = await harness!
          .debugInjectEnvelope(kind: 'onDestroy', argument: false)
          .timeout(const Duration(seconds: 2));
      expect(reply, isA<DispatcherTestError>());
      expect(
        (reply as DispatcherTestError).message,
        contains('boom'),
      );
    });

    test('forwards onReceiveData to the handler', () async {
      harness!.attachTaskHandler(handler);

      await harness!.debugInjectEnvelope(
        kind: 'onReceiveData',
        argument: <String, Object>{'key': 'value', 'n': 42},
        expectReply: false,
      );

      await _waitFor(() => handler.receivedData.isNotEmpty);
      expect(handler.receivedData.single, equals({'key': 'value', 'n': 42}));
    });

    test('forwards notification lifecycle events', () async {
      harness!.attachTaskHandler(handler);

      await harness!.debugInjectEnvelope(
        kind: 'onNotificationButtonPressed',
        argument: 'action_1',
        expectReply: false,
      );
      await harness!.debugInjectEnvelope(
        kind: 'onNotificationDismissed',
        expectReply: false,
      );
      await harness!.debugInjectEnvelope(
        kind: 'onNotificationPressed',
        expectReply: false,
      );

      await _waitFor(() =>
          handler.notificationButtonIds.isNotEmpty &&
          handler.notificationDismissedCount == 1 &&
          handler.notificationPressedCount == 1);
      expect(handler.notificationButtonIds, equals(<String>['action_1']));
      expect(handler.notificationDismissedCount, 1);
      expect(handler.notificationPressedCount, 1);
    });
  });
}

Future<void> _waitFor(bool Function() predicate,
    {Duration timeout = const Duration(seconds: 2)}) async {
  final DateTime deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    if (predicate()) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw TimeoutException('predicate never became true within $timeout');
}

class _RecordingTaskHandler extends TaskHandler {
  _RecordingTaskHandler({this.failOnDestroy = false});

  final bool failOnDestroy;
  final List<int> startStarterIndices = <int>[];
  final List<DateTime> repeatTimestamps = <DateTime>[];
  final List<bool> destroyTimeoutValues = <bool>[];
  final List<dynamic> receivedData = <dynamic>[];
  final List<String> notificationButtonIds = <String>[];
  int notificationDismissedCount = 0;
  int notificationPressedCount = 0;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    startStarterIndices.add(starter.index);
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    repeatTimestamps.add(timestamp);
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    destroyTimeoutValues.add(isTimeout);
    if (failOnDestroy) {
      throw StateError('boom');
    }
  }

  @override
  void onReceiveData(Object data) {
    receivedData.add(data);
  }

  @override
  void onNotificationButtonPressed(String id) {
    notificationButtonIds.add(id);
  }

  @override
  void onNotificationDismissed() {
    notificationDismissedCount++;
  }

  @override
  void onNotificationPressed() {
    notificationPressedCount++;
  }
}
