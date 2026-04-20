import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../flutter_foreground_task_controller.dart';
import '../task_handler.dart';

/// Dart-side plumbing for [TaskExecutionMode.backgroundIsolate].
///
/// Invariants of this layer:
///
///  * [foregroundTaskBackgroundIsolateBootstrap] is the entrypoint the
///    native side launches inside the secondary `FlutterEngine` *instead
///    of* the user's `startCallback`. It runs on the secondary engine's
///    root isolate.
///  * Inside the bootstrap isolate we open the background
///    `MethodChannel`, capture `RootIsolateToken.instance`, and
///    `Isolate.spawn` a nested pure Dart isolate that will host the
///    user's [TaskHandler]. Lifecycle messages arriving on the
///    `MethodChannel` are forwarded to the nested isolate over a
///    [SendPort]; responses (acks) flow back the other way so
///    `MethodChannel.invokeMethod` can `await` the user's async
///    `onStart` etc.
///  * The nested isolate runs [_taskIsolateEntry]. It calls
///    `BackgroundIsolateBinaryMessenger.ensureInitialized` with the
///    bootstrap's token, flips [isInBackgroundTaskIsolate] to `true`,
///    and then invokes the user's original callback. The user's
///    `FlutterForegroundTask.setTaskHandler(handler)` then registers
///    with the dispatcher on *this* isolate (not with the MethodChannel
///    on the bootstrap isolate), and from that point on the dispatcher
///    is in charge of turning incoming `SendPort` messages into
///    `TaskHandler` method calls.
///
/// This file is intentionally side-effect-free at import time --
/// neither the bootstrap nor the nested entrypoint runs unless the
/// native side deliberately invokes it as a Dart callback. The
/// functions themselves are annotated with `@pragma('vm:entry-point')`
/// so the Dart compiler keeps them reachable for
/// `PluginUtilities.getCallbackHandle`.
///
/// Until the Android / iOS native sides are updated to execute the
/// bootstrap entrypoint (see
/// `documentation/merged_platform_ui_thread_mitigation.md` \u00a78 Phase 2),
/// the runtime still downgrades `backgroundIsolate` mode to
/// `mergedEngine`. The Dart plumbing below is therefore exercised only
/// by unit tests in this slice.

// ---------------------------------------------------------------------------
// Internal protocol between the bootstrap isolate and the task isolate.
// ---------------------------------------------------------------------------

/// Lifecycle message types forwarded from the bootstrap isolate (which
/// owns the MethodChannel) to the nested task isolate (which hosts the
/// user's TaskHandler). Kept as strings so they survive the isolate-port
/// copy path and stay readable in logs.
class _BootstrapMessage {
  _BootstrapMessage._();

  static const String onServiceIdSet = 'onServiceIdSet';
  static const String onStart = 'onStart';
  static const String onRepeatEvent = 'onRepeatEvent';
  static const String onDestroy = 'onDestroy';
  static const String onReceiveData = 'onReceiveData';
  static const String onNotificationButtonPressed =
      'onNotificationButtonPressed';
  static const String onNotificationDismissed = 'onNotificationDismissed';
  static const String onNotificationPressed = 'onNotificationPressed';
  static const String shutdown = '__shutdown__';
}

/// Envelope sent from the bootstrap isolate to the task isolate. The
/// [replyPort] is optional: it is non-null for messages where the
/// bootstrap needs to `await` completion before responding to the
/// native MethodChannel caller (e.g. [ _BootstrapMessage.onStart ]).
class _BootstrapEnvelope {
  _BootstrapEnvelope({
    required this.kind,
    this.argument,
    this.replyPort,
    required this.timestampMicros,
  });

  final String kind;
  final Object? argument;
  final SendPort? replyPort;

  /// Microsecond epoch of when the bootstrap isolate received the
  /// underlying native call. Forwarded so the task isolate can produce
  /// the same `DateTime.timestamp()` the MethodChannel path uses.
  final int timestampMicros;
}

/// Handshake payload sent from the task isolate to the bootstrap once
/// the user's `setTaskHandler` has registered a handler. The bootstrap
/// only starts draining its inbox after receiving this, so early
/// lifecycle events cannot race with handler registration.
class _DispatcherReady {
  _DispatcherReady(this.inboundPort);

  final SendPort inboundPort;
}

