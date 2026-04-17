package com.pravera.flutter_foreground_task.service

import android.app.ActivityManager
import android.app.AlarmManager
import android.app.ForegroundServiceStartNotAllowedException
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import com.pravera.flutter_foreground_task.RequestCode
import com.pravera.flutter_foreground_task.models.ForegroundServiceAction
import com.pravera.flutter_foreground_task.models.ForegroundServiceStatus
import com.pravera.flutter_foreground_task.utils.PluginUtils

/**
 * The receiver that receives restart alarm event.
 *
 * @author Dev-hwang
 * @version 2.0
 */
class RestartReceiver : BroadcastReceiver() {
	companion object {
		private val TAG = RestartReceiver::class.java.simpleName

		private fun requestCodeFor(serviceId: String): Int =
			RequestCode.SET_RESTART_SERVICE_ALARM xor serviceId.hashCode()

		fun setRestartAlarm(context: Context, serviceId: String, millis: Int) {
			val triggerTime = System.currentTimeMillis() + millis

			val intent = Intent(context, RestartReceiver::class.java).apply {
				putExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID, serviceId)
			}
			var flags = PendingIntent.FLAG_UPDATE_CURRENT
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
				flags = flags or PendingIntent.FLAG_MUTABLE
			}
			val operation = PendingIntent.getBroadcast(
				context, requestCodeFor(serviceId), intent, flags)

			val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
				PluginUtils.canScheduleExactAlarms(context)) {
				val info = AlarmManager.AlarmClockInfo(triggerTime, operation)
				alarmManager.setAlarmClock(info, operation)
			} else {
				alarmManager.set(AlarmManager.RTC_WAKEUP, triggerTime, operation)
			}
		}

		fun cancelRestartAlarm(context: Context, serviceId: String) {
			val intent = Intent(context, RestartReceiver::class.java).apply {
				putExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID, serviceId)
			}
			var flags = PendingIntent.FLAG_CANCEL_CURRENT
			if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
				flags = flags or PendingIntent.FLAG_MUTABLE
			}
			val operation = PendingIntent.getBroadcast(
				context, requestCodeFor(serviceId), intent, flags)

			val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
			alarmManager.cancel(operation)
		}
	}

	override fun onReceive(context: Context?, intent: Intent?) {
		if (context == null) return

		val serviceId = intent?.getStringExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID)
			?: FlutterForegroundServiceRegistry.DEFAULT_ID

		if (!FlutterForegroundServiceRegistry.isServiceDeclaredInManifest(context, serviceId)) {
			return
		}

		val serviceStatus = ForegroundServiceStatus.getData(context, serviceId)
		if (serviceStatus.isCorrectlyStopped()) {
			return
		}

		val cls = FlutterForegroundServiceRegistry.resolveClass(serviceId) ?: return

		val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
		val isRunningService = manager.getRunningServices(Integer.MAX_VALUE)
			.any { it.service.className == cls.name }
		if (isRunningService) {
			return
		}

		val isIgnoringBatteryOptimizations = PluginUtils.isIgnoringBatteryOptimizations(context)
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !isIgnoringBatteryOptimizations) {
			Log.w(TAG, "Turn off battery optimization to restart service in the background.")
		}

		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
			try {
				val nIntent = Intent(context, cls)
				nIntent.putExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID, serviceId)
				ForegroundServiceStatus.setData(context, serviceId, ForegroundServiceAction.RESTART)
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
				ForegroundServiceStatus.setData(context, serviceId, ForegroundServiceAction.RESTART)
				ContextCompat.startForegroundService(context, nIntent)
			} catch (e: Exception) {
				Log.e(TAG, e.message, e)
			}
		}
	}
}
