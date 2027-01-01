// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

package top.ws42.scomm

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import androidx.annotation.RequiresApi
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.muninn.core.MeshListener
import com.muninn.core.Node
import com.muninn.core.P
import com.muninn.core.StoredMessage
import com.muninn.core.dmConv
import com.muninn.core.hex
import com.muninn.core.unhex
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

// Chat over Bluetooth (lib/s_comm/nearby/), with Muninn's mesh (../muninn).
//
// The radio only runs in SCommNearbyService, from when it's switched on until
// the time it was switched on for. Otherwise the mesh is only opened to read
// and write chats, which uses no Bluetooth, and only when Dart asks for it.
object SCommNearby {
    private const val CHANNEL = "top.ws42.scomm/nearby"
    private const val TAG = "SCommNearby"
    private const val KEY_ALIAS = "scomm_nearby"
    private const val FRIENDS = "scomm_friends"
    private const val FIND_SECONDS = 300
    private const val REQUEST_PERMISSIONS = 0x5c0b
    private const val RELAY_REDIAL_SECONDS = 3600L

    // Everything that touches the mesh or its database, off the main thread.
    private val work = Executors.newSingleThreadExecutor { Thread(it, "nearby").apply { isDaemon = true } }
    private val main = Handler(Looper.getMainLooper())

    private var storage: SCommNearbyStorage? = null
    @Volatile private var node: Node? = null
    @Volatile private var radio: SCommNearbyRadio? = null
    @Volatile private var radioOn = false
    /** The tests have no Keystore. */
    var databaseKeyOf: (Context) -> SecretKey = ::databaseKey
    private var permissionResult: MethodChannel.Result? = null

    fun prefs(context: Context) = context.getSharedPreferences("scomm_nearby", Context.MODE_PRIVATE)

    private fun permissions() = arrayOf(
        Manifest.permission.BLUETOOTH_CONNECT,
        Manifest.permission.BLUETOOTH_SCAN,
        Manifest.permission.BLUETOOTH_ADVERTISE,
    )

    private fun adapter(context: Context) =
        context.getSystemService(BluetoothManager::class.java)?.adapter

    private fun isSupported(context: Context) = Build.VERSION.SDK_INT >= 31 && adapter(context) != null

    fun isPermitted(context: Context) = Build.VERSION.SDK_INT >= 31 && permissions().all {
        ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
    }

    /** Stops the radio at this percentage. */
    fun lowBattery(context: Context) = prefs(context).getInt("low_battery", 15)

    // -------------------------------------------------------------------- Dart