/// Arguments for `Isolate.spawn(_taskIsolateEntry, ...)`. Must be
/// sendable: token is a [RootIsolateToken], the handle is an `int`,
/// the SendPort is sendable by Dart.
class _TaskIsolateSpawnArgs {
  _TaskIsolateSpawnArgs({
    required this.rootIsolateToken,
    required this.userCallbackHandle,
    required this.bootstrapSendPort,
  });

  final RootIsolateToken rootIsolateToken;
  final int userCallbackHandle;
  final SendPort bootstrapSendPort;
}

// ---------------------------------------------------------------------------
// Public (library-internal) flags and accessors used by the
// MethodChannelFlutterForegroundTask routing logic.
// ---------------------------------------------------------------------------

/// Zone-level flag: `true` if the current isolate is the nested task
/// isolate spawned by [foregroundTaskBackgroundIsolateBootstrap]. The
/// dispatcher sets this once, early, so
/// `MethodChannelFlutterForegroundTask.setTaskHandler` can branch on it.
///
/// This is isolate-local by virtue of being a plain Dart static: every
/// isolate has its own copy of the field.
bool _isInBackgroundTaskIsolate = false;

/// Returns `true` when the caller runs inside the nested task isolate.
bool get isInBackgroundTaskIsolate => _isInBackgroundTaskIsolate;

/// Marks the current isolate as the nested task isolate. Exposed for
/// tests and for the dispatcher itself.
@visibleForTesting
void debugMarkAsBackgroundTaskIsolate({bool value = true}) {
  _isInBackgroundTaskIsolate = value;
}

/// Registry used by `MethodChannelFlutterForegroundTask.setTaskHandler`
/// when [isInBackgroundTaskIsolate] is true. The dispatcher sets its
/// own receiver here before invoking the user's callback, so when the
/// user's callback calls `FlutterForegroundTask.setTaskHandler(handler)`
/// the handler lands on the dispatcher rather than on an unreachable
/// MethodChannel.
BackgroundTaskDispatcher? _activeDispatcher;

/// The dispatcher protocol exposed to
/// `MethodChannelFlutterForegroundTask`.
abstract class BackgroundTaskDispatcher {
  /// Called by `setTaskHandler` when running in the nested task
  /// isolate. The dispatcher takes ownership of [handler] and wires it
  /// to its inbound SendPort.
  void attachTaskHandler(TaskHandler handler);
}

/// Registers a dispatcher for the current isolate. Must be called
/// exactly once per nested task isolate, from the dispatcher itself.
void registerBackgroundTaskDispatcher(BackgroundTaskDispatcher dispatcher) {
  _activeDispatcher = dispatcher;
}

/// Clears the registered dispatcher. Exposed for tests; the runtime
/// leaves the dispatcher in place for the lifetime of the isolate.
@visibleForTesting
void debugClearBackgroundTaskDispatcher() {
  _activeDispatcher = null;
}

/// Returns the currently-registered dispatcher, or `null` if this
/// isolate has no dispatcher (e.g. it is the UI isolate or the
/// mergedEngine / dedicatedEngine path).
BackgroundTaskDispatcher? get activeBackgroundTaskDispatcher =>
    _activeDispatcher;

// ---------------------------------------------------------------------------
// Bootstrap entrypoint (runs inside the secondary FlutterEngine).
// ---------------------------------------------------------------------------

/// Top-level entrypoint invoked by the native side (Android
/// `DartExecutor.executeDartCallback`, iOS
/// `FlutterEngine.run(withEntrypoint:)`) when a service is starting in
/// [TaskExecutionMode.backgroundIsolate] mode.
///
/// The native side must have resolved this function's callback handle
/// via `PluginUtilities.getCallbackHandle` on the Dart side beforehand
/// and passed that integer down to the native service so it can look it
/// up with `FlutterCallbackInformation.lookupCallbackInformation`. See
/// `ServiceStartOptions.toJson` for the payload shape.
@pragma('vm:entry-point')
Future<void> foregroundTaskBackgroundIsolateBootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  final _BackgroundIsolateBootstrap bootstrap =
      _BackgroundIsolateBootstrap._();
  await bootstrap._run();
}

