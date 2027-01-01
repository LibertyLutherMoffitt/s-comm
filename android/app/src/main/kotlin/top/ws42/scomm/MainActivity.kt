package top.ws42.scomm

import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint

import android.content.Context
import android.content.Intent
import android.os.Bundle

class MainActivity : FlutterFragmentActivity() {

    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
    }

    // s-comm: what was tapped in a widget on the Home screen.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        current = this // s-comm
        SCommHomeWidgets.onIntent(intent)
    }

    override fun onDestroy() {
        if (current === this) current = null // s-comm
        super.onDestroy()
    }

    // s-comm: chat over Bluetooth asks for its permissions.
    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        SCommNearby.onPermissions(applicationContext, requestCode)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        SCommHomeWidgets.onIntent(intent)
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        return provideEngine(getApplicationContext())
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // do nothing, because the engine was been configured in provideEngine
    }

    // Prevent Flutter engine gets destroyed on back button close.
    override fun createFlutterFragment(): FlutterFragment =
        super.createFlutterFragment().apply {
            arguments?.putBoolean("destroy_engine_with_fragment", false)
        }

    companion object {
        var current: MainActivity? = null // s-comm
        var engine: FlutterEngine? = null
        fun provideEngine(context: Context): FlutterEngine {
            val eng = engine ?: FlutterEngine(context, emptyArray(), true, false)
                .also { SCommUpdater.register(it, context) } // s-comm: updates
                .also { SCommScheduledSend.register(it, context) } // s-comm: send later
                .also { SCommReminders.register(it, context) } // s-comm: events
                .also { SCommHomeWidgets.register(it, context) } // s-comm: widgets
                .also { SCommNearby.register(it, context) } // s-comm: Bluetooth chat
                .also { // s-comm: translation
                    TranslatorChannel(context).register(it.dartExecutor.binaryMessenger)
                }
            engine = eng
            return eng
        }

        // Make push services run in the same engine.
        // https://codeberg.org/UnifiedPush/flutter-connector/src/branch/main/unifiedpush_android/android/src/main/kotlin/org/unifiedpush/flutter/connector/UnifiedPushService.kt#L17-L32
        fun provideRunningEngine(context: Context): FlutterEngine {
            var eng = engine
            if (eng == null) {
                eng = provideEngine(context)
                eng.getLocalizationPlugin().sendLocalesToFlutter(
                    context.getResources().getConfiguration())
                eng.getDartExecutor().executeDartEntrypoint(
                    DartEntrypoint.createDefault())
            }
            return eng
        }
    }
}
