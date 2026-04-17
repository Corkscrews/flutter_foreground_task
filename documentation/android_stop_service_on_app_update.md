# Stop foreground service on app update (Android)

> **Upstream issue**: [flutter_foreground_task#366](https://github.com/Dev-hwang/flutter_foreground_task/issues/366)

## Problem

When `android:stopWithTask="false"` is set on the `ForegroundService` component,
the foreground service survives the app being swiped away.  This is intentional —
but it creates a dangerous edge case during **app updates** (Play Store or any
installer):

1. The service is running with `START_STICKY` and `stopWithTask="false"`.
2. The Play Store replaces the APK.  Android kills every process belonging to the
   old package.
3. Because the service was not explicitly stopped, `SharedPreferences` still
   records `ForegroundServiceAction.API_START` (or `API_RESTART`, etc.) — the
   service is **not** marked as correctly stopped.
4. Android delivers `ACTION_MY_PACKAGE_REPLACED` to `RebootReceiver`.
5. `RebootReceiver` checks `autoRunOnMyPackageReplaced`.  Two outcomes:
   - **true** → the service is restarted (this path works today).
   - **false** → `RebootReceiver` returns without doing anything.
6. In the "false" path, the stale service status is never cleaned up:
   - `allowAutoRestart` logic in `ForegroundService.onDestroy` may schedule a
     `RestartReceiver` alarm.
   - The alarm fires and tries to restart the service with outdated state.
   - When the user opens the updated app, the Flutter engine cannot attach to
     this zombie service, causing the app to **freeze**.

## Root cause

`RebootReceiver` treats `MY_PACKAGE_REPLACED` as a no-op when
`autoRunOnMyPackageReplaced` is false, leaving stale service status and pending
restart alarms behind.

## Fix

Modify `RebootReceiver.onReceive` so that, when `ACTION_MY_PACKAGE_REPLACED` is
received:

1. **Always** cancel any pending `RestartReceiver` alarms — they belong to the
   old process and must not fire.
2. If `autoRunOnMyPackageReplaced` is **true**, restart the service as before.
3. If `autoRunOnMyPackageReplaced` is **false**, mark the service as correctly
   stopped (`ForegroundServiceAction.API_STOP`) so that:
   - `ForegroundService.onDestroy` (if it somehow runs) sees
     `isCorrectlyStopped() == true` and skips the auto-restart path.
   - The next call to `ForegroundServiceManager.start()` from the Flutter side
     proceeds normally instead of throwing or conflicting with a ghost service.

### Affected file

`android/src/main/kotlin/com/pravera/flutter_foreground_task/service/RebootReceiver.kt`

### Changed logic (pseudocode)

```
onReceive(context, intent):
    // existing guard: skip if stopWithTask is true
    // existing guard: skip if service was correctly stopped

    options = ForegroundTaskOptions.getData(context)

    if intent is BOOT_COMPLETED / QUICKBOOT and autoRunOnBoot:
        startForegroundService(context)
        return

    if intent is MY_PACKAGE_REPLACED:
        RestartReceiver.cancelRestartAlarm(context)          // NEW

        if options.autoRunOnMyPackageReplaced:
            startForegroundService(context)                  // existing
        else:
            ForegroundServiceStatus.setData(                 // NEW
                context, ForegroundServiceAction.API_STOP)
        return
```

## Testing guidance

1. **Manual test with `adb`**:
   - Start the service with `autoRunOnMyPackageReplaced = false` and
     `stopWithTask = false`.
   - Install a new version of the app (`adb install -r`).
   - Verify the service does **not** restart, no restart alarm fires, and
     opening the updated app works normally.

2. **With `autoRunOnMyPackageReplaced = true`**:
   - Same setup, but the service should restart cleanly after the update.

3. **With `stopWithTask = true`** (baseline):
   - `RebootReceiver` exits early and no service action is taken — existing
     behavior, should remain unchanged.