/// Test-only hook: runs the bootstrap with an injected method channel
/// and an injected "spawn" function, letting unit tests exercise the
/// SendPort wiring without touching a real `FlutterEngine` or a real
/// `Isolate.spawn`.
///
/// `spawnTaskIsolate` is given the arguments the real bootstrap would
/// pass to `Isolate.spawn`; tests typically run [_taskIsolateEntry]
/// directly on the same isolate for simplicity.
@visibleForTesting
Future<BackgroundIsolateBootstrapTestHandle> debugRunBootstrap({
  required MethodChannel channel,
  required RootIsolateToken rootIsolateToken,
  required int userCallbackHandle,
  required Future<void> Function(_TaskIsolateSpawnArgs args)
      spawnTaskIsolate,
}) async {
  final _BackgroundIsolateBootstrap bootstrap =
      _BackgroundIsolateBootstrap._(
    channel: channel,
    rootIsolateTokenOverride: rootIsolateToken,
    userCallbackHandleOverride: userCallbackHandle,
    spawnTaskIsolateOverride: spawnTaskIsolate,
  );
  unawaited(bootstrap._run());
  return BackgroundIsolateBootstrapTestHandle._(bootstrap);
}

/// Test-only handle returned by [debugRunBootstrap].
@visibleForTesting
class BackgroundIsolateBootstrapTestHandle {
  BackgroundIsolateBootstrapTestHandle._(this._bootstrap);

  final _BackgroundIsolateBootstrap _bootstrap;

  /// Waits until the bootstrap has received the dispatcher's `ready`
  /// handshake and is prepared to forward lifecycle events. Tests use
  /// this to avoid races between `onStart` and handler registration.
  Future<void> get ready => _bootstrap._dispatcherReady.future;

  /// Feed a synthetic MethodCall through the same code path the native
  /// side would exercise. Returns whatever the handler returns, which
  /// is what would be marshalled back to the native caller.
  Future<Object?> debugInjectMethodCall(MethodCall call) {
    return _bootstrap._handleChannelCall(call);
  }

  Future<void> shutdown() => _bootstrap._shutdown();
}

class _BackgroundIsolateBootstrap {
  _BackgroundIsolateBootstrap._({
    MethodChannel? channel,
    RootIsolateToken? rootIsolateTokenOverride,
    int? userCallbackHandleOverride,
    Future<void> Function(_TaskIsolateSpawnArgs args)?
        spawnTaskIsolateOverride,
  })  : _channel = channel ??
            const MethodChannel('flutter_foreground_task/background'),
        _rootIsolateTokenOverride = rootIsolateTokenOverride,
        _userCallbackHandleOverride = userCallbackHandleOverride,
        _spawnTaskIsolateOverride = spawnTaskIsolateOverride;

  final MethodChannel _channel;
  final RootIsolateToken? _rootIsolateTokenOverride;
  final int? _userCallbackHandleOverride;
  final Future<void> Function(_TaskIsolateSpawnArgs args)?
      _spawnTaskIsolateOverride;

  final Completer<void> _dispatcherReady = Completer<void>();
  SendPort? _dispatcherPort;
  ReceivePort? _fromDispatcher;

  Future<void> _run() async {
    _channel.setMethodCallHandler(_handleChannelCall);

    final RootIsolateToken? token =
        _rootIsolateTokenOverride ?? RootIsolateToken.instance;
    if (token == null) {
      // `RootIsolateToken.instance` can only be null in environments
      // that don't support background-isolate messaging (e.g. the
      // web). The native side already guarantees we only reach this
      // entrypoint on supported platforms, so failing loud here is
      // appropriate.
      throw StateError(
        'RootIsolateToken.instance is null; backgroundIsolate mode is not '
        'available in this runtime.',
      );
    }

    final int userHandle = _userCallbackHandleOverride ??
        await _fetchUserCallbackHandle();

    _fromDispatcher = ReceivePort();
    _fromDispatcher!.listen(_handleDispatcherMessage);

    final _TaskIsolateSpawnArgs spawnArgs = _TaskIsolateSpawnArgs(
      rootIsolateToken: token,
      userCallbackHandle: userHandle,
      bootstrapSendPort: _fromDispatcher!.sendPort,
    );

    final Future<void> Function(_TaskIsolateSpawnArgs args)? override =
        _spawnTaskIsolateOverride;
    if (override != null) {
      await override(spawnArgs);
    } else {
      await Isolate.spawn<_TaskIsolateSpawnArgs>(
        _taskIsolateEntry,
        spawnArgs,
        debugName: 'flutter_foreground_task::backgroundIsolate',
      );
    }

    // From here on the dispatcher is in charge. The bootstrap isolate
    // keeps running (owning the MethodChannel) but does nothing
    // interesting until the dispatcher signals readiness.
  }

