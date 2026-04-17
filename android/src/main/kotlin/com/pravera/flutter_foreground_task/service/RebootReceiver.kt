package com.pravera.flutter_foreground_task.service

import android.app.ForegroundServiceStartNotAllowedException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import com.pravera.flutter_foreground_task.models.ForegroundServiceAction
import com.pravera.flutter_foreground_task.models.ForegroundServiceStatus
import com.pravera.flutter_foreground_task.models.ForegroundTaskOptions
import com.pravera.flutter_foreground_task.utils.ForegroundServiceUtils

/**
 * The receiver that receives the BOOT_COMPLETED and MY_PACKAGE_REPLACED intent.
 *
 * Iterates all registered service ids so each service can be independently
 * restarted on boot or package replacement.
 *
 * @author Dev-hwang
 * @version 2.0
 */
class RebootReceiver : BroadcastReceiver() {
    companion object {
        private val TAG = RebootReceiver::class.java.simpleName
    }

    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return

        for (serviceId in FlutterForegroundServiceRegistry.registeredIds()) {
            if (!FlutterForegroundServiceRegistry.isServiceDeclaredInManifest(context, serviceId)) {
                continue
            }
            handleServiceId(context, intent, serviceId)
        }
    }

    private fun handleServiceId(context: Context, intent: Intent, serviceId: String) {
        // Ignore autoRunOnBoot option when android:stopWithTask is set to true.
        if (ForegroundServiceUtils.isSetStopWithTaskFlag(context, serviceId)) {
            return
        }

        // Ignore autoRunOnBoot option when service is stopped by developer.
        val serviceStatus = ForegroundServiceStatus.getData(context, serviceId)
        if (serviceStatus.isCorrectlyStopped()) {
            return
        }

        val options = ForegroundTaskOptions.getData(context, serviceId)

        // Check whether to start the service at boot intent.
        if ((intent.action == Intent.ACTION_BOOT_COMPLETED ||
                intent.action == "android.intent.action.QUICKBOOT_POWERON") && options.autoRunOnBoot) {
            return startForegroundService(context, serviceId)
        }

        // Handle app update: cancel stale restart alarms and either restart the
        // service or mark it stopped so zombie restarts don't freeze the app.
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            RestartReceiver.cancelRestartAlarm(context, serviceId)

            if (options.autoRunOnMyPackageReplaced) {
                return startForegroundService(context, serviceId)
            } else {
                ForegroundServiceStatus.setData(context, serviceId, ForegroundServiceAction.API_STOP)
                return
            }
        }
    }

    private fun startForegroundService(context: Context, serviceId: String) {
        val cls = FlutterForegroundServiceRegistry.resolveClass(serviceId) ?: return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val nIntent = Intent(context, cls)
                nIntent.putExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID, serviceId)
                ForegroundServiceStatus.setData(context, serviceId, ForegroundServiceAction.REBOOT)
                ContextCompat.startForegroundService(context, nIntent)
            } catch (e: ForegroundServiceStartNotAllowedException) {
                Log.e(TAG, "Foreground service start not allowed exception: ${e.message}")
            } catch (e: Exception) {
                Log.e(TAG, e.message, e)
            }
        } else {
            try {
                val nIntent = Intent(context, cls)
                nIntent.putExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID, serviceId)
                ForegroundServiceStatus.setData(context, serviceId, ForegroundServiceAction.REBOOT)
                ContextCompat.startForegroundService(context, nIntent)
            } catch (e: Exception) {
                Log.e(TAG, e.message, e)
            }
        }
    }
}
