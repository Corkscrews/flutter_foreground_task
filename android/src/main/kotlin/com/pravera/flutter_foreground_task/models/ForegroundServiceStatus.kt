package com.pravera.flutter_foreground_task.models

import android.content.Context
import com.pravera.flutter_foreground_task.PreferencesKey as PrefsKey
import com.pravera.flutter_foreground_task.service.FlutterForegroundServiceRegistry
import com.pravera.flutter_foreground_task.storage.ForegroundTaskStorageProvider

data class ForegroundServiceStatus(val action: String) {
    companion object {
        fun getData(context: Context, serviceId: String = FlutterForegroundServiceRegistry.DEFAULT_ID): ForegroundServiceStatus {
            val prefs = ForegroundTaskStorageProvider.getPreferences(
                context, serviceId, PrefsKey.FOREGROUND_SERVICE_STATUS_PREFS)

            val action = prefs.getString(PrefsKey.FOREGROUND_SERVICE_ACTION, null)
                ?: ForegroundServiceAction.API_STOP

            return ForegroundServiceStatus(action = action)
        }

        fun setData(context: Context, serviceId: String = FlutterForegroundServiceRegistry.DEFAULT_ID, action: String) {
            val prefs = ForegroundTaskStorageProvider.getPreferences(
                context, serviceId, PrefsKey.FOREGROUND_SERVICE_STATUS_PREFS)

            with(prefs.edit()) {
                putString(PrefsKey.FOREGROUND_SERVICE_ACTION, action)
                commit()
            }
        }
    }

    fun isCorrectlyStopped(): Boolean {
        return action == ForegroundServiceAction.API_STOP
    }
}
