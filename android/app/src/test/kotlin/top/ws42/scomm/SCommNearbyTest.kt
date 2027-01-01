// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

package top.ws42.scomm

import android.Manifest
import android.app.AlarmManager
import android.app.Application
import android.app.NotificationManager
import android.bluetooth.BluetoothAdapter
import android.content.Context
import android.content.Intent
import android.os.BatteryManager
import android.os.Looper
import com.muninn.core.Nacl
import com.muninn.core.OutboxEntry
import com.muninn.core.P
import com.muninn.core.StoredMessage
import com.muninn.core.dmConv
import com.muninn.core.hex
import java.io.File
import javax.crypto.spec.SecretKeySpec
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [31, 34], application = Application::class)
class SCommNearbyTest {
    private val app: Application = RuntimeEnvironment.getApplication()
    private val key = SecretKeySpec(ByteArray(32) { it.toByte() }, "AES")
    private val alarms = app.getSystemService(AlarmManager::class.java)
    private val notifications = app.getSystemService(NotificationManager::class.java)

    @Before fun setUp() {
        SCommNearby.databaseKeyOf = { key }
        shadowOf(app).grantPermissions(
            Manifest.permission.BLUETOOTH_CONNECT,
            Manifest.permission.BLUETOOTH_SCAN,
            Manifest.permission.BLUETOOTH_ADVERTISE,
        )
        @Suppress("DEPRECATION")
        shadowOf(BluetoothAdapter.getDefaultAdapter()).setEnabled(true)
        battery(80)
    }

    @After fun tearDown() = SCommNearbyService.stop(app)

    private fun battery(percent: Int, plugged: Int = 0) = app.sendStickyBroadcast(
        Intent(Intent.ACTION_BATTERY_CHANGED)
            .putExtra(BatteryManager.EXTRA_LEVEL, percent)
            .putExtra(BatteryManager.EXTRA_SCALE, 100)
            .putExtra(BatteryManager.EXTRA_PLUGGED, plugged)
    )

    // ------------------------------------------------------------------ storage

    private val friend = "02:00:00:00:00:01"
    private val other = "02:00:00:00:00:02"

    @Test fun keepsChatsAndEncryptsThem() {
        val id = Nacl.randomBytes(16)
        val secret = Nacl.newSecretKey()
        SCommNearbyStorage(app, key).run {
            createIdentity(secret, "")
            upsertPeer(friend, ByteArray(32) { 7 }, "", 0)
            assertTrue(saveMessage(
                StoredMessage(id, dmConv(friend), "me", 100, "text", "meet at the plaintext", meta = mapOf("dev" to "x")),
                listOf(friend),
            ))
            outboxAdd(OutboxEntry(ByteArray(16) { 1 }, friend, "plaintext too".toByteArray(), 100, id, 0))
            setReaction(id, friend, "👍", true)
            markDelivered(id, friend)
            close()
        }
        val files = app.getDatabasePath(SCommNearbyStorage.FILE).parentFile!!.listFiles()!!
        assertTrue(files.isNotEmpty())
        for (file in files) {
            val bytes = String(file.readBytes(), Charsets.ISO_8859_1)
            assertFalse(file.name, "plaintext" in bytes)
            assertFalse(file.name, String(secret, Charsets.ISO_8859_1) in bytes)
        }
        SCommNearbyStorage(app, key).run {
            assertArrayEquals(secret, getIdentity()!!.privkey)
            val message = loadHistory(dmConv(friend), 10).single()
            assertEquals("meet at the plaintext", message.text)
            assertEquals("delivered", message.state)
            assertEquals(mapOf("dev" to "x"), message.meta)
            assertEquals(mapOf("👍" to listOf(friend)), message.reactions)
            assertEquals("plaintext too", String(outboxLoad().single().body))
            assertEquals(message.idHex, lastMessages()[dmConv(friend)]!!.idHex)
            assertTrue(editMessage(id, "me", "edited"))
            assertEquals("edited", getMessage(id)!!.text)
            assertTrue(deleteMessage(id, "me"))
            assertEquals("", getMessage(id)!!.text)
            close()
        }
    }

    @Test fun movesAChatToANewPhoneAndBack() {
        SCommNearbyStorage(app, key).run {
            upsertPeer(friend, ByteArray(32) { 1 }, "", 0)
            upsertPeer(other, ByteArray(32) { 2 }, "", 0)
            val id = Nacl.randomBytes(16)
            saveMessage(StoredMessage(id, dmConv(friend), friend, 100, "text", "hi"))
            outboxAdd(OutboxEntry(ByteArray(16) { 1 }, friend, "waits".toByteArray(), 100, null, 0))
            assertEquals("waits", String(migratePeer(friend, other).single().body))
            assertEquals(emptyList<Any>(), outboxLoad())
            assertEquals(other, loadHistory(dmConv(other), 10).single().sender)
            assertEquals(mapOf(dmConv(other) to 1), unreadCounts())
            assertEquals(other, loadPeers().first { it.nodeId == friend }.replacedBy)
            setPeerKey(friend, ByteArray(32) { 3 })
            val peer = loadPeers().first { it.nodeId == friend }
            assertNull(peer.replacedBy)
            assertEquals(3, peer.pubkey[0].toInt())
            assertEquals(listOf(id.hex() to other), markReadLocal(dmConv(other)).map { it.first.hex() to it.second })
            deleteConversation(dmConv(other))
            assertEquals(emptyList<Any>(), loadHistory(dmConv(other), 10))
            assertTrue(claimSeen(id)); assertFalse(claimSeen(id))
            relayPut(id, friend, byteArrayOf(1)); relayExpire(P.now(), 10)
            assertEquals(1, relayTake(friend).size)
            close()
        }
    }

