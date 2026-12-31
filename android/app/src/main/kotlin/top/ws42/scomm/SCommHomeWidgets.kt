// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

package top.ws42.scomm

import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONException

// Your games on the Home screen (lib/s_comm/games_page/home_widgets.dart). Dart
// asks the site and sends the rows; they are kept here, so the widgets can be
// drawn without starting the app.
object SCommHomeWidgets {
    private const val CHANNEL = "top.ws42.scomm/home_widgets"
    private const val ROWS = "rows"
    private const val JOB = 0x5c0301
    private const val GAMES_PAGE = "/rooms/games"
    const val EXTRA_ROUTE = "top.ws42.scomm.ROUTE"

    private val widgets = listOf(
        SCommGamesWidget::class.java,
        SCommTurnsWidget::class.java,
    )

    data class Row(
        val title: String,
        val status: String,
        val yourTurn: Boolean,
        val route: String,
    )

    // What was tapped, until Dart takes it.
    private var tapped: String? = null

    private fun prefs(context: Context) =
        context.getSharedPreferences("scomm_home_widgets", Context.MODE_PRIVATE)

    // Null before the first answer from the site.
    fun rows(context: Context): List<Row>? {
        val stored = prefs(context).getString(ROWS, null) ?: return null
        return try {
            val json = JSONArray(stored)
            List(json.length()) { i ->
                json.getJSONObject(i).run {
                    Row(
                        getString("title"),
                        getString("status"),
                        getBoolean("yourTurn"),
                        getString("route"),
                    )
                }
            }
        } catch (e: JSONException) {
            null
        }
    }

    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeTapped" -> {
                        result.success(tapped)
                        tapped = null
                    }
                    "update" -> {
                        prefs(context).edit().putString(ROWS, call.arguments as String).apply()
                        draw(context)
                        result.success(true)
                    }
                    "setEnabled" -> {
                        setEnabled(context, call.arguments == true)
                        result.success(true)
                    }
                    "add" -> result.success(add(context, small = call.arguments == true))
                    else -> result.notImplemented()
                }
            }
    }

    // Off, the widgets aren't in Android's list. The manifest has them on, so Dart
    // calls this at every start.
    private fun setEnabled(context: Context, on: Boolean) {
        for (widget in widgets) {
            context.packageManager.setComponentEnabledSetting(
                ComponentName(context, widget),
                if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
        if (!on) {
            stopAsking(context)
            prefs(context).edit().clear().apply()
        }
    }

    private fun add(context: Context, small: Boolean): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        if (Build.VERSION.SDK_INT < 26 || !manager.isRequestPinAppWidgetSupported) return false
        val widget = ComponentName(context, widgets[if (small) 1 else 0])
        return try {
            manager.requestPinAppWidget(widget, null, null)
        } catch (e: IllegalStateException) {
            false
        }
    }

    // Keeps what was tapped in [intent] for Dart, once.
    fun onIntent(intent: Intent?) {
        val route = intent?.getStringExtra(EXTRA_ROUTE) ?: return
        intent.removeExtra(EXTRA_ROUTE)
        // Opened again from the recent apps, not from the Home screen.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        tapped = route
        val engine = MainActivity.engine ?: return
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).invokeMethod("tapped", null)
    }

    private fun open(context: Context, code: Int, route: String?, flags: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (route != null) intent.putExtra(EXTRA_ROUTE, route)
        return PendingIntent.getActivity(
            context,
            code,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or flags,
        )
    }

    fun draw(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        for (id in manager.getAppWidgetIds(ComponentName(context, SCommGamesWidget::class.java))) {
            drawGames(context, manager, id)
        }
        for (id in manager.getAppWidgetIds(ComponentName(context, SCommTurnsWidget::class.java))) {
            drawTurns(context, manager, id)
        }
    }

    fun drawGames(context: Context, manager: AppWidgetManager, id: Int) {
        val waiting = rows(context)?.count { it.yourTurn }
        val views = RemoteViews(context.packageName, R.layout.scomm_widget_games)
        views.setTextViewText(
            R.id.scomm_widget_title,
            if (waiting == null || waiting == 0) context.getString(R.string.scomm_widget_games)
            else context.getString(R.string.scomm_widget_games_waiting, waiting),
        )
        views.setTextViewText(
            R.id.scomm_widget_empty,
            context.getString(
                if (waiting == null) R.string.scomm_widget_loading else R.string.scomm_widget_none
            ),
        )
        @Suppress("DEPRECATION") // What replaces it needs Android 12.
        views.setRemoteAdapter(
            R.id.scomm_widget_list,
            Intent(context, SCommGamesWidgetService::class.java),
        )
        views.setEmptyView(R.id.scomm_widget_list, R.id.scomm_widget_empty)
        views.setOnClickPendingIntent(
            R.id.scomm_widget_root,
            open(context, 1, GAMES_PAGE, PendingIntent.FLAG_IMMUTABLE),
        )
        // The rows fill in their route, which needs one that can be changed. It
        // names MainActivity, so it can't go anywhere else.
        views.setPendingIntentTemplate(
            R.id.scomm_widget_list,
            open(
                context,
                2,
                null,
                if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0,
            ),
        )
        manager.updateAppWidget(id, views)
        @Suppress("DEPRECATION")
        manager.notifyAppWidgetViewDataChanged(id, R.id.scomm_widget_list)
    }

    fun drawTurns(context: Context, manager: AppWidgetManager, id: Int) {
        val waiting = rows(context)?.count { it.yourTurn }
        val views = RemoteViews(context.packageName, R.layout.scomm_widget_turns)
        views.setTextViewText(R.id.scomm_widget_count, waiting?.toString() ?: "–")
        views.setOnClickPendingIntent(
            R.id.scomm_widget_root,
            open(context, 1, GAMES_PAGE, PendingIntent.FLAG_IMMUTABLE),
        )
        manager.updateAppWidget(id, views)
    }

    private fun anyWidgets(context: Context): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        return widgets.any { manager.getAppWidgetIds(ComponentName(context, it)).isNotEmpty() }
    }

    // Has Android ask for news about twice an hour, while online. It decides
    // when, and does so less while the phone isn't used.
    fun keepAsking(context: Context) {
        val jobs = context.getSystemService(JobScheduler::class.java)
        if (jobs.getPendingJob(JOB) != null) return
        jobs.schedule(
            JobInfo.Builder(JOB, ComponentName(context, SCommWidgetJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(30 * 60_000L)
                .setPersisted(true)
                .build()
        )
    }

    fun stopAsking(context: Context) {
        context.getSystemService(JobScheduler::class.java).cancel(JOB)
    }

    fun widgetRemoved(context: Context) {
        if (!anyWidgets(context)) stopAsking(context)
    }

    // Has Dart ask the site, starting the app in the background if needed.
    fun refresh(context: Context, onDone: () -> Unit) {
        val startsApp = MainActivity.engine == null
        val engine = MainActivity.provideRunningEngine(context)
        // Waits in the channel until Dart listens to it.
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .invokeMethod("refresh", startsApp, object : MethodChannel.Result {
                override fun success(result: Any?) = onDone()
                override fun error(code: String, message: String?, details: Any?) = onDone()
                override fun notImplemented() = onDone()
            })
    }
}

// The list of games.
class SCommGamesWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { SCommHomeWidgets.drawGames(context, manager, it) }
        SCommHomeWidgets.keepAsking(context)
    }

    override fun onDisabled(context: Context) = SCommHomeWidgets.widgetRemoved(context)
}

