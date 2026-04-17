package com.pravera.flutter_foreground_task

import android.content.Intent
import com.pravera.flutter_foreground_task.service.FlutterForegroundServiceBase
import com.pravera.flutter_foreground_task.service.ForegroundServiceManager
import com.pravera.flutter_foreground_task.service.ForegroundServiceRuntime
import com.pravera.flutter_foreground_task.service.FlutterForegroundServiceRegistry
import com.pravera.flutter_foreground_task.service.NotificationPermissionManager
import com.pravera.flutter_foreground_task.service.ServiceProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry.NewIntentListener

/** FlutterForegroundTaskPlugin */
class FlutterForegroundTaskPlugin : FlutterPlugin, ActivityAware, ServiceProvider, NewIntentListener {
    companion object {
        /** Add a lifecycle listener for the default service. */
        fun addTaskLifecycleListener(listener: FlutterForegroundTaskLifecycleListener) {
            addTaskLifecycleListener(FlutterForegroundServiceRegistry.DEFAULT_ID, listener)
        }

        /** Add a lifecycle listener for a specific service id. */
        fun addTaskLifecycleListener(serviceId: String, listener: FlutterForegroundTaskLifecycleListener) {
            ForegroundServiceRuntime.addTaskLifecycleListener(serviceId, listener)
        }

        /** Remove a lifecycle listener from the default service. */
        fun removeTaskLifecycleListener(listener: FlutterForegroundTaskLifecycleListener) {
            removeTaskLifecycleListener(FlutterForegroundServiceRegistry.DEFAULT_ID, listener)
        }

        /** Remove a lifecycle listener from a specific service id. */
        fun removeTaskLifecycleListener(serviceId: String, listener: FlutterForegroundTaskLifecycleListener) {
            ForegroundServiceRuntime.removeTaskLifecycleListener(serviceId, listener)
        }
    }

    private lateinit var notificationPermissionManager: NotificationPermissionManager
    private lateinit var foregroundServiceManager: ForegroundServiceManager

    private var activityBinding: ActivityPluginBinding? = null
    private lateinit var methodCallHandler: MethodCallHandlerImpl

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        // The default service is registered inside FlutterForegroundServiceRegistry's
        // static initializer so that it is available at cold boot, before any Flutter
        // engine has attached. We just need to make sure the registry class is loaded.
        FlutterForegroundServiceRegistry.registeredIds()

        notificationPermissionManager = NotificationPermissionManager()
        foregroundServiceManager = ForegroundServiceManager()

        methodCallHandler = MethodCallHandlerImpl(binding.applicationContext, this)
        methodCallHandler.init(binding.binaryMessenger)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        if (::methodCallHandler.isInitialized) {
            methodCallHandler.dispose()
        }
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        methodCallHandler.setActivity(binding.activity)
        binding.addRequestPermissionsResultListener(notificationPermissionManager)
        binding.addActivityResultListener(methodCallHandler)
        binding.addOnNewIntentListener(this)
        activityBinding = binding

        val intent = binding.activity.intent
        FlutterForegroundServiceBase.handleNotificationContentIntent(intent)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        onDetachedFromActivity()
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(notificationPermissionManager)
        activityBinding?.removeActivityResultListener(methodCallHandler)
        activityBinding?.removeOnNewIntentListener(this)
        activityBinding = null
        methodCallHandler.setActivity(null)
    }

    override fun onNewIntent(intent: Intent): Boolean {
        FlutterForegroundServiceBase.handleNotificationContentIntent(intent)
        return true
    }

    override fun getNotificationPermissionManager() = notificationPermissionManager

    override fun getForegroundServiceManager() = foregroundServiceManager
}
