# Multiple Foreground Services (Android)

This guide explains how to run more than one foreground service simultaneously using `flutter_foreground_task`.

## Overview

By default the library provides a single service class (`ForegroundService`) that is referenced from your `AndroidManifest.xml`. This covers the majority of use cases. When your app needs **multiple independent services** (for example a location tracker *and* a media player running side by side), you can register additional services, each with its own notification, task handler, lifecycle, and isolated Dart engine.

### How it works

```
Dart                              Android
------                            -------
FlutterForegroundTaskController    ──►  ForegroundServiceManager
  .of("locationTracker")                   │
  .startService(...)                       ├─ FlutterForegroundServiceRegistry
                                           │     "default"  → ForegroundService.class
                                           │     "locationTracker" → LocationTrackerService.class
                                           │
                                           └─ Intent(context, LocationTrackerService.class)
                                                 └─ each service reads/writes its own
                                                    scoped SharedPreferences files
```

Each service:
- Runs as a separate Android `Service` component (sharing the app's process by default).
- Has its own notification channel, notification content, and foreground service type.
- Creates its own `FlutterEngine` and Dart isolate (the callback passed to `startService`).
- Stores all configuration in SharedPreferences files namespaced by service id.

## Setup

### 1. Create a Kotlin subclass

Create a Kotlin class in your app that extends `FlutterForegroundServiceBase` and sets a unique `serviceId`:

```kotlin
// android/app/src/main/kotlin/.../LocationTrackerService.kt
package com.example.myapp

import com.pravera.flutter_foreground_task.service.FlutterForegroundServiceBase

class LocationTrackerService : FlutterForegroundServiceBase() {
    override val serviceId: String = "locationTracker"
}
```

### 2. Declare the service in AndroidManifest.xml

Add a `<service>` entry for each service class you intend to use.

The default `ForegroundService` entry is **optional**: if your app only
uses custom service subclasses, you can omit it entirely. The library
validates the manifest before starting any service — if a service class
is not declared, `startService` will throw with a clear error message
instead of crashing, and `RebootReceiver` / `RestartReceiver` will
silently skip it.

Each foreground service type requires a matching permission. Make sure the
appropriate `FOREGROUND_SERVICE_*` permission is declared in the manifest for
every type you use:

```xml
<!-- required for *every* foreground service -->
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />

<!-- permission for the additional service's type -->
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION" />

<!-- Only include the default service if you actually use it.
     Omit this block if you only use custom service subclasses. -->
<!--
<service
    android:name="com.pravera.flutter_foreground_task.service.ForegroundService"
    android:foregroundServiceType="dataSync"
    android:exported="false" />
-->

<!-- Your additional service -->
<service
    android:name=".LocationTrackerService"
    android:foregroundServiceType="location"
    android:exported="false" />
```

Each service can declare its own `android:foregroundServiceType` and `android:stopWithTask` attributes.

### 3. Register the service in Application.onCreate

The registration must happen in `Application.onCreate()` because `RebootReceiver` fires before any Activity is created:

```kotlin
// android/app/src/main/kotlin/.../MyApp.kt
package com.example.myapp

import android.app.Application
import com.pravera.flutter_foreground_task.service.FlutterForegroundServiceRegistry

class MyApp : Application() {
    override fun onCreate() {
        super.onCreate()
        FlutterForegroundServiceRegistry.register(
            "locationTracker",
            LocationTrackerService::class.java
        )
    }
}
```

Make sure your `AndroidManifest.xml` references this Application class:

```xml
<application android:name=".MyApp" ...>
```

> The default service (`"default"` -> `ForegroundService`) is registered
> automatically inside `FlutterForegroundServiceRegistry`'s static
> initializer, so it is available even at cold boot (before any Flutter
> engine attaches). You do not need to register it yourself.
>
> However, the default service **will only be started** if it is also
> declared as a `<service>` in your `AndroidManifest.xml`. If your app
> exclusively uses custom service subclasses, you can safely omit the
> default entry from the manifest.

### 4. Use FlutterForegroundTaskController from Dart

```dart
// Obtain a controller for your service id.
final locationCtrl = FlutterForegroundTaskController.of('locationTracker');

// Initialize (call once, e.g. in initState or main).
locationCtrl.init(
  androidNotificationOptions: AndroidNotificationOptions(
    channelId: 'location_tracker_channel',
    channelName: 'Location Tracker',
  ),
  iosNotificationOptions: const IOSNotificationOptions(
    showNotification: false,
  ),
  foregroundTaskOptions: ForegroundTaskOptions(
    eventAction: ForegroundTaskEventAction.repeat(5000),
  ),
);

// Start the service.
await locationCtrl.startService(
  notificationTitle: 'Tracking location',
  notificationText: 'Running...',
  callback: locationCallback,
);

// Stop it later.
await locationCtrl.stopService();
```

### 5. Task handler & communication

Each service spawns its own Dart isolate. The callback is a **top-level function** just like the single-service case:

```dart
@pragma('vm:entry-point')
void locationCallback() {
  FlutterForegroundTask.setTaskHandler(LocationTaskHandler());
}

class LocationTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async { ... }

  @override
  void onRepeatEvent(DateTime timestamp) { ... }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async { ... }
}
```

Communication ports are scoped per controller. Inside the task handler
isolate, `FlutterForegroundTask.sendDataToMain` is service-id aware: the
native side hands the isolate its own service id as soon as the isolate
starts (via the `onServiceIdSet` background channel call), and the static
method routes to the matching controller automatically. You can also
address a specific controller explicitly if you prefer.

```dart
// In your UI widget:
locationCtrl.initCommunicationPort();
locationCtrl.addTaskDataCallback((data) {
  print('Received from location service: $data');
});

// From inside the task handler (runs in a separate isolate).
// The static method routes to the correct controller automatically:
FlutterForegroundTask.sendDataToMain(someData);

// You can also address the controller explicitly:
FlutterForegroundTaskController.of(FlutterForegroundTask.currentServiceId)
    .sendDataToMain(someData);

// Send data to the task handler from the UI:
locationCtrl.sendDataToTask(someCommand);
```

> `FlutterForegroundTask.currentServiceId` is set by the native layer
> immediately after the task isolate starts. It is always `"default"` on
> the UI isolate.

## Backward compatibility

Existing single-service apps require **zero changes**:

| Aspect | Before | After |
|---|---|---|
| Manifest `<service>` entry | `ForegroundService` | Same, unchanged |
| Dart API | `FlutterForegroundTask.init(...)` | Same, unchanged |
| SharedPreferences files | `com.pravera...prefs.NOTIFICATION_OPTIONS` | Same file names for `"default"` id |
| Lifecycle listeners | `FlutterForegroundTaskPlugin.addTaskLifecycleListener(listener)` | Same signature, targets default |

The `FlutterForegroundTask` static API delegates to `FlutterForegroundTaskController.of('default')` internally.

## SharedPreferences scoping

Each service id gets its own isolated preference files:

| Service id | File name pattern |
|---|---|
| `"default"` | `com.pravera.flutter_foreground_task.prefs.NOTIFICATION_OPTIONS` (unchanged) |
| `"locationTracker"` | `com.pravera.flutter_foreground_task.prefs.locationTracker.NOTIFICATION_OPTIONS` |

This means existing installs keep their data with zero migration.

## Lifecycle listeners (Kotlin)

You can listen to lifecycle events for a specific service:

```kotlin
FlutterForegroundTaskPlugin.addTaskLifecycleListener(
    "locationTracker",
    myListener
)
```

The single-argument overload targets the default service for backward compatibility.

## Limitations

- **Android only.** iOS does not support multiple simultaneous foreground services. The multi-service controller can still be used on iOS for organizational purposes, but only one service can run at a time.
- Each additional service requires writing a small Kotlin class and registering it in `Application.onCreate()`.
- The `RebootReceiver` iterates all registered service ids on boot/package-replaced but **skips any id whose service class is not declared in the manifest**. Each remaining id is independently evaluated for `autoRunOnBoot` / `autoRunOnMyPackageReplaced`.
- Restart alarms are scoped by service id and use distinct PendingIntent request codes derived from the id's hash code. `RestartReceiver` also validates the manifest before restarting.
- Calling `startService` for a service id whose class is not in the manifest will throw an `IllegalStateException` with a message explaining which `<service>` entry is missing.
