package com.pravera.flutter_foreground_task.service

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
}
