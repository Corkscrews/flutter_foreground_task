# Threading model

Starting with **Flutter 3.29** the engine began merging the platform and UI
threads, and as of **Flutter 3.32** the merge is the default on both Android
and iOS. Every `FlutterEngine` in the process — including the secondary engine
this plugin spawns for `TaskHandler` — now multiplexes its UI isolate onto the
**same OS thread as the main app**. Code that assumed the background engine ran
on its own thread no longer gets that isolation.

For the motivation, upstream references, and long-term roadmap, see
[merged_platform_ui_thread_mitigation.md](./merged_platform_ui_thread_mitigation.md).
This page documents the knobs the plugin exposes today and how to choose
between them.

## TL;DR

```dart
ForegroundTaskOptions(
  eventAction: ForegroundTaskEventAction.repeat(5000),

  // Default on the current plugin version. Matches Flutter 3.29+ behaviour:
  // the TaskHandler shares the platform thread with the UI isolate.
  executionMode: TaskExecutionMode.mergedEngine,
);
```

If your app's task work is mostly `await`-heavy (waiting on I/O, platform
channels, timers) the default is fine. If you do CPU-bound work inside the
TaskHandler you need to do one of:

1. **Move the hot loop off the UI thread yourself** with `Isolate.run`,
   `compute`, or a long-lived background isolate you manage, and keep
   `executionMode: TaskExecutionMode.mergedEngine`.
2. **Opt into `TaskExecutionMode.dedicatedEngine`** *and* set the Flutter
   merged-thread opt-out flag on the platform. The plugin detects whether the
   flag is present and, if not, logs a clear warning and falls back to
   `mergedEngine`.

## Execution modes

| Mode | What the plugin does | Thread isolation |
| ---- | -------------------- | ---------------- |
| `mergedEngine` *(default)* | Spawns a secondary `FlutterEngine` for the TaskHandler. Flutter multiplexes it on the platform/UI thread. | None — same OS thread as UI. |
| `dedicatedEngine` | Same as above, but relies on the platform opt-out flag so the secondary engine runs on its own OS thread. | Yes on engines that still honor the flag (Flutter ≤ 3.37). Falls back to `mergedEngine` when the flag is missing. |
| `backgroundIsolate` | Reserved for a future pure-`Isolate.spawn` implementation. Currently falls back to `mergedEngine` with a log warning. | Planned. Not yet available. |

The enum values are stable strings (`"mergedEngine"`, `"dedicatedEngine"`,
`"backgroundIsolate"`) and get persisted with the rest of the service options,
so changes take effect on the next service start.

## Opting into `dedicatedEngine`

`dedicatedEngine` requires both a Flutter engine that still supports the
merged-thread opt-out **and** the corresponding app-level flag. The plugin
checks for the flag at service start, logs a warning if it is missing, and
falls back to `mergedEngine`.

### Android — `AndroidManifest.xml`

```xml
<application ...>
  ...
  <meta-data
      android:name="io.flutter.embedding.android.DisableMergedPlatformUIThread"
      android:value="true" />
</application>
```

### iOS — `Info.plist`

```xml
<key>FLTEnableMergedPlatformUIThread</key>
<false/>
```

> **Important:** These flags stopped being honored in **Flutter 3.38**. On
> engines that ignore them, `dedicatedEngine` will still compile and run, but
> the secondary engine will end up on the platform thread just like
> `mergedEngine`. Use `debugThreadId()` (below) to verify behavior on the
> specific Flutter release you target.

### Dart

```dart
FlutterForegroundTask.init(
  androidNotificationOptions: AndroidNotificationOptions(
    channelId: 'foreground_service',
    channelName: 'Foreground Service',
  ),
  iosNotificationOptions: const IOSNotificationOptions(),
  foregroundTaskOptions: ForegroundTaskOptions(
    eventAction: ForegroundTaskEventAction.repeat(5000),
    executionMode: TaskExecutionMode.dedicatedEngine,
  ),
);
```

If the flag is missing you will see a log line similar to:

```
W/FlutterForegroundTask: TaskExecutionMode.dedicatedEngine was requested but
the `DisableMergedPlatformUIThread` AndroidManifest meta-data is not set.
Flutter 3.29+ multiplexes every FlutterEngine onto the main platform thread,
so the task will run on the same thread as the UI. Falling back to
TaskExecutionMode.mergedEngine. See documentation/threading_model.md for
guidance.
```

The equivalent message is emitted on iOS when
`FLTEnableMergedPlatformUIThread=false` is missing from `Info.plist`.

## Verifying which mode is in effect: `debugThreadId()`

The plugin exposes a debug helper that returns the OS thread id of the thread
servicing the plugin's method channel in the calling isolate:

```dart
// From the UI isolate
final uiTid = await FlutterForegroundTask.debugThreadId();
print('UI thread tid: $uiTid');

// From inside a TaskHandler
class MyTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final taskTid = await FlutterForegroundTask.debugThreadId();
    print('Task thread tid: $taskTid');
  }

  // ...
}
```

Interpretation:

- `uiTid == taskTid` → the TaskHandler is sharing the platform/UI thread
  (`mergedEngine`, or `dedicatedEngine` on a Flutter release that no longer
  honors the opt-out flag).
- `uiTid != taskTid` → the TaskHandler has its own OS thread
  (`dedicatedEngine` on a supported engine).

On Android the value is `android.os.Process.myTid()`; on iOS it is
`pthread_mach_thread_np(pthread_self())`. The helper returns `null` on
platforms where it is not implemented. It is intended for debugging and
diagnostics only — don't branch production logic on the return value.

## FAQ

**Q: My app is on Flutter 3.32+ and I don't want my TaskHandler to jank the
UI. What should I do?**

Keep `executionMode: TaskExecutionMode.mergedEngine` (the default) and make
sure any CPU-heavy work inside the TaskHandler is offloaded — either to
`Isolate.run` / `compute` for one-shot work, or to a dedicated long-lived
isolate you manage yourself. The TaskHandler itself can then stay lightweight
(orchestration, platform channels, reporting progress).

**Q: Why isn't `backgroundIsolate` implemented yet?**

`Isolate.spawn` is the Flutter team's preferred replacement, but
`MethodChannel.setMessageHandler` is not supported on the
`BackgroundIsolateBinaryMessenger` used there
([flutter/flutter#119207](https://github.com/flutter/flutter/issues/119207),
[#130570](https://github.com/flutter/flutter/issues/130570)). That breaks
plugins that deliver events via platform channels (BLE, sensors, location,
etc.). The enum value is reserved so that once a viable path exists the
plugin can switch over without breaking user code.

**Q: My logs show `TaskExecutionMode.dedicatedEngine` falling back even though
I set the meta-data / plist entry.**

Double-check the flag is in the main `AndroidManifest.xml` of your
**application** module (not a library) and that the key/value spelling matches
exactly. On iOS make sure the key lives in the main app's `Info.plist` and the
value is a boolean `<false/>`, not a string.

If the flag is present and still gets overridden, you are likely on Flutter
3.38+ where the opt-out was removed upstream — see
[flutter/flutter#169339](https://github.com/flutter/flutter/issues/169339).
