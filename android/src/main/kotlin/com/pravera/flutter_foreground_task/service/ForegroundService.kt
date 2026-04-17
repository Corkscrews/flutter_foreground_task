package com.pravera.flutter_foreground_task.service

/**
 * The default foreground service class.
 *
 * This is the class that existing apps reference in their AndroidManifest:
 * `android:name="com.pravera.flutter_foreground_task.service.ForegroundService"`.
 *
 * It simply sets `serviceId` to [FlutterForegroundServiceRegistry.DEFAULT_ID].
 */
class ForegroundService : FlutterForegroundServiceBase() {
    override val serviceId: String = FlutterForegroundServiceRegistry.DEFAULT_ID
}
