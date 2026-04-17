package com.pravera.flutter_foreground_task.service

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import com.pravera.flutter_foreground_task.errors.ServiceAlreadyStartedException
import com.pravera.flutter_foreground_task.errors.ServiceNotStartedException
import com.pravera.flutter_foreground_task.models.ForegroundServiceAction
import com.pravera.flutter_foreground_task.models.ForegroundServiceStatus
import com.pravera.flutter_foreground_task.models.ForegroundServiceTypes
import com.pravera.flutter_foreground_task.models.ForegroundTaskData
import com.pravera.flutter_foreground_task.models.ForegroundTaskOptions
import com.pravera.flutter_foreground_task.models.NotificationContent
import com.pravera.flutter_foreground_task.models.NotificationOptions
import com.pravera.flutter_foreground_task.storage.ForegroundTaskStorageProvider

/**
 * A class that provides foreground service control and management functions.
 *
 * @author Dev-hwang
 * @version 2.0
 */
class ForegroundServiceManager {
	/** Start the foreground service. */
	fun start(context: Context, serviceId: String, arguments: Any?) {
		if (isRunningService(serviceId)) {
			throw ServiceAlreadyStartedException()
		}

		val cls = FlutterForegroundServiceRegistry.resolveClass(serviceId)
			?: throw IllegalArgumentException("No service registered for id: $serviceId")

		if (!FlutterForegroundServiceRegistry.isServiceDeclaredInManifest(context, serviceId)) {
			throw IllegalStateException(
				"Service class ${cls.name} for id \"$serviceId\" is not declared in AndroidManifest.xml. " +
				"Add a <service android:name=\"${cls.name}\" .../> entry to your manifest."
			)
		}

		val nIntent = Intent(context, cls)
		nIntent.putExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID, serviceId)
		val argsMap = arguments as? Map<*, *>
		val storagePrefix = argsMap?.get("storagePrefix") as? String
		ForegroundTaskStorageProvider.configure(storagePrefix)
		ForegroundServiceStatus.setData(context, serviceId, ForegroundServiceAction.API_START)
		ForegroundServiceTypes.setData(context, serviceId, argsMap)
		NotificationOptions.setData(context, serviceId, argsMap)
		ForegroundTaskOptions.setData(context, serviceId, argsMap)
		ForegroundTaskData.setData(context, serviceId, argsMap)
		NotificationContent.setData(context, serviceId, argsMap)
		ContextCompat.startForegroundService(context, nIntent)
	}

	/** Restart the foreground service. */
	fun restart(context: Context, serviceId: String) {
		if (!isRunningService(serviceId)) {
			throw ServiceNotStartedException()
		}

		val cls = FlutterForegroundServiceRegistry.resolveClass(serviceId)
			?: throw IllegalArgumentException("No service registered for id: $serviceId")

		val nIntent = Intent(context, cls)
		nIntent.putExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID, serviceId)
		ForegroundServiceStatus.setData(context, serviceId, ForegroundServiceAction.API_RESTART)
		ContextCompat.startForegroundService(context, nIntent)
	}

	/** Update the foreground service. */
	fun update(context: Context, serviceId: String, arguments: Any?) {
		if (!isRunningService(serviceId)) {
			throw ServiceNotStartedException()
		}

		val cls = FlutterForegroundServiceRegistry.resolveClass(serviceId)
			?: throw IllegalArgumentException("No service registered for id: $serviceId")

		val nIntent = Intent(context, cls)
		nIntent.putExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID, serviceId)
		val argsMap = arguments as? Map<*, *>
		ForegroundServiceStatus.setData(context, serviceId, ForegroundServiceAction.API_UPDATE)
		ForegroundTaskOptions.updateData(context, serviceId, argsMap)
		ForegroundTaskData.updateData(context, serviceId, argsMap)
		NotificationContent.updateData(context, serviceId, argsMap)
		// Use startService instead of startForegroundService because the service
		// is already running in the foreground and we only need to deliver the
		// update command. This avoids the startForeground() contract requirement.
		context.startService(nIntent)
	}

	/** Stop the foreground service. */
	fun stop(context: Context, serviceId: String) {
		if (!isRunningService(serviceId)) {
			throw ServiceNotStartedException()
		}

		val cls = FlutterForegroundServiceRegistry.resolveClass(serviceId)
			?: throw IllegalArgumentException("No service registered for id: $serviceId")

		val nIntent = Intent(context, cls)
		nIntent.putExtra(FlutterForegroundServiceBase.EXTRA_SERVICE_ID, serviceId)
		ForegroundServiceStatus.setData(context, serviceId, ForegroundServiceAction.API_STOP)
		ForegroundServiceTypes.clearData(context, serviceId)
		NotificationOptions.clearData(context, serviceId)
		ForegroundTaskOptions.clearData(context, serviceId)
		ForegroundTaskData.clearData(context, serviceId)
		NotificationContent.clearData(context, serviceId)
		// Use startService instead of startForegroundService because the service
		// is already running in the foreground and we only need to deliver the
		// stop command. This avoids the startForeground() contract requirement.
		context.startService(nIntent)
	}

	/** Send data to TaskHandler. */
	fun sendData(serviceId: String, data: Any?) {
		if (data != null) {
			FlutterForegroundServiceBase.sendData(serviceId, data)
		}
	}

	/** Returns whether the foreground service with the given [serviceId] is running. */
	fun isRunningService(serviceId: String): Boolean =
		ForegroundServiceRuntime.isRunning(serviceId)

	/** Returns the set of currently running service ids. */
	fun runningServiceIds(): Set<String> = ForegroundServiceRuntime.runningIds()
}
