# `ForegroundTaskCallbackRelay`: delivering native callbacks into a Dart isolate

`flutter_foreground_task` exposes `ForegroundTaskCallbackRelay` in
[`lib/utils/foreground_task_callback_relay.dart`](../lib/utils/foreground_task_callback_relay.dart).
It is a thin wrapper around Dart's
[`NativeCallable.listener`](https://api.dart.dev/dart-ffi/NativeCallable/NativeCallable.listener.html)
that delivers raw byte payloads from native code into the Dart isolate
that created it.

The relay was added to unblock plugins that today deliver events via
`MethodChannel.setMessageHandler` but need to keep working when their
consumer runs in a **background isolate** (either one you spawned
yourself, or the upcoming `TaskExecutionMode.backgroundIsolate` mode of
this plugin). Background isolates cannot receive
`setMessageHandler` callbacks over `BackgroundIsolateBinaryMessenger`
— see
[flutter/flutter#119207](https://github.com/flutter/flutter/issues/119207)
— so the relay provides an FFI side channel that *does* work across
isolates and threads.

## When to use it

Reach for `ForegroundTaskCallbackRelay` when **all** of the following
hold:

- The data you need to deliver is event-driven (your plugin currently
  uses `MethodChannel.setMessageHandler`, an `EventChannel`, or a
  native-side registration callback).
- The Dart consumer runs inside an isolate that cannot install a
  `setMessageHandler` (e.g. a background isolate launched via
  `BackgroundIsolateBinaryMessenger.ensureInitialized`).
- The native side can afford to allocate the payload as raw bytes.

If your plugin only needs `invokeMethod` (Dart → native), you do **not**
need the relay — `BackgroundIsolateBinaryMessenger` already covers that
direction.

## Minimal usage

```dart
import 'dart:typed_data';

import 'package:flutter_foreground_task/utils/foreground_task_callback_relay.dart';

final ForegroundTaskCallbackRelay relay =
    ForegroundTaskCallbackRelay.listener((Uint8List bytes) {
  // Parse `bytes` however your plugin's wire format encodes events.
  // Called on *this* isolate's event loop regardless of which OS
  // thread the native side invoked it on.
});

// Hand the native function pointer to your native side. On Android /
// iOS plugin code this is typically done by passing `relay.address`
// (an int) through a MethodChannel and reconstituting it as
// `void (*)(uint8_t*, int32_t)` in C / Kotlin / Swift.
await _myPlugin.channel.invokeMethod('installCallback', relay.address);

// When you're done, release the NativeCallable. Tell the native side
// to stop issuing events first; invoking a closed relay is undefined
// behaviour.
relay.close();
```

### Native side (Android / Kotlin sketch)

```kotlin
// The Dart side has sent us `pointerAddress` (a Long).
private var callback: CPointer<CFunction<(CValuesRef<ByteVar>, Int) -> Unit>>? = null

fun installCallback(pointerAddress: Long) {
    callback = pointerAddress.toCPointer()
}

fun onEvent(payload: ByteArray) {
    val cb = callback ?: return
    memScoped {
        val buffer = allocArray<ByteVar>(payload.size)
        for (i in payload.indices) buffer[i] = payload[i]
        cb.invoke(buffer, payload.size)
        // buffer goes out of scope after `memScoped` returns; the
        // relay has already taken a copy internally before this line.
    }
}
```

### Native side (iOS / Swift sketch)

```swift
typealias CallbackFn = @convention(c) (UnsafeMutablePointer<UInt8>?, Int32) -> Void
private var callback: CallbackFn?

func installCallback(pointerAddress: Int) {
    let raw = UnsafeRawPointer(bitPattern: pointerAddress)!
    callback = unsafeBitCast(raw, to: CallbackFn.self)
}

func onEvent(_ payload: Data) {
    guard let cb = callback else { return }
    payload.withUnsafeBytes { (rawBuf: UnsafeRawBufferPointer) in
        let ptr = UnsafeMutablePointer<UInt8>(
            mutating: rawBuf.bindMemory(to: UInt8.self).baseAddress!)
        cb(ptr, Int32(payload.count))
    }
}
```

## Buffer-lifetime contract

`NativeCallable.listener` delivers the invocation to Dart
**asynchronously**: the native call returns immediately and the Dart
closure runs on the originating isolate's event loop. That means the
bytes are read on the Dart side **after** the native call has returned.
The native caller therefore **must keep the buffer alive until Dart has
had a chance to dispatch the event**.

Two patterns satisfy this:

1. **Per-event allocation.** The native side allocates a fresh buffer
   per event (`malloc`, `calloc`, or equivalent) and the *Dart side*
   frees it after `onEvent` has copied the contents.

   > The current relay implementation does not free native memory for
   > you — if your native code relies on heap allocations, wrap the
   > relay with a second pointer the Dart side can invoke to hand
   > ownership back.
2. **Single long-lived buffer.** The native side owns a buffer that
   lives at least until the relay is closed (or until it has received
   an acknowledgement that the current event has been consumed). The
   native caller must not mutate the buffer between the call and the
   Dart-side dispatch.

If neither pattern fits cleanly, use a primitive-only signature
(`void (*)(int64_t)`, `void (*)(int32_t, int32_t)`, …) so the payload
travels by value through `NativeCallable.listener`'s message encoding
and does not depend on native memory lifetime. In that case you do not
need this relay — create your own `NativeCallable.listener` directly
with the primitive signature you want.

## Lifecycle

- Create the relay **once** per consumer isolate, on that isolate.
- Single-consumer: only one native subscriber should hold the pointer
  at a time. If multiple subscribers need delivery, create one relay
  per subscriber or multiplex on top of a single one.
- Call `close()` before the isolate exits. `close()` is idempotent;
  accessing `nativeFunction` or `address` after `close()` throws
  `StateError`.

## Design references

- Section 2.5.4 of
  [merged_platform_ui_thread_mitigation.md](./merged_platform_ui_thread_mitigation.md)
  — rationale for adopting `NativeCallable.listener`.
- Section 7.3 of the same document — how the relay fits into the
  upcoming `TaskExecutionMode.backgroundIsolate` dispatcher.
- [`test/foreground_task_callback_relay_test.dart`](../test/foreground_task_callback_relay_test.dart)
  — worked examples of correct usage, including cross-isolate delivery.
