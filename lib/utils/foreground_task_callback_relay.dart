import 'dart:ffi';
import 'dart:typed_data';

const int _callbackRelayAbiVersion = 1;
const int _defaultMaxInFlight = 64;

/// Native C signature exposed by [ForegroundTaskCallbackRelay].
///
/// ```c
/// typedef void (*fft_callback_v1)(
///   uint64_t relay_id,
///   const uint8_t* bytes,
///   intptr_t length,
///   uint64_t sequence
/// );
/// ```
///
/// `NativeCallable.listener` delivers the invocation to Dart asynchronously:
/// the native call returns immediately and the attached Dart closure runs on
/// the creating isolate's event loop. Native must keep `bytes` valid until
/// Dart acknowledges the matching `sequence`.
typedef ForegroundTaskCallbackRelaySignature =
    Void Function(
      Uint64 relayId,
      Pointer<Uint8> bytes,
      IntPtr length,
      Uint64 sequence,
    );

/// Dart signature matching [ForegroundTaskCallbackRelaySignature].
typedef ForegroundTaskCallbackRelayFn =
    void Function(int relayId, Pointer<Uint8> bytes, int length, int sequence);

/// Called after Dart has copied the native payload and before user code runs.
typedef ForegroundTaskRelayAcknowledge =
    void Function(ForegroundTaskRelayAck ack);

/// Called by [ForegroundTaskCallbackRelay.stop] to request native shutdown.
typedef ForegroundTaskRelayStop = Future<void> Function(int relayId);

/// Acknowledgement emitted after Dart copies one V1 relay event.
class ForegroundTaskRelayAck {
  const ForegroundTaskRelayAck({required this.relayId, required this.sequence});

  final int relayId;
  final int sequence;

  Map<String, Object> toJson() => <String, Object>{
    'relayId': relayId,
    'sequence': sequence,
  };
}

/// Registration payload handed to native code.
///
/// Native must treat [callbackAddress] as an opaque pointer-sized value
/// (`jlong` on Android/JNI, `UInt64`/`UInt` on Swift) and invoke it only
/// through a C-compatible `fft_callback_v1` trampoline.
class ForegroundTaskRelayRegistration {
  const ForegroundTaskRelayRegistration({
    required this.relayId,
    required this.callbackAddress,
    this.maxInFlight = _defaultMaxInFlight,
  }) : abiVersion = _callbackRelayAbiVersion,
       assert(maxInFlight > 0, 'maxInFlight must be greater than zero.');

  final int abiVersion;
  final int relayId;
  final int callbackAddress;
  final int maxInFlight;

  Map<String, Object> toJson() => <String, Object>{
    'abiVersion': abiVersion,
    'relayId': relayId,
    'callbackAddress': callbackAddress,
    'maxInFlight': maxInFlight,
  };
}

/// A raw-bytes FFI callback relay for delivering events from native code into
/// a Dart isolate.
///
/// Use this when a plugin's native side normally delivers events via
/// `MethodChannel.setMessageHandler` and you need the same events to reach a
/// background isolate where `BackgroundIsolateBinaryMessenger` cannot deliver
/// them (for example [TaskExecutionMode.backgroundIsolate], or any custom
/// isolate you spawn yourself).
///
/// The relay wraps [NativeCallable.listener] so that callbacks run on the
/// isolate that created the relay. Each invocation copies `bytes` to a
/// Dart-owned [Uint8List], acknowledges `sequence`, then invokes [onEvent].
///
/// Lifecycle:
///
///  * Create via [ForegroundTaskCallbackRelay.listener] on the isolate that
///    should receive events.
///  * Hand [registration] to native. It includes the ABI version, relay id,
///    opaque callback address, and bounded in-flight window.
///  * Call [stop] before the isolate exits. It sends `stop(relayId)` through
///    your [ForegroundTaskRelayStop] hook, waits for native to unregister the
///    callback and drain acknowledged sequences, then closes the callable.
class ForegroundTaskCallbackRelay {
  ForegroundTaskCallbackRelay._({
    required NativeCallable<ForegroundTaskCallbackRelaySignature> callable,
    required void Function(Uint8List bytes) onEvent,
    required int relayId,
    required int maxInFlight,
    required ForegroundTaskRelayAcknowledge onAcknowledge,
    ForegroundTaskRelayStop? onStop,
  }) : _callable = callable,
       _onEvent = onEvent,
       _relayId = relayId,
       _maxInFlight = maxInFlight,
       _onAcknowledge = onAcknowledge,
       _onStop = onStop;

