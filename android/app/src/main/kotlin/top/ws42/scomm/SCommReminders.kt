// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

package top.ws42.scomm

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.provider.AlarmClock
import android.provider.CalendarContract
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Hands events (lib/s_comm/events/) to the clock and calendar apps. Both open
// with it filled in, so s-comm needs no access to the calendar.
object SCommReminders {
    private const val CHANNEL = "top.ws42.scomm/reminders"

    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                val intent = when (call.method) {
                    "setAlarm" -> Intent(AlarmClock.ACTION_SET_ALARM)
                        .putExtra(AlarmClock.EXTRA_HOUR, call.argument<Int>("hour"))
                        .putExtra(AlarmClock.EXTRA_MINUTES, call.argument<Int>("minute"))
                        .putExtra(AlarmClock.EXTRA_MESSAGE, call.argument<String>("title"))
                    "addToCalendar" -> {
                        val start = call.argument<Number>("start")!!.toLong()
                        Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI)
                            .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, start)
                            .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, start + 3_600_000L)
                            .putExtra(CalendarContract.Events.TITLE, call.argument<String>("title"))
                            .putExtra(
                                CalendarContract.Events.EVENT_LOCATION,
                                call.argument<String>("place"),
                            )
                            .putExtra(
                                CalendarContract.Events.DESCRIPTION,
                                call.argument<String>("notes"),
                            )
                    }
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                try {
                    context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    result.success(true)
                } catch (e: ActivityNotFoundException) {
                    result.success(false)
                } catch (e: SecurityException) {
                    result.error("refused", e.message, null)
                }
            }
    }
}
