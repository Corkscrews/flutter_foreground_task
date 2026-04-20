import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_foreground_task/utils/foreground_task_callback_relay.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ForegroundTaskCallbackRelay', () {
    test(
        'delivers a Uint8List copy to onEvent; the Uint8List is independent '
        'of the native buffer after dispatch', () async {
      final Completer<Uint8List> received = Completer<Uint8List>();
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener((Uint8List bytes) {
        if (!received.isCompleted) {
          received.complete(bytes);
        }
      });

      // Simulate the native side: allocate a buffer, fill it, call the
      // native function pointer. Per the relay's buffer-lifetime contract,
      // the buffer must stay alive until Dart dispatches the event.
      final Uint8List payload = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
      final Pointer<Uint8> buf = calloc<Uint8>(payload.length);
      buf.asTypedList(payload.length).setAll(0, payload);
      final ForegroundTaskCallbackRelayFn fn = relay.nativeFunction
          .asFunction<ForegroundTaskCallbackRelayFn>();
      fn(buf, payload.length);

      final Uint8List delivered =
          await received.future.timeout(const Duration(seconds: 2));
      expect(delivered, equals(payload));

      // After dispatch, mutating / freeing the native buffer must not
      // affect the Uint8List the listener received (because the relay
      // took a defensive copy). This is the part of the contract the
      // relay can enforce by itself.
      buf.asTypedList(payload.length).fillRange(0, payload.length, 0);
      expect(delivered, equals(payload));

      calloc.free(buf);
      relay.close();
    });

    test('handles zero-length payloads', () async {
      final Completer<Uint8List> received = Completer<Uint8List>();
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener((Uint8List bytes) {
        if (!received.isCompleted) {
          received.complete(bytes);
        }
      });

      final Pointer<Uint8> buf = calloc<Uint8>(1);
      final ForegroundTaskCallbackRelayFn fn = relay.nativeFunction
          .asFunction<ForegroundTaskCallbackRelayFn>();
      fn(buf, 0);

      final Uint8List delivered =
          await received.future.timeout(const Duration(seconds: 2));
      expect(delivered, isEmpty);

      calloc.free(buf);
      relay.close();
    });

    test('handles null pointer and negative length without crashing',
        () async {
      final List<Uint8List> received = <Uint8List>[];
      final Completer<void> observedBoth = Completer<void>();
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener((Uint8List bytes) {
        received.add(bytes);
        if (received.length == 2 && !observedBoth.isCompleted) {
          observedBoth.complete();
        }
      });

      final ForegroundTaskCallbackRelayFn fn = relay.nativeFunction
          .asFunction<ForegroundTaskCallbackRelayFn>();

      // length <= 0 branch: we pass a non-null pointer but negative length.
      final Pointer<Uint8> buf = calloc<Uint8>(1);
      fn(buf, -1);

      // nullptr + length = 0 branch.
      fn(nullptr, 0);

      await observedBoth.future.timeout(const Duration(seconds: 2));
      expect(received, hasLength(2));
      expect(received[0], isEmpty);
      expect(received[1], isEmpty);

      calloc.free(buf);
      relay.close();
    });

    test(
        'delivers events invoked from a different isolate (simulates a '
        'native thread)', () async {
      final Completer<Uint8List> received = Completer<Uint8List>();
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener((Uint8List bytes) {
        if (!received.isCompleted) {
          received.complete(bytes);
        }
      });

      // `Isolate.spawn` is used (rather than `Isolate.run`) because the
      // latter serialises the closure, which would implicitly capture
      // `relay` / `received` from the enclosing scope and fail at
      // send-time. A top-level entrypoint avoids that entirely.
      final ReceivePort donePort = ReceivePort();
      final int address = relay.address;
      final Isolate isolate = await Isolate.spawn(
        _invokeFromForeignIsolate,
        _InvokeRequest(address: address, done: donePort.sendPort),
      );
      await donePort.first.timeout(const Duration(seconds: 2));
      donePort.close();
      isolate.kill();

      final Uint8List delivered =
          await received.future.timeout(const Duration(seconds: 2));
      expect(delivered, equals(Uint8List.fromList(<int>[9, 8, 7])));

      relay.close();
    });

    test('close() is idempotent and invalidates nativeFunction', () {
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener((_) {});

      expect(relay.isClosed, isFalse);
      relay.close();
      expect(relay.isClosed, isTrue);
      // Calling close again is a no-op.
      relay.close();

      expect(
        () => relay.nativeFunction,
        throwsA(isA<StateError>()),
      );
    });
  });
}

class _InvokeRequest {
  _InvokeRequest({required this.address, required this.done});

  final int address;
  final SendPort done;
}

/// Top-level helper called from a spawned isolate. Using a top-level
/// function keeps the closure that `Isolate.spawn` has to serialise
/// trivial (no captured state) and satisfies `SendPort.send()`'s
/// restrictions on sendable arguments.
void _invokeFromForeignIsolate(_InvokeRequest request) {
  final Pointer<NativeFunction<ForegroundTaskCallbackRelaySignature>> fnPtr =
      Pointer<NativeFunction<ForegroundTaskCallbackRelaySignature>>.fromAddress(
    request.address,
  );
  final ForegroundTaskCallbackRelayFn fn =
      fnPtr.asFunction<ForegroundTaskCallbackRelayFn>();

  final Uint8List payload = Uint8List.fromList(<int>[9, 8, 7]);
  final Pointer<Uint8> buf = calloc<Uint8>(payload.length);
  buf.asTypedList(payload.length).setAll(0, payload);
  fn(buf, payload.length);
  // NOTE: we intentionally do NOT free the buffer here. The relay's
  // listener runs asynchronously on the originating isolate; freeing
  // before dispatch would race with Dart reading `asTypedList`. In a
  // real plugin you would either allocate a fresh buffer per event and
  // let Dart free it, or keep the buffer alive for the lifetime of the
  // relay. For test purposes leaking ~3 bytes is fine.
  request.done.send(null);
}
