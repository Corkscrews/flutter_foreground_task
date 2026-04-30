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
| `backgroundIsolate` | Reserved. Once shipped, the service spawns the secondary `FlutterEngine` as today (plugins stay registered, process stays alive), and inside that engine a nested `Isolate.spawn` hosts the `TaskHandler`. Incoming plugin callbacks are relayed via `NativeCallable.listener`. Currently falls back to `mergedEngine` with a log warning. | Planned. Not yet available. See `merged_platform_ui_thread_mitigation.md` §2.5 for the adopted design and §8 Phase 2 for the implementation roadmap. |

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
> `mergedEngine`.
>
> Use [`FlutterForegroundTask.debugThreadId()`](#runtime-verification-with-debugthreadid)
> to tell the difference at runtime. The helper is now backed by an
> isolate-side `package:universal_ffi/ffi.dart` probe (`gettid` on Android,
> `pthread_mach_thread_np(pthread_self())` on iOS/macOS), so it reports the
> OS thread of whichever isolate invoked it. Earlier versions of this plugin
> implemented `debugThreadId()` via a `MethodChannel` round-trip, which
> always returned the main platform thread and could not distinguish
> `mergedEngine` from `dedicatedEngine`.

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

## Runtime verification with `debugThreadId()`

`FlutterForegroundTask.debugThreadId()` returns the OS thread id of the Dart
isolate that calls it. The implementation lives in
`lib/utils/thread_id_probe.dart` and uses `package:universal_ffi/ffi.dart`
directly:

- Android: `gettid()` from `libc.so` (returns a Linux TID).
- iOS / macOS: `pthread_mach_thread_np(pthread_self())` from the main
  process image (returns a `mach_port_t`).
- Other platforms (Linux/Windows desktop, web): `null`.

Because the probe runs inside the calling isolate, its answer reflects the
true OS thread of that isolate — not the platform-channel handler thread.
Compare one reading from the UI isolate with one from inside
`TaskHandler.onStart`:

```dart
final uiTid = await FlutterForegroundTask.debugThreadId();

class MyTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final taskTid = await FlutterForegroundTask.debugThreadId();
    print('uiTid=$uiTid taskTid=$taskTid');
  }

  // ...
}
```

Interpretation:

- `uiTid == taskTid` -> the task isolate is sharing the platform/UI thread
  (`mergedEngine`, or `dedicatedEngine` on a Flutter release that no longer
  honors the opt-out flag).
- `uiTid != taskTid` -> the task isolate has its own OS thread
  (`dedicatedEngine` on a supported engine).

### Why the older `MethodChannel`-based helper was unreliable

Earlier versions of this plugin implemented `debugThreadId()` by invoking a
method on the plugin's platform channel that returned `Process.myTid()`
(Android) or `pthread_mach_thread_np(pthread_self())` (iOS) from a default
`MethodChannel.setMethodCallHandler` body. Flutter's platform-channel
threading rules dispatch those handlers on the target engine's platform
task runner — which, on Android and iOS, is the main thread for every
`FlutterEngine` in the process unless the channel is built with a
`BinaryMessenger.TaskQueue`. None of the plugin's channels used a Task
Queue, so the helper always measured the main thread and returned the same
TID whether `mergedEngine` or `dedicatedEngine` was active.

See `documentation/merged_platform_ui_thread_mitigation.md` (Bug #1) for
the full history and the fix plan that produced the current FFI-based
implementation.

### What to expect per configuration

- Missing opt-out flag -> the plugin logs a warning and falls back to
  `mergedEngine`; `uiTid == taskTid`.
- Opt-out flag present on Flutter <= 3.37 -> `dedicatedEngine` behaves like
  the legacy dedicated-thread model; `uiTid != taskTid`.
- Opt-out flag present on Flutter 3.38+ -> the engine may still merge
  threads. `debugThreadId()` will show `uiTid == taskTid` if that happened;
  treat the effective mode as `mergedEngine` and surface it in your logs.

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
etc.).

The design adopted for this plugin (see
[`merged_platform_ui_thread_mitigation.md` §2.5](./merged_platform_ui_thread_mitigation.md#25-design-revisions-adopted-from-issue-352-maintainer-feedback))
is to keep the secondary `FlutterEngine` created by the foreground service
and, from its Dart bootstrap, `Isolate.spawn` a nested task isolate that
hosts `TaskHandler`. Plugin `invokeMethod` calls continue to work through
`BackgroundIsolateBinaryMessenger.ensureInitialized` using the **secondary**
engine's `RootIsolateToken`, and inbound callbacks are delivered via a
[`NativeCallable.listener`](https://api.dart.dev/dart-ffi/NativeCallable/NativeCallable.listener.html)
FFI trampoline that the plugin ships alongside the mode. The enum value is
reserved today so apps can opt in once the dispatcher + relay land in a
follow-up release.

**Q: My logs show `TaskExecutionMode.dedicatedEngine` falling back even though
I set the meta-data / plist entry.**

Double-check the flag is in the main `AndroidManifest.xml` of your
**application** module (not a library) and that the key/value spelling matches
exactly. On iOS make sure the key lives in the main app's `Info.plist` and the
value is a boolean `<false/>`, not a string.

If the flag is present and you still see merged-thread behavior, you are likely
on Flutter 3.38+ where the opt-out was removed upstream — see
[flutter/flutter#169339](https://github.com/flutter/flutter/issues/169339).
Confirm by calling `FlutterForegroundTask.debugThreadId()` from the UI
isolate and again from inside `TaskHandler.onStart`; equal values mean the
runtime merged the threads despite the flag, and the task is effectively
running in `mergedEngine` mode.

---

## Review issues found on 2026-04-30

These are the user-facing caveats that still need to be resolved or made
explicit before this page can be treated as the final migration guide.

1. **`backgroundIsolate` will not make existing callback-heavy plugins work by
   itself.** The reserved mode depends on plugins adopting the
   `NativeCallable.listener` relay, or on app authors adding an equivalent
   native bridge. Plugins that only expose `EventChannel` /
   `MethodChannel.setMessageHandler` callbacks will still need `mergedEngine`
   (or `dedicatedEngine` on a Flutter release where the opt-out flag works).

2. **The relay needs a native integration guide before users can rely on it.**
   A Dart callback pointer can be represented as an integer, but Kotlin and
   Swift plugin code still need a safe C/JNI/Swift-callable trampoline, buffer
   lifetime rules, a way to stop events before `close()`, and guidance for
   failures / backpressure. Without that, "callbacks are relayed via
   `NativeCallable.listener`" reads more complete than the shipped surface is.

3. **`dedicatedEngine` fallback is only automatic when the flag is missing.**
   If the manifest / plist flag is present but the Flutter runtime ignores it,
   users currently have to verify with `debugThreadId()` and interpret the
   result themselves. The plugin does not yet feed that comparison back into an
   effective-mode value or a one-shot runtime warning.

4. **Thread isolation should be described as practical, not contractual, until
   device tests prove it across supported Flutter versions.** A nested
   `Isolate.spawn` is expected to run away from the merged UI/platform thread,
   but Dart has not shipped thread pinning or a public guarantee that the
   isolate stays on one dedicated OS thread. The guide should avoid promising
   real-time behavior or stable thread identity for `backgroundIsolate`.
