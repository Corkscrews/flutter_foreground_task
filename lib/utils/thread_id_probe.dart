import 'package:platform/platform.dart' show LocalPlatform;
import 'package:universal_ffi/ffi.dart';

const LocalPlatform _platform = LocalPlatform();

// Background
// ----------
// Flutter 3.29+ merges the platform and UI threads by default, and `Flutter
// 3.38` removed the global merge-opt-out flags entirely. To diagnose which
// `TaskExecutionMode` is actually in effect we need to read the OS thread id
// of the *calling Dart isolate* -- i.e. the thread that currently owns the
// Dart VM slot for this isolate.
//
// A `MethodChannel` handler cannot do that: its callback runs on the platform
// task runner of the target engine, which on Android and iOS is always the
// main platform thread (regardless of whether the UI thread is merged with
// it), unless the channel is constructed with a `BinaryMessenger.TaskQueue`.
// See `documentation/threading_model.md` and
// `documentation/merged_platform_ui_thread_mitigation.md` (Bug #1) for the
// full rationale.
//
// This file contains a pure Dart, in-isolate probe built on
// `package:universal_ffi/ffi.dart`. It returns the kernel-level thread
// identifier of whichever isolate calls it:
//
//   * Android -> `gettid()` from `libc.so` (bionic). Returns a Linux TID.
//   * iOS / macOS -> `pthread_mach_thread_np(pthread_self())` from the main
//     process image (libSystem). Returns a `mach_port_t`.
//   * Everything else (Linux/Windows desktop, web) -> `null`. The helper is a
//     debug utility; a clearly-missing value is strictly better than a
//     silently-wrong one.
//
// `pthread_t` on Darwin is `struct _opaque_pthread_t *`, which maps cleanly to
// `Pointer<Void>` on every architecture iOS/macOS has shipped against Flutter
// (always 64-bit). Function lookups are cached on first use so repeated
// `debugThreadId()` calls do not hit the dynamic loader.

typedef _GettidNative = Int32 Function();
typedef _GettidDart = int Function();

typedef _PthreadSelfNative = Pointer<Void> Function();
typedef _PthreadSelfDart = Pointer<Void> Function();

typedef _PthreadMachThreadNpNative = Uint32 Function(Pointer<Void>);
typedef _PthreadMachThreadNpDart = int Function(Pointer<Void>);

_GettidDart? _gettid;
_PthreadSelfDart? _pthreadSelf;
_PthreadMachThreadNpDart? _pthreadMachThreadNp;
Future<void>? _initFuture;

Future<void> _initProbe() {
  return _initFuture ??= () async {
  try {
    if (_platform.isAndroid) {
      // On Android API 21+ `gettid` is a regular libc symbol; `libc.so` is the
      // standard library name on bionic.
      final DynamicLibrary lib = await DynamicLibrary.open('libc.so');
      _gettid = lib.lookupFunction<_GettidNative, _GettidDart>('gettid');
    } else if (_platform.isIOS || _platform.isMacOS) {
      // On Darwin the plugin binary is linked against libSystem, which exposes
      // both `pthread_self` and `pthread_mach_thread_np` through the process
      // image. Using `DynamicLibrary.process()` keeps this working under the
      // App Store's on-device code signing constraints where opening arbitrary
      // dylibs is not allowed.
      final DynamicLibrary lib = DynamicLibrary.process();
      _pthreadSelf = lib
          .lookupFunction<_PthreadSelfNative, _PthreadSelfDart>('pthread_self');
      _pthreadMachThreadNp = lib.lookupFunction<_PthreadMachThreadNpNative,
          _PthreadMachThreadNpDart>('pthread_mach_thread_np');
    }
  } catch (_) {
    // If symbol resolution fails on an exotic runtime we keep `_gettid` /
    // `_pthreadSelf` null, which makes `nativeThreadId()` return `null`. The
    // caller treats that as "unknown" and surfaces nothing to the user.
  }
  }();
}

/// Returns the OS thread id of the isolate that invoked this function, or
/// `null` on platforms where the probe is not implemented (Linux/Windows
/// desktop, web).
///
/// Values returned on supported platforms:
///
///  * Android: the `gettid()` result (a positive `pid_t`).
///  * iOS / macOS: the `mach_port_t` for the current pthread, produced by
///    `pthread_mach_thread_np(pthread_self())` (a positive `uint32_t`).
///
/// The numbers are not comparable across platforms but are stable within a
/// single process, which is all that the `TaskExecutionMode` verification
/// check needs: same id across two isolates means same OS thread, different
/// ids means different OS threads.
Future<int?> nativeThreadId() async {
  await _initProbe();
  try {
    final gettid = _gettid;
    if (gettid != null) {
      return gettid();
    }
    final pthreadSelf = _pthreadSelf;
    final toMach = _pthreadMachThreadNp;
    if (pthreadSelf != null && toMach != null) {
      return toMach(pthreadSelf());
    }
  } catch (_) {
    return null;
  }
  return null;
}
