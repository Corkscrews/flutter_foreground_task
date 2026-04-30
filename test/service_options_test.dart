import 'dart:ui';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_foreground_task/models/service_options.dart';
import 'package:flutter_foreground_task/utils/background_isolate_bootstrap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform/platform.dart';

// Dummy top-level function used as the user's startCallback. Must be
// annotated with @pragma('vm:entry-point') so PluginUtilities can
// resolve its handle.
@pragma('vm:entry-point')
void _dummyStartCallback() {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final AndroidNotificationOptions android = AndroidNotificationOptions(
    channelId: 'test_channel',
    channelName: 'Test Channel',
  );
  const IOSNotificationOptions ios = IOSNotificationOptions();

  final FakePlatform androidHost =
      FakePlatform(operatingSystem: Platform.android);

  group('ServiceStartOptions.toJson bootstrapCallbackHandle', () {
    test(
        'omits bootstrapCallbackHandle for mergedEngine (the current '
        'runtime default)', () {
      final ServiceStartOptions opts = ServiceStartOptions(
        androidNotificationOptions: android,
        iosNotificationOptions: ios,
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
        ),
        notificationContentTitle: 't',
        notificationContentText: 'x',
        callback: _dummyStartCallback,
      );
      final Map<String, dynamic> json = opts.toJson(androidHost);
      expect(json.containsKey('callbackHandle'), isTrue);
      expect(json.containsKey('bootstrapCallbackHandle'), isFalse);
      expect(json['executionMode'], TaskExecutionMode.mergedEngine.rawValue);
    });

    test('omits bootstrapCallbackHandle for dedicatedEngine', () {
      final ServiceStartOptions opts = ServiceStartOptions(
        androidNotificationOptions: android,
        iosNotificationOptions: ios,
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          executionMode: TaskExecutionMode.dedicatedEngine,
        ),
        notificationContentTitle: 't',
        notificationContentText: 'x',
        callback: _dummyStartCallback,
      );
      final Map<String, dynamic> json = opts.toJson(androidHost);
      expect(json.containsKey('bootstrapCallbackHandle'), isFalse);
    });

    test(
        'includes bootstrapCallbackHandle for backgroundIsolate and it '
        'resolves to the bootstrap entrypoint', () {
      final ServiceStartOptions opts = ServiceStartOptions(
        androidNotificationOptions: android,
        iosNotificationOptions: ios,
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          executionMode: TaskExecutionMode.backgroundIsolate,
        ),
        notificationContentTitle: 't',
        notificationContentText: 'x',
        callback: _dummyStartCallback,
      );
      final Map<String, dynamic> json = opts.toJson(androidHost);

      final int expected =
          PluginUtilities.getCallbackHandle(
                  foregroundTaskBackgroundIsolateBootstrap)
              !.toRawHandle();
      expect(json['bootstrapCallbackHandle'], equals(expected));

      // The user's handle still goes under the existing `callbackHandle`
      // key so the native side can hand it to the bootstrap once the
      // bootstrap is running.
      final int userExpected =
          PluginUtilities.getCallbackHandle(_dummyStartCallback)!
              .toRawHandle();
      expect(json['callbackHandle'], equals(userExpected));
      expect(json['bootstrapCallbackHandle'],
          isNot(equals(json['callbackHandle'])));
    });
  });

  group('ServiceUpdateOptions.toJson bootstrapCallbackHandle', () {
    test(
        'includes bootstrapCallbackHandle when executionMode switches to '
        'backgroundIsolate mid-flight', () {
      final ServiceUpdateOptions opts = ServiceUpdateOptions(
        foregroundTaskOptions: ForegroundTaskOptions(
          eventAction: ForegroundTaskEventAction.nothing(),
          executionMode: TaskExecutionMode.backgroundIsolate,
        ),
        notificationContentTitle: 't',
        notificationContentText: 'x',
        callback: _dummyStartCallback,
      );
      final Map<String, dynamic> json = opts.toJson(androidHost);
      expect(json.containsKey('bootstrapCallbackHandle'), isTrue);
    });

    test(
        'omits bootstrapCallbackHandle when foregroundTaskOptions is not '
        'supplied (pure notification update)', () {
      const ServiceUpdateOptions opts = ServiceUpdateOptions(
        foregroundTaskOptions: null,
        notificationContentTitle: 't',
        notificationContentText: 'x',
      );
      final Map<String, dynamic> json = opts.toJson(androidHost);
      expect(json.containsKey('bootstrapCallbackHandle'), isFalse);
    });
  });
}
