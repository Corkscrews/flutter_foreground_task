# iOS Persistence (UserDefaults)

## Why the library persists data

iOS has no foreground-service primitive comparable to Android's `startForegroundService`. When iOS kills or suspends the app, the only way to restore the service state on relaunch is to read it from persistent storage.

The library uses `UserDefaults` to persist two categories of data:

| Category | Purpose |
|---|---|
| **Service state** | Which lifecycle action the service was last performing (`start`, `stop`, `restart`, `update`, `app_terminate`) so `BackgroundService.run()` can branch correctly after a relaunch. |
| **Configuration** | Notification options, notification content, foreground task options, callback handle, and (iOS 26+) continued processing task metadata. Written by Dart via the method channel and re-read on the native side whenever the service runs. |

## Keys written

All keys are stored in a **namespaced `UserDefaults` suite** (`com.pravera.flutter_foreground_task`) that is isolated from the host app's `UserDefaults.standard`.

| Key | Type | Model |
|---|---|---|
| `backgroundServiceAction` | `String` | `BackgroundServiceStatus` |
| `showNotification` | `Bool` | `NotificationOptions` |
| `playSound` | `Bool` | `NotificationOptions` |
| `continuedProcessingTask` | `Dictionary` | `ContinuedProcessingTaskOptions` |
| `notificationContentTitle` | `String` | `NotificationContent` |
| `notificationContentText` | `String` | `NotificationContent` |
| `buttons` | `String` (JSON) | `NotificationContent` |
| `taskEventAction` | `String` (JSON) | `ForegroundTaskOptions` |
| `interval` | `Int` (deprecated) | `ForegroundTaskOptions` |
| `isOnceEvent` | `Bool` (deprecated) | `ForegroundTaskOptions` |
| `callbackHandle` | `Int64` | `ForegroundTaskData` |

The nested dictionary stored under `continuedProcessingTask` contains:

| Nested key | Type |
|---|---|
| `identifier` | `String` |
| `title` | `String` |
| `subtitle` | `String?` |
| `submissionStrategy` | `String` |

## Customizing the suite name

By default no action is needed -- the library writes to its own suite and never touches `UserDefaults.standard`.

If you need a specific suite (for example an **App Group** suite so a widget extension can read service state), pass `storageSuiteName` when initializing the plugin:

```dart
FlutterForegroundTask.init(
  iosNotificationOptions: IOSNotificationOptions(
    showNotification: true,
    playSound: false,
    storageSuiteName: 'group.com.example.myapp',
  ),
  // ...
);
```

The suite name is sent to the native side via the method channel and applied before any data is written. When `storageSuiteName` is `null` (the default), the library uses its own isolated suite.

## Architecture

Internally the library defines a `ForegroundTaskStorage` protocol that mirrors the subset of `UserDefaults` methods it needs. A central provider (`ForegroundTaskStorageProvider`) holds the current storage instance. All model structs read and write through this provider rather than accessing `UserDefaults` directly.

```
Dart (IOSNotificationOptions)
  └─ method channel ──► BackgroundServiceManager.start()
                            └─ ForegroundTaskStorageProvider.configure(suiteName:)
                                  └─ sets ForegroundTaskStorageProvider.current
                                        └─ used by all model getData/setData/clearData
```

## Dart-side storage (SharedPreferences)

Separately from the iOS-side `UserDefaults` usage described above, the library exposes a Dart storage API (`FlutterForegroundTask.saveData`, `getData`, etc.) backed by `SharedPreferences`. Those keys are prefixed with `com.pravera.flutter_foreground_task.prefs.` and are unrelated to the native-side persistence documented here.