  /// Requests the user's callback handle from the native side. The
  /// native side exposes it via a `getUserCallbackHandle` MethodCall
  /// on the background channel.
  Future<int> _fetchUserCallbackHandle() async {
    final Object? result =
        await _channel.invokeMethod<Object?>('getUserCallbackHandle');
    if (result is int) {
      return result;
    }
    throw StateError(
      'Native side did not return a user callback handle for '
      'backgroundIsolate bootstrap (got: $result).',
    );
  }

  void _handleDispatcherMessage(dynamic message) {
    if (message is _DispatcherReady) {
      _dispatcherPort = message.inboundPort;
      if (!_dispatcherReady.isCompleted) {
        _dispatcherReady.complete();
      }
    }
    // All other messages flowing from the dispatcher back to the
    // bootstrap are handled via per-call replyPorts, not via this
    // main receive port.
  }

  Future<Object?> _handleChannelCall(MethodCall call) async {
    await _dispatcherReady.future;

    final DateTime timestamp = DateTime.timestamp();
    final int micros = timestamp.microsecondsSinceEpoch;

    switch (call.method) {
      case 'onServiceIdSet':
        _forward(
          kind: _BootstrapMessage.onServiceIdSet,
          argument: call.arguments,
          micros: micros,
        );
        return null;
      case 'onStart':
        return _forwardAndAwait(
          kind: _BootstrapMessage.onStart,
          argument: call.arguments,
          micros: micros,
        );
      case 'onRepeatEvent':
        _forward(
          kind: _BootstrapMessage.onRepeatEvent,
          argument: null,
          micros: micros,
        );
        return null;
      case 'onDestroy':
        return _forwardAndAwait(
          kind: _BootstrapMessage.onDestroy,
          argument: call.arguments,
          micros: micros,
        );
      case 'onReceiveData':
        _forward(
          kind: _BootstrapMessage.onReceiveData,
          argument: call.arguments,
          micros: micros,
        );
        return null;
      case 'onNotificationButtonPressed':
        _forward(
          kind: _BootstrapMessage.onNotificationButtonPressed,
          argument: call.arguments,
          micros: micros,
        );
        return null;
      case 'onNotificationDismissed':
        _forward(
          kind: _BootstrapMessage.onNotificationDismissed,
          argument: null,
          micros: micros,
        );
        return null;
      case 'onNotificationPressed':
        _forward(
          kind: _BootstrapMessage.onNotificationPressed,
          argument: null,
          micros: micros,
        );
        return null;
    }
    return null;
  }

  void _forward({
    required String kind,
    required Object? argument,
    required int micros,
  }) {
    _dispatcherPort!.send(_BootstrapEnvelope(
      kind: kind,
      argument: argument,
      timestampMicros: micros,
    ));
  }

  Future<Object?> _forwardAndAwait({
    required String kind,
    required Object? argument,
    required int micros,
  }) {
    final ReceivePort reply = ReceivePort();
    _dispatcherPort!.send(_BootstrapEnvelope(
      kind: kind,
      argument: argument,
      replyPort: reply.sendPort,
      timestampMicros: micros,
    ));
    final Future<Object?> done = reply.first.then((dynamic value) {
      reply.close();
      if (value is _DispatchError) {
        // Surface as a platform exception so the native side receives
        // the same shape it would for a failing mergedEngine handler.
        throw PlatformException(
          code: 'background_isolate_dispatch_error',
          message: value.message,
          details: value.stackTrace?.toString(),
        );
      }
      return value;
    });
    return done;
  }

  Future<void> _shutdown() async {
    _channel.setMethodCallHandler(null);
    final SendPort? port = _dispatcherPort;
    if (port != null) {
      final ReceivePort reply = ReceivePort();
      port.send(_BootstrapEnvelope(
        kind: _BootstrapMessage.shutdown,
        replyPort: reply.sendPort,
        timestampMicros: DateTime.timestamp().microsecondsSinceEpoch,
      ));
      try {
        await reply.first.timeout(const Duration(seconds: 2));
      } catch (_) {
        // Best-effort shutdown; the dispatcher may already be gone.
      } finally {
        reply.close();
      }
    }
    _fromDispatcher?.close();
    _dispatcherPort = null;
  }
}

// ---------------------------------------------------------------------------
// Nested task-isolate entrypoint.
// ---------------------------------------------------------------------------

/// Sentinel wrapper signalling that the dispatcher caught an
/// exception while running a TaskHandler method and wants the
/// bootstrap to surface it as a PlatformException to the native side.
class _DispatchError {
  _DispatchError(this.message, this.stackTrace);