    fun register(engine: FlutterEngine, context: Context) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (Build.VERSION.SDK_INT < 31 || !isSupported(context)) {
                if (call.method == "supported") result.success(false)
                else result.error("unsupported", "Nearby needs Android 12 and Bluetooth", null)
                return@setMethodCallHandler
            }
            try {
                onCall(context, call, result)
            } catch (e: Exception) {
                Log.w(TAG, "${call.method} failed", e)
                result.error("failed", e.message, null)
            }
        }
    }

    @RequiresApi(31)
    private fun onCall(context: Context, call: MethodCall, result: MethodChannel.Result) {
        fun later(what: () -> Any?) = work.execute {
            val answer = runCatching(what)
            main.post {
                answer.fold(
                    { result.success(if (it == Unit) null else it) },
                    { Log.w(TAG, "${call.method} failed", it); result.error("failed", it.message, null) },
                )
            }
        }
        fun peer() = call.argument<String>("peer")!!
        fun conv() = dmConv(peer())
        when (call.method) {
            "supported" -> result.success(true)
            "askPermission" -> askPermission(context, result)
            "state" -> {
                val on = SCommNearbyService.until
                later { state(context, on) }
            }
            "start" -> {
                val until = call.argument<Number>("until")!!.toLong()
                val problem = whyNot(context)
                if (problem != null) return result.error(problem, null, null)
                SCommNearbyService.start(context, until)
                result.success(null)
            }
            "stop" -> {
                SCommNearbyService.stop(context)
                result.success(null)
            }
            "lowBattery" -> {
                prefs(context).edit().putInt("low_battery", call.argument<Int>("percent")!!).apply()
                result.success(null)
            }
            "look" -> {
                // The system asks whether others may see this phone meanwhile.
                if (call.argument<Boolean>("visible") == true) context.startActivity(
                    Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
                        .putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, FIND_SECONDS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                later { open(context).findPeople(FIND_SECONDS.toDouble()) }
            }
            "stopLooking" -> later { open(context).stopFinding() }
            "turnOnBluetooth" -> {
                context.startActivity(
                    Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
                result.success(null)
            }
            "setFriends" -> {
                val friends = call.argument<List<Map<String, Any?>>>("friends")!!
                later { setFriends(open(context), friends) }
            }
            "history" -> {
                val limit = call.argument<Int>("limit")!!
                later { open(context).let { n -> n.storage.loadHistory(conv(), limit).map { toMap(it, n.nodeId) } } }
            }
            "send" -> {
                val text = call.argument<String>("text")!!
                val replyTo = call.argument<String>("reply_to")
                later { open(context).mesh.sendText(conv(), text, replyTo?.unhex()).hex() }
            }
            "react" -> {
                val id = call.argument<String>("id")!!.unhex()
                val emoji = call.argument<String>("emoji")!!
                val remove = call.argument<Boolean>("remove") == true
                later { open(context).mesh.react(conv(), id, emoji, remove) }
            }
            "markRead" -> {
                val tell = call.argument<Boolean>("receipts") == true
                later { open(context).mesh.run { setPrivacy("receipts", tell); markRead(conv()) } }
            }
            "deleteChat" -> later { open(context).mesh.deleteConversation(conv()) }
            "wipe" -> {
                SCommNearbyService.stop(context)
                later { wipe(context) }
            }
            else -> result.notImplemented()
        }
    }

    private fun askPermission(context: Context, result: MethodChannel.Result) {
        val activity = MainActivity.current
        if (isPermitted(context) || activity == null) return result.success(isPermitted(context))
        permissionResult?.success(false)
        permissionResult = result
        ActivityCompat.requestPermissions(activity, permissions(), REQUEST_PERMISSIONS)
    }

    fun onPermissions(context: Context, requestCode: Int) {
        if (requestCode != REQUEST_PERMISSIONS) return
        permissionResult?.success(isPermitted(context))
        permissionResult = null
    }

    /** What keeps the radio from being switched on, or null. */
    private fun whyNot(context: Context): String? = when {
        !isPermitted(context) -> "permission"
        adapter(context)?.isEnabled != true -> "bluetooth_off"
        isBatteryLow(context, null) -> "low_battery"
        else -> null
    }

    fun isBatteryLow(context: Context, changed: Intent?): Boolean {
        val battery = changed
            ?: context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)) ?: return false
        val level = battery.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
        val scale = battery.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
        if (level < 0 || scale <= 0 || battery.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0) return false
        return level * 100 / scale <= lowBattery(context)
    }

    @RequiresApi(31)
    private fun state(context: Context, until: Long): Map<String, Any?> {
        val n = open(context)
        val unread = n.storage.unreadCounts()
        val last = n.storage.lastMessages()
        return mapOf(
            "permitted" to isPermitted(context),
            "bluetooth" to (adapter(context)?.isEnabled == true),
            "until" to until.takeIf { it > 0 },
            "looking" to if (until > 0) n.findLeft() else 0,
            "low_battery" to lowBattery(context),
            "id" to n.nodeId,
            "key" to Base64.encodeToString(n.mesh.pubkey, Base64.NO_WRAP),
            "addr" to n.mesh.ownAddr,
            "peers" to n.mesh.friends.orEmpty().associateWith { id ->
                val conv = dmConv(id)
                mapOf(
                    "state" to if (until > 0) n.presence(id).state else "offline",
                    "unread" to (unread[conv] ?: 0),
                    "waiting" to n.mesh.pendingCount(id),
                    "last" to last[conv]?.let { toMap(it, n.nodeId) },
                )
            },
        )
    }

    private fun toMap(m: StoredMessage, self: String): Map<String, Any?> = mapOf(
        "id" to m.idHex,
        "mine" to (m.sender == self),
        "ts" to m.ts * 1000,
        "system" to (m.kind == "system"),
        "text" to m.text,
        "reply_to" to m.replyTo?.hex(),
        "edited" to m.edited,
        "deleted" to m.deleted,
        "state" to m.state,
        "read" to m.readLocal,
        "reactions" to m.reactions.mapValues { (_, who) -> mapOf("count" to who.size, "mine" to (self in who)) },
    )

    // -------------------------------------------------------------------- mesh

    /** The mesh, opened if needed. Its radio is off until [radioOn]. Only in [work]. */
    @RequiresApi(31)
    private fun open(context: Context): Node {
        node?.let { return it }
        val store = storage ?: SCommNearbyStorage(context, databaseKeyOf(context)).also { storage = it }
        val transport = SCommNearbyRadio(context)
        // No name: it would be passed on to strangers' phones.
        return Node(transport, store, "") { Log.d(TAG, it) }.also {
            it.setAutoFind(false)
            it.setReconnectMode("saver")
            it.mayRedial = { id, lastOk ->
                id in it.mesh.friends.orEmpty() || P.now() - lastOk < RELAY_REDIAL_SECONDS
            }
            it.mesh.autoDownloadMax = 0
            // Never null, which would let anybody write.
            it.mesh.setFriends(store.getSetting(FRIENDS)?.split(' ')?.filter(String::isNotEmpty)?.toSet() ?: emptySet())
            it.mesh.addListener(object : MeshListener {
                override fun onMessage(m: StoredMessage) = onMessage(context, m, it.nodeId)
                override fun onUpdate(msgId: ByteArray) = changed()
                override fun onPeers() = changed()
            })
            radio = transport
            node = it
        }
    }

    /** The friends whose keys came through Matrix, each with the IDs that they had before. */
    private fun setFriends(n: Node, friends: List<Map<String, Any?>>) {
        for (friend in friends) {
            val id = friend["id"] as String
            n.mesh.pinFriend(id, Base64.decode(friend["key"] as String, Base64.NO_WRAP))
            for (old in friend["was"] as? List<*> ?: emptyList<Any>()) n.mesh.moveFriend(old as String, id)
            (friend["addr"] as? String)?.let { n.storage.addTransportHint(id, it) }
        }
        val ids = friends.map { it["id"] as String }.toSet()
        n.mesh.setFriends(ids)
        n.storage.setSetting(FRIENDS, ids.joinToString(" "))
    }

    @RequiresApi(31)
    fun radioOn(context: Context, onFailure: () -> Unit) = work.execute {
        if (radioOn) return@execute
        try {
            open(context).start()
            radioOn = true
            changed()
        } catch (e: Exception) {
            Log.e(TAG, "Unable to start", e)
            main.post(onFailure)
        }
    }

    // A stopped mesh can't be started again: the next use opens a new one.
    fun radioOff() = work.execute {
        if (!radioOn) return@execute
        radioOn = false
        node?.stop()
        node = null
        radio = null
        changed()
    }

    fun onBluetoothOn() = work.execute {
        radio?.restartListener()
        node?.poke()
    }

    /** How many friends are connected, or reachable through others, right now. */
    fun friendsInReach(): Int {
        val mesh = node?.mesh ?: return 0
        return mesh.friends.orEmpty().count { mesh.reachable(it) }
    }

    private val tellChanged = Runnable {
        SCommNearbyService.update()
        MainActivity.engine?.let {
            MethodChannel(it.dartExecutor.binaryMessenger, CHANNEL).invokeMethod("changed", null)
        }
    }

    /** Has Dart read the state again, once for changes that come together. */
    fun changed() {
        main.removeCallbacks(tellChanged)
        main.postDelayed(tellChanged, 200)
    }

    private fun onMessage(context: Context, m: StoredMessage, self: String) {
        changed()
        if (m.sender == self || m.kind != "text") return
        // Long enough for Dart to show a notification.
        context.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "scomm:nearby")
            .acquire(10_000)
        main.post {
            val engine = MainActivity.provideRunningEngine(context)
            // Dart looks up everything unread from them, as the channel only
            // keeps the latest call for it while it starts.
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).invokeMethod("message", m.sender)
        }
    }

    private fun wipe(context: Context) {
        node?.stop()
        node = null
        radio = null
        radioOn = false
        storage?.close()
        storage = null
        context.deleteDatabase(SCommNearbyStorage.FILE)
        prefs(context).edit().remove("key").apply()
        KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry(KEY_ALIAS)
    }

    // A key in the Keystore can't leave the phone, but is slow. So it only
    // protects the key that the database uses.
    private fun databaseKey(context: Context): SecretKey {
        val keystore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val stored = prefs(context).getString("key", null)?.let { Base64.decode(it, Base64.NO_WRAP) }
        val keeper = keystore.getKey(KEY_ALIAS, null) as SecretKey?
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        if (stored != null && keeper != null) {
            cipher.init(Cipher.DECRYPT_MODE, keeper, GCMParameterSpec(128, stored, 0, 12))
            return SecretKeySpec(cipher.doFinal(stored, 12, stored.size - 12), "AES")
        }
        // Nothing can read an older database any more.
        context.deleteDatabase(SCommNearbyStorage.FILE)
        val fresh = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        cipher.init(Cipher.ENCRYPT_MODE, KeyGenerator.getInstance("AES", "AndroidKeyStore").apply {
            init(
                KeyGenParameterSpec.Builder(
                    KEY_ALIAS,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build()
            )
        }.generateKey())
        val sealed = cipher.iv + cipher.doFinal(fresh.encoded)
        prefs(context).edit().putString("key", Base64.encodeToString(sealed, Base64.NO_WRAP)).commit()
        return fresh
    }
}

