// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

package top.ws42.scomm

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import java.io.File

// Installs an s-comm APK over the running app. From Android 12 an app may
// update itself without the system asking, when the user has allowed it to
// install apps. Android closes the app to replace it and doesn't let it open
// itself again, so a notification offers that.
@RequiresApi(Build.VERSION_CODES.S)
object SCommInstaller {
    const val ACTION_STATUS = "top.ws42.scomm.INSTALL_STATUS"
    private const val TAG = "SCommInstaller"
    private const val PREFS = "s_comm_updates"
    private const val KEY_UPDATING = "updating"
    private const val CHANNEL = "s_comm_updates"
    private const val NOTIFICATION_ID = 0x5C0331

    // How the install ended, unless it worked: then the app is gone.
    const val NEEDS_CONFIRMATION = "needs_confirmation"
    const val ABORTED = "aborted"
    const val FAILED = "install_failed"

    private val main = Handler(Looper.getMainLooper())
    private var sessionId = -1
    private var onEnd: ((code: String, message: String?) -> Unit)? = null

    // Calls [end] on the main thread, at most once, and not on success.
    fun install(context: Context, apk: File, end: (code: String, message: String?) -> Unit) {
        onEnd = end
        Thread {
            try {
                commit(context, apk)
            } catch (e: Exception) {
                Log.w(TAG, "Unable to install the update", e)
                main.post { finish(context, FAILED, e.message) }
            }
        }.start()
    }

    private fun commit(context: Context, apk: File) {
        val installer = context.packageManager.packageInstaller
        // Left over from an update that never finished, and as big as the APK.
        installer.mySessions.forEach {
            try {
                installer.abandonSession(it.sessionId)
            } catch (e: Exception) {
                Log.w(TAG, "Unable to abandon session ${it.sessionId}", e)
            }
        }

        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        ).apply {
            setAppPackageName(context.packageName)
            setSize(apk.length())
            setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        sessionId = id
        try {
            installer.openSession(id).use { session ->
                session.openWrite("s-comm.apk", 0, apk.length()).use { out ->
                    apk.inputStream().use { it.copyTo(out, 1 shl 16) }
                    session.fsync(out)
                }
                setUpdating(context, true)
                // Mutable: the system adds the status to it.
                val status = PendingIntent.getBroadcast(
                    context,
                    id,
                    Intent(context, SCommInstallReceiver::class.java).setAction(ACTION_STATUS),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
                )
                session.commit(status.intentSender)
            }
        } catch (e: Exception) {
            try {
                installer.abandonSession(id)
            } catch (_: Exception) {
            }
            throw e
        }
    }

    fun onStatus(context: Context, intent: Intent) {
        val status = intent.getIntExtra(
            PackageInstaller.EXTRA_STATUS,
            PackageInstaller.STATUS_FAILURE,
        )
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        val id = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
        // An abandoned session reports back too.
        if (id != sessionId) return
        when (status) {
            PackageInstaller.STATUS_SUCCESS -> {}
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                @Suppress("DEPRECATION")
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                try {
                    context.startActivity(confirm!!.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    end(NEEDS_CONFIRMATION, null)
                } catch (e: Exception) {
                    Log.w(TAG, "Unable to ask to confirm the update", e)
                    finish(context, FAILED, e.message)
                }
            }
            PackageInstaller.STATUS_FAILURE_ABORTED -> finish(context, ABORTED, message)
            else -> {
                Log.w(TAG, "Update failed: $status $message")
                finish(context, FAILED, message)
            }
        }
    }

    private fun finish(context: Context, code: String, message: String?) {
        setUpdating(context, false)
        end(code, message)
    }

    private fun end(code: String, message: String?) {
        val callback = onEnd
        onEnd = null
        callback?.invoke(code, message)
    }

    // Written at once: the process may be killed right after.
    private fun setUpdating(context: Context, updating: Boolean) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit().putBoolean(KEY_UPDATING, updating).commit()
    }

    // Runs in the new version. Only after an update from the app: not when
    // the user installed an APK by hand, and has the installer's Open button.
    fun onReplaced(context: Context) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_UPDATING, false)) return
        setUpdating(context, false)
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "App updates", NotificationManager.IMPORTANCE_DEFAULT)
                .apply { setSound(null, null) },
        )
        val version = context.packageManager.getPackageInfo(context.packageName, 0).versionName
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.notifications_icon)
            .setContentTitle("s-comm is updated to $version")
            .setContentText("Tap to open it again.")
            .setAutoCancel(true)
            .setContentIntent(
                PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE),
            )
            .build()
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (e: SecurityException) {
            Log.w(TAG, "Not allowed to notify", e)
        }
    }
}

class SCommInstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        when (intent.action) {
            SCommInstaller.ACTION_STATUS -> SCommInstaller.onStatus(context, intent)
            Intent.ACTION_MY_PACKAGE_REPLACED -> SCommInstaller.onReplaced(context)
        }
    }
}
