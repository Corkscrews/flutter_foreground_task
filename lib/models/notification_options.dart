import 'notification_channel_importance.dart';
import 'notification_priority.dart';
import 'notification_visibility.dart';

/// Notification options for Android platform.
class AndroidNotificationOptions {
  /// Constructs an instance of [AndroidNotificationOptions].
  AndroidNotificationOptions({
    @Deprecated('Use startService(serviceId) instead.') this.id,
    required this.channelId,
    required this.channelName,
    this.channelDescription,
    this.channelImportance = NotificationChannelImportance.LOW,
    this.priority = NotificationPriority.LOW,
    this.enableVibration = false,
    this.playSound = false,
    this.showWhen = false,
    this.showBadge = false,
    this.onlyAlertOnce = false,
    this.visibility = NotificationVisibility.VISIBILITY_PUBLIC,
    this.storagePrefix,
  })  : assert(channelId.isNotEmpty),
        assert(channelName.isNotEmpty);

  /// Unique ID of the notification.
  final int? id;

  /// Unique ID of the notification channel.
  ///
  /// It is set only once for the first time on Android 8.0+.
  final String channelId;

  /// The name of the notification channel.
  ///
  /// It is set only once for the first time on Android 8.0+.
  final String channelName;

  /// The description of the notification channel.
  ///
  /// It is set only once for the first time on Android 8.0+.
  final String? channelDescription;

  /// The importance of the notification channel.
  /// The default is `NotificationChannelImportance.LOW`.
  ///
  /// It is set only once for the first time on Android 8.0+.
  final NotificationChannelImportance channelImportance;

  /// Priority of notifications for Android 7.1 and lower.
  /// The default is `NotificationPriority.LOW`.
  final NotificationPriority priority;

  /// Whether to enable vibration when creating notifications.
  /// The default is `false`.
  ///
  /// It is set only once for the first time on Android 8.0+.
  final bool enableVibration;

  /// Whether to play sound when creating notifications.
  /// The default is `false`.
  ///
  /// It is set only once for the first time on Android 8.0+.
  final bool playSound;

  /// Whether to show the timestamp when the notification was created in the content view.
  /// The default is `false`.
  final bool showWhen;

  /// Whether to show the badge near the app icon when service is started.
  /// The default is `false`.
  ///
  /// It is set only once for the first time on Android 8.0+.
  final bool showBadge;

  /// Whether to only alert once when the notification is created.
  /// The default is `false`.
  final bool onlyAlertOnce;

  /// Control the level of detail displayed in notifications on the lock screen.
  /// The default is `NotificationVisibility.VISIBILITY_PUBLIC`.
  final NotificationVisibility visibility;

  /// Custom prefix for Android `SharedPreferences` file names.
  ///
  /// By default the library uses named preference files prefixed with
  /// `com.pravera.flutter_foreground_task.prefs.` that are fully isolated
  /// from the host app's default preferences. Override this when you need
  /// a specific prefix, for example to share state with another component.
  ///
  /// Passing `null` (the default) keeps the library's own prefix.
  final String? storagePrefix;

  /// Returns the data fields of [AndroidNotificationOptions] in JSON format.
  Map<String, dynamic> toJson() {
    return {
      'notificationId': id,
      'notificationChannelId': channelId,
      'notificationChannelName': channelName,
      'notificationChannelDescription': channelDescription,
      'notificationChannelImportance': channelImportance.rawValue,
      'notificationPriority': priority.rawValue,
      'enableVibration': enableVibration,
      'playSound': playSound,
      'showWhen': showWhen,
      'showBadge': showBadge,
      'onlyAlertOnce': onlyAlertOnce,
      'visibility': visibility.rawValue,
      if (storagePrefix != null) 'storagePrefix': storagePrefix,
    };
  }

  /// Creates a copy of the object replaced with new values.
  AndroidNotificationOptions copyWith({
    String? channelId,
    String? channelName,
    String? channelDescription,
    NotificationChannelImportance? channelImportance,
    NotificationPriority? priority,
    bool? enableVibration,
    bool? playSound,
    bool? showWhen,
    bool? showBadge,
    bool? onlyAlertOnce,
    NotificationVisibility? visibility,
    String? storagePrefix,
  }) =>
      AndroidNotificationOptions(
        channelId: channelId ?? this.channelId,
        channelName: channelName ?? this.channelName,
        channelDescription: channelDescription ?? this.channelDescription,
        channelImportance: channelImportance ?? this.channelImportance,
        priority: priority ?? this.priority,
        enableVibration: enableVibration ?? this.enableVibration,
        playSound: playSound ?? this.playSound,
        showWhen: showWhen ?? this.showWhen,
        showBadge: showBadge ?? this.showBadge,
        onlyAlertOnce: onlyAlertOnce ?? this.onlyAlertOnce,
        visibility: visibility ?? this.visibility,
        storagePrefix: storagePrefix ?? this.storagePrefix,
      );
}

/// Notification options for iOS platform.
class IOSNotificationOptions {
  /// Constructs an instance of [IOSNotificationOptions].
  const IOSNotificationOptions({
    this.showNotification = true,
    this.playSound = false,
    this.continuedProcessingTask,
    this.storageSuiteName,
  });

  /// Whether to show notifications.
  /// The default is `true`.
  final bool showNotification;

  /// Whether to play sound when creating notifications.
  /// The default is `false`.
  final bool playSound;