// How many games wait for you.
class SCommTurnsWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { SCommHomeWidgets.drawTurns(context, manager, it) }
        SCommHomeWidgets.keepAsking(context)
    }

    override fun onDisabled(context: Context) = SCommHomeWidgets.widgetRemoved(context)
}

// The rows of SCommGamesWidget.
class SCommGamesWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent) = object : RemoteViewsFactory {
        private var rows = emptyList<SCommHomeWidgets.Row>()

        override fun onCreate() {}
        override fun onDestroy() {}
        override fun onDataSetChanged() {
            rows = SCommHomeWidgets.rows(applicationContext) ?: emptyList()
        }

        override fun getCount() = rows.size
        override fun getViewTypeCount() = 1
        override fun getItemId(position: Int) = position.toLong()
        override fun hasStableIds() = false
        override fun getLoadingView(): RemoteViews? = null
        override fun getViewAt(position: Int): RemoteViews {
            val views = RemoteViews(packageName, R.layout.scomm_widget_game)
            // The rows can have changed since the count was asked for.
            val row = rows.getOrNull(position) ?: return views
            views.setTextViewText(R.id.scomm_widget_game_title, row.title)
            views.setTextViewText(R.id.scomm_widget_game_status, row.status)
            views.setViewVisibility(
                R.id.scomm_widget_game_light,
                if (row.yourTurn) View.VISIBLE else View.INVISIBLE,
            )
            views.setOnClickFillInIntent(
                R.id.scomm_widget_game,
                Intent().putExtra(SCommHomeWidgets.EXTRA_ROUTE, row.route),
            )
            return views
        }
    }
}

class SCommWidgetJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        SCommHomeWidgets.refresh(applicationContext) { jobFinished(params, false) }
        return true
    }

    // Out of time or offline. The next one comes anyway.
    override fun onStopJob(params: JobParameters) = false
}
