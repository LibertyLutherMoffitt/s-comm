package top.ws42.scomm

// Android side of s-comm's on-device translator (see "Translation" in S-COMM.md).
// The Dart side is lib/s_comm/translation/android_os_translation_engine.dart.
//
// Channel `top.ws42.scomm/translate`, methods:
//   isAvailable()                                -> Boolean
//   availability(codes: List<String>)            -> List<{source, target, state}>
//   translate(text, sourceCodes, targetCodes)    -> String
//   detectLanguage(text)                         -> List<{code, confidence}>
//   openSettings()                               -> Boolean
//   openInTranslatorApp(text)                    -> Boolean (ACTION_TRANSLATE, Android 10+)
// States: "ready", "needsDownload", "downloading", "unavailable".
// Error codes: "unsupported", "needsDownload", "failed".
//
// sourceCodes/targetCodes list every subtag that means the language (Bokmål is "nb" or
// "no" depending on the service); the best on-device match is used.

import android.app.ActivityOptions
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.view.textclassifier.TextClassificationManager
import android.view.textclassifier.TextLanguage
import android.view.translation.TranslationCapability
import android.view.translation.TranslationContext
import android.view.translation.TranslationManager
import android.view.translation.TranslationRequest
import android.view.translation.TranslationRequestValue
import android.view.translation.TranslationResponse
import android.view.translation.TranslationSpec
import android.view.translation.Translator
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor
import java.util.concurrent.Executors

class TranslatorChannel(private val context: Context) : MethodChannel.MethodCallHandler {