    // ------------------------------------------------------------------ service

    private fun start(minutes: Long): ServiceController<SCommNearbyService> {
        SCommNearbyService.start(app, System.currentTimeMillis() + minutes * 60_000)
        assertNotNull(shadowOf(app).nextStartedService)
        return Robolectric.buildService(SCommNearbyService::class.java).create().startCommand(0, 1)
    }

    private fun isStopped(service: ServiceController<SCommNearbyService>) =
        shadowOf(service.get()).isStoppedBySelf

    @Test fun runsUntilTheAlarm() {
        val service = start(60)
        assertFalse(isStopped(service))
        val shown = shadowOf(service.get()).lastForegroundNotification
        assertEquals("Nearby is on", shadowOf(shown).contentTitle)
        assertEquals("Turn off", shown.actions.single().title)
        assertEquals(SCommNearbyService.until, shown.`when`)
        val alarm = shadowOf(alarms).scheduledAlarms.single()
        assertEquals(SCommNearbyService.until, alarm.triggerAtMs)

        // Too early, as from before it was made longer: goes on.
        SCommNearbyReceiver().onReceive(app, Intent(SCommNearbyService.ACTION_TIME_UP))
        assertFalse(isStopped(service))

        SCommNearby.prefs(app).edit().putLong("until", System.currentTimeMillis() - 1).commit()
        SCommNearbyReceiver().onReceive(app, Intent(SCommNearbyService.ACTION_TIME_UP))
        assertTrue(isStopped(service))
        assertEquals(0, SCommNearbyService.until)
        assertTrue(shadowOf(alarms).scheduledAlarms.isEmpty())
        service.destroy()
    }

    @Test fun turnsOffFromItsNotification() {
        val service = start(60)
        SCommNearbyReceiver().onReceive(app, Intent(SCommNearbyService.ACTION_OFF))
        assertTrue(isStopped(service))
        assertFalse(SCommNearby.prefs(app).contains("until"))
        service.destroy()
    }

    @Test fun turnsOffAtALowBatteryUnlessCharging() {
        val service = start(60)
        battery(10, plugged = BatteryManager.BATTERY_PLUGGED_USB)
        shadowOf(Looper.getMainLooper()).idle()
        assertFalse(isStopped(service))
        battery(16)
        shadowOf(Looper.getMainLooper()).idle()
        assertFalse(isStopped(service))
        battery(15)
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue(isStopped(service))
        assertTrue(shadowOf(notifications).allNotifications.any { shadowOf(it).contentTitle == "Nearby turned off" })
        service.destroy()
    }

    @Test fun endsAtOnceIfItWasTurnedOffBeforeItStarted() {
        SCommNearbyService.start(app, System.currentTimeMillis() + 60_000)
        SCommNearbyService.stop(app)
        val service = Robolectric.buildService(SCommNearbyService::class.java).create().startCommand(0, 1)
        // Android ends the app if a service like this never shows its notification.
        assertTrue(shadowOf(service.get()).lastForegroundNotificationId != 0)
        assertTrue(isStopped(service))
        service.destroy()
    }

    @Test fun goesOnIfAndroidStartsItAgainButNotPastItsTime() {
        val prefs = app.getSharedPreferences("scomm_nearby", Context.MODE_PRIVATE)
        val until = System.currentTimeMillis() + 60_000
        prefs.edit().putLong("until", until).commit()
        val again = Robolectric.buildService(SCommNearbyService::class.java).create()
        again.get().onStartCommand(null, 0, 1)
        assertFalse(isStopped(again))
        assertEquals(until, SCommNearbyService.until)
        SCommNearbyService.stop(app)
        again.destroy()

        prefs.edit().putLong("until", System.currentTimeMillis() - 1).commit()
        val late = Robolectric.buildService(SCommNearbyService::class.java).create()
        late.get().onStartCommand(null, 0, 2)
        assertTrue(isStopped(late))
        late.destroy()
    }

    @Test fun nothingOfItRunsWhileItIsOff() {
        assertEquals(0, SCommNearbyService.until)
        assertNull(shadowOf(app).nextStartedService)
        assertTrue(shadowOf(alarms).scheduledAlarms.isEmpty())
        assertFalse(File(app.applicationInfo.dataDir, "databases/${SCommNearbyStorage.FILE}").exists())
    }
}