  /// Options for submitting an iOS 26+ `BGContinuedProcessingTask` alongside
  /// the service. When non-null and the device runs iOS 26 or later, starting
  /// the service submits a continued processing task so the system can manage
  /// progress UI and continue the work if the user backgrounds the app.
  ///
  /// On older iOS versions this value is ignored — the service uses the
  /// legacy background execution model.
  ///
  /// IMPORTANT: Apple requires the continued processing task to be submitted
  /// in direct response to a user action. `startService` must therefore be
  /// invoked synchronously from an explicit user gesture (e.g. a button tap).
  final IOSContinuedProcessingTaskOptions? continuedProcessingTask;

  /// Custom `UserDefaults` suite name for iOS-side persistence.
  ///
  /// By default the library uses a namespaced suite
  /// (`com.pravera.flutter_foreground_task`) that is fully isolated from
  /// the host app's `UserDefaults.standard`. Override this when you need a
  /// specific suite, for example an App Group suite for sharing state with
  /// an extension.
  ///
  /// Passing `null` (the default) keeps the library's own isolated suite.
  final String? storageSuiteName;

  /// Returns the data fields of [IOSNotificationOptions] in JSON format.
  Map<String, dynamic> toJson() {
    return {
      'showNotification': showNotification,
      'playSound': playSound,
      if (continuedProcessingTask != null)
        'continuedProcessingTask': continuedProcessingTask!.toJson(),
      if (storageSuiteName != null) 'storageSuiteName': storageSuiteName,
    };
  }

  /// Creates a copy of the object replaced with new values.
  IOSNotificationOptions copyWith({
    bool? showNotification,
    bool? playSound,
    IOSContinuedProcessingTaskOptions? continuedProcessingTask,
    String? storageSuiteName,
  }) =>
      IOSNotificationOptions(
        showNotification: showNotification ?? this.showNotification,
        playSound: playSound ?? this.playSound,
        continuedProcessingTask:
            continuedProcessingTask ?? this.continuedProcessingTask,
        storageSuiteName: storageSuiteName ?? this.storageSuiteName,
      );
}

/// Submission strategy for a `BGContinuedProcessingTaskRequest`.
///
/// Mirrors `BGContinuedProcessingTaskRequest.SubmissionStrategy` introduced
/// in iOS 26.
enum IOSContinuedProcessingSubmissionStrategy {
  /// Let the system queue the request if it can't run immediately.
  /// This is the system default and is appropriate when the user can tolerate
  /// a short delay before the work begins.
  queue('queue'),

  /// Fail the submission immediately if the system cannot start the task
  /// right away. Use this when the user is actively waiting and a deferred
  /// start would be worse than an error.
  fail('fail');

  const IOSContinuedProcessingSubmissionStrategy(this.rawValue);

  /// The raw string value sent across the method channel to the native layer.
  final String rawValue;
}

/// Options for an iOS 26+ `BGContinuedProcessingTask`.
///
/// When provided on [IOSNotificationOptions.continuedProcessingTask], starting
/// the foreground service also submits a `BGContinuedProcessingTaskRequest`
/// so the system:
///
/// - Shows a user-facing progress UI with a cancel affordance.
/// - Continues executing the task when the app is backgrounded.
/// - Reclaims execution time based on the progress you report rather than a
///   hard time limit.
///
/// Setup checklist:
///
/// 1. Enable the *Background processing* capability in Xcode.
/// 2. Add your `identifier` to `BGTaskSchedulerPermittedIdentifiers` in your
///    app's `Info.plist`. A wildcard suffix (e.g. `com.example.app.upload.*`)
///    is supported if you need per-invocation identifiers.
/// 3. Call [FlutterForegroundTask.updateIOSContinuedProcessingTaskProgress]
///    from your task handler at least once per reporting interval. The system
///    will expire a task that stops reporting progress.
/// 4. Stop the service (or let the task handler finish) to complete the task.
///
/// See: https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados
class IOSContinuedProcessingTaskOptions {
  /// Constructs an instance of [IOSContinuedProcessingTaskOptions].
  const IOSContinuedProcessingTaskOptions({
    required this.identifier,
    required this.title,
    this.subtitle,
    this.submissionStrategy =
        IOSContinuedProcessingSubmissionStrategy.queue,
  }) : assert(identifier.length > 0),
        assert(title.length > 0);

  /// The `BGContinuedProcessingTaskRequest` identifier.
  ///
  /// Must exactly match one of the entries (or wildcard patterns) declared in
  /// `BGTaskSchedulerPermittedIdentifiers` in the app's `Info.plist`.
  final String identifier;

  /// Localized title shown in the system progress UI while the task runs.
  final String title;

  /// Optional localized subtitle shown beneath the title in the system
  /// progress UI.
  final String? subtitle;

  /// Submission strategy controlling how the system treats the request when
  /// it cannot start the task immediately.
  final IOSContinuedProcessingSubmissionStrategy submissionStrategy;

  /// Returns the data fields in JSON format for the method channel.
  Map<String, dynamic> toJson() {
    return {
      'identifier': identifier,
      'title': title,
      'subtitle': subtitle,
      'submissionStrategy': submissionStrategy.rawValue,
    };
  }

  /// Creates a copy of the object replaced with new values.
  IOSContinuedProcessingTaskOptions copyWith({
    String? identifier,
    String? title,
    String? subtitle,
    IOSContinuedProcessingSubmissionStrategy? submissionStrategy,
  }) =>
      IOSContinuedProcessingTaskOptions(
        identifier: identifier ?? this.identifier,
        title: title ?? this.title,
        subtitle: subtitle ?? this.subtitle,
        submissionStrategy: submissionStrategy ?? this.submissionStrategy,
      );
}
