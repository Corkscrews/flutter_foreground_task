package com.pravera.flutter_foreground_task.models

import android.content.Context
import com.pravera.flutter_foreground_task.PreferencesKey as PrefsKey
import com.pravera.flutter_foreground_task.service.FlutterForegroundServiceRegistry
import com.pravera.flutter_foreground_task.storage.ForegroundTaskStorageProvider

data class ForegroundTaskData(val callbackHandle: Long?) {
    companion object {
        fun getData(context: Context, serviceId: String = FlutterForegroundServiceRegistry.DEFAULT_ID): ForegroundTaskData {
            val prefs = ForegroundTaskStorageProvider.getPreferences(
                context, serviceId, PrefsKey.FOREGROUND_TASK_OPTIONS_PREFS)

            val callbackHandle = if (prefs.contains(PrefsKey.CALLBACK_HANDLE)) {
                prefs.getLong(PrefsKey.CALLBACK_HANDLE, 0L)
            } else {
                null
            }

            return ForegroundTaskData(callbackHandle = callbackHandle)
        }

        fun setData(context: Context, serviceId: String = FlutterForegroundServiceRegistry.DEFAULT_ID, map: Map<*, *>?) {
            val prefs = ForegroundTaskStorageProvider.getPreferences(
                context, serviceId, PrefsKey.FOREGROUND_TASK_OPTIONS_PREFS)

            val callbackHandle = "${map?.get(PrefsKey.CALLBACK_HANDLE)}".toLongOrNull()

            with(prefs.edit()) {
                remove(PrefsKey.CALLBACK_HANDLE)
                callbackHandle?.let { putLong(PrefsKey.CALLBACK_HANDLE, it) }
                commit()
            }
        }

        fun updateData(context: Context, serviceId: String = FlutterForegroundServiceRegistry.DEFAULT_ID, map: Map<*, *>?) {
            val prefs = ForegroundTaskStorageProvider.getPreferences(
                context, serviceId, PrefsKey.FOREGROUND_TASK_OPTIONS_PREFS)

            val callbackHandle = "${map?.get(PrefsKey.CALLBACK_HANDLE)}".toLongOrNull()

            with(prefs.edit()) {
                callbackHandle?.let { putLong(PrefsKey.CALLBACK_HANDLE, it) }
                commit()
            }
        }

        fun clearData(context: Context, serviceId: String = FlutterForegroundServiceRegistry.DEFAULT_ID) {
            val prefs = ForegroundTaskStorageProvider.getPreferences(
                context, serviceId, PrefsKey.FOREGROUND_TASK_OPTIONS_PREFS)

            with(prefs.edit()) {
                clear()
                commit()
            }
        }
    }
}