  final String message;
  final StackTrace? stackTrace;
}

/// Entrypoint for the nested Dart isolate that actually hosts the
/// user's [TaskHandler]. Spawned by
/// [foregroundTaskBackgroundIsolateBootstrap] on the secondary
/// engine's root isolate.
@pragma('vm:entry-point')
Future<void> _taskIsolateEntry(_TaskIsolateSpawnArgs args) async {
  BackgroundIsolateBinaryMessenger.ensureInitialized(args.rootIsolateToken);

  _isInBackgroundTaskIsolate = true;

  final _BackgroundIsolateDispatcher dispatcher =
      _BackgroundIsolateDispatcher(
    bootstrapPort: args.bootstrapSendPort,
  );
  registerBackgroundTaskDispatcher(dispatcher);
  dispatcher._start();

  // Invoke the user's original callback. They will call
  // `FlutterForegroundTask.setTaskHandler(handler)` somewhere inside,
  // which reaches `attachTaskHandler` on *this* dispatcher.
  final CallbackHandle handle = CallbackHandle.fromRawHandle(
    args.userCallbackHandle,
  );
  final Function? userCallback =
      PluginUtilities.getCallbackFromHandle(handle);
  if (userCallback == null) {
    throw StateError(
      'Could not resolve user callback handle ${args.userCallbackHandle} '
      'in the background task isolate. Make sure your callback is a '
      'top-level function annotated with @pragma("vm:entry-point").',
    );
  }

  final dynamic maybeFuture = Function.apply(userCallback, const <dynamic>[]);
  if (maybeFuture is Future) {
    await maybeFuture;
  }
}

/// Test-only entrypoint that runs the dispatcher on the *current*
/// isolate rather than spawning a new one. Tests can drive it using
/// the returned [BackgroundTaskDispatcherTestHarness].
@visibleForTesting
BackgroundTaskDispatcherTestHarness debugStartDispatcher({
  required SendPort bootstrapPort,
}) {
  _isInBackgroundTaskIsolate = true;
  final _BackgroundIsolateDispatcher dispatcher =
      _BackgroundIsolateDispatcher(bootstrapPort: bootstrapPort);
  registerBackgroundTaskDispatcher(dispatcher);
  dispatcher._start();
  return BackgroundTaskDispatcherTestHarness._(dispatcher);
}

@visibleForTesting
class BackgroundTaskDispatcherTestHarness {
  BackgroundTaskDispatcherTestHarness._(this._dispatcher);

  final _BackgroundIsolateDispatcher _dispatcher;

  /// Attach a task handler as if `setTaskHandler` had been invoked
  /// from the user's callback.
  void attachTaskHandler(TaskHandler handler) {
    _dispatcher.attachTaskHandler(handler);
  }

  /// Inject a synthetic lifecycle envelope at the dispatcher's inbound
  /// port. Accepts the same `kind` strings the bootstrap forwards:
  /// `onStart`, `onRepeatEvent`, `onDestroy`, `onReceiveData`,
  /// `onServiceIdSet`, `onNotificationButtonPressed`,
  /// `onNotificationDismissed`, `onNotificationPressed`.
  ///
  /// Returns a Future that completes with the reply the dispatcher
  /// sends back, or `null` for fire-and-forget kinds (no `replyPort`).
  Future<Object?> debugInjectEnvelope({
    required String kind,
    Object? argument,
    DateTime? timestamp,
    bool expectReply = true,
  }) {
    final int micros =
        (timestamp ?? DateTime.timestamp()).microsecondsSinceEpoch;
    if (!expectReply) {
      _dispatcher._inbound.sendPort.send(_BootstrapEnvelope(
        kind: kind,
        argument: argument,
        timestampMicros: micros,
      ));
      return Future<Object?>.value(null);
    }
    final ReceivePort reply = ReceivePort();
    _dispatcher._inbound.sendPort.send(_BootstrapEnvelope(
      kind: kind,
      argument: argument,
      replyPort: reply.sendPort,
      timestampMicros: micros,
    ));
    return reply.first.then((dynamic value) {
      reply.close();
      if (value is _DispatchError) {
        return DispatcherTestError(value.message, value.stackTrace);
      }
      return value;
    });
  }

  /// Stop the dispatcher, release static registration, and clear the
  /// isolate flag so later tests start from a clean slate.
  void close() {
    _dispatcher._stop();
    debugClearBackgroundTaskDispatcher();
    _isInBackgroundTaskIsolate = false;
  }
}

