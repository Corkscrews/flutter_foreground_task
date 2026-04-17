package com.pravera.flutter_foreground_task.service

import com.pravera.flutter_foreground_task.FlutterForegroundTaskLifecycleListener
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.ConcurrentHashMap

/**
 * Per-service runtime state that was previously stored as statics inside
 * `ForegroundService.companion`. Moving it here lets multiple service
 * instances coexist with isolated state.
 */
object ForegroundServiceRuntime {
    private val running = ConcurrentHashMap<String, MutableStateFlow<Boolean>>()
    private val tasks = ConcurrentHashMap<String, ForegroundTask>()
    private val lifecycleListeners = ConcurrentHashMap<String, ForegroundTaskLifecycleListeners>()

    fun isRunning(id: String): Boolean = running[id]?.value ?: false

    fun stateFlow(id: String): MutableStateFlow<Boolean> =
        running.getOrPut(id) { MutableStateFlow(false) }

    fun readOnlyStateFlow(id: String) = stateFlow(id).asStateFlow()

    fun task(id: String): ForegroundTask? = tasks[id]

    fun setTask(id: String, task: ForegroundTask?) {
        if (task == null) tasks.remove(id) else tasks[id] = task
    }

    fun listeners(id: String): ForegroundTaskLifecycleListeners =
        lifecycleListeners.getOrPut(id) { ForegroundTaskLifecycleListeners() }

    fun addTaskLifecycleListener(id: String, listener: FlutterForegroundTaskLifecycleListener) {
        listeners(id).addListener(listener)
    }

    fun removeTaskLifecycleListener(id: String, listener: FlutterForegroundTaskLifecycleListener) {
        listeners(id).removeListener(listener)
    }

    fun runningIds(): Set<String> = running.entries.filter { it.value.value }.map { it.key }.toSet()

    fun anyRunning(): Boolean = running.values.any { it.value }
}