// Keeps the radio on while the app is closed, with a notification that says
// so. Ends by itself: at the time it was switched on for, or at a low battery.
class SCommNearbyService : Service() {
    private val timeUp = Runnable { stop(this) }
    private val main = Handler(Looper.getMainLooper())

    private val system = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                BluetoothAdapter.ACTION_STATE_CHANGED -> {
                    val state = intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, -1)
                    if (state == BluetoothAdapter.STATE_ON) SCommNearby.onBluetoothOn()
                    SCommNearby.changed()
                }
                Intent.ACTION_BATTERY_CHANGED -> if (SCommNearby.isBatteryLow(context, intent)) {
                    tellBatteryLow()
                    stop(context)
                }
            }
        }
    }
    private var listening = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Android starts it again if it had to end the app meanwhile.
        if (intent == null) until = SCommNearby.prefs(this).getLong("until", 0)
        if (Build.VERSION.SDK_INT < 31) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            // Even if it is to end at once: Android insists.
            startForeground(NOTIFICATION, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } catch (e: Exception) {
            Log.w("SCommNearby", "Android doesn't let Nearby run", e)
            stop(this)
            stopSelf()
            return START_NOT_STICKY
        }
        instance = this
        val left = until - System.currentTimeMillis()
        if (left <= 0) {
            stop(this)
            return START_NOT_STICKY
        }
        main.removeCallbacks(timeUp)
        main.postDelayed(timeUp, left)
        setAlarm(this, until)
        if (!listening) {
            listening = true
            ContextCompat.registerReceiver(this, system, IntentFilter().apply {
                addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
                addAction(Intent.ACTION_BATTERY_CHANGED)
            }, ContextCompat.RECEIVER_EXPORTED) // Bluetooth isn't part of the system to Android.
        }
        SCommNearby.radioOn(applicationContext) { stop(this) }
        return START_STICKY
    }

    override fun onDestroy() {
        instance = null
        main.removeCallbacks(timeUp)
        if (listening) unregisterReceiver(system)
        listening = false
        SCommNearby.radioOff()
        super.onDestroy()
    }

    private fun notification() = NotificationCompat.Builder(this, channel(this))
        .setSmallIcon(R.drawable.notifications_icon)
        .setContentTitle("Nearby is on")
        .setContentText(
            when (val friends = SCommNearby.friendsInReach()) {
                0 -> "No friends in range"
                1 -> "1 friend in range"
                else -> "$friends friends in range"
            }
        )
        .setWhen(until)
        .setShowWhen(true)
        .setUsesChronometer(true)
        .setChronometerCountDown(true)
        .setOngoing(true)
        .setOnlyAlertOnce(true)
        .setCategory(NotificationCompat.CATEGORY_SERVICE)
        .setContentIntent(openApp(this))
        .addAction(0, "Turn off", offIntent(this, ACTION_OFF))
        .build()

    private fun tellBatteryLow() {
        getSystemService(NotificationManager::class.java).notify(
            NOTIFICATION + 1,
            NotificationCompat.Builder(this, channel(this))
                .setSmallIcon(R.drawable.notifications_icon)
                .setContentTitle("Nearby turned off")
                .setContentText("The battery is at ${SCommNearby.lowBattery(this)}% or less")
                .setContentIntent(openApp(this))
                .setAutoCancel(true)
                .build(),
        )
    }

    companion object {
        private const val NOTIFICATION = 0x5c0a
        const val ACTION_OFF = "top.ws42.scomm.NEARBY_OFF"
        const val ACTION_TIME_UP = "top.ws42.scomm.NEARBY_TIME_UP"

        @SuppressLint("StaticFieldLeak") // Null once it's destroyed.
        private var instance: SCommNearbyService? = null

        /** When the radio goes off, or 0 while it's off. */
        @Volatile var until = 0L
            private set

        fun start(context: Context, at: Long) {
            until = at
            // commit, as Android may end the app any time.
            SCommNearby.prefs(context).edit().putLong("until", at).commit()
            try {
                ContextCompat.startForegroundService(context, Intent(context, SCommNearbyService::class.java))
            } catch (e: Exception) {
                stop(context)
                throw e
            }
            SCommNearby.changed()
        }

        fun stop(context: Context) {
            until = 0
            SCommNearby.prefs(context).edit().remove("until").commit()
            setAlarm(context, null)
            // Not running yet: it ends itself when it sees the time is up.
            instance?.run {
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
            SCommNearby.changed()
        }

        fun update() {
            val service = instance ?: return
            if (until == 0L) return
            service.getSystemService(NotificationManager::class.java).notify(NOTIFICATION, service.notification())
        }

        private fun channel(context: Context): String {
            context.getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("scomm_nearby", "Nearby is on", NotificationManager.IMPORTANCE_LOW)
            )
            return "scomm_nearby"
        }

        private fun openApp(context: Context) = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        private fun offIntent(context: Context, action: String) = PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, SCommNearbyReceiver::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        // The timer in the service stands still while the phone sleeps.
        private fun setAlarm(context: Context, at: Long?) {
            val alarms = context.getSystemService(AlarmManager::class.java)
            val intent = offIntent(context, ACTION_TIME_UP)
            if (at == null) {
                alarms.cancel(intent)
            } else if (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
            } else {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
            }
        }
    }
}

class SCommNearbyReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        when (intent.action) {
            SCommNearbyService.ACTION_OFF -> SCommNearbyService.stop(app)
            SCommNearbyService.ACTION_TIME_UP -> {
                // An alarm from before it was switched on for longer.
                val until = SCommNearby.prefs(app).getLong("until", 0)
                if (until <= System.currentTimeMillis()) SCommNearbyService.stop(app)
            }
        }
    }
}
