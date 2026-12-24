// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

package top.ws42.scomm

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.os.Build
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// Its own class, so its <provider> never clashes with a plugin's FileProvider.
class SCommUpdateFileProvider : FileProvider()

// The Android side of lib/s_comm/updater.dart: installs a downloaded APK, and
// says whether the connection is one to download it on.
object SCommUpdater {
    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "top.ws42.scomm/updates")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("no_path", "No APK path", null)
                        } else {
                            install(context, File(path), result)
                        }
                    }
                    "isMetered" -> {
                        val connectivity =
                            context.getSystemService(ConnectivityManager::class.java)
                        result.success(connectivity.isActiveNetworkMetered)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Answers with an error, or with null once the system installer has taken
    // over. After an update without questions there is no one left to answer.
    private fun install(context: Context, apk: File, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            openSystemInstaller(context, apk, result)
            return
        }
        SCommInstaller.install(context, apk) { code, message ->
            when (code) {
                SCommInstaller.NEEDS_CONFIRMATION -> result.success(null)
                SCommInstaller.ABORTED -> result.error(code, message, null)
                // Some vendors' Androids break install sessions, but not this.
                else -> {
                    Log.w("SCommUpdater", "Trying the system installer: $message")
                    openSystemInstaller(context, apk, result)
                }
            }
        }
    }

    private fun openSystemInstaller(context: Context, apk: File, result: MethodChannel.Result) {
        try {
            val uri = FileProvider.getUriForFile(
                context,
                context.packageName + ".scomm_updates",
                apk,
            )
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_ACTIVITY_NEW_TASK,
                )
            context.startActivity(intent)
            result.success(null)
        } catch (e: Exception) {
            result.error("install_failed", e.message, null)
        }
    }
}