    private val worker: Executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    // Translators are costly to create, so keep one per pair of locale tags.
    // Only touched on the worker thread.
    private val translators = HashMap<String, Translator>()

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    private val translationManager: TranslationManager?
        get() = if (Build.VERSION.SDK_INT >= 31) {
            context.getSystemService(TranslationManager::class.java)
        } else null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val reply = MainThreadResult(result, main)
        when (call.method) {
            "isAvailable" -> reply.success(translationManager != null)
            "availability" -> worker.execute {
                if (Build.VERSION.SDK_INT < 31) return@execute reply.success(emptyList<Any>())
                reply.guard { availability(call.argument<List<String>>("codes").orEmpty().toSet()) }
            }
            "translate" -> worker.execute {
                if (Build.VERSION.SDK_INT < 31) {
                    return@execute reply.error("unsupported", "Needs Android 12", null)
                }
                translate(
                    call.argument<String>("text").orEmpty(),
                    call.argument<List<String>>("sourceCodes").orEmpty(),
                    call.argument<List<String>>("targetCodes").orEmpty(),
                    reply,
                )
            }
            "detectLanguage" -> worker.execute {
                if (Build.VERSION.SDK_INT < 29) return@execute reply.success(emptyList<Any>())
                reply.guard { detectLanguage(call.argument<String>("text").orEmpty()) }
            }
            "openSettings" -> reply.success(openSettings())
            "openInTranslatorApp" ->
                reply.success(openInTranslatorApp(call.argument<String>("text").orEmpty()))
            else -> reply.notImplemented()
        }
    }

    // ---- Availability ---------------------------------------------------------------------

    @RequiresApi(31)
    private fun capabilities(): Set<TranslationCapability> =
        translationManager?.getOnDeviceTranslationCapabilities(
            TranslationSpec.DATA_FORMAT_TEXT, TranslationSpec.DATA_FORMAT_TEXT,
        ) ?: emptySet()

    @RequiresApi(31)
    private fun availability(codes: Set<String>): List<Map<String, String>> =
        capabilities()
            .filter { it.sourceSpec.locale.language in codes && it.targetSpec.locale.language in codes }
            .map {
                mapOf(
                    "source" to it.sourceSpec.locale.language,
                    "target" to it.targetSpec.locale.language,
                    "state" to stateName(it.state),
                )
            }

    private fun stateName(state: Int) = when (state) {
        TranslationCapability.STATE_ON_DEVICE -> "ready"
        TranslationCapability.STATE_AVAILABLE_TO_DOWNLOAD -> "needsDownload"
        TranslationCapability.STATE_DOWNLOADING -> "downloading"
        else -> "unavailable"
    }

    // ---- Translation ----------------------------------------------------------------------

    @RequiresApi(31)
    private fun translate(
        text: String,
        sourceCodes: List<String>,
        targetCodes: List<String>,
        reply: MainThreadResult,
    ) {
        val manager = translationManager
            ?: return reply.error("unsupported", "No on-device translation service", null)

        // Best capability for the pair, preferring ones already on the device, then the
        // order of the codes we were given.
        val matches = try {
            capabilities().filter {
                it.sourceSpec.locale.language in sourceCodes &&
                    it.targetSpec.locale.language in targetCodes
            }
        } catch (t: Throwable) {
            return reply.error("failed", t.toString(), null)
        }
        val capability = matches.minWithOrNull(
            compareBy<TranslationCapability>(
                { if (it.state == TranslationCapability.STATE_ON_DEVICE) 0 else 1 },
                { sourceCodes.indexOf(it.sourceSpec.locale.language) },
                { targetCodes.indexOf(it.targetSpec.locale.language) },
            ),
        )
        when (capability?.state) {
            TranslationCapability.STATE_ON_DEVICE -> Unit
            TranslationCapability.STATE_AVAILABLE_TO_DOWNLOAD,
            TranslationCapability.STATE_DOWNLOADING ->
                return reply.error("needsDownload", "Language data not on the device", null)
            else -> return reply.error("unsupported", "Pair not supported on this device", null)
        }

        val key = "${capability.sourceSpec.locale}>${capability.targetSpec.locale}"
        val cached = translators[key]?.takeUnless { it.isDestroyed }
        if (cached != null) return runTranslation(cached, key, text, reply)

        val translationContext = TranslationContext.Builder(
            capability.sourceSpec, capability.targetSpec,
        ).build()
        manager.createOnDeviceTranslator(translationContext, worker) { translator ->
            if (translator == null) {
                reply.error("unsupported", "The service refused the pair", null)
            } else {
                translators[key] = translator
                runTranslation(translator, key, text, reply)
            }
        }
    }

    @RequiresApi(31)
    private fun runTranslation(
        translator: Translator,
        key: String,
        text: String,
        reply: MainThreadResult,
    ) {
        val request = TranslationRequest.Builder()
            .setTranslationRequestValues(listOf(TranslationRequestValue.forText(text)))
            .build()
        try {
            translator.translate(request, CancellationSignal(), worker) { response ->
                if (response.translationStatus != TranslationResponse.TRANSLATION_STATUS_SUCCESS) {
                    // Drop the translator in case it has gone bad; the next call makes a new one.
                    translators.remove(key)?.destroy()
                    return@translate reply.error(
                        "failed", "Translation status ${response.translationStatus}", null,
                    )
                }
                val values = response.translationResponseValues
                val out = (0 until values.size())
                    .mapNotNull { values.valueAt(it).text?.toString() }
                    .joinToString("")
                reply.success(out)
            }
        } catch (t: Throwable) {
            translators.remove(key)?.destroy()
            reply.error("failed", t.toString(), null)
        }
    }

    // ---- Language detection ---------------------------------------------------------------

    @RequiresApi(29)
    private fun detectLanguage(text: String): List<Map<String, Any>> {
        val classifier = context.getSystemService(TextClassificationManager::class.java)
            ?.textClassifier ?: return emptyList()
        val detected = classifier.detectLanguage(TextLanguage.Request.Builder(text).build())
        return (0 until detected.localeHypothesisCount).map {
            val locale = detected.getLocale(it)
            mapOf(
                "code" to locale.language,
                "confidence" to detected.getConfidenceScore(locale).toDouble(),
            )
        }
    }

    // ---- Settings -------------------------------------------------------------------------

    private fun openSettings(): Boolean {
        if (Build.VERSION.SDK_INT < 31) return false
        val pending = translationManager?.onDeviceTranslationSettingsActivityIntent ?: return false
        return try {
            // From Android 14 the sender must allow the activity start explicitly; we're in the
            // foreground when the user taps the button.
            val options = when {
                Build.VERSION.SDK_INT >= 36 -> ActivityOptions.makeBasic()
                    .setPendingIntentBackgroundActivityStartMode(
                        ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOW_IF_VISIBLE,
                    ).toBundle()
                Build.VERSION.SDK_INT >= 34 -> ActivityOptions.makeBasic()
                    .setPendingIntentBackgroundActivityStartMode(
                        @Suppress("DEPRECATION")
                        ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED,
                    ).toBundle()
                else -> null
            }
            pending.send(context, 0, null, null, null, null, options)
            true
        } catch (t: Throwable) {
            false
        }
    }

    /** Hands [text] to the phone's translator app; the result shows there, not in s-comm. */
    private fun openInTranslatorApp(text: String): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        return try {
            context.startActivity(
                Intent(Intent.ACTION_TRANSLATE)
                    .putExtra(Intent.EXTRA_TEXT, text)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    // ---- Helpers --------------------------------------------------------------------------

    /** Posts results to the main thread, as Flutter requires, and answers only once. */
    private class MainThreadResult(
        private val result: MethodChannel.Result,
        private val main: Handler,
    ) {
        private var answered = false

        private fun post(block: () -> Unit) {
            main.post {
                if (!answered) {
                    answered = true
                    block()
                }
            }
        }

        fun success(value: Any?) = post { result.success(value) }
        fun error(code: String, message: String?, details: Any?) =
            post { result.error(code, message, details) }
        fun notImplemented() = post { result.notImplemented() }

        fun guard(block: () -> Any?) {
            try {
                success(block())
            } catch (t: Throwable) {
                error("failed", t.toString(), null)
            }
        }
    }

    companion object {
        const val CHANNEL = "top.ws42.scomm/translate"
    }
}
