// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

package top.ws42.scomm

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Wakes the app when a scheduled message (lib/s_comm/scheduled_send.dart) is
// due. Only the time is kept here; the messages stay on the Dart side.
object SCommScheduledSend {
    private const val CHANNEL = "top.ws42.scomm/scheduled_send"
    private const val KEY = "alarm_at"

    private fun prefs(context: Context) =
        context.getSharedPreferences("scomm_scheduled_send", Context.MODE_PRIVATE)

    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "setAlarm") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val at = (call.arguments as? Number)?.toLong()
                prefs(context).edit().apply {
                    if (at == null) remove(KEY) else putLong(KEY, at)
                }.apply()
                setAlarm(context, at)
                result.success(null)
            }
    }

    // Android forgets alarms on a restart and on an update of the app.
    fun restoreAlarm(context: Context) {
        val at = prefs(context).getLong(KEY, 0)
        if (at == 0L) return
        // Give the phone a moment to get online after a restart.
        setAlarm(context, maxOf(at, System.currentTimeMillis() + 30_000))
    }

    private fun setAlarm(context: Context, at: Long?) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        val intent = PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, SCommScheduledSendReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        if (at == null) {
            alarms.cancel(intent)
        } else if (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
        }
    }

    // Has Dart send what is due, starting the app in the background if needed,
    // and keeps the phone awake until it is done.
    fun sendDue(context: Context, onDone: () -> Unit) {
        // Try again later if the app dies first. Dart replaces or cancels this.
        setAlarm(context, System.currentTimeMillis() + 15 * 60_000L)

        val wakeLock = context.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "scomm:scheduled_send")
        wakeLock.setReferenceCounted(false)
        wakeLock.acquire(3 * 60_000L)

        // A receiver may only take so long. By then Dart runs a foreground
        // service, which keeps the app alive.
        var finished = false
        val finish = {
            if (!finished) {
                finished = true
                onDone()
            }
        }
        Handler(Looper.getMainLooper()).postDelayed(finish, 8_000)

        val done = {
            wakeLock.release()
            finish()
        }
        val startsApp = MainActivity.engine == null
        val engine = MainActivity.provideRunningEngine(context)
        // Waits in the channel until Dart listens to it.
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .invokeMethod("due", startsApp, object : MethodChannel.Result {
                override fun success(result: Any?) = done()
                override fun error(code: String, message: String?, details: Any?) = done()
                override fun notImplemented() = done()
            })
    }
}

class SCommScheduledSendReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED ->
                SCommScheduledSend.restoreAlarm(app)
            null -> {
                val pending = goAsync()
                SCommScheduledSend.sendDue(app) { pending.finish() }
            }
        }
    }
}
