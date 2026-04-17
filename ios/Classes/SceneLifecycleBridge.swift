import Flutter
import UIKit

/// Bridges UIScene lifecycle events into a caller-supplied closure.
///
/// Registers itself with the Flutter plugin registrar via an ObjC runtime check,
/// so this plugin compiles on all Flutter versions ≥ 3.22.0 — not only those
/// that expose `addSceneDelegate` (introduced in Flutter 3.38.0).
///
/// Flutter dispatches scene lifecycle callbacks through ObjC messaging
/// (`respondsToSelector:` + `performSelector:`), so a formal
/// `FlutterSceneLifeCycleDelegate` conformance declaration is not required and
/// is intentionally omitted to avoid a compile-time dependency on that protocol.
@available(iOS 13.0, *)
class SceneLifecycleBridge: NSObject {
  // Retained for the app lifetime; released only if a new bridge is registered.
  private static var instance: SceneLifecycleBridge?

  private let onSceneDidEnterBackground: () -> Void

  private init(onSceneDidEnterBackground: @escaping () -> Void) {
    self.onSceneDidEnterBackground = onSceneDidEnterBackground
  }

  /// Instantiates a bridge and registers it as a Flutter scene delegate.
  /// Silently no-ops on Flutter versions that do not expose `addSceneDelegate`.
  static func register(
    with registrar: FlutterPluginRegistrar,
    onSceneDidEnterBackground: @escaping () -> Void
  ) {
    let sel = NSSelectorFromString("addSceneDelegate:")
    guard (registrar as AnyObject).responds(to: sel) else { return }
    let bridge = SceneLifecycleBridge(onSceneDidEnterBackground: onSceneDidEnterBackground)
    instance = bridge
    _ = (registrar as AnyObject).perform(sel, with: bridge)
  }

  @objc func sceneDidEnterBackground(_: UIScene) {
    onSceneDidEnterBackground()
  }
}
