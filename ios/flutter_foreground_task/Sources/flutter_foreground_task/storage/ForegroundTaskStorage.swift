//
//  ForegroundTaskStorage.swift
//  flutter_foreground_task
//

import Foundation

/// Abstraction over key-value persistence so the library never accesses
/// `UserDefaults.standard` directly. The default implementation uses a
/// namespaced `UserDefaults` suite isolated from the host app.
protocol ForegroundTaskStorage {
    func string(forKey key: String) -> String?
    func bool(forKey key: String) -> Bool
    func integer(forKey key: String) -> Int
    func object(forKey key: String) -> Any?
    func dictionary(forKey key: String) -> [String: Any]?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: ForegroundTaskStorage {}

enum ForegroundTaskStorageProvider {
    private static let defaultSuiteName = "com.pravera.flutter_foreground_task"

    static var current: ForegroundTaskStorage = UserDefaults(
        suiteName: defaultSuiteName
    )!

    /// Reconfigure the storage backend with a custom `UserDefaults` suite.
    /// Pass `nil` to reset to the library's default isolated suite.
    static func configure(suiteName: String?) {
        let name = suiteName ?? defaultSuiteName
        current = UserDefaults(suiteName: name)!
    }
}