  /// Creates a relay that forwards each native invocation to [onEvent].
  ///
  /// [onEvent] is invoked on the creating isolate's event loop. The [Uint8List]
  /// it receives is a fresh copy owned by Dart; it is safe to retain or mutate.
  ///
  /// [onAcknowledge] is invoked after that copy succeeds and before [onEvent]
  /// runs. Native uses it to free/reuse the event buffer and advance its
  /// bounded in-flight window.
  factory ForegroundTaskCallbackRelay.listener(
    void Function(Uint8List bytes) onEvent, {
    int relayId = 1,
    int maxInFlight = _defaultMaxInFlight,
    ForegroundTaskRelayAcknowledge? onAcknowledge,
    ForegroundTaskRelayStop? onStop,
  }) {
    if (maxInFlight <= 0) {
      throw ArgumentError.value(
        maxInFlight,
        'maxInFlight',
        'must be greater than zero',
      );
    }

    late final ForegroundTaskCallbackRelay relay;
    final NativeCallable<ForegroundTaskCallbackRelaySignature> callable =
        NativeCallable<ForegroundTaskCallbackRelaySignature>.listener((
          int callbackRelayId,
          Pointer<Uint8> ptr,
          int length,
          int sequence,
        ) {
          relay._copyAcknowledgeAndDispatch(
            callbackRelayId,
            ptr,
            length,
            sequence,
          );
        });

    relay = ForegroundTaskCallbackRelay._(
      callable: callable,
      onEvent: onEvent,
      relayId: relayId,
      maxInFlight: maxInFlight,
      onAcknowledge: onAcknowledge ?? (_) {},
      onStop: onStop,
    );
    return relay;
  }

  final NativeCallable<ForegroundTaskCallbackRelaySignature> _callable;
  final void Function(Uint8List bytes) _onEvent;
  final int _relayId;
  final int _maxInFlight;
  final ForegroundTaskRelayAcknowledge _onAcknowledge;
  final ForegroundTaskRelayStop? _onStop;

  bool _closed = false;

  /// The raw native function pointer. Pass this to native code so it can invoke
  /// the relay like any other C callback.
  ///
  /// Throws [StateError] after [close] has been called.
  Pointer<NativeFunction<ForegroundTaskCallbackRelaySignature>>
  get nativeFunction {
    if (_closed) {
      throw StateError(
        'ForegroundTaskCallbackRelay.nativeFunction accessed after close().',
      );
    }
    return _callable.nativeFunction;
  }

  /// Registration payload for native code.
  ///
  /// This is the preferred value to send over a method channel because it
  /// carries the ABI version and relay metadata along with the pointer.
  ForegroundTaskRelayRegistration get registration =>
      ForegroundTaskRelayRegistration(
        relayId: _relayId,
        callbackAddress: address,
        maxInFlight: _maxInFlight,
      );

  /// Convenience: the integer address of [nativeFunction].
  ///
  /// Native must treat this as an opaque pointer-sized value and reconstitute
  /// it as `fft_callback_v1`; prefer sending [registration] where possible.
  int get address => nativeFunction.address;

  /// Returns `true` once [close] has released the underlying callable.
  bool get isClosed => _closed;

  /// Requests native shutdown for this relay, waits for confirmation, then
  /// closes the underlying [NativeCallable].
  ///
  /// Native must unregister the callback and wait until all in-flight sequences
  /// have been acknowledged before [ForegroundTaskRelayStop] completes. If no
  /// stop hook was provided this method only closes the callable, which is
  /// useful for tests and pure-Dart simulations.
  Future<void> stop() async {
    if (_closed) {
      return;
    }
    await _onStop?.call(_relayId);
    close();
  }

  /// Releases the underlying `NativeCallable`. Idempotent.
  ///
  /// After calling [close], the [nativeFunction] pointer becomes invalid;
  /// native code must not invoke it. Prefer [stop] when native currently holds
  /// the pointer.
  void close() {
    if (_closed) {
      return;
    }
    _closed = true;
    _callable.close();
  }

  void _copyAcknowledgeAndDispatch(
    int callbackRelayId,
    Pointer<Uint8> ptr,
    int length,
    int sequence,
  ) {
    if (_closed || callbackRelayId != _relayId) {
      return;
    }

    final Uint8List copy;
    if (length <= 0 || ptr == nullptr) {
      copy = Uint8List(0);
    } else {
      // `asTypedList(length)` produces a view over native memory. Copy before
      // acknowledging so native can release/reuse the buffer safely.
      copy = Uint8List.fromList(ptr.asTypedList(length));
    }

    _onAcknowledge(
      ForegroundTaskRelayAck(relayId: callbackRelayId, sequence: sequence),
    );
    _onEvent(copy);
  }
}
