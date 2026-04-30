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

- `Isolate.spawn` is the Flutter team's preferred migration path, but it does not support `MethodChannel.setMessageHandler` on `BackgroundIsolateBinaryMessenger`, so plugins that deliver inbound events over platform channels (BLE, sensors, location, Firebase messaging...) need a relay-aware native integration before they can work in background isolates.
- Dart SDK is likely to add `Isolate.spawn(..., dedicatedThread: true)` ([dart-lang/sdk#46943](https://github.com/dart-lang/sdk/issues/46943)), but it is not yet implemented and does not fix the callback problem.
- The "headless engine on a dedicated thread" proposal ([flutter/flutter#176053](https://github.com/flutter/flutter/issues/176053)) is `P2` and was pushed back by the engine team.

This document describes the migration path this plugin should take so that:

1. Apps on **Flutter ≤ 3.37** keep working without regressions (today's behavior + the escape-hatch flags we document).
2. Apps on **Flutter 3.38+**, where the escape hatch is gone, still get a usable, documented threading model.
3. When upstream APIs (dedicated-thread isolates or headless engines) ship, we can adopt them with minimal breakage.

---

## 2. Known bugs in the current implementation

The items in this section are concrete regressions or defects in the code as
it currently ships on this branch. They are listed in the order they need to
be fixed; items stay here until they are landed and verified.

### Bug #1 — `debugThreadId()` measures the wrong thread

- **Status**: fix landed on this branch. The helper is now backed by a Dart
  FFI probe (`lib/utils/thread_id_probe.dart`). Keep this entry until the
  integration coverage described in Phase 1 below ships.
- **Severity**: High. This is the helper the documentation tells users to
  call to decide whether `dedicatedEngine` actually separated the task
  isolate from the UI isolate. If it answers wrong, every derived conclusion
  (user guidance, CI signal, fallback logic) is wrong too.

#### Symptom

```dart
final uiTid = await FlutterForegroundTask.debugThreadId();

class MyTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final taskTid = await FlutterForegroundTask.debugThreadId();
    // Observed: uiTid == taskTid on *every* TaskExecutionMode.
    // Expected: distinct ids when dedicatedEngine is actually honored.
  }
}
```

Even with `DisableMergedPlatformUIThread=true` /
`FLTEnableMergedPlatformUIThread=false` set, or with the merged-thread
regression reverted locally, the two TIDs would come back equal because the
helper never looked at the Dart isolate's OS thread in the first place.

#### Root cause

The original implementation returned `Process.myTid()` (Android) /
`pthread_mach_thread_np(pthread_self())` (iOS) from inside a default
`MethodChannel` handler:

- `android/src/main/kotlin/com/pravera/flutter_foreground_task/MethodCallHandlerImpl.kt`
- `android/src/main/kotlin/com/pravera/flutter_foreground_task/service/ForegroundTask.kt`
- `ios/.../SwiftFlutterForegroundTaskPlugin.swift`
- `ios/.../service/ForegroundTask.swift`

Flutter's platform-channel threading rules say that handler invocations are
dispatched on the platform task runner of the target engine **unless** the
channel is created with a `BinaryMessenger.TaskQueue`. None of these
channels were. Per the Flutter engine architecture docs, on Android and iOS
*every* `FlutterEngine` in a process shares the **same** platform task
runner (and therefore the same OS thread) for channel delivery. So the
handlers always executed on the main thread and the probe always returned
the main thread's TID — whether the Dart isolate that invoked the method
was merged onto the platform thread or not.

The Dart-side glue in `lib/flutter_foreground_task_method_channel.dart`
additionally "preferred the background channel when wired and fell back to
the main channel". Both channels hit the same platform thread, so this
preference ordering only hid the bug behind plausible-looking log output
instead of fixing it.

#### Fix plan

1. Move the probe from native into the Dart VM so it executes on whichever
   isolate actually called it.
2. Use `package:universal_ffi/ffi.dart` to read the current OS thread id
   directly:
   - Android: `gettid` from `libc.so`.
   - iOS / macOS: `pthread_mach_thread_np(pthread_self())` from the main
     process image.
   - Other platforms: return `null`. The helper is a debug utility; a
     clearly-missing value is strictly better than a silently-wrong value.
3. Delete the stale `debugThreadId` handlers on both Android channels and
   the iOS plugin channel. Every code path that used to reach them is now
   served by the FFI probe.
4. Keep the public API surface identical
   (`FlutterForegroundTask.debugThreadId()` returning `Future<int?>`) so
   existing user code keeps compiling.
5. Update `documentation/threading_model.md` so the runtime-verification
   section describes the shipping behavior instead of an aspirational one.

#### Verification

Unit tests cover the Dart-side plumbing by exercising
`MethodChannelFlutterForegroundTask.debugThreadId()` on the host platform
and asserting it returns a positive integer on Android / iOS / macOS and
`null` elsewhere. Integration coverage that compares the UI isolate's TID
with `TaskHandler.onStart`'s TID on a device is still owned by
Phase 1 of the roadmap below.

---

## 2.5 Design revisions adopted from issue #352 maintainer feedback

After an initial draft of this plan was posted on
[Dev-hwang/flutter_foreground_task#352](https://github.com/Dev-hwang/flutter_foreground_task/issues/352),
@srmncnk (the issue opener) gave concrete feedback that changed the intended
shape of `TaskExecutionMode.backgroundIsolate`. The points below are captured
verbatim in intent and marked with their current status. Each point that
changed the design has a link to the section it now governs so future readers
can follow the chain.

### 2.5.1 Keep the secondary `FlutterEngine` and spawn a pure Dart `Isolate` *from* it

> "You can still spawn a new flutter engine and immediately spawn a pure dart
> isolate. That will guarantee continuous execution. It will guarantee a
> different thread than the one from UI."
> — @srmncnk, [2026-04-19](https://github.com/Dev-hwang/flutter_foreground_task/issues/352#issuecomment-3007198987)

**Status**: ✅ **Adopted.** Replaces the previous design in §7.2.1 that dropped
the secondary engine entirely. The revised topology is: the foreground service
continues to instantiate a secondary `FlutterEngine` (so plugins stay
registered and the process stays alive via the service notification), and the
`TaskHandler` body runs inside a pure Dart `Isolate` spawned from that
engine's isolate. See updated §7.2.1 (Android), §7.2.2 (iOS) and §7.3
(dispatcher).

**Why this is strictly better than "spawn from the app's UI isolate"**:

- Survives OS teardown of the UI engine — the task isolate's parent is the
  service's engine, which is kept alive by the foreground notification, not
  by the UI.
- Keeps `registerPlugins(engine)` working on the service side, so incoming
  plugin callbacks (§2.5.3) have a live messenger to dispatch against.
- Plays nicely with `BackgroundIsolateBinaryMessenger.ensureInitialized(token)`
  using the secondary engine's `RootIsolateToken` instead of the app's.

### 2.5.2 `FlutterEngineGroup` does not help here

> "IMO separate FlutterEngineGroup does not help."
> — @srmncnk, [2026-04-19](https://github.com/Dev-hwang/flutter_foreground_task/issues/352#issuecomment-3007198987)

**Status**: ✅ **Confirmed as non-goal.** Already aligned with the plan — no
section referenced `FlutterEngineGroup` as a solution, and Phase 3 only
mentions it as a possible future *option* if upstream ships dedicated-thread
semantics on engine groups. No change required; this entry exists so the
rationale is not lost the next time somebody proposes it.

### 2.5.3 Thread pinning is not guaranteed until Dart SDK lands it

> "It will not be always the same thread (still waiting for the [dart] team
> pr to land)."
> — @srmncnk, [2026-04-19](https://github.com/Dev-hwang/flutter_foreground_task/issues/352#issuecomment-3007198987)

**Status**: ✅ **Acknowledged in design.** The Dart isolate spawned from the
secondary engine will run on Dart's VM thread pool, which today can migrate
between OS threads across GC / suspend points. This is acceptable because:

- The *UI thread is still distinct* from whichever pool thread is carrying the
  task isolate at any moment — that solves the regression §1 describes.
- When [dart-lang/sdk#46943](https://github.com/dart-lang/sdk/issues/46943)
  ships `Isolate.spawn(..., dedicatedThread: true)` (or the equivalent), we
  flip a single flag in the dispatcher. No API change is required.

The public documentation (§7.5, `documentation/threading_model.md`) already
calls this out as "separate thread, not a pinned thread"; keep that framing
when writing user-facing copy.

### 2.5.4 `MethodChannel.setMessageHandler` callbacks can migrate via FFI

> "Callbacks won't work but can be achieved via hacking the ffi api."
> "Did you use NativeCallable?
> https://api.dart.dev/dart-ffi/NativeCallable/NativeCallable.listener.html"
> — @srmncnk,
> [2026-04-19](https://github.com/Dev-hwang/flutter_foreground_task/issues/352#issuecomment-3007198987),
> [2026-04-20](https://github.com/Dev-hwang/flutter_foreground_task/issues/352#issuecomment-3017642842)

**Status**: ✅ **Adopted as an opt-in callback migration path.** This solves the
callback problem only for plugins that adopt the relay; it does not make
arbitrary `EventChannel` / `setMessageHandler` traffic work in a background
isolate. Concretely:

- [`NativeCallable.listener`](https://api.dart.dev/dart-ffi/NativeCallable/NativeCallable.listener.html)
  creates a native function pointer that posts to the port of the isolate
  that created it. Any native thread can invoke it; the Dart-side listener
  runs on the *creating* isolate.
- The task isolate creates one `NativeCallable.listener` per callback-bearing
  plugin method, hands the pointer to native through an FFI trampoline
  (Kotlin/Swift side), and lets native invoke it whenever the underlying
  plugin would have invoked `channel.invokeMethod` against a
  `BackgroundIsolateBinaryMessenger`.
- Inbound events therefore flow: `native plugin → FFI trampoline →
  NativeCallable.listener → task isolate port → user code`, which is
  equivalent in latency to a method-channel callback but does not depend on
  `setMessageHandler` on `BackgroundIsolateBinaryMessenger` working.

The implementation shape is described in the revised §7.3 and prototyped in
§8 Phase 2. It is deliberately opt-in per plugin: we ship a **generic
`NativeCallable.listener` relay** so that plugin authors (or app authors) can
bridge their own channel-callback plugins without reinventing the FFI glue.
This supersedes the old §5 "callback problem is a non-starter" constraint only
for relay-aware plugins. Platform-channel-only plugins remain incompatible with
`backgroundIsolate` for inbound callbacks until they add a native relay
integration; apps that depend on those callbacks should choose `mergedEngine`
or `dedicatedEngine` where the legacy flags are still honored.

See the updated §12 open question about whether to ship this relay as part of
the plugin or as a sibling package.

### 2.5.5 Prior art: the author's FFI callback prototype

> "I implemented a solution that hacks the ffi for the callbacks, it's in the
> list of issues reported."
> — @ppamorim, [2026-04-19](https://github.com/Dev-hwang/flutter_foreground_task/issues/352#issuecomment-3014013113)

**Status**: 🔗 **Tracked.** The prototype informs the Phase 2 design in §8.
When the Phase 2 code lands, cross-link the PR from this section so future
readers can see the reference implementation.

---

## 3. Background: what exactly changed in Flutter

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

### 3.1 Why this directly breaks `flutter_foreground_task`

The plugin's whole selling point is "run Dart code in the background without blocking the UI". Post-merge, the background engine's isolate shares a thread with the main engine's isolate. From the OS perspective the foreground service still keeps the process alive and prevents Android from killing it, but inside the process the TaskHandler runs on the same thread as the UI.

Consequences visible to users:

- Heavy work inside `TaskHandler` (computations, synchronous FFI, database batches) janks the main UI.
- Heavy work on the main UI janks the `TaskHandler` loop, delaying sensor sampling, location updates, etc.
- Existing timing assumptions (e.g. `onRepeatEvent` being called roughly every `N` ms) no longer hold if either side is busy.
- On Flutter 3.38+ users cannot even opt out — their apps are strictly worse than on 3.28.

---

## 4. Current implementation (what we need to change)

### 4.1 Android — `ForegroundTask.kt`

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

### 4.2 iOS — `ForegroundTask.swift`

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

### 4.3 Dart-side API (`TaskHandler`)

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

## 5. Constraints & non-goals

Constraints (hard):

- **Must compile and behave reasonably** on Flutter 3.22 (our minimum in `pubspec.yaml`) up through the latest stable.
- **Must not break the existing `TaskHandler` API.** Users rely on `onStart`/`onRepeatEvent`/etc.
- **Must not rely on unreleased APIs** as the only path. Anything we depend on must exist today.
- **Must not require every user to rewrite their app.** A small, clearly-documented migration is acceptable; a forced architectural rewrite is not.
- **`invokeMethod` must keep working, and incoming callbacks must have a documented migration path.** A large fraction of our users drive plugins that use `MethodChannel.setMessageHandler` / `EventChannel` streams (BLE, location, sensors, Firebase messaging). `BackgroundIsolateBinaryMessenger` cannot deliver those callbacks directly ([flutter/flutter#119207](https://github.com/flutter/flutter/issues/119207)), so for `backgroundIsolate` mode the plugin exposes a `NativeCallable.listener`-based relay (§2.5.4, §7.3). Apps must audit callback-driven plugins before choosing this mode: plugins with no inbound callbacks are compatible, relay-aware plugins are compatible after migration, and platform-channel-only callback plugins must stay on `mergedEngine` / `dedicatedEngine` where available.

Non-goals:

- Solving the upstream threading problem. That is the Flutter/Dart teams' job.
- Offering low-latency / real-time guarantees. Dart GC still stops the world; anything truly real-time must live in C/Kotlin/Swift.
- Supporting `dart:ui` in background isolates. This plugin does not need it.

---

## 6. Threading models to support

We will offer **three execution modes** (internally; exposed as one `enum` on the Dart side) and let the user pick per-service:

| Mode | Where Dart code runs | Pros | Cons | Requires |
|------|----------------------|------|------|----------|
| `dedicatedEngine` *(current behavior, pre-3.38 only)* | Secondary `FlutterEngine` with global merge flag disabled | Full plugin support, method-channel callbacks work, same API as today | Global flag, deprecated/removed in 3.38+, forces main app onto separated threads too | Android manifest + iOS Info.plist flags still honored |
| `mergedEngine` *(default on 3.29+)* | Secondary `FlutterEngine` multiplexed on main thread | Works on every Flutter version, plugin API unchanged, method-channel callbacks work | Heavy work blocks the UI. Requires user discipline (offload via FFI/JNI/`compute`). | Nothing (default) |
| `backgroundIsolate` *(new)* | Secondary `FlutterEngine` spawned by the service (keeps process + plugins alive), and inside that engine a pure Dart `Isolate` spawned via `Isolate.spawn` with the engine's `RootIsolateToken`. `MethodChannel.invokeMethod` works through `BackgroundIsolateBinaryMessenger`; incoming callbacks work only for plugins that adopt the `NativeCallable.listener` relay (§2.5.4, §7.3). | Separate OS thread from the UI (Dart VM thread pool — not pinned until [dart-lang/sdk#46943](https://github.com/dart-lang/sdk/issues/46943) ships, see §2.5.3), survives UI engine teardown, safe against merge regression | No `dart:ui`. Platform-channel-only inbound callbacks (`EventChannel`, `setMessageHandler`) do not work until the plugin adds the relay; stream-heavy plugins such as BLE, sensors, location, and Firebase messaging need explicit verification. | Flutter 3.7+ `RootIsolateToken` support plus a plugin audit: no inbound callbacks, or relay-aware callbacks |

### 6.1 Why not just "pick one"?

The discussion on `#169339` and `#176053` makes it clear that:

- Dropping the extra engine entirely regresses plugin-callback users and loses the
  process-keepalive property of the service-owned engine. Maintainers of
  `location`, `background_locator_2`, BLE plugins, etc. all rely on method
  channels. This is why the revised `backgroundIsolate` mode (§2.5.1) keeps the
  secondary engine and nests an isolate inside it rather than replacing it.
- Keeping the extra engine only (only `mergedEngine`) regresses CPU-bound users who need a separate thread.
- There is no way to satisfy both with a single fixed choice, so we must surface the choice.

---

## 7. Proposed design

### 7.1 New Dart API

Add a new enum and an option on `ForegroundTaskOptions`:

```dart
/// Controls where the TaskHandler runs when the service starts.
///
/// - [dedicatedEngine]: Legacy behavior. A secondary `FlutterEngine`
///   is created and, if the platform allows it, the global
///   merged-thread flag is expected to be set so this engine runs
///   on a separate OS thread. If the flag is absent, startup uses
///   [mergedEngine]. If the flag is present but ignored by the
///   runtime (Flutter 3.38+), Phase 1 runtime verification must log
///   the mismatch and report [mergedEngine] as the effective mode.
/// - [mergedEngine]: A secondary `FlutterEngine` is created but is
///   multiplexed onto the main platform thread. Plugin API remains
///   fully available, including method-channel callbacks.
/// - [backgroundIsolate]: The foreground service instantiates a
///   secondary `FlutterEngine` as today (keeping the process alive
///   and plugins registered), and inside that engine's Dart isolate
///   we `Isolate.spawn` a pure Dart isolate that owns the
///   `TaskHandler`. `MethodChannel.invokeMethod` works through
///   `BackgroundIsolateBinaryMessenger` initialised with the
///   secondary engine's `RootIsolateToken`. Incoming plugin callbacks
///   work only for relay-aware plugins that route them through
///   `NativeCallable.listener` (see the threading model doc);
///   platform-channel-only callbacks won't deliver into this mode.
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

### 7.2 Native plumbing

#### 7.2.1 Android

Introduce an `executionMode` field inside `ForegroundTaskOptions` (the Kotlin model) and branch in `ForegroundTask.kt`:

```kotlin
when (executionMode) {
    ExecutionMode.DEDICATED_ENGINE,
    ExecutionMode.MERGED_ENGINE -> startWithFlutterEngine(context, /* ... */)
    ExecutionMode.BACKGROUND_ISOLATE -> startEngineAndSpawnNestedIsolate(context, /* ... */)
}
```

For the `backgroundIsolate` path (revised per §2.5.1) we **still** spawn a
secondary `FlutterEngine` — but the engine's Dart entrypoint does almost
nothing beyond calling `Isolate.spawn` to create the real task isolate and
handing over a `SendPort`/`RootIsolateToken` pair. Specifically:

1. `ForegroundTask.kt` instantiates `FlutterEngine(context)` and runs the
   plugin's registrant callback. This step is identical to the other two
   modes, so the plugin's existing plugin-registration and keep-alive
   guarantees are preserved.
2. The Dart entrypoint on the secondary engine is a thin bootstrap: it
   captures `RootIsolateToken.instance`, opens a `ReceivePort`, spawns the
   task isolate with `Isolate.spawn(entry, (token, sendPort, taskCallback))`,
   and forwards `onStart/onRepeatEvent/onDestroy` calls it receives from
   native onto the task isolate via `SendPort`.
3. The task isolate calls
   `BackgroundIsolateBinaryMessenger.ensureInitialized(token)` so that any
   `MethodChannel.invokeMethod` inside `TaskHandler` reaches the secondary
   engine's messenger. Incoming plugin callbacks are delivered via the
   `NativeCallable.listener` relay (§7.3).
4. The `FlutterForegroundService` Android component keeps doing what it does
   today — holds a foreground notification so the process stays alive and
   calls the lifecycle callbacks.

The lifecycle listener interface (`FlutterForegroundTaskLifecycleListener`) already abstracts "an engine was created / destroyed". We add a parallel set of hooks so services can observe the nested isolate without peeking inside the dispatcher:

```kotlin
interface FlutterForegroundTaskLifecycleListener {
    // existing
    fun onEngineCreate(flutterEngine: FlutterEngine) {}
    fun onEngineWillDestroy() {}
    fun onTaskStart(starter: FlutterForegroundTaskStarter) {}
    fun onTaskRepeatEvent() {}
    fun onTaskDestroy() {}

    // new (backgroundIsolate mode) — fire after the secondary engine's
    // bootstrap has spawned the task isolate and, respectively, before it
    // is torn down.
    fun onBackgroundIsolateStart() {}
    fun onBackgroundIsolateStop() {}
}
```

#### 7.2.2 iOS

iOS follows the same shape. `ForegroundTask.swift` continues to instantiate
`FlutterEngine(name:project:allowHeadlessExecution:)` and register plugins;
the engine's Dart entrypoint bootstraps the nested isolate exactly as on
Android. Because the engine (and therefore the nested isolate) is owned by
the plugin's native side, iOS-only lifecycle hooks such as
`BGContinuedProcessingTask`, `UNUserNotificationCenter`, or audio-category
wiring stay in the plugin as today — the task isolate only has to care about
Dart.

### 7.3 Dart-side dispatcher

Today the plugin publishes a single top-level entrypoint via `PluginUtils.getFlutterCallbackHandle` for a user-supplied `Function callback` and executes it in the background engine. Under `backgroundIsolate` mode, the user's callback still runs against the secondary engine, but via a nested `Isolate.spawn` whose entrypoint becomes the real host of `TaskHandler`.

Revised Dart flow for `backgroundIsolate` mode (per §2.5.1):

```
┌───────────────────────┐
│  Secondary engine's   │
│  Dart bootstrap       │   Isolate.spawn(entry, (token, sendPort, cb))
│  (spawned by native)  │────────────────────────────────────────────┐
│                       │                                            │
│  - RootIsolateToken   │                                            ▼
│  - ReceivePort        │                                    ┌──────────────────┐
│  - forwards           │                                    │ Task isolate     │
│    onStart/...        │                                    │  - RootToken     │
│                       │                                    │  - TaskHandler   │
└─────────┬─────────────┘                                    │  - BackgroundIso.│
          │   SendPort (lifecycle events)                    │    BinaryMsgr    │
          └─────────────────────────────────────────────────►│  - Ncb.listener  │
                                                             └─────────▲────────┘
                                                                       │ FFI
                                                                       │ (NativeCallable.listener)
                                                             ┌─────────┴────────┐
┌────────────────┐   method channel (no change)              │   Native plugin  │
│  UI isolate    │────────────────────────────────────────►  │   side (Kotlin/  │
│                │                                           │   Swift) inside  │
└────────────────┘                                           │   the secondary  │
                                                             │   engine         │
┌────────────────┐   method channel (existing)               └──────────────────┘
│  UI isolate    │───────────────────────────────────────►   ┌──────────────────┐
│                │                                           │  Android service │
└────────────────┘                                           │  (notification,  │
                                                             │   wakelock, OS)  │
                                                             └──────────────────┘
```

Implementation notes:

- Re-use `FlutterForegroundTask.initCommunicationPort` + `sendDataToMain`/`sendDataToTask` infrastructure. Under `backgroundIsolate` mode, lifecycle events (`onStart`, `onRepeatEvent`, `onDestroy`) are forwarded from the secondary engine's bootstrap isolate into the nested task isolate over a `SendPort`; they still originate from the native side's existing method-channel calls, so there is no new platform surface.
- The bootstrap isolate captures `RootIsolateToken.instance` from the secondary engine and forwards it to the nested isolate. The nested isolate calls `BackgroundIsolateBinaryMessenger.ensureInitialized(token)` before invoking any `MethodChannel`. Because the token belongs to the *secondary* engine, `invokeMethod` delivery hits the plugin code registered on that engine — not the UI engine.
- **Callback relay via `NativeCallable.listener`** (§2.5.4). The relay is a
  versioned native ABI, not just a raw Dart function-pointer address passed
  over a method channel. V1 exposes one C-callable trampoline shape:

  ```c
  typedef void (*fft_callback_v1)(
    uint64_t relay_id,
    const uint8_t* bytes,
    intptr_t length,
    uint64_t sequence
  );
  ```

  The Dart side owns the `NativeCallable.listener` and exposes a small helper:

  ```dart
  typedef CallbackSig = Void Function(
    Uint64 relayId,
    Pointer<Uint8> bytes,
    IntPtr length,
    Uint64 sequence,
  );

  class ForegroundTaskCallbackRelay {
    /// Registers a V1 relay and returns the opaque native pointer address plus
    /// the relay id that native must echo on every callback.
    ForegroundTaskRelayRegistration register(
      void Function(Uint8List bytes) onEvent, {
      int maxInFlight = 64,
    });

    /// Sends stop(relayId), waits for stopped(relayId), then closes the
    /// NativeCallable. Native must not invoke the pointer after this completes.
    Future<void> stop(int relayId);
  }

  class ForegroundTaskRelayRegistration {
    final int abiVersion; // 1 for fft_callback_v1.
    final int relayId;
    final int callbackAddress; // NativeCallable.nativeFunction.address.
    final int maxInFlight;
  }
  ```

  ABI rules for V1:

  - Kotlin and Swift wrappers treat the function pointer as an opaque
    pointer-sized value (`jlong` on Android/JNI, `UInt64` or `UInt` on Swift)
    and never narrow it to `Int32`. Kotlin does not call the pointer directly;
    it passes the `jlong` to a tiny JNI/C or C++ shim that casts it to
    `fft_callback_v1` and invokes the C-callable trampoline. Swift should also
    go through a C-compatible shim or an explicitly typed
    `@convention(c)` wrapper.
  - `relay_id` identifies the registered callback stream. Native must echo it
    unchanged; Dart rejects unknown ids. `sequence` is monotonically increasing
    per `relay_id` and is used only for acknowledgement and shutdown ordering.
  - `bytes` is immutable event data owned by native. `length` is pointer-sized
    (`intptr_t` / Dart `IntPtr`) and must be non-negative. Native keeps the
    pointed-to memory alive until Dart acknowledges the matching `sequence`.
    Dart copies the bytes into a `Uint8List` immediately, before running user
    code, and sends the acknowledgement after the copy succeeds. The ack is
    not delayed until the user callback finishes.
  - Each `relay_id` has a bounded in-flight window; V1 defaults to 64
    unacknowledged events. When the window is full, native must either pause
    the producer or drop according to that plugin's documented policy. It must
    not allocate an unbounded queue behind the relay.
  - Shutdown is a two-phase handshake. Dart first sends `stop(relay_id)` over
    the relay control channel. Native unregisters the callback, stops accepting
    new producer events for that relay, waits until all already-in-flight
    sequences are acknowledged, and replies `stopped(relay_id)`. Only after
    that reply may Dart call `NativeCallable.close()`.

  Plugin authors (or app authors for closed-source plugins) wire their native
  side to accept the V1 registration payload (`abiVersion`, `relayId`,
  `callbackAddress`, `maxInFlight`) through a small FFI/JNI/Swift-callable
  boundary such as `ffRegisterEventCallbackV1(...)`. The plugin ships one
  representative example in `example/` to keep the API honest.
- **Repeat-event ownership in `backgroundIsolate` mode.** Native owns
  foreground-service lifetime, notification updates, wakelock, OS callbacks,
  and the public `updateService` entrypoint. The secondary-engine bootstrap
  isolate serializes scheduling messages. The task isolate owns the active Dart
  `Timer.periodic` only after it has acknowledged the scheduling generation.
  Native must not also fire `onRepeatEvent` in this mode.
  - Startup sends the initial `TaskEventAction` from native to the bootstrap
    isolate and then to the task isolate. The task isolate starts
    `Timer.periodic` only after `TaskHandler.onStart` completes, then sends
    `repeatReady(generation)` so the bootstrap can record the active
    generation.
  - `updateService` increments a generation number and sends
    `replaceRepeatAction(generation, action)` through the bootstrap isolate.
    The task isolate cancels the previous timer before starting the new one and
    acknowledges the generation that is now active.
  - `stopService` / `onDestroy` sends `cancelRepeat(generation)` before
    dispatching destroy. The task isolate cancels the timer synchronously,
    suppresses stale ticks for older generations, then runs
    `TaskHandler.onDestroy`.
  - Tests must cover startup, interval replacement, cancellation during an
    in-flight tick, and `onDestroy` ordering before this mode is considered
    production-ready.

### 7.4 Feature detection and fallback

`dedicatedEngine` is only meaningful when the Flutter runtime still honors the
merge opt-out flag. Detection must happen in two phases:

1. **Configuration-time check**:
   - **Android**: read the `DisableMergedPlatformUIThread` meta-data ourselves and surface a warning at startup if it is missing but the user asked for `dedicatedEngine`.
   - **iOS**: read `FLTEnableMergedPlatformUIThread` from `Info.plist`. Same warning.
2. **Runtime verification when the flag is present** *(Phase 1 implementation
   requirement; not shipped until the result feeds logs and
   `effectiveExecutionMode`)*:
   - Do **not** use a `MethodChannel` handler that returns
     `Process.myTid()` / `pthread_mach_thread_np(pthread_self())`. By default,
     Flutter executes platform-channel handlers on the platform main thread
     unless the channel is explicitly attached to a Task Queue, so that only
     measures the native handler thread, not the Dart isolate we care about.
   - Instead, use the shipping isolate-side FFI probe
     (`lib/utils/thread_id_probe.dart`, exposed publicly via
     `FlutterForegroundTask.debugThreadId()`) and execute it from both the UI
     isolate and the task isolate:
     - Android: `gettid` from `libc.so`.
     - iOS / macOS: `pthread_mach_thread_np(pthread_self())` from the main
       process image.
   - When `executionMode = dedicatedEngine` and the manifest/plist flag is
     present, collect both values after `TaskHandler.onStart`.
   - If they still match, log once that the runtime ignored the opt-out flag
     and report the effective mode as `mergedEngine`.

Until that feedback loop is implemented on both Android and iOS, documentation
must present this as planned fallback behavior. Users who cannot rely on the
legacy flags should verify with `debugThreadId()` themselves or choose
`mergedEngine` / `backgroundIsolate` after auditing their plugins.

### 7.5 Documentation deliverables

As part of this work we ship:

1. This file (`documentation/merged_platform_ui_thread_mitigation.md`).
2. A new top-level `documentation/threading_model.md` explaining the three modes, the trade-offs, how to pick one, and how to mitigate main-thread contention via `compute`, FFI, Kotlin/Swift worker threads, etc. It must include this compatibility matrix:

   | Plugin behavior | `backgroundIsolate` support | Guidance |
   |-----------------|-----------------------------|----------|
   | No inbound callbacks; app only calls plugin methods | Compatible | Audit for hidden streams, then use `backgroundIsolate` if CPU isolation is needed. |
   | Inbound callbacks routed through the relay | Compatible after plugin migration | Use the V1 `NativeCallable.listener` relay and cover it with a device test. |
   | Platform-channel-only inbound callbacks (`EventChannel`, `setMessageHandler`) | Not compatible | Use `mergedEngine` or `dedicatedEngine` where available until the plugin adopts the relay. |

3. A `CHANGELOG.md` entry explicitly calling out the Flutter 3.29+ regression and our recommended migration. It must distinguish the shipped FFI `debugThreadId()` probe from the planned runtime demotion of ignored `dedicatedEngine` opt-out flags.
4. README updates (linking to the new docs; updating the "important notes" box). The README mode-selection guidance must tell users to audit callback-driven plugins before choosing `backgroundIsolate`, explicitly including BLE, sensors, location, Firebase messaging, and similar stream-heavy plugins.

---

## 8. Step-by-step implementation plan

### Phase 0 — Groundwork (no behavior change)

1. Create `TaskExecutionMode` enum and `executionMode` field on `ForegroundTaskOptions` (Dart). Default: `mergedEngine`. Equivalent enum in Kotlin and Swift with the same defaults.
2. Plumb the option through the method-channel payload (`PreferencesKey` / `ForegroundTaskOptions` native model on both platforms).
3. Add `assert`s / warnings so that unknown enum values in native fall back to `mergedEngine` and log.
4. Ship this as a minor version bump. No functional change for existing users.

### Phase 1 — `dedicatedEngine` detection, warning, and verification

1. Android: in `FlutterForegroundTaskPlugin.onAttachedToEngine`, read the `DisableMergedPlatformUIThread` meta-data. Persist the result in `PluginUtils`.
2. iOS: on first plugin call, read `FLTEnableMergedPlatformUIThread` from `Info.plist`. Persist similarly.
3. ✅ **Shipped** — `lib/utils/thread_id_probe.dart` exposes a `nativeThreadId()`
   helper backed by `package:universal_ffi/ffi.dart` (`gettid` on Android,
   `pthread_mach_thread_np(pthread_self())` on iOS/macOS). Reuse it from
   `MethodChannelFlutterForegroundTask.debugThreadId`. Phase 1 runtime
   verification will also reuse it once effective-mode reporting is wired. Do
   **not** implement this
   via `MethodChannel`; that only reports the native handler thread unless the
   channel uses a Task Queue.
4. **Implementation requirement** — when `startService` is called with
   `executionMode = dedicatedEngine`:
   - If the flag is missing → log a clear message and continue with
     `mergedEngine`.
   - If the flag is present → capture a UI-isolate TID before service start and
     a task-isolate TID from `TaskHandler.onStart`.
   - If the values differ → keep `dedicatedEngine`.
   - If the values match → log a clear message ("The merged-thread opt-out flag
     is present but the runtime still scheduled both isolates on the same OS
     thread. Reporting mergedEngine as the effective mode."), continue with
     `mergedEngine`, and expose `mergedEngine` via the public
     `effectiveExecutionMode` value.
   - Until Android and iOS both implement the log + effective-mode feedback
     loop and have a Flutter 3.38+ device test for it, user-facing docs must
     describe this fallback as planned behavior rather than shipped behavior.

### Phase 2 — `backgroundIsolate` mode

1. Dart side:
   - Add `_BackgroundIsolateBootstrap` that runs as the secondary engine's Dart entrypoint. It captures `RootIsolateToken.instance`, calls `Isolate.spawn` to create the task isolate, sets up the `SendPort`/`ReceivePort` bridge, and forwards method-channel lifecycle calls (`onStart`, `onRepeatEvent`, `onDestroy`, `onReceiveData`, notification callbacks) to the task isolate.
   - Inside the task isolate, add `_BackgroundIsolateDispatcher` that calls `BackgroundIsolateBinaryMessenger.ensureInitialized(token)`, instantiates the user's `TaskHandler`, and drives `onStart`/`onRepeatEvent`/`onDestroy`. The repeat-event timer lives here and follows the generation protocol in §7.3: startup waits for `repeatReady(generation)`, `updateService` sends `replaceRepeatAction(generation, action)`, and `stopService` / `onDestroy` sends `cancelRepeat(generation)` before destroy.
   - Add `ForegroundTaskCallbackRelay` (§7.3) wrapping `NativeCallable.listener` — lifecycle is tied to the task isolate.
   - `FlutterForegroundTaskController.startService` detects the mode and picks dispatcher: engine-only (`mergedEngine`/`dedicatedEngine`) vs engine + nested isolate (`backgroundIsolate`).
2. Android side:
   - `ForegroundService.onStartCommand` keeps running as today (notification, wakelock). In `backgroundIsolate` mode it **still instantiates** `ForegroundTask`/`FlutterEngine`; the difference is the Dart entrypoint it runs is the isolate bootstrap rather than the user's callback directly. This preserves `registerPlugins(engine)`, keeps plugins' `MethodCallHandler`s on the secondary engine reachable, and keeps process lifetime tied to the service.
   - Broadcast receivers (`onNotificationPressed`, `onNotificationButtonPressed`) invoke the usual method-channel calls; the bootstrap isolate relays them to the task isolate over its `SendPort`.
3. iOS side:
   - `BackgroundService.startService` instantiates the `FlutterEngine` as today in all modes. In `backgroundIsolate` mode, the engine runs the isolate-bootstrap entrypoint; notification / `BGContinuedProcessingTask` wiring stays in the native plugin.
4. Callback-relay docs:
   - Add `documentation/native_callback_relay.md` (new) that shows the minimal Kotlin/Swift side of a plugin integrating the FFI callback trampoline.
   - Wire one sensor-ish example in `example/` to exercise the relay end-to-end.
5. Repeat scheduling tests:
   - Cover startup ordering (`onStart` completes before the first timer starts
     and `repeatReady(generation)` is recorded).
   - Cover `updateService` replacing the interval/type with a new generation
     and cancelling the previous timer.
   - Cover `stopService` / `onDestroy` cancelling the active generation before
     destroy and suppressing stale in-flight ticks.
   - Assert native does not dispatch `onRepeatEvent` directly in
     `backgroundIsolate` mode.
6. Provide a `README` section: "Which mode should I pick?" flowchart:
   - Does your task use plugins with `setMessageHandler` callbacks **and** those plugins don't expose (and you don't want to add) an FFI callback trampoline? → `mergedEngine` (or `dedicatedEngine` on Flutter ≤ 3.37).
   - Is your task CPU-bound and uses only FFI / pure Dart / plugins you call into (or plugins that adopt the relay)? → `backgroundIsolate`.
   - Are you on Flutter ≤ 3.37 and the escape-hatch flag is set? → `dedicatedEngine` (old behavior).

### Phase 3 — Forward-looking hooks

1. Stub points ready to accept:
   - `Isolate.spawn(..., dedicatedThread: true)` once that lands in Dart SDK. Behind a version check, we can make `backgroundIsolate` mode pin to a dedicated thread automatically.
   - A `FlutterEngineGroup.Options.runOnDedicatedThread` or equivalent, if the proposal in [`flutter/flutter#176053`](https://github.com/flutter/flutter/issues/176053) lands. Add a fourth enum value (`TaskExecutionMode.dedicatedEngineOnNewThread`) with a feature-detect at runtime.
2. ✅ **Shipped** — `FlutterForegroundTask.debugThreadId()` is backed by a
   Dart-side FFI probe (`gettid` from `libc.so` on Android,
   `pthread_mach_thread_np(pthread_self())` on iOS/macOS) defined in
   `lib/utils/thread_id_probe.dart`. The previous `MethodChannel`-based
   handlers have been removed because they only measured the handler thread
   (always the platform main thread unless the channel uses a Task Queue).
   This gives users and CI a way to verify which mode is actually in effect.

### Phase 4 — Migration aids

1. `flutter_foreground_task doctor` style check: a helper that prints the current detected threading setup ("you are on Flutter 3.38, `DisableMergedPlatformUIThread` is not honored, your `executionMode` is X, therefore your task runs on thread Y").
2. A lint-on-import note (in the README's "Getting started") that points Flutter-3.38+ users directly to this document.

---

## 9. Testing plan

- **Unit tests (Dart)**: mock the platform interface and assert that `executionMode` round-trips through `ForegroundTaskOptions` preferences.
- **Integration tests**:
  - Spin a service in each mode, measure the FFI-backed `debugThreadId` from inside `TaskHandler.onStart` and compare to the UI isolate's TID. Expected:
    - `dedicatedEngine` (flag honored) → distinct TID.
    - `mergedEngine` → same TID as UI.
    - `backgroundIsolate` → distinct TID (most of the time; thread-pool).
  - On Flutter 3.38+, start `dedicatedEngine` with the legacy opt-out flag
    present and verify Android / iOS log the ignored-flag warning, expose
    `mergedEngine` as `effectiveExecutionMode`, and document the fallback as
    shipped only after this test passes.
  - Block the UI isolate for 500 ms and verify:
    - In `mergedEngine` the task's `onRepeatEvent` also stalls.
    - In `backgroundIsolate` it doesn't.
  - In `backgroundIsolate`, verify repeat scheduling uses the generation
    protocol: startup records `repeatReady(generation)`, `updateService`
    replaces the timer without stale ticks, and `stopService` / `onDestroy`
    cancels the active generation before destroy.
- **Regression tests** for the existing examples app: all modes must pass the existing `example/` smoke tests on Flutter 3.22 (minimum), current stable, and master.
- **Platform matrix**:
  - Android API 21, 26 (first with channels), 33 (POST_NOTIFICATIONS), 34 (foreground service types), 35 (compile target).
  - iOS 13, 16 (UNUserNotificationCenter nuances), 17, 26 (BGContinuedProcessingTask).

---

## 10. Risks & mitigations

| Risk | Mitigation |
|------|------------|
| `BackgroundIsolateBinaryMessenger` doesn't deliver `setMessageHandler` callbacks ([flutter/flutter#119207](https://github.com/flutter/flutter/issues/119207)). | ⚠️ Documented migration path — the `backgroundIsolate` mode ships a `NativeCallable.listener` relay (§2.5.4, §7.3) so plugins that adopt it can deliver inbound events into the task isolate. Existing platform-channel-only plugins are not transparently fixed; apps that depend on them must stay on `mergedEngine`/`dedicatedEngine` or add a per-plugin relay integration. |
| Users expect `TaskHandler` to survive the UI being killed by the OS. | ✅ Resolved in design — because `backgroundIsolate` (per §2.5.1) nests the task isolate inside the **service-owned** secondary engine, the task isolate's lifetime is tied to the foreground service (notification-backed on Android), not to the UI engine. On iOS parity with today applies: the OS can still reclaim the app, but while the process is alive the isolate runs regardless of the UI engine's state. |
| Third-party plugins register in the old engine-based flow (`setPluginRegistrantCallback`). | ✅ Resolved in design — because `backgroundIsolate` keeps the secondary engine (§2.5.1), `registerPlugins(engine)` still runs and plugins stay registered. The task isolate reaches them via `BackgroundIsolateBinaryMessenger.ensureInitialized(rootIsolateToken)` using the **secondary** engine's token. |
| A `debugThreadId()` helper implemented through `MethodChannel` measures the wrong thread. | ✅ Resolved — the probe now runs via `package:universal_ffi/ffi.dart` inside the calling isolate (`lib/utils/thread_id_probe.dart`), so it reports the actual OS thread id of that isolate. Never infer isolate affinity from the host platform-channel handler thread. See Bug #1 in §2. |
| Detection of `DisableMergedPlatformUIThread` effectiveness is heuristic. | ⚠️ Implementation requirement — run an explicit FFI TID probe when `executionMode = dedicatedEngine` is first entered. If the TID matches the main thread, log the warning and report the effective mode as `mergedEngine`; until that feedback loop lands, docs must call this a planned fallback rather than shipped behavior. |
| Upstream lands a new API (e.g. `dedicatedThread: true`) that supersedes part of this plan. | Phase 3 leaves the `TaskExecutionMode` enum extensible. The default stays `mergedEngine`, so introducing new values is non-breaking. |
| Users on Flutter 3.22–3.28 still get the old behavior "for free" and don't need to do anything. | Make sure `executionMode = dedicatedEngine` continues to *just work* on pre-3.29 Flutter without any warnings. |

---

## 11. Roll-out & communication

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

## 12. Open questions for the maintainers

1. Should the default be `mergedEngine` (safe, same as Flutter's own default) or `backgroundIsolate` (better UX for CPU-bound tasks, needs opt-in for callback-driven plugins)? **Proposed: `mergedEngine`.**
2. Do we want to deprecate `dedicatedEngine` immediately, or keep it as a documented-but-warned mode until Flutter 3.37 is out of support? **Proposed: keep it, with loud warnings, until Flutter 3.41 is minimum.**
3. Do we publish a separate companion package (e.g. `flutter_foreground_task_isolate`) for the `backgroundIsolate` mode, or keep it in the main package behind the enum? **Proposed: main package, behind the enum. Single import surface is worth the slight binary size.**
4. How do we want to evolve `TaskHandler`? Do we introduce a mode-aware interface (e.g. split lifecycle hooks by "engine mode" vs "isolate mode"), or keep a single interface and document which hooks are no-ops in which mode? **Proposed: single interface; `onNotificationButtonPressed` etc. stay wired via bootstrap-isolate → port in `backgroundIsolate` mode.**
5. **(New, from §2.5.4)** Do we ship the `NativeCallable.listener` relay (`ForegroundTaskCallbackRelay` + a minimal Kotlin/Swift sample) inside this package, or as a sibling package (`flutter_foreground_task_callback_relay`) so plugin authors can depend on it without pulling the foreground-service surface? **Proposed: keep it inside this package for v9.4, re-evaluate once a second consumer appears. A sibling package pre-emptively is over-engineering given current adoption signals on issue #352.**
6. **(New)** Should the relay be Dart-typed (e.g. `ForegroundTaskCallbackRelay<T>` with a codec) or raw-bytes (`Pointer<Uint8>` + length, like §7.3 suggests)? **Proposed: raw bytes for v1 (escape hatch), optional typed wrapper on top. Plugin authors already know their wire format; forcing a codec choice makes integration harder.**

---

## 13. References

- Flutter 3.29 release notes / thread-merge announcement.
- [flutter/flutter#150525 — Merge the platform and UI threads](https://github.com/flutter/flutter/issues/150525)
- [flutter/flutter#169339 — Flutter 3.32.0 threading issue](https://github.com/flutter/flutter/issues/169339)
- [flutter/flutter#176053 — Proposal: Headless Flutter Engine With Dedicated Thread](https://github.com/flutter/flutter/issues/176053)
- [flutter/flutter#119207 / #130570 — setMessageHandler in background isolates](https://github.com/flutter/flutter/issues/119207)
- [dart-lang/sdk#46943 — API to allow setting thread pinning for Isolates](https://github.com/dart-lang/sdk/issues/46943)
- [dart-lang/sdk#56841 — runSync / synchronous isolate entry](https://github.com/dart-lang/sdk/issues/56841)
- [naviter/flutter_threading — reproducer](https://github.com/naviter/flutter_threading)

---

## 14. Review issues found on 2026-04-30

These are the remaining design / implementation concerns found during review.
They should stay visible until each one is either fixed in code or explicitly
accepted as a documented limitation.

Criticality scale used below: **Critical** = implementation blocker or likely
crash / correctness hazard, **High** = major production or migration risk,
**Medium** = important but primarily documentation / expectation-management
risk.

1. **`backgroundIsolate` is not yet an ecosystem-wide compatibility fix.**

   Criticality: **High**
   Status: **Documentation fix applied**

   The proposed `NativeCallable.listener` relay only helps plugins that add a
   native integration point and route their callbacks through it. Existing
   platform-channel-only plugins (BLE, sensors, location, Firebase, etc.) will
   still fail to deliver inbound `EventChannel` / `setMessageHandler` messages
   into the task isolate without per-plugin work. The risk table now keeps this
   as a documented migration path rather than a transparent fix.

   **Applied fix:** the relay design stays, but the documentation contract is
   now "background isolates provide an opt-in callback migration path" rather
   than "background isolates fix plugin callbacks." In practice:

   - §2.5.4 says the relay supersedes the old "callback problem is a
     non-starter" constraint only for plugins that adopt the relay; it does not
     make arbitrary `EventChannel` / `setMessageHandler` traffic work in a
     background isolate.
   - §7.5 now requires `documentation/threading_model.md` / README to include a
     compatibility matrix with three plugin categories: no inbound callbacks
     (compatible), relay-aware callbacks (compatible after plugin migration),
     and platform-channel-only inbound callbacks (not compatible with
     `backgroundIsolate`; use `mergedEngine` or `dedicatedEngine` where
     available).
   - The mode-selection guidance requires app authors to audit every
     callback-driven plugin before choosing `backgroundIsolate`, and calls out
     BLE, sensors, location, Firebase messaging, and similar stream-heavy
     plugins as examples that need explicit verification.
   - The risk table remains marked as a documented migration path rather than
     "resolved in design" until at least one representative third-party callback
     plugin has an end-to-end relay example and passing device test.

2. **The FFI callback relay needs a concrete native ABI contract.**

   Criticality: **Critical**
   Status: **Solved**

   Passing `NativeCallable.listener.nativeFunction.address` over a method
   channel is not enough for a Kotlin / Swift plugin to call it safely. The plan
   still needs a minimal C/JNI/Swift-callable trampoline contract, pointer-size
   handling, memory ownership rules, backpressure / acknowledgement behavior,
   and a shutdown handshake that guarantees native code stops invoking the
   pointer before Dart calls `NativeCallable.close()`.

   **Proposed fix:** make §7.3 define a versioned relay ABI before any code
   lands. V1 should expose only a C-callable trampoline, with Kotlin/Swift
   wrappers treating the Dart function pointer as an opaque `jlong`/`UInt64`
   and never narrowing it:

   ```c
   typedef void (*fft_callback_v1)(
     uint64_t relay_id,
     const uint8_t* bytes,
     intptr_t length,
     uint64_t sequence
   );
   ```

   Native code must pass immutable bytes that stay alive until the Dart relay
   acknowledges `sequence`; Dart copies the payload before running user code and
   sends the acknowledgement after the copy, not after user callback completion.
   The relay should document a small bounded in-flight window (for example 64
   events per `relay_id`), where native either drops according to the plugin's
   documented policy or pauses its producer until acknowledgements arrive.
   Shutdown is a two-phase handshake: Dart first sends `stop(relay_id)`, native
   unregisters the callback and waits until all in-flight sequences are acked,
   then replies `stopped(relay_id)`. Only after that reply may Dart call
   `NativeCallable.close()`.

3. **Runtime fallback for ignored opt-out flags is planned but not implemented.**

   Criticality: **High**
   Status: **Documentation fix applied; runtime fallback pending**

   The docs describe comparing FFI-backed `debugThreadId()` values and treating
   `dedicatedEngine` as `mergedEngine` when the flag is ignored. Current Android
   and iOS native code only checks whether the manifest / plist flag is present;
   if Flutter 3.38+ ignores the flag, `effectiveExecutionMode` can still report
   `dedicatedEngine` even though the real engine topology is merged. The
   detection result needs to feed back into logs and effective-mode reporting.

   **Applied fix:** the documentation contract now says the fallback is a Phase
   1 implementation requirement, not an automatic shipped fallback. Until
   native startup consumes the FFI-backed TID comparison and updates the
   effective-mode state, docs describe this as planned behavior only:

   - §7.4 and Phase 1 keep the two-step detection design, but make clear that
     runtime verification is not complete until the task-isolate TID result
     feeds back into native logs and the public `effectiveExecutionMode` value.
   - `documentation/threading_model.md` and README must not promise automatic
     demotion from `dedicatedEngine` to `mergedEngine` on Flutter 3.38+ yet.
     They tell users to verify with `debugThreadId()` themselves, or choose
     `mergedEngine` / `backgroundIsolate` when they cannot rely on the legacy
     opt-out flags.
   - The changelog for this release must distinguish between the shipped FFI
     thread probe and the not-yet-shipped runtime fallback. The probe can be
     documented as available; fallback and effective-mode reporting stay under
     "planned" until covered by device integration tests.
   - This review item can move to **Solved** only after Android and iOS both log
     the ignored-flag warning, expose `mergedEngine` as the effective mode, and
     have at least one Flutter 3.38+ device test proving the demotion path.

4. **The "separate OS thread" wording is stronger than Dart's public guarantee.**

   Criticality: **Medium**

   `Isolate.spawn` is expected to move the nested task isolate off the merged
   UI/platform thread in current Flutter builds, and issue repros support that,
   but Dart does not yet guarantee a pinned or dedicated thread. Until
   dart-lang/sdk#46943 lands, the docs should treat `backgroundIsolate` as
   "off the UI thread in supported Flutter runtimes, not pinned and not
   real-time" and require device integration tests before recommending it as the
   main Flutter 3.38+ migration.

5. **Repeat-event ownership is underspecified for `backgroundIsolate`.**

   Criticality: **High**
   Status: **Documentation fix applied; implementation/tests pending**

   Section 7.3 previously said the repeat timer moves entirely into Dart, while the
   existing Android / iOS services currently own repeat scheduling and service
   updates mutate native `taskEventAction`. Phase 2 needs to spell out how
   `updateService` changes the interval/type after startup, which isolate owns
   cancellation, and how `onDestroy` races are handled when the timer is no
   longer native-owned.

   **Applied fix:** §7.3 and Phase 2 now document a single owner for repeat
   scheduling in `backgroundIsolate` mode. The clean contract is: native owns
   foreground-service lifetime and receives `updateService` requests, the
   bootstrap isolate serializes those requests, and the task isolate owns the
   active Dart timer after acknowledging each scheduling state:

   - Startup sends the initial `TaskEventAction` from native to the bootstrap
     isolate, then to the task isolate. The task isolate starts `Timer.periodic`
     only after `onStart` completes and the bootstrap records an
     `repeatReady(generation)` acknowledgement.
   - `updateService` increments a generation number and sends
     `replaceRepeatAction(generation, action)` through the bootstrap isolate.
     The task isolate cancels the previous timer before starting the new one
     and acknowledges the generation that is now active.
   - `stopService` / `onDestroy` sends `cancelRepeat(generation)` first. The
     task isolate cancels the timer synchronously, suppresses any stale tick for
     older generations, then runs `TaskHandler.onDestroy`.
   - Native should not also fire `onRepeatEvent` in `backgroundIsolate` mode.
     Its repeat scheduler is disabled for this mode; native remains responsible
     only for service lifetime, notification updates, wakelock, and OS callbacks.
   - This item can move to **Solved** when the generation protocol is
     implemented and tests cover startup, interval replacement, cancellation
     during an in-flight tick, and `onDestroy` ordering.