/// Test-only error type returned by [BackgroundTaskDispatcherTestHarness
/// .debugInjectEnvelope] when the dispatcher captured an exception from
/// the TaskHandler. Tests assert against its [message] / [stackTrace]
/// rather than matching the internal `_DispatchError` type.
@visibleForTesting
class DispatcherTestError {
  DispatcherTestError(this.message, this.stackTrace);

  final String message;
  final StackTrace? stackTrace;

  @override
  String toString() => 'DispatcherTestError($message)';
}

class _BackgroundIsolateDispatcher implements BackgroundTaskDispatcher {
  _BackgroundIsolateDispatcher({required this.bootstrapPort});

  final SendPort bootstrapPort;

  final ReceivePort _inbound = ReceivePort();
  StreamSubscription<dynamic>? _subscription;
  TaskHandler? _handler;
  final List<_BootstrapEnvelope> _pending = <_BootstrapEnvelope>[];

  void _start() {
    _subscription = _inbound.listen(_onMessage);
    // Announce ourselves to the bootstrap; it won't forward anything
    // until it receives this.
    bootstrapPort.send(_DispatcherReady(_inbound.sendPort));
  }

  void _stop() {
    _subscription?.cancel();
    _subscription = null;
    _inbound.close();
    _handler = null;
    _pending.clear();
  }

  @override
  void attachTaskHandler(TaskHandler handler) {
    _handler = handler;
    // Drain anything that may have queued up between "dispatcher
    // started" and "user called setTaskHandler".
    final List<_BootstrapEnvelope> queued =
        List<_BootstrapEnvelope>.of(_pending);
    _pending.clear();
    for (final _BootstrapEnvelope env in queued) {
      _dispatch(env);
    }
  }

  void _onMessage(dynamic message) {
    if (message is! _BootstrapEnvelope) {
      return;
    }
    if (message.kind == _BootstrapMessage.shutdown) {
      message.replyPort?.send(null);
      _stop();
      return;
    }
    if (_handler == null) {
      // Hold onto early events until the user's callback has
      // registered a handler.
      _pending.add(message);
      return;
    }
    _dispatch(message);
  }

  Future<void> _dispatch(_BootstrapEnvelope env) async {
    final TaskHandler handler = _handler!;
    // Reconstruct in UTC to match the MethodChannel path, which uses
    // `DateTime.timestamp()` in the bootstrap. Using `isUtc: false`
    // would silently shift the timezone by whatever the host is set
    // to, breaking any TaskHandler that compares incoming timestamps
    // against its own `DateTime.timestamp()` calls.
    final DateTime timestamp = DateTime.fromMicrosecondsSinceEpoch(
      env.timestampMicros,
      isUtc: true,
    );

    try {
      switch (env.kind) {
        case _BootstrapMessage.onServiceIdSet:
          final Object? arg = env.argument;
          if (arg is String) {
            FlutterForegroundTaskController.setCurrentServiceId(arg);
          }
          break;
        case _BootstrapMessage.onStart:
          final int starterIndex = (env.argument as int?) ?? 0;
          final TaskStarter starter = TaskStarter.fromIndex(starterIndex);
          await handler.onStart(timestamp, starter);
          break;
        case _BootstrapMessage.onRepeatEvent:
          handler.onRepeatEvent(timestamp);
          break;
        case _BootstrapMessage.onDestroy:
          final bool isTimeout = (env.argument as bool?) ?? false;
          await handler.onDestroy(timestamp, isTimeout);
          break;
        case _BootstrapMessage.onReceiveData:
          dynamic data = env.argument;
          if (data is List || data is Map || data is Set) {
            try {
              data = jsonDecode(jsonEncode(data));
            } catch (_) {
              // Fall through with the original value; mirrors the
              // MethodChannel path's silent-recovery behaviour.
            }
          }
          handler.onReceiveData(data);
          break;
        case _BootstrapMessage.onNotificationButtonPressed:
          handler.onNotificationButtonPressed(env.argument.toString());
          break;
        case _BootstrapMessage.onNotificationDismissed:
          handler.onNotificationDismissed();
          break;
        case _BootstrapMessage.onNotificationPressed:
          handler.onNotificationPressed();
          break;
      }
      env.replyPort?.send(null);
    } catch (e, s) {
      env.replyPort?.send(_DispatchError(e.toString(), s));
    }
  }
}
