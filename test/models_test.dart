import 'dart:ui';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ForegroundTaskEventAction', () {
    test('nothing() factory', () {
      final action = ForegroundTaskEventAction.nothing();
      expect(action.type, ForegroundTaskEventType.nothing);
      expect(action.interval, isNull);
    });

    test('once() factory', () {
      final action = ForegroundTaskEventAction.once();
      expect(action.type, ForegroundTaskEventType.once);
      expect(action.interval, isNull);
    });

    test('repeat() factory', () {
      final action = ForegroundTaskEventAction.repeat(5000);
      expect(action.type, ForegroundTaskEventType.repeat);
      expect(action.interval, 5000);
    });

    test('toJson for nothing', () {
      final json = ForegroundTaskEventAction.nothing().toJson();
      expect(json['taskEventType'], ForegroundTaskEventType.nothing.value);
      expect(json['taskEventInterval'], isNull);
    });

    test('toJson for once', () {
      final json = ForegroundTaskEventAction.once().toJson();
      expect(json['taskEventType'], ForegroundTaskEventType.once.value);
      expect(json['taskEventInterval'], isNull);
    });

    test('toJson for repeat', () {
      final json = ForegroundTaskEventAction.repeat(2000).toJson();
      expect(json['taskEventType'], ForegroundTaskEventType.repeat.value);
      expect(json['taskEventInterval'], 2000);
    });
  });

  group('ForegroundTaskEventType', () {
    test('values', () {
      expect(ForegroundTaskEventType.nothing.value, 1);
      expect(ForegroundTaskEventType.once.value, 2);
      expect(ForegroundTaskEventType.repeat.value, 3);
    });
  });

  group('NotificationButton', () {
    test('constructor sets fields', () {
      const button = NotificationButton(id: 'btn1', text: 'Click');
      expect(button.id, 'btn1');
      expect(button.text, 'Click');
      expect(button.textColor, isNull);
    });

    test('constructor with textColor', () {
      const button = NotificationButton(
        id: 'btn1',
        text: 'Click',
        textColor: Color(0xFFFF0000),
      );
      expect(button.textColor, const Color(0xFFFF0000));
    });

    test('toJson without textColor', () {
      const button = NotificationButton(id: 'btn1', text: 'Click');
      final json = button.toJson();
      expect(json['id'], 'btn1');
      expect(json['text'], 'Click');
      expect(json['textColorRgb'], isNull);
    });

    test('toJson with textColor', () {
      const button = NotificationButton(
        id: 'btn1',
        text: 'Click',
        textColor: Color(0xFFFF0000),
      );
      final json = button.toJson();
      expect(json['id'], 'btn1');
      expect(json['text'], 'Click');
      expect(json['textColorRgb'], isNotNull);
    });

    test('copyWith replaces fields', () {
      const original = NotificationButton(
        id: 'btn1',
        text: 'Click',
        textColor: Color(0xFFFF0000),
      );
      final copy = original.copyWith(id: 'btn2');
      expect(copy.id, 'btn2');
      expect(copy.text, 'Click');
      expect(copy.textColor, const Color(0xFFFF0000));
    });

    test('copyWith preserves all fields when no args', () {
      const original = NotificationButton(
        id: 'btn1',
        text: 'Click',
        textColor: Color(0xFF00FF00),
      );
      final copy = original.copyWith();
      expect(copy.id, original.id);
      expect(copy.text, original.text);
      expect(copy.textColor, original.textColor);
    });

    test('copyWith replaces text', () {
      const original = NotificationButton(id: 'btn1', text: 'Click');
      final copy = original.copyWith(text: 'Press');
      expect(copy.text, 'Press');
    });

    test('copyWith replaces textColor', () {
      const original = NotificationButton(id: 'btn1', text: 'Click');
      final copy = original.copyWith(textColor: const Color(0xFF0000FF));
      expect(copy.textColor, const Color(0xFF0000FF));
    });
  });

  group('NotificationIcon', () {
    test('constructor sets fields', () {
      const icon = NotificationIcon(metaDataName: 'icon_meta');
      expect(icon.metaDataName, 'icon_meta');
      expect(icon.backgroundColor, isNull);
    });

    test('constructor with backgroundColor', () {
      const icon = NotificationIcon(
        metaDataName: 'icon_meta',
        backgroundColor: Color(0xFF00FF00),
      );
      expect(icon.backgroundColor, const Color(0xFF00FF00));
    });

    test('toJson without backgroundColor', () {
      const icon = NotificationIcon(metaDataName: 'icon_meta');
      final json = icon.toJson();
      expect(json['metaDataName'], 'icon_meta');
      expect(json['backgroundColorRgb'], isNull);
    });

    test('toJson with backgroundColor', () {
      const icon = NotificationIcon(
        metaDataName: 'icon_meta',
        backgroundColor: Color(0xFF00FF00),
      );
      final json = icon.toJson();
      expect(json['metaDataName'], 'icon_meta');
      expect(json['backgroundColorRgb'], isNotNull);
    });

    test('copyWith replaces metaDataName', () {
      const original = NotificationIcon(metaDataName: 'icon1');
      final copy = original.copyWith(metaDataName: 'icon2');
      expect(copy.metaDataName, 'icon2');
      expect(copy.backgroundColor, isNull);
    });

    test('copyWith replaces backgroundColor', () {
      const original = NotificationIcon(metaDataName: 'icon1');
      final copy =
          original.copyWith(backgroundColor: const Color(0xFFFF0000));
      expect(copy.metaDataName, 'icon1');
      expect(copy.backgroundColor, const Color(0xFFFF0000));
    });

    test('copyWith preserves all fields when no args', () {
      const original = NotificationIcon(
        metaDataName: 'icon1',
        backgroundColor: Color(0xFF0000FF),
      );
      final copy = original.copyWith();
      expect(copy.metaDataName, original.metaDataName);
      expect(copy.backgroundColor, original.backgroundColor);
    });
  });

  group('ForegroundTaskOptions', () {
    test('constructor defaults', () {
      final options = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      );
      expect(options.autoRunOnBoot, false);
      expect(options.autoRunOnMyPackageReplaced, false);
      expect(options.allowWakeLock, true);
      expect(options.allowWifiLock, false);
      expect(options.allowAutoRestart, true);
      expect(options.stopWithTask, isNull);
      // Default matches Flutter 3.29+ behavior; see TaskExecutionMode docs.
      expect(options.executionMode, TaskExecutionMode.mergedEngine);
    });

    test('toJson includes all fields', () {
      final options = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(1000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: false,
        allowWifiLock: true,
        allowAutoRestart: false,
        stopWithTask: true,
        executionMode: TaskExecutionMode.dedicatedEngine,
      );
      final json = options.toJson();
      expect(json['autoRunOnBoot'], true);
      expect(json['autoRunOnMyPackageReplaced'], true);
      expect(json['allowWakeLock'], false);
      expect(json['allowWifiLock'], true);
      expect(json['allowAutoRestart'], false);
      expect(json['stopWithTask'], true);
      expect(json['taskEventAction'], isA<Map>());
      expect(json['executionMode'], 'dedicatedEngine');
    });

    test('toJson defaults executionMode to mergedEngine', () {
      final options = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      );
      expect(options.toJson()['executionMode'], 'mergedEngine');
    });

    test('copyWith replaces executionMode', () {
      final original = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      );
      final copy = original.copyWith(
        executionMode: TaskExecutionMode.backgroundIsolate,
      );
      expect(copy.executionMode, TaskExecutionMode.backgroundIsolate);
      expect(copy.eventAction.type, original.eventAction.type);
    });

    test('toJson omits stopWithTask when null', () {
      final options = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      );
      final json = options.toJson();
      expect(json.containsKey('stopWithTask'), isFalse);
    });

    test('copyWith replaces eventAction', () {
      final original = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      );
      final copy = original.copyWith(
        eventAction: ForegroundTaskEventAction.once(),
      );
      expect(copy.eventAction.type, ForegroundTaskEventType.once);
      expect(copy.autoRunOnBoot, original.autoRunOnBoot);
    });

    test('copyWith replaces boolean fields', () {
      final original = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      );
      final copy = original.copyWith(
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: false,
        allowWifiLock: true,
        allowAutoRestart: false,
      );
      expect(copy.autoRunOnBoot, true);
      expect(copy.autoRunOnMyPackageReplaced, true);
      expect(copy.allowWakeLock, false);
      expect(copy.allowWifiLock, true);
      expect(copy.allowAutoRestart, false);
    });

    test('copyWith replaces stopWithTask', () {
      final original = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
      );
      final copy = original.copyWith(stopWithTask: true);
      expect(copy.stopWithTask, true);
    });

    test('copyWith can set stopWithTask to null', () {
      final original = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        stopWithTask: true,
      );
      final copy = original.copyWith(stopWithTask: null);
      expect(copy.stopWithTask, isNull);
    });

    test('copyWith preserves all fields when no args', () {
      final original = ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(500),
        autoRunOnBoot: true,
        stopWithTask: false,
      );
      final copy = original.copyWith();
      expect(copy.eventAction.type, original.eventAction.type);
      expect(copy.eventAction.interval, original.eventAction.interval);
      expect(copy.autoRunOnBoot, original.autoRunOnBoot);
      expect(copy.stopWithTask, original.stopWithTask);
    });
  });

  group('TaskExecutionMode', () {
    test('rawValues round-trip through fromRawValue', () {
      for (final mode in TaskExecutionMode.values) {
        expect(TaskExecutionMode.fromRawValue(mode.rawValue), mode);
      }
    });

    test('fromRawValue falls back to mergedEngine for null/unknown', () {
      expect(TaskExecutionMode.fromRawValue(null),
          TaskExecutionMode.mergedEngine);
      expect(TaskExecutionMode.fromRawValue('bogus'),
          TaskExecutionMode.mergedEngine);
      expect(TaskExecutionMode.fromRawValue(''),
          TaskExecutionMode.mergedEngine);
    });

    test('rawValues are stable strings shared with native', () {
      // These values are the public contract with the native side; changing
      // them breaks persisted preferences.
      expect(TaskExecutionMode.dedicatedEngine.rawValue, 'dedicatedEngine');
      expect(TaskExecutionMode.mergedEngine.rawValue, 'mergedEngine');
      expect(TaskExecutionMode.backgroundIsolate.rawValue, 'backgroundIsolate');
    });
  });

  group('AndroidNotificationOptions', () {
    test('constructor defaults', () {
      final options = AndroidNotificationOptions(
        channelId: 'ch1',
        channelName: 'Channel 1',
      );
      expect(options.channelImportance, NotificationChannelImportance.LOW);
      expect(options.priority, NotificationPriority.LOW);
      expect(options.enableVibration, false);
      expect(options.playSound, false);
      expect(options.showWhen, false);
      expect(options.showBadge, false);
      expect(options.onlyAlertOnce, false);
      expect(options.visibility, NotificationVisibility.VISIBILITY_PUBLIC);
      expect(options.storagePrefix, isNull);
    });

    test('toJson includes all fields', () {
      final options = AndroidNotificationOptions(
        channelId: 'ch1',
        channelName: 'Channel 1',
        channelDescription: 'desc',
        channelImportance: NotificationChannelImportance.HIGH,
        priority: NotificationPriority.HIGH,
        enableVibration: true,
        playSound: true,
        showWhen: true,
        showBadge: true,
        onlyAlertOnce: true,
        visibility: NotificationVisibility.VISIBILITY_PRIVATE,
        storagePrefix: 'prefix_',
      );
      final json = options.toJson();
      expect(json['notificationChannelId'], 'ch1');
      expect(json['notificationChannelName'], 'Channel 1');
      expect(json['notificationChannelDescription'], 'desc');
      expect(json['enableVibration'], true);
      expect(json['playSound'], true);
      expect(json['showWhen'], true);
      expect(json['showBadge'], true);
      expect(json['onlyAlertOnce'], true);
      expect(json['storagePrefix'], 'prefix_');
    });

    test('toJson omits storagePrefix when null', () {
      final options = AndroidNotificationOptions(
        channelId: 'ch1',
        channelName: 'Channel 1',
      );
      final json = options.toJson();
      expect(json.containsKey('storagePrefix'), isFalse);
    });

    test('copyWith replaces fields', () {
      final original = AndroidNotificationOptions(
        channelId: 'ch1',
        channelName: 'Channel 1',
      );
      final copy = original.copyWith(
        channelId: 'ch2',
        channelName: 'Channel 2',
        channelDescription: 'new desc',
        channelImportance: NotificationChannelImportance.MAX,
        priority: NotificationPriority.MAX,
        enableVibration: true,
        playSound: true,
        showWhen: true,
        showBadge: true,
        onlyAlertOnce: true,
        visibility: NotificationVisibility.VISIBILITY_SECRET,
        storagePrefix: 'new_prefix',
      );
      expect(copy.channelId, 'ch2');
      expect(copy.channelName, 'Channel 2');
      expect(copy.channelDescription, 'new desc');
      expect(copy.channelImportance, NotificationChannelImportance.MAX);
      expect(copy.priority, NotificationPriority.MAX);
      expect(copy.enableVibration, true);
      expect(copy.playSound, true);
      expect(copy.showWhen, true);
      expect(copy.showBadge, true);
      expect(copy.onlyAlertOnce, true);
      expect(copy.visibility, NotificationVisibility.VISIBILITY_SECRET);
      expect(copy.storagePrefix, 'new_prefix');
    });

    test('copyWith preserves all fields when no args', () {
      final original = AndroidNotificationOptions(
        channelId: 'ch1',
        channelName: 'Channel 1',
        channelDescription: 'desc',
        storagePrefix: 'pfx',
      );
      final copy = original.copyWith();
      expect(copy.channelId, original.channelId);
      expect(copy.channelName, original.channelName);
      expect(copy.channelDescription, original.channelDescription);
      expect(copy.storagePrefix, original.storagePrefix);
    });
  });

  group('IOSNotificationOptions', () {
    test('constructor defaults', () {
      const options = IOSNotificationOptions();
      expect(options.showNotification, true);
      expect(options.playSound, false);
      expect(options.continuedProcessingTask, isNull);
      expect(options.storageSuiteName, isNull);
    });

    test('toJson includes showNotification and playSound', () {
      const options = IOSNotificationOptions(
        showNotification: false,
        playSound: true,
      );
      final json = options.toJson();
      expect(json['showNotification'], false);
      expect(json['playSound'], true);
    });

    test('toJson omits storageSuiteName when null', () {
      const options = IOSNotificationOptions();
      final json = options.toJson();
      expect(json.containsKey('storageSuiteName'), isFalse);
    });

    test('toJson includes storageSuiteName when set', () {
      const options = IOSNotificationOptions(storageSuiteName: 'group.app');
      final json = options.toJson();
      expect(json['storageSuiteName'], 'group.app');
    });

    test('copyWith replaces fields', () {
      const original = IOSNotificationOptions();
      final copy = original.copyWith(
        showNotification: false,
        playSound: true,
        storageSuiteName: 'group.test',
      );
      expect(copy.showNotification, false);
      expect(copy.playSound, true);
      expect(copy.storageSuiteName, 'group.test');
    });

    test('copyWith replaces continuedProcessingTask', () {
      const original = IOSNotificationOptions();
      final copy = original.copyWith(
        continuedProcessingTask: const IOSContinuedProcessingTaskOptions(
          identifier: 'com.example.task',
          title: 'Task',
        ),
      );
      expect(copy.continuedProcessingTask, isNotNull);
      expect(copy.continuedProcessingTask!.identifier, 'com.example.task');
    });

    test('copyWith preserves all fields when no args', () {
      const original = IOSNotificationOptions(
        showNotification: false,
        playSound: true,
        storageSuiteName: 'suite',
      );
      final copy = original.copyWith();
      expect(copy.showNotification, original.showNotification);
      expect(copy.playSound, original.playSound);
      expect(copy.storageSuiteName, original.storageSuiteName);
    });
  });

  group('IOSContinuedProcessingSubmissionStrategy', () {
    test('rawValues', () {
      expect(IOSContinuedProcessingSubmissionStrategy.queue.rawValue, 'queue');
      expect(IOSContinuedProcessingSubmissionStrategy.fail.rawValue, 'fail');
    });
  });

  group('ServiceRequestResult', () {
    test('ServiceRequestSuccess is a ServiceRequestResult', () {
      const result = ServiceRequestSuccess();
      expect(result, isA<ServiceRequestResult>());
    });

    test('ServiceRequestFailure holds error', () {
      final result = ServiceRequestFailure(error: 'some error');
      expect(result, isA<ServiceRequestResult>());
      expect(result.error, 'some error');
    });
  });

  group('TaskStarter', () {
    test('fromIndex returns developer', () {
      expect(TaskStarter.fromIndex(0), TaskStarter.developer);
    });

    test('fromIndex returns system', () {
      expect(TaskStarter.fromIndex(1), TaskStarter.system);
    });
  });

  group('NotificationPermission', () {
    test('fromIndex covers all values', () {
      expect(NotificationPermission.fromIndex(0), NotificationPermission.granted);
      expect(NotificationPermission.fromIndex(1), NotificationPermission.denied);
      expect(NotificationPermission.fromIndex(2), NotificationPermission.permanently_denied);
    });
  });

  group('NotificationChannelImportance', () {
    test('rawValues', () {
      expect(NotificationChannelImportance.NONE.rawValue, 0);
      expect(NotificationChannelImportance.MIN.rawValue, 1);
      expect(NotificationChannelImportance.LOW.rawValue, 2);
      expect(NotificationChannelImportance.DEFAULT.rawValue, 3);
      expect(NotificationChannelImportance.HIGH.rawValue, 4);
      expect(NotificationChannelImportance.MAX.rawValue, 5);
    });
  });

  group('NotificationPriority', () {
    test('rawValues', () {
      expect(NotificationPriority.MIN.rawValue, -2);
      expect(NotificationPriority.LOW.rawValue, -1);
      expect(NotificationPriority.DEFAULT.rawValue, 0);
      expect(NotificationPriority.HIGH.rawValue, 1);
      expect(NotificationPriority.MAX.rawValue, 2);
    });
  });

  group('NotificationVisibility', () {
    test('rawValues', () {
      expect(NotificationVisibility.VISIBILITY_PUBLIC.rawValue, 1);
      expect(NotificationVisibility.VISIBILITY_SECRET.rawValue, -1);
      expect(NotificationVisibility.VISIBILITY_PRIVATE.rawValue, 0);
    });
  });

  group('ForegroundServiceTypes', () {
    test('rawValues cover all types', () {
      expect(ForegroundServiceTypes.camera.rawValue, 0);
      expect(ForegroundServiceTypes.connectedDevice.rawValue, 1);
      expect(ForegroundServiceTypes.dataSync.rawValue, 2);
      expect(ForegroundServiceTypes.health.rawValue, 3);
      expect(ForegroundServiceTypes.location.rawValue, 4);
      expect(ForegroundServiceTypes.mediaPlayback.rawValue, 5);
      expect(ForegroundServiceTypes.mediaProjection.rawValue, 6);
      expect(ForegroundServiceTypes.microphone.rawValue, 7);
      expect(ForegroundServiceTypes.phoneCall.rawValue, 8);
      expect(ForegroundServiceTypes.remoteMessaging.rawValue, 9);
      expect(ForegroundServiceTypes.shortService.rawValue, 10);
      expect(ForegroundServiceTypes.specialUse.rawValue, 11);
      expect(ForegroundServiceTypes.systemExempted.rawValue, 12);
      expect(ForegroundServiceTypes.mediaProcessing.rawValue, 13);
    });
  });
}
