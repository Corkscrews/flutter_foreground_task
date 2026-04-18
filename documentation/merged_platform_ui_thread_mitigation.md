# Plan: Mitigating the Flutter 3.29+ Merged Platform/UI Thread Regression

> Tracks: [Dev-hwang/flutter_foreground_task#352](https://github.com/Dev-hwang/flutter_foreground_task/issues/352)
>
> Upstream references:
> - [flutter/flutter#150525 — Merge the platform and UI threads](https://github.com/flutter/flutter/issues/150525)
> - [flutter/flutter#169339 — Flutter 3.32.0 threading issue](https://github.com/flutter/flutter/issues/169339)
> - [flutter/flutter#176053 — Proposal: Headless Flutter Engine With Dedicated Thread](https://github.com/flutter/flutter/issues/176053)
> - [dart-lang/sdk#46943 — API to allow setting thread pinning for Isolates](https://github.com/dart-lang/sdk/issues/46943)
> - [flutter/flutter#119207 / #130570 — setMessageHandler in background isolates](https://github.com/flutter/flutter/issues/119207)

---

## 1. TL;DR

Flutter 3.29 started merging the platform thread with the UI (Dart) thread, and in 3.32 the merge became the default on iOS and Android. From that release on, **all `FlutterEngine` instances in a process multiplex their UI isolates onto the same OS thread (the main/platform thread)**. This plugin's core design — spawning a secondary `FlutterEngine` from a foreground service so heavy Dart work runs off the UI thread — no longer achieves thread isolation.

The temporary escape hatches (`DisableMergedPlatformUIThread` on Android, `FLTEnableMergedPlatformUIThread=false` on iOS) stopped working in **Flutter 3.38**. At the time of writing there is no official replacement yet:

- `Isolate.spawn` is the Flutter team's preferred migration path, but it does not support `MethodChannel.setMessageHandler` on `BackgroundIsolateBinaryMessenger`, so plugins that deliver events over platform channels (BLE, sensors, location...) break in background isolates.
- Dart SDK is likely to add `Isolate.spawn(..., dedicatedThread: true)` ([dart-lang/sdk#46943](https://github.com/dart-lang/sdk/issues/46943)), but it is not yet implemented and does not fix the callback problem.
- The "headless engine on a dedicated thread" proposal ([flutter/flutter#176053](https://github.com/flutter/flutter/issues/176053)) is `P2` and was pushed back by the engine team.

This document describes the migration path this plugin should take so that:

1. Apps on **Flutter ≤ 3.37** keep working without regressions (today's behavior + the escape-hatch flags we document).
2. Apps on **Flutter 3.38+**, where the escape hatch is gone, still get a usable, documented threading model.
3. When upstream APIs (dedicated-thread isolates or headless engines) ship, we can adopt them with minimal breakage.

---

## 2. Background: what exactly changed in Flutter

Historically each `FlutterEngine` came with its own OS thread for the UI (Dart) isolate — separate from the platform (main) thread. A foreground service created with this plugin would:

- Instantiate `FlutterEngine(context)` (Android) or `FlutterEngine(name:, allowHeadlessExecution: true)` (iOS).
- Start a Dart entrypoint via `DartExecutor.executeDartCallback(...)` / `engine.run(withEntrypoint:)`.
- Communicate with it via a `MethodChannel` on that engine's binary messenger.

Because that second engine had its **own UI thread**, users could run blocking or heavy Dart work in `TaskHandler.onStart/onRepeatEvent/...` without janking the app's UI.

Starting Flutter 3.29 and defaulting in 3.32:

- **All UI isolates in the process share the platform thread.** Spawning multiple `FlutterEngine`s now multiplexes them onto a single thread. Heavy work in the background engine directly blocks the main UI.
- `runOnPlatformThread` / platform isolates (`EnablePlatformIsolates`) became supported, enabling synchronous FFI from Dart to platform APIs.
- Two opt-outs were introduced to restore the old behavior globally:
  - **Android** (`AndroidManifest.xml`):
    ```xml
    <meta-data
        android:name="io.flutter.embedding.android.DisableMergedPlatformUIThread"
        android:value="true" />
    ```
  - **iOS** (`Info.plist`):
    ```xml
    <key>FLTEnableMergedPlatformUIThread</key>
    <false/>
    ```
- Those flags **stopped being honored in Flutter 3.38.x** (see `#169339` Feb 24 2026 comment). Flutter 3.35.7 is the last stable version that both supports Xcode 26 and still accepts these flags.

### 2.1 Why this directly breaks `flutter_foreground_task`

The plugin's whole selling point is "run Dart code in the background without blocking the UI". Post-merge, the background engine's isolate shares a thread with the main engine's isolate. From the OS perspective the foreground service still keeps the process alive and prevents Android from killing it, but inside the process the TaskHandler runs on the same thread as the UI.

Consequences visible to users:

- Heavy work inside `TaskHandler` (computations, synchronous FFI, database batches) janks the main UI.
- Heavy work on the main UI janks the `TaskHandler` loop, delaying sensor sampling, location updates, etc.
- Existing timing assumptions (e.g. `onRepeatEvent` being called roughly every `N` ms) no longer hold if either side is busy.
- On Flutter 3.38+ users cannot even opt out — their apps are strictly worse than on 3.28.

---

## 3. Current implementation (what we need to change)

### 3.1 Android — `ForegroundTask.kt`

```50:72:android/src/main/kotlin/com/pravera/flutter_foreground_task/service/ForegroundTask.kt
// create flutter engine
flutterEngine = FlutterEngine(context)
flutterLoader = FlutterInjector.instance().flutterLoader()
...
taskLifecycleListener.onEngineCreate(flutterEngine)

// create background channel
val messenger = flutterEngine.dartExecutor.binaryMessenger
backgroundChannel = MethodChannel(messenger, "flutter_foreground_task/background")
backgroundChannel.setMethodCallHandler(this)

// execute callback
val callbackHandle = taskData.callbackHandle
if (callbackHandle != null) {
    val bundlePath = flutterLoader.findAppBundlePath()
    val callbackInfo = FlutterCallbackInformation.lookupCallbackInformation(callbackHandle)
    val dartCallback = DartExecutor.DartCallback(context.assets, bundlePath, callbackInfo)
    flutterEngine.dartExecutor.executeDartCallback(dartCallback)
}
```

This is a direct `FlutterEngine(context)` — which means it is subject to thread merging. The plugin has no current mechanism to:

- Opt that specific engine out of thread merging.
- Use a `FlutterEngineGroup` (which would, in the post-merge world, enable "spawn" semantics that share the isolate group).
- Fall back to a pure Dart `Isolate` when the merged-thread penalty would be unacceptable.

### 3.2 iOS — `ForegroundTask.swift`

```63:79:ios/flutter_foreground_task/Sources/flutter_foreground_task/service/ForegroundTask.swift
// create flutter engine & execute callback
let flutterEngine = FlutterEngine(name: BG_ISOLATE_NAME, project: nil, allowHeadlessExecution: true)
let isRunningEngine = flutterEngine.run(withEntrypoint: entrypoint, libraryURI: libraryURI)

if isRunningEngine {
  // register plugins
  registerPlugins(flutterEngine)
  taskLifecycleListener.onEngineCreate(flutterEngine: flutterEngine)
  ...
}
```

Same story on iOS. One more wrinkle: iOS does not have a real foreground-service concept, so we cannot piggy-back on a separate OS process to get a separate thread.

### 3.3 Dart-side API (`TaskHandler`)

```4:33:lib/task_handler.dart
abstract class TaskHandler {
  Future<void> onStart(DateTime timestamp, TaskStarter starter);
  void onRepeatEvent(DateTime timestamp);
  Future<void> onDestroy(DateTime timestamp, bool isTimeout);
  void onReceiveData(Object data) {}
  void onNotificationButtonPressed(String id) {}
  void onNotificationPressed() {}
  void onNotificationDismissed() {}
}
```

Any migration must preserve this contract. Users should not have to rewrite `TaskHandler` implementations to get a fix.

---

## 4. Constraints & non-goals

Constraints (hard):

- **Must compile and behave reasonably** on Flutter 3.22 (our minimum in `pubspec.yaml`) up through the latest stable.
- **Must not break the existing `TaskHandler` API.** Users rely on `onStart`/`onRepeatEvent`/etc.
- **Must not rely on unreleased APIs** as the only path. Anything we depend on must exist today.
- **Must not require every user to rewrite their app.** A small, clearly-documented migration is acceptable; a forced architectural rewrite is not.
- **Method-channel callbacks must keep working.** A large fraction of our users drive a plugin that uses `MethodChannel.setMessageHandler` (BLE, location, sensors). Moving to `BackgroundIsolateBinaryMessenger` without replacing callback delivery is a non-starter ([flutter/flutter#119207](https://github.com/flutter/flutter/issues/119207)).

Non-goals:

- Solving the upstream threading problem. That is the Flutter/Dart teams' job.
- Offering low-latency / real-time guarantees. Dart GC still stops the world; anything truly real-time must live in C/Kotlin/Swift.
- Supporting `dart:ui` in background isolates. This plugin does not need it.

---

## 5. Threading models to support

We will offer **three execution modes** (internally; exposed as one `enum` on the Dart side) and let the user pick per-service:

| Mode | Where Dart code runs | Pros | Cons | Requires |
|------|----------------------|------|------|----------|
| `dedicatedEngine` *(current behavior, pre-3.38 only)* | Secondary `FlutterEngine` with global merge flag disabled | Full plugin support, method-channel callbacks work, same API as today | Global flag, deprecated/removed in 3.38+, forces main app onto separated threads too | Android manifest + iOS Info.plist flags still honored |
| `mergedEngine` *(default on 3.29+)* | Secondary `FlutterEngine` multiplexed on main thread | Works on every Flutter version, plugin API unchanged, method-channel callbacks work | Heavy work blocks the UI. Requires user discipline (offload via FFI/JNI/`compute`). | Nothing (default) |
| `backgroundIsolate` *(new)* | Pure Dart `Isolate` spawned from the main engine's isolate, with `BackgroundIsolateBinaryMessenger.ensureInitialized(rootIsolateToken)` | Truly separate OS thread (thread-pool), dies only with the process, safe against merge regression | No `setMessageHandler` support — plugins that send callbacks over channels won't deliver them here. No `dart:ui`. | Plugins used in the task must be FFI/JNI-based or receive-only from Dart side |

### 5.1 Why not just "pick one"?

The discussion on `#169339` and `#176053` makes it clear that:

- Dropping the extra engine entirely (only `backgroundIsolate`) regresses plugin-callback users. Maintainers of `location`, `background_locator_2`, BLE plugins, etc. all rely on method channels.
- Keeping the extra engine only (only `mergedEngine`) regresses CPU-bound users who need a separate thread.
- There is no way to satisfy both with a single fixed choice, so we must surface the choice.

---

## 6. Proposed design

### 6.1 New Dart API

Add a new enum and an option on `ForegroundTaskOptions`:

```dart
/// Controls where the TaskHandler runs when the service starts.
///
/// - [dedicatedEngine]: Legacy behavior. A secondary `FlutterEngine`
///   is created and, if the platform allows it, the global
///   merged-thread flag is expected to be set so this engine runs
///   on a separate OS thread. Falls back to [mergedEngine] when the
///   flag is not effective (Flutter 3.38+) or absent.
/// - [mergedEngine]: A secondary `FlutterEngine` is created but is
///   multiplexed onto the main platform thread. Plugin API remains
///   fully available, including method-channel callbacks.
/// - [backgroundIsolate]: A pure Dart `Isolate` is spawned from the
///   main engine's UI isolate. Plugins that only invoke methods from
///   Dart still work via `BackgroundIsolateBinaryMessenger`, but
///   plugins that deliver events via `setMessageHandler` do not.
enum TaskExecutionMode {
  dedicatedEngine,
  mergedEngine,
  backgroundIsolate,
}
```

Wire it into `ForegroundTaskOptions`:

```dart
class ForegroundTaskOptions {
  // ... existing fields
  final TaskExecutionMode executionMode;

  const ForegroundTaskOptions({
    // ... existing params
    this.executionMode = TaskExecutionMode.mergedEngine, // safe default
  });
}
```

Default is `mergedEngine` because:

- It's the behavior users already get on Flutter 3.29+ whether they want it or not.
- It preserves 100% of the plugin API (method-channel callbacks, platform channels, `dart:ui` if anyone uses it).
- Users who explicitly want the old "dedicated thread" behavior or the new "pure isolate" behavior opt in.

### 6.2 Native plumbing

#### 6.2.1 Android

Introduce an `executionMode` field inside `ForegroundTaskOptions` (the Kotlin model) and branch in `ForegroundTask.kt`:

```kotlin
when (executionMode) {
    ExecutionMode.DEDICATED_ENGINE,
    ExecutionMode.MERGED_ENGINE -> startWithFlutterEngine(context, /* ... */)
    ExecutionMode.BACKGROUND_ISOLATE -> startWithBackgroundIsolate(context, /* ... */)
}
```

For the `backgroundIsolate` path we do **not** spawn a `FlutterEngine` at all on the service side. Instead:

1. The main engine (the app's UI engine) is responsible for spawning the isolate using `Isolate.spawn` with a `RootIsolateToken`.
2. The `FlutterForegroundService` Android component keeps doing what it does today — holds a foreground notification so the process stays alive and calls the lifecycle callbacks.
3. The service ↔ isolate communication flips direction: instead of the service pushing into a Dart engine, it publishes service lifecycle events through a `SendPort` / `ReceivePort` set up when the service starts. We already have a `sendDataToTask` / `sendDataToMain` pipeline in Dart that can be reused.

The lifecycle listener interface (`FlutterForegroundTaskLifecycleListener`) already abstracts "an engine was created / destroyed". We add a parallel set of hooks:

```kotlin
interface FlutterForegroundTaskLifecycleListener {
    // existing
    fun onEngineCreate(flutterEngine: FlutterEngine) {}
    fun onEngineWillDestroy() {}
    fun onTaskStart(starter: FlutterForegroundTaskStarter) {}
    fun onTaskRepeatEvent() {}
    fun onTaskDestroy() {}

    // new (backgroundIsolate mode) — engine hooks are simply never
    // called; the Dart side pairs with the service through a SendPort
    fun onBackgroundIsolateStart() {}
    fun onBackgroundIsolateStop() {}
}
```

#### 6.2.2 iOS

iOS cannot rely on a separate process. `backgroundIsolate` mode works the same way: spawn a Dart isolate from the main engine; the native plugin holds whatever iOS needs (`BGContinuedProcessingTask`, UNUserNotificationCenter, audio category, etc.).

### 6.3 Dart-side dispatcher

Today the plugin publishes a single top-level entrypoint via `PluginUtils.getFlutterCallbackHandle` for a user-supplied `Function callback` and executes it in the background engine. Under `backgroundIsolate` mode, the same callback runs as the entrypoint of a plain `Isolate.spawn`.

Proposed Dart flow for `backgroundIsolate` mode:

```
┌────────────────┐         spawn (RootIsolateToken)
│  UI isolate    │────────────────────────────────────────┐
│                │                                        │
│  startService  │                                        ▼
│                │                                ┌──────────────────┐
└────┬───────────┘                                │ Task isolate     │
     │        ReceivePort                         │  - RootToken     │
     │◄───────────────────────── dataToMain ──────│  - TaskHandler   │
     │                                            │  - BinaryMsgrs   │
     │        sendDataToTask                      │  - FFI-friendly  │
     │───────────────────── SendPort ────────────►│                  │
     │                                            └──────────────────┘
     │
     ▼
┌────────────────┐   method channel (no change)   ┌──────────────────┐
│  UI isolate    │──────────────────────────────►│  Android service │
│                │                                │  (notification,  │
└────────────────┘                                │   wakelock, OS)  │
                                                  └──────────────────┘
```

Implementation notes:

- Re-use `FlutterForegroundTask.initCommunicationPort` + `sendDataToMain`/`sendDataToTask` infrastructure. Under `backgroundIsolate` mode, lifecycle events (`onStart`, `onRepeatEvent`, `onDestroy`) are just ports-based messages instead of method-channel calls.
- Expose `RootIsolateToken.instance` once at plugin init time and pass it via `SendPort`. The isolate calls `BackgroundIsolateBinaryMessenger.ensureInitialized(token)` before invoking any `MethodChannel`.
- The repeat-event timer moves entirely into Dart (a simple `Timer.periodic`), so there is no native ↔ Dart hop per tick. This is actually a small win: it removes one of the current sources of main-thread traffic.

### 6.4 Feature detection and fallback

`dedicatedEngine` is only meaningful when the Flutter runtime still honors the merge opt-out flag. Detection:

- **Android**: read the `DisableMergedPlatformUIThread` meta-data ourselves and surface a warning at startup if it is missing but the user asked for `dedicatedEngine`.
- **iOS**: read `FLTEnableMergedPlatformUIThread` from `Info.plist`. Same warning.
- **Both**: if we are on Flutter 3.38+ (detected via a Dart version check or via an engine capability probe), log once that the flag is ineffective and fall back to `mergedEngine`.

No crashes. Worst case, we silently do what we'd do today and tell the user about it in logs + README.

### 6.5 Documentation deliverables

As part of this work we ship:

1. This file (`documentation/merged_platform_ui_thread_mitigation.md`).
2. A new top-level `documentation/threading_model.md` explaining the three modes, the trade-offs, how to pick one, and how to mitigate main-thread contention via `compute`, FFI, Kotlin/Swift worker threads, etc.
3. A `CHANGELOG.md` entry explicitly calling out the Flutter 3.29+ regression and our recommended migration.
4. README updates (linking to the new docs; updating the "important notes" box).

---

## 7. Step-by-step implementation plan

### Phase 0 — Groundwork (no behavior change)

1. Create `TaskExecutionMode` enum and `executionMode` field on `ForegroundTaskOptions` (Dart). Default: `mergedEngine`. Equivalent enum in Kotlin and Swift with the same defaults.
2. Plumb the option through the method-channel payload (`PreferencesKey` / `ForegroundTaskOptions` native model on both platforms).
3. Add `assert`s / warnings so that unknown enum values in native fall back to `mergedEngine` and log.
4. Ship this as a minor version bump. No functional change for existing users.

### Phase 1 — `dedicatedEngine` detection & warning

1. Android: in `FlutterForegroundTaskPlugin.onAttachedToEngine`, read the `DisableMergedPlatformUIThread` meta-data. Persist the result in `PluginUtils`.
2. iOS: on first plugin call, read `FLTEnableMergedPlatformUIThread` from `Info.plist`. Persist similarly.
3. When `startService` is called with `executionMode = dedicatedEngine`, check the persisted value:
   - If effective → behave exactly as today.
   - If not → log a clear message ("The DisableMergedPlatformUIThread flag is not honored in Flutter 3.38+. Falling back to mergedEngine. Consider TaskExecutionMode.backgroundIsolate for plugins that can use FFI/JNI."), continue with `mergedEngine`.

### Phase 2 — `backgroundIsolate` mode

1. Dart side:
   - Add `_BackgroundIsolateDispatcher` that spawns the task isolate, wires up `ReceivePort` bridges, calls `BackgroundIsolateBinaryMessenger.ensureInitialized(token)`, and invokes `TaskHandler.onStart/onRepeatEvent/onDestroy`.
   - `FlutterForegroundTaskController.startService` detects the mode and picks dispatcher (engine-based vs isolate-based).
2. Android side:
   - `ForegroundService.onStartCommand` still runs as today (notification, wakelock) but does **not** instantiate `ForegroundTask`/`FlutterEngine` in `backgroundIsolate` mode.
   - Broadcast receivers (`onNotificationPressed`, `onNotificationButtonPressed`) forward actions to the main isolate via an AIDL-less `LocalBroadcast` → main engine → Dart port.
3. iOS side:
   - `BackgroundService.startService` skips the `FlutterEngine` creation in `backgroundIsolate` mode. Notification/`BGContinuedProcessingTask` still live in the native plugin.
4. Provide a `README` section: "Which mode should I pick?" flowchart:
   - Does your task use plugins with `setMessageHandler` callbacks? → `mergedEngine` (or `dedicatedEngine` on Flutter ≤ 3.37).
   - Is your task CPU-bound and uses only FFI / pure Dart / plugins you call into? → `backgroundIsolate`.
   - Are you on Flutter ≤ 3.37 and the escape-hatch flag is set? → `dedicatedEngine` (old behavior).

### Phase 3 — Forward-looking hooks

1. Stub points ready to accept:
   - `Isolate.spawn(..., dedicatedThread: true)` once that lands in Dart SDK. Behind a version check, we can make `backgroundIsolate` mode pin to a dedicated thread automatically.
   - A `FlutterEngineGroup.Options.runOnDedicatedThread` or equivalent, if the proposal in [`flutter/flutter#176053`](https://github.com/flutter/flutter/issues/176053) lands. Add a fourth enum value (`TaskExecutionMode.dedicatedEngineOnNewThread`) with a feature-detect at runtime.
2. Expose a public test hook (`FlutterForegroundTask.debugThreadId()`) that returns the OS TID via FFI (`syscall(SYS_gettid)` on Android, `pthread_mach_thread_np(pthread_self())` on iOS). This gives users and CI a way to verify which mode is actually in effect.

### Phase 4 — Migration aids

1. `flutter_foreground_task doctor` style check: a helper that prints the current detected threading setup ("you are on Flutter 3.38, `DisableMergedPlatformUIThread` is not honored, your `executionMode` is X, therefore your task runs on thread Y").
2. A lint-on-import note (in the README's "Getting started") that points Flutter-3.38+ users directly to this document.

---

## 8. Testing plan

- **Unit tests (Dart)**: mock the platform interface and assert that `executionMode` round-trips through `ForegroundTaskOptions` preferences.
- **Integration tests**:
  - Spin a service in each mode, measure `debugThreadId` from inside `TaskHandler.onStart` and compare to the UI isolate's TID. Expected:
    - `dedicatedEngine` (flag honored) → distinct TID.
    - `mergedEngine` → same TID as UI.
    - `backgroundIsolate` → distinct TID (most of the time; thread-pool).
  - Block the UI isolate for 500 ms and verify:
    - In `mergedEngine` the task's `onRepeatEvent` also stalls.
    - In `backgroundIsolate` it doesn't.
- **Regression tests** for the existing examples app: all modes must pass the existing `example/` smoke tests on Flutter 3.22 (minimum), current stable, and master.
- **Platform matrix**:
  - Android API 21, 26 (first with channels), 33 (POST_NOTIFICATIONS), 34 (foreground service types), 35 (compile target).
  - iOS 13, 16 (UNUserNotificationCenter nuances), 17, 26 (BGContinuedProcessingTask).

---

## 9. Risks & mitigations

| Risk | Mitigation |
|------|------------|
| `BackgroundIsolateBinaryMessenger` doesn't deliver `setMessageHandler` callbacks ([flutter/flutter#119207](https://github.com/flutter/flutter/issues/119207)). | Document explicitly; point users at FFI/JNI alternatives or tell them to use `mergedEngine`. Do not silently break. |
| Users expect `TaskHandler` to survive the UI being killed by the OS. In `backgroundIsolate` mode the isolate dies when the root isolate dies. | The Android foreground service still keeps the process alive — the root isolate lives as long as the service does. On iOS, parity with today (iOS already cannot guarantee background survival). Call this out in the docs. |
| Third-party plugins register in the old engine-based flow (`setPluginRegistrantCallback`). | For `backgroundIsolate` mode we do not call `registerPlugins` (there is no secondary engine). Plugins that work via the root isolate's messenger are still available. Plugins that require a second engine must stick to `mergedEngine`/`dedicatedEngine`. |
| Detection of `DisableMergedPlatformUIThread` effectiveness is heuristic. | Run an explicit FFI TID probe when `executionMode = dedicatedEngine` is first entered. If the TID matches the main thread, log the warning and flip to `mergedEngine`. |
| Upstream lands a new API (e.g. `dedicatedThread: true`) that supersedes part of this plan. | Phase 3 leaves the `TaskExecutionMode` enum extensible. The default stays `mergedEngine`, so introducing new values is non-breaking. |
| Users on Flutter 3.22–3.28 still get the old behavior "for free" and don't need to do anything. | Make sure `executionMode = dedicatedEngine` continues to *just work* on pre-3.29 Flutter without any warnings. |

---

## 10. Roll-out & communication

1. **Version bump**: ship the `executionMode` option as a **minor** release (default behavior unchanged). Changelog entry must explicitly describe:
   - The underlying Flutter change.
   - The three modes.
   - The default (`mergedEngine`).
   - Why it is different from pre-3.29 Flutter (calls out the "same thread as UI" caveat).
2. **README**: add a prominent callout at the top ("If you upgraded to Flutter 3.29+, please read this") pointing at `documentation/threading_model.md`.
3. **Issue triage template**: update `.github` issue template to ask the user which `TaskExecutionMode` they're using + Flutter version, since those will be the two dominant causes of reports.
4. **Long-term**: track upstream progress. Re-evaluate defaults when:
   - [`dart-lang/sdk#46943`](https://github.com/dart-lang/sdk/issues/46943) lands `dedicatedThread: true` in a stable Dart SDK → adopt in `backgroundIsolate` mode, likely making it the recommended default.
   - [`flutter/flutter#176053`](https://github.com/flutter/flutter/issues/176053) lands headless-engine-with-dedicated-thread → add `TaskExecutionMode.dedicatedEngineOnNewThread` and probably flip the default there.

---

## 11. Open questions for the maintainers

1. Should the default be `mergedEngine` (safe, same as Flutter's own default) or `backgroundIsolate` (better UX, but breaks method-channel-callback plugins)? **Proposed: `mergedEngine`.**
2. Do we want to deprecate `dedicatedEngine` immediately, or keep it as a documented-but-warned mode until Flutter 3.37 is out of support? **Proposed: keep it, with loud warnings, until Flutter 3.41 is minimum.**
3. Do we publish a separate companion package (e.g. `flutter_foreground_task_isolate`) for the `backgroundIsolate` mode, or keep it in the main package behind the enum? **Proposed: main package, behind the enum. Single import surface is worth the slight binary size.**
4. How do we want to evolve `TaskHandler`? Do we introduce a mode-aware interface (e.g. split lifecycle hooks by "engine mode" vs "isolate mode"), or keep a single interface and document which hooks are no-ops in which mode? **Proposed: single interface; `onNotificationButtonPressed` etc. stay wired via root-isolate → port in `backgroundIsolate` mode.**

---

## 12. References

- Flutter 3.29 release notes / thread-merge announcement.
- [flutter/flutter#150525 — Merge the platform and UI threads](https://github.com/flutter/flutter/issues/150525)
- [flutter/flutter#169339 — Flutter 3.32.0 threading issue](https://github.com/flutter/flutter/issues/169339)
- [flutter/flutter#176053 — Proposal: Headless Flutter Engine With Dedicated Thread](https://github.com/flutter/flutter/issues/176053)
- [flutter/flutter#119207 / #130570 — setMessageHandler in background isolates](https://github.com/flutter/flutter/issues/119207)
- [dart-lang/sdk#46943 — API to allow setting thread pinning for Isolates](https://github.com/dart-lang/sdk/issues/46943)
- [dart-lang/sdk#56841 — runSync / synchronous isolate entry](https://github.com/dart-lang/sdk/issues/56841)
- [naviter/flutter_threading — reproducer](https://github.com/naviter/flutter_threading)
