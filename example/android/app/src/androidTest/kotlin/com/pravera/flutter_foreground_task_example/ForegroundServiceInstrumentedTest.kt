package com.pravera.flutter_foreground_task_example

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.pravera.flutter_foreground_task.PreferencesKey as PrefsKey
import com.pravera.flutter_foreground_task.models.ForegroundServiceAction
import com.pravera.flutter_foreground_task.models.ForegroundServiceStatus
import com.pravera.flutter_foreground_task.models.ForegroundServiceTypes
import com.pravera.flutter_foreground_task.models.ForegroundTaskData
import com.pravera.flutter_foreground_task.models.ForegroundTaskOptions
import com.pravera.flutter_foreground_task.models.NotificationContent
import com.pravera.flutter_foreground_task.models.NotificationOptions
import com.pravera.flutter_foreground_task.service.ForegroundService
import com.pravera.flutter_foreground_task.storage.ForegroundTaskStorageProvider
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ForegroundServiceInstrumentedTest {

    private val context: Context
        get() = InstrumentationRegistry.getInstrumentation().targetContext

    companion object {
        private const val TEST_CHANNEL_ID = "test_channel"
        private const val TEST_CHANNEL_NAME = "Test Channel"
        private const val TEST_SERVICE_ID = 256
        private const val POLL_INTERVAL_MS = 200L
        private const val DEFAULT_TIMEOUT_MS = 10_000L
    }

    @Before
    fun setUp() {
        ForegroundTaskStorageProvider.configure(null)
        clearAllPreferences()
    }

    @After
    fun tearDown() {
        if (ForegroundService.isRunningServiceState.value) {
            deliverStopIntent()
            waitForCondition { !ForegroundService.isRunningServiceState.value }
        }
        clearAllPreferences()
        deleteNotificationChannel()
    }

    @Test
    fun serviceStartsAndReportsRunning() {
        configureServicePreferences()
        startService()

        waitForCondition { ForegroundService.isRunningServiceState.value }

        val status = ForegroundServiceStatus.getData(context)
        assertEquals(ForegroundServiceAction.API_START, status.action)
    }

    @Test
    fun serviceStopsAndCleansUp() {
        configureServicePreferences()
        startService()
        waitForCondition { ForegroundService.isRunningServiceState.value }

        deliverStopIntent()
        waitForCondition { !ForegroundService.isRunningServiceState.value }

        val status = ForegroundServiceStatus.getData(context)
        assertTrue(status.isCorrectlyStopped())
    }

    @Test
    fun notificationChannelCreated() {
        configureServicePreferences()
        startService()
        waitForCondition { ForegroundService.isRunningServiceState.value }

        val nm = context.getSystemService(NotificationManager::class.java)
        val channel = nm.getNotificationChannel(TEST_CHANNEL_ID)
        assertNotNull("Notification channel should exist after service start", channel)
        assertEquals(TEST_CHANNEL_NAME, channel!!.name.toString())
    }

    @Test
    fun serviceLifecycleFullCycle() {
        assertFalse(
            "Service should not be running before test",
            ForegroundService.isRunningServiceState.value
        )

        configureServicePreferences()
        startService()
        waitForCondition { ForegroundService.isRunningServiceState.value }

        // Simulate a period of work while the service is alive.
        Thread.sleep(3_000)
        assertTrue(
            "Service should remain running during work period",
            ForegroundService.isRunningServiceState.value
        )

        deliverStopIntent()
        waitForCondition { !ForegroundService.isRunningServiceState.value }

        val status = ForegroundServiceStatus.getData(context)
        assertTrue(
            "Service should report correctly stopped",
            status.isCorrectlyStopped()
        )
    }

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------

    private fun configureServicePreferences() {
        ForegroundServiceStatus.setData(context, ForegroundServiceAction.API_START)

        val notifPrefs = ForegroundTaskStorageProvider.getPreferences(
            context, PrefsKey.NOTIFICATION_OPTIONS_PREFS
        )
        with(notifPrefs.edit()) {
            putInt(PrefsKey.SERVICE_ID, TEST_SERVICE_ID)
            putString(PrefsKey.NOTIFICATION_CHANNEL_ID, TEST_CHANNEL_ID)
            putString(PrefsKey.NOTIFICATION_CHANNEL_NAME, TEST_CHANNEL_NAME)
            putInt(PrefsKey.NOTIFICATION_CHANNEL_IMPORTANCE, 2)
            putBoolean(PrefsKey.ENABLE_VIBRATION, false)
            putBoolean(PrefsKey.PLAY_SOUND, false)
            putBoolean(PrefsKey.SHOW_WHEN, false)
            putBoolean(PrefsKey.SHOW_BADGE, false)
            putBoolean(PrefsKey.ONLY_ALERT_ONCE, true)
            putInt(PrefsKey.VISIBILITY, 1)

            putString(PrefsKey.NOTIFICATION_CONTENT_TITLE, "Test Service")
            putString(PrefsKey.NOTIFICATION_CONTENT_TEXT, "Running integration test")
            commit()
        }

        val taskPrefs = ForegroundTaskStorageProvider.getPreferences(
            context, PrefsKey.FOREGROUND_TASK_OPTIONS_PREFS
        )
        with(taskPrefs.edit()) {
            // NOTHING event type (value 1) -- no repeat events, avoids Dart task churn.
            putString(
                PrefsKey.TASK_EVENT_ACTION,
                """{"taskEventType":1,"taskEventInterval":5000}"""
            )
            putBoolean(PrefsKey.AUTO_RUN_ON_BOOT, false)
            putBoolean(PrefsKey.AUTO_RUN_ON_MY_PACKAGE_REPLACED, false)
            putBoolean(PrefsKey.ALLOW_WAKE_LOCK, false)
            putBoolean(PrefsKey.ALLOW_WIFI_LOCK, false)
            putBoolean(PrefsKey.ALLOW_AUTO_RESTART, false)
            remove(PrefsKey.STOP_WITH_TASK)
            remove(PrefsKey.CALLBACK_HANDLE)
            commit()
        }
    }

    private fun startService() {
        val intent = Intent(context, ForegroundService::class.java)
        ContextCompat.startForegroundService(context, intent)
    }

    /**
     * Mirrors [com.pravera.flutter_foreground_task.service.ForegroundServiceManager.stop]:
     * set status to API_STOP, clear data prefs, then deliver an intent so
     * [ForegroundService.onStartCommand] reads the stop action.
     */
    private fun deliverStopIntent() {
        ForegroundServiceStatus.setData(context, ForegroundServiceAction.API_STOP)
        ForegroundServiceTypes.clearData(context)
        NotificationOptions.clearData(context)
        ForegroundTaskOptions.clearData(context)
        ForegroundTaskData.clearData(context)
        NotificationContent.clearData(context)
        context.startService(Intent(context, ForegroundService::class.java))
    }

    private fun waitForCondition(
        timeoutMs: Long = DEFAULT_TIMEOUT_MS,
        condition: () -> Boolean
    ) {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (!condition() && System.currentTimeMillis() < deadline) {
            Thread.sleep(POLL_INTERVAL_MS)
        }
        assertTrue("Condition not met within ${timeoutMs}ms", condition())
    }

    private fun clearAllPreferences() {
        val prefNames = listOf(
            PrefsKey.FOREGROUND_SERVICE_STATUS_PREFS,
            PrefsKey.FOREGROUND_SERVICE_TYPES_PREFS,
            PrefsKey.NOTIFICATION_OPTIONS_PREFS,
            PrefsKey.FOREGROUND_TASK_OPTIONS_PREFS,
        )
        for (name in prefNames) {
            ForegroundTaskStorageProvider.getPreferences(context, name)
                .edit().clear().commit()
        }
    }

    private fun deleteNotificationChannel() {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.deleteNotificationChannel(TEST_CHANNEL_ID)
    }
}
