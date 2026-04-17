package com.pravera.flutter_foreground_task.utils

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.content.pm.PackageManager.NameNotFoundException
import android.content.pm.ServiceInfo
import android.util.Log
import com.pravera.flutter_foreground_task.service.FlutterForegroundServiceRegistry
import com.pravera.flutter_foreground_task.PreferencesKey as PrefsKey
import com.pravera.flutter_foreground_task.storage.ForegroundTaskStorageProvider

class ForegroundServiceUtils {
    companion object {
        private val TAG = ForegroundServiceUtils::class.java.simpleName

        fun isSetStopWithTaskFlag(context: Context, serviceId: String = FlutterForegroundServiceRegistry.DEFAULT_ID): Boolean {
            try {
                val prefs = ForegroundTaskStorageProvider.getPreferences(context, serviceId, PrefsKey.FOREGROUND_TASK_OPTIONS_PREFS)
                if (prefs.contains(PrefsKey.STOP_WITH_TASK))
                  return prefs.getBoolean(PrefsKey.STOP_WITH_TASK, false)

                val cls = FlutterForegroundServiceRegistry.resolveClass(serviceId) ?: return true
                val pm = context.packageManager
                val cName = ComponentName(context, cls)
                val flags = pm.getServiceInfo(cName, PackageManager.GET_META_DATA).flags
                return (flags and ServiceInfo.FLAG_STOP_WITH_TASK) != 0
            } catch (e: NameNotFoundException) {
                Log.e(TAG, "isSetStopWithTaskFlag >> The service component cannot be found on the system.")
                return true
            } catch (e: Exception) {
                Log.e(TAG, "isSetStopWithTaskFlag >> $e")
                return true
            }
        }
    }
}
