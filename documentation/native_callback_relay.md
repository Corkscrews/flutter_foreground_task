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
}, relayId: 42, onAcknowledge: (ForegroundTaskRelayAck ack) {
  // Tell native that `ack.sequence` has been copied and its buffer can be
  // released/reused.
});

// Hand the V1 registration payload to native. Native treats
// `callbackAddress` as an opaque pointer-sized value and invokes it through
// a C-compatible `fft_callback_v1` trampoline.
await _myPlugin.channel.invokeMethod(
  'installCallbackV1',
  relay.registration.toJson(),
);

// When you're done, request native shutdown and wait for it to unregister the
// callback before the NativeCallable is closed.
await relay.stop();
```

### Native side (Android / Kotlin sketch)

```kotlin
data class RelayRegistration(
    val abiVersion: Int,
    val relayId: Long,
    val callbackAddress: Long,
    val maxInFlight: Int,
)

// Kotlin keeps the pointer opaque. A tiny JNI/C shim casts callbackAddress to
// fft_callback_v1 and invokes it; Kotlin never narrows the Long to Int.
private var registration: RelayRegistration? = null
private var nextSequence = 0L

fun installCallbackV1(payload: Map<String, Any>) {
    registration = RelayRegistration(
        abiVersion = payload["abiVersion"] as Int,
        relayId = payload["relayId"] as Long,
        callbackAddress = payload["callbackAddress"] as Long,
        maxInFlight = payload["maxInFlight"] as Int,
    )
}

fun onEvent(payload: ByteArray) {
    val relay = registration ?: return
    val sequence = nextSequence++
    // Allocate/copy a stable buffer and keep it alive until Dart acknowledges
    // `sequence`; do not use a stack/memScoped buffer for listener callbacks.
    val bufferAddress = allocateStableNativeBuffer(payload)
    FftRelayJni.invokeCallbackV1(
        relay.callbackAddress,
        relay.relayId,
        bufferAddress,
        payload.size,
        sequence,
    )
}

fun onAck(relayId: Long, sequence: Long) {
    releaseStableNativeBuffer(relayId, sequence)
}
```

### Native side (iOS / Swift sketch)

```swift
typealias CallbackFn = @convention(c) (
    UInt64,
    UnsafePointer<UInt8>?,
    Int,
    UInt64
) -> Void

struct RelayRegistration {
    let abiVersion: Int
    let relayId: UInt64
    let callbackAddress: UInt64
    let maxInFlight: Int
}

private var registration: RelayRegistration?
private var callback: CallbackFn?
private var nextSequence: UInt64 = 0

func installCallbackV1(_ payload: [String: Any]) {
    let relay = RelayRegistration(
        abiVersion: payload["abiVersion"] as! Int,
        relayId: payload["relayId"] as! UInt64,
        callbackAddress: payload["callbackAddress"] as! UInt64,
        maxInFlight: payload["maxInFlight"] as! Int
    )
    registration = relay
    let raw = UnsafeRawPointer(bitPattern: UInt(relay.callbackAddress))!
    callback = unsafeBitCast(raw, to: CallbackFn.self)
}

func onEvent(_ payload: Data) {
    guard let relay = registration, let cb = callback else { return }
    let sequence = nextSequence
    nextSequence += 1
    let stableBuffer = allocateStableNativeBuffer(payload, sequence: sequence)
    cb(relay.relayId, stableBuffer, payload.count, sequence)
}

func onAck(relayId: UInt64, sequence: UInt64) {
    releaseStableNativeBuffer(relayId: relayId, sequence: sequence)
}
```

## Buffer-lifetime contract

`NativeCallable.listener` delivers the invocation to Dart
**asynchronously**: the native call returns immediately and the Dart
closure runs on the originating isolate's event loop. That means the
bytes are read on the Dart side **after** the native call has returned.
The native caller therefore **must keep the buffer alive until Dart
acknowledges the event's `sequence`**. Dart copies the payload before
running user code and invokes `onAcknowledge` after the copy succeeds.
The acknowledgement is not delayed until the user callback completes.

Each relay has a bounded in-flight window. The Dart helper exposes
`maxInFlight` in the registration payload; native must either pause the
producer or drop according to the plugin's documented policy when that
window is full. Do not hide an unbounded queue behind the relay.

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
- Call `stop()` before the isolate exits. Native should unregister the
  callback, wait until all in-flight sequences are acknowledged, then
  complete the stop hook so Dart can close the `NativeCallable`.
- `close()` remains available for tests and already-stopped native state.
  Accessing `nativeFunction` or `address` after `close()` throws `StateError`.

## Design references

- Section 2.5.4 of
  [merged_platform_ui_thread_mitigation.md](./merged_platform_ui_thread_mitigation.md)
  — rationale for adopting `NativeCallable.listener`.
- Section 7.3 of the same document — how the relay fits into the
  upcoming `TaskExecutionMode.backgroundIsolate` dispatcher.
- [`test/foreground_task_callback_relay_test.dart`](../test/foreground_task_callback_relay_test.dart)
  — worked examples of correct usage, including cross-isolate delivery.
