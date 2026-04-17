// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "flutter_foreground_task",
    platforms: [
        .iOS("12.0")
    ],
    products: [
        .library(name: "flutter-foreground-task", targets: ["flutter_foreground_task"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "flutter_foreground_task",
            dependencies: [],
            exclude: ["FlutterForegroundTaskPlugin.h", "FlutterForegroundTaskPlugin.m"]
        )
    ]
)
