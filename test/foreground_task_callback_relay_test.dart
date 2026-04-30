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
      final List<String> order = <String>[];
      final List<ForegroundTaskRelayAck> acks = <ForegroundTaskRelayAck>[];
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener(
        (Uint8List bytes) {
          order.add('event');
          if (!received.isCompleted) {
            received.complete(bytes);
          }
        },
        relayId: 42,
        onAcknowledge: (ForegroundTaskRelayAck ack) {
          order.add('ack');
          acks.add(ack);
        },
      );

      // Simulate the native side: allocate a buffer, fill it, call the
      // native function pointer. Per the relay's buffer-lifetime contract,
      // the buffer must stay alive until Dart acknowledges the sequence.
      final Uint8List payload = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
      final Pointer<Uint8> buf = calloc<Uint8>(payload.length);
      buf.asTypedList(payload.length).setAll(0, payload);
      final ForegroundTaskCallbackRelayFn fn =
          relay.nativeFunction.asFunction<ForegroundTaskCallbackRelayFn>();
      fn(42, buf, payload.length, 7);

      final Uint8List delivered = await received.future.timeout(
        const Duration(seconds: 2),
      );
      expect(delivered, equals(payload));
      expect(order, equals(<String>['ack', 'event']));
      expect(acks.single.relayId, 42);
      expect(acks.single.sequence, 7);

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
      final ForegroundTaskCallbackRelayFn fn =
          relay.nativeFunction.asFunction<ForegroundTaskCallbackRelayFn>();
      fn(1, buf, 0, 11);

      final Uint8List delivered = await received.future.timeout(
        const Duration(seconds: 2),
      );
      expect(delivered, isEmpty);

      calloc.free(buf);
      relay.close();
    });

    test('handles null pointer and negative length without crashing', () async {
      final List<Uint8List> received = <Uint8List>[];
      final Completer<void> observedBoth = Completer<void>();
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener((Uint8List bytes) {
        received.add(bytes);
        if (received.length == 2 && !observedBoth.isCompleted) {
          observedBoth.complete();
        }
      });

      final ForegroundTaskCallbackRelayFn fn =
          relay.nativeFunction.asFunction<ForegroundTaskCallbackRelayFn>();

      // length <= 0 branch: we pass a non-null pointer but negative length.
      final Pointer<Uint8> buf = calloc<Uint8>(1);
      fn(1, buf, -1, 1);

      // nullptr + length = 0 branch.
      fn(1, nullptr, 0, 2);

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
        _InvokeRequest(
          address: address,
          relayId: relay.registration.relayId,
          done: donePort.sendPort,
        ),
      );
      await donePort.first.timeout(const Duration(seconds: 2));
      donePort.close();
      isolate.kill();

      final Uint8List delivered = await received.future.timeout(
        const Duration(seconds: 2),
      );
      expect(delivered, equals(Uint8List.fromList(<int>[9, 8, 7])));

      relay.close();
    });

    test('exposes V1 registration metadata', () {
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener(
        (_) {},
        relayId: 99,
        maxInFlight: 8,
      );

      final ForegroundTaskRelayRegistration registration = relay.registration;
      expect(registration.abiVersion, 1);
      expect(registration.relayId, 99);
      expect(registration.callbackAddress, relay.address);
      expect(registration.maxInFlight, 8);
      expect(registration.toJson(), <String, Object>{
        'abiVersion': 1,
        'relayId': 99,
        'callbackAddress': relay.address,
        'maxInFlight': 8,
      });

      relay.close();
    });

    test('ignores callbacks for a different relay id', () async {
      final List<Uint8List> received = <Uint8List>[];
      final List<ForegroundTaskRelayAck> acks = <ForegroundTaskRelayAck>[];
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener(
        received.add,
        relayId: 5,
        onAcknowledge: acks.add,
      );

      final ForegroundTaskCallbackRelayFn fn =
          relay.nativeFunction.asFunction<ForegroundTaskCallbackRelayFn>();
      final Pointer<Uint8> buf = calloc<Uint8>(1);
      fn(6, buf, 1, 1);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(received, isEmpty);
      expect(acks, isEmpty);

      calloc.free(buf);
      relay.close();
    });

    test('validates maxInFlight', () {
      expect(
        () => ForegroundTaskCallbackRelay.listener((_) {}, maxInFlight: 0),
        throwsArgumentError,
      );
    });

    test('stop waits for native shutdown hook before closing', () async {
      final List<String> order = <String>[];
      final Completer<void> stopCompleter = Completer<void>();
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener(
        (_) {},
        relayId: 123,
        onStop: (int relayId) async {
          order.add('stop:$relayId');
          await stopCompleter.future;
          order.add('stopped:$relayId');
        },
      );

      final Future<void> stopFuture = relay.stop();
      await Future<void>.delayed(Duration.zero);
      expect(relay.isClosed, isFalse);
      expect(order, equals(<String>['stop:123']));

      stopCompleter.complete();
      await stopFuture.timeout(const Duration(seconds: 2));
      expect(order, equals(<String>['stop:123', 'stopped:123']));
      expect(relay.isClosed, isTrue);
      await relay.stop();
      expect(order, equals(<String>['stop:123', 'stopped:123']));
    });

    test('close() is idempotent and invalidates nativeFunction', () {
      final ForegroundTaskCallbackRelay relay =
          ForegroundTaskCallbackRelay.listener((_) {});

      expect(relay.isClosed, isFalse);
      relay.close();
      expect(relay.isClosed, isTrue);
      // Calling close again is a no-op.
      relay.close();

      expect(() => relay.nativeFunction, throwsA(isA<StateError>()));
    });
  });
}

class _InvokeRequest {
  _InvokeRequest({
    required this.address,
    required this.relayId,
    required this.done,
  });

  final int address;
  final int relayId;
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
  fn(request.relayId, buf, payload.length, 1);
  // NOTE: we intentionally do NOT free the buffer here. The relay's listener
  // runs asynchronously on the originating isolate; freeing before ack would
  // race with Dart reading `asTypedList`. In a real plugin native would release
  // this buffer after receiving the acknowledgement for sequence 1.
  request.done.send(null);
}
