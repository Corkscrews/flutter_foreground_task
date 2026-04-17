package com.pravera.flutter_foreground_task.service

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import java.util.concurrent.ConcurrentHashMap

/**
 * Global registry that maps a `serviceId` to the concrete [Service] subclass
 * that implements it.
 *
 * The default single-service (`"default"` -> [ForegroundService]) is
 * registered in this object's static initializer so it is available as
 * soon as the class is loaded. This guarantees [RebootReceiver] and
 * [RestartReceiver] can resolve the default service at cold boot, before
 * any Flutter engine has attached.
 *
 * Additional services must be registered from `Application.onCreate()`.
 *
 * A service will only actually be started if it is both registered here
 * **and** declared as a `<service>` in the `AndroidManifest.xml`. Use
 * [isServiceDeclaredInManifest] to check at runtime.
 */
object FlutterForegroundServiceRegistry {
    const val DEFAULT_ID = "default"

    private val services = ConcurrentHashMap<String, Class<out FlutterForegroundServiceBase>>()

    init {
        services[DEFAULT_ID] = ForegroundService::class.java
    }

    fun register(id: String, cls: Class<out FlutterForegroundServiceBase>) {
        services[id] = cls
    }

    fun resolveClass(id: String): Class<out FlutterForegroundServiceBase>? = services[id]

    fun registeredIds(): Set<String> = services.keys.toSet()

    fun resolveId(cls: Class<*>): String? = services.entries.firstOrNull { it.value == cls }?.key

    /**
     * Returns `true` when [serviceId] maps to a service class that is
     * declared in the app's `AndroidManifest.xml`.
     *
     * This lets callers skip services that are registered in code but
     * not present in the manifest (e.g. the default [ForegroundService]
     * when the app only uses custom service subclasses).
     */
    fun isServiceDeclaredInManifest(context: Context, serviceId: String): Boolean {
        val cls = resolveClass(serviceId) ?: return false
        return try {
            context.packageManager.getServiceInfo(
                ComponentName(context, cls),
                PackageManager.GET_META_DATA
            )
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }
}
