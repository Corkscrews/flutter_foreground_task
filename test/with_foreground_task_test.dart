import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_method_channel.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform/platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MethodChannelFlutterForegroundTask platformChannel;
  bool serviceRunning = false;
  int minimizeAppCallCount = 0;

  setUp(() {
    platformChannel = MethodChannelFlutterForegroundTask();
    platformChannel.platform =
        FakePlatform(operatingSystem: Platform.android);
    FlutterForegroundTaskPlatform.instance = platformChannel;
    FlutterForegroundTask.resetStatic();
    serviceRunning = false;
    minimizeAppCallCount = 0;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      platformChannel.mMDChannel,
      (MethodCall methodCall) async {
        if (methodCall.method == 'isRunningService') {
          return serviceRunning;
        }
        if (methodCall.method == 'minimizeApp') {
          minimizeAppCallCount++;
          return null;
        }
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(platformChannel.mMDChannel, null);
  });

  group('WithForegroundTask', () {
    testWidgets('renders child widget', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: WithForegroundTask(
            child: Scaffold(body: Text('Hello')),
          ),
        ),
      );

      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets(
      'back button minimizes app when service is running and cannot pop',
      (tester) async {
        serviceRunning = true;

        await tester.pumpWidget(
          const MaterialApp(
            home: WithForegroundTask(
              child: Scaffold(body: Text('Root')),
            ),
          ),
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(minimizeAppCallCount, 1);
        expect(find.text('Root'), findsOneWidget);
      },
    );

    testWidgets(
      'back button exits app when service is not running and cannot pop',
      (tester) async {
        serviceRunning = false;

        await tester.pumpWidget(
          const MaterialApp(
            home: WithForegroundTask(
              child: Scaffold(body: Text('Root')),
            ),
          ),
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // minimizeApp should not have been called.
        expect(minimizeAppCallCount, 0);
      },
    );

    testWidgets(
      'back button pops normally when navigator has history',
      (tester) async {
        serviceRunning = true;

        await tester.pumpWidget(
          MaterialApp(
            home: WithForegroundTask(
              child: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const Scaffold(
                            body: Text('Page 2'),
                          ),
                        ),
                      );
                    },
                    child: const Text('Go'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Go'));
        await tester.pumpAndSettle();
        expect(find.text('Page 2'), findsOneWidget);

        // canPop is true so the system handles the pop directly.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(minimizeAppCallCount, 0);
        expect(find.text('Go'), findsOneWidget);
      },
    );
  });
}
