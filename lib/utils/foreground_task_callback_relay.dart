import 'dart:ffi';
import 'dart:typed_data';

/// Native C signature exposed by [ForegroundTaskCallbackRelay].
///
/// `void (*)(uint8_t* bytes, int32_t length)`.
///
/// **Buffer lifetime contract.** `NativeCallable.listener` delivers the
/// invocation to Dart *asynchronously*: the native call returns immediately
/// and the attached Dart closure runs on the Dart isolate's event loop.
/// The bytes are therefore read on the Dart side **after** the native call
/// has returned, which means the native caller must keep `bytes` valid
/// until Dart has had a chance to dispatch the event.
///
/// Two patterns satisfy this:
///
///  1. **Per-event allocation**: the native side allocates a fresh
///     buffer per event, lets the relay consume it, and the *Dart side*
///     frees it after [ForegroundTaskCallbackRelay] has copied the
///     contents. Today the relay itself does not free native memory —
///     wrap the relay with your own free-callback if your native code
///     allocates; see the Risks section of
///     `documentation/merged_platform_ui_thread_mitigation.md`.
///  2. **Single long-lived buffer**: the native side owns a buffer that
///     lives at least until the relay is closed (or until the native
///     side has received an acknowledgement that the current event has
///     been consumed). The caller must not mutate the buffer between
///     the call and the Dart-side dispatch.
///
/// If neither pattern fits, use primitive-only callback signatures
/// (e.g. `void (*)(int64_t)`) so the payload travels by value through
/// `NativeCallable.listener`'s message encoding and does not depend on
/// native memory lifetime.
typedef ForegroundTaskCallbackRelaySignature = Void Function(
    Pointer<Uint8> bytes, Int32 length);

/// Dart signature matching [ForegroundTaskCallbackRelaySignature].
typedef ForegroundTaskCallbackRelayFn = void Function(
    Pointer<Uint8> bytes, int length);

/// A raw-bytes FFI callback relay for delivering events from native code
/// into a Dart isolate.
///
/// Use this when a plugin's native side normally delivers events via
/// `MethodChannel.setMessageHandler` and you need the same events to
/// reach a background isolate where `BackgroundIsolateBinaryMessenger`
/// cannot deliver them (for example [TaskExecutionMode.backgroundIsolate],
/// or any custom isolate you spawn yourself).
///
/// The relay wraps [NativeCallable.listener] so that the callback runs on
/// the isolate that created the relay, regardless of which OS thread the
/// native side invoked it on. Each invocation delivers a copy of the
/// bytes the native caller wrote into `bytes`, as a [Uint8List]. See
/// `documentation/merged_platform_ui_thread_mitigation.md` (§2.5.4, §7.3)
/// for the surrounding design.
///
/// Lifecycle:
///
///  * Create via [ForegroundTaskCallbackRelay.listener] on the isolate
///    that should receive events.
///  * Hand the native side [nativeFunction] (or its integer [address],
///    e.g. via a method-channel payload).
///  * Call [close] before the isolate exits to release the underlying
///    `NativeCallable`. Invoking the pointer after `close` is undefined
///    behavior on the native side — treat the relay's lifetime as part
///    of the plugin-native contract.
///
/// The relay is single-consumer: only one native caller should hold the
/// pointer at a time. If multiple native subscribers need delivery,
/// create one relay per subscriber or multiplex on top of a single one.
class ForegroundTaskCallbackRelay {
  ForegroundTaskCallbackRelay._(this._callable, this._onEvent);

  /// Creates a relay that forwards each native invocation to [onEvent].
  ///
  /// [onEvent] is invoked on the creating isolate's event loop (via the
  /// `NativeCallable.listener` machinery). The [Uint8List] it receives
  /// is a fresh copy owned by Dart; it is safe to retain or mutate.
  ///
  /// Throws [UnsupportedError] if FFI callbacks are not available on
  /// this runtime (e.g. web).
  factory ForegroundTaskCallbackRelay.listener(
    void Function(Uint8List bytes) onEvent,
  ) {
    final NativeCallable<ForegroundTaskCallbackRelaySignature> callable =
        NativeCallable<ForegroundTaskCallbackRelaySignature>.listener(
      (Pointer<Uint8> ptr, int length) {
        _copyAndDispatch(ptr, length, onEvent);
      },
    );
    return ForegroundTaskCallbackRelay._(callable, onEvent);
  }

  final NativeCallable<ForegroundTaskCallbackRelaySignature> _callable;

  /// Retained only so [onEvent] is reachable for the lifetime of the
  /// relay; invoked indirectly through the NativeCallable trampoline.
  // ignore: unused_field
  final void Function(Uint8List bytes) _onEvent;

  bool _closed = false;

  /// The raw native function pointer. Pass this to native code so it can
  /// invoke the relay like any other C callback.
  ///
  /// Throws [StateError] after [close] has been called.
  Pointer<NativeFunction<ForegroundTaskCallbackRelaySignature>>
      get nativeFunction {
    if (_closed) {
      throw StateError(
          'ForegroundTaskCallbackRelay.nativeFunction accessed after close().');
    }
    return _callable.nativeFunction;
  }

  /// Convenience: the integer address of [nativeFunction], suitable for
  /// shipping over a method channel. The native side reconstitutes it as
  /// a `void (*)(uint8_t*, int32_t)` C function pointer.
  int get address => nativeFunction.address;

  /// Returns `true` once [close] has released the underlying callable.
  bool get isClosed => _closed;

  /// Releases the underlying `NativeCallable`. Idempotent.
  ///
  /// After calling [close], the [nativeFunction] pointer becomes
  /// invalid; native code must not invoke it. Callers are responsible
  /// for signalling the native side to stop issuing events before
  /// closing the relay.
  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    _callable.close();
  }

  static void _copyAndDispatch(
    Pointer<Uint8> ptr,
    int length,
    void Function(Uint8List bytes) onEvent,
  ) {
    if (length <= 0 || ptr == nullptr) {
      onEvent(Uint8List(0));
      return;
    }
    // `asTypedList(length)` produces a view over native memory. We take a
    // defensive copy so `onEvent` can safely outlive the native call that
    // delivered the bytes -- which is the whole point of the listener
    // variant of `NativeCallable`.
    final Uint8List copy = Uint8List.fromList(ptr.asTypedList(length));
    onEvent(copy);
  }
}
