package com.muninn.core

import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** What s-comm changed: friends whose keys come through Matrix, and fewer tries while alone. */
class FriendsTest {
    /** Who is where: the radio address of each phone that is on, and who is out of whose range. */
    private class Air {
        val ports = ConcurrentHashMap<String, Int>()
        val apart = ConcurrentHashMap.newKeySet<Set<String>>()
        val open = ConcurrentHashMap<Set<String>, MutableList<Socket>>()

        fun separate(a: String, b: String) {
            apart.add(setOf(a, b))
            open.remove(setOf(a, b))?.forEach { runCatching { it.close() } }
        }
        fun rejoin(a: String, b: String) { apart.remove(setOf(a, b)) }
    }

    private class Radio(val air: Air, val addr: String) : Transport {
        private val server = ServerSocket(0, 50, InetAddress.getLoopbackAddress())
        val dials = AtomicInteger()
        val scans = AtomicInteger()

        class SockConn(val s: Socket) : Conn {
            override val input = s.getInputStream()
            override val output = s.getOutputStream()
            override fun close() = s.close()
        }

        override fun localAddr() = addr
        override fun start(onIncoming: (Conn, String) -> Unit) {
            air.ports[addr] = server.localPort
            Thread {
                while (true) {
                    val s = try { server.accept() } catch (_: IOException) { break }
                    val from = ByteArray(17).also { java.io.DataInputStream(s.getInputStream()).readFully(it) }
                    onIncoming(SockConn(s), String(from))
                }
            }.apply { isDaemon = true; start() }
        }
        override fun stop() { air.ports.remove(addr, server.localPort); server.close() }
        override fun connect(addr: String): Conn {
            dials.incrementAndGet()
            val pair = setOf(this.addr, addr)
            val port = air.ports[addr]
            if (port == null || pair in air.apart) throw IOException("not in range")
            val s = Socket(InetAddress.getLoopbackAddress(), port)
            s.getOutputStream().write(this.addr.toByteArray())
            air.open.getOrPut(pair) { java.util.Collections.synchronizedList(ArrayList()) }.add(s)
            return SockConn(s)
        }
        override fun scan(durationMs: Long): List<ScanResult> { scans.incrementAndGet(); return emptyList() }
    }

    private val air = Air()
    private val nodes = ArrayList<Node>()

    private fun phone(addr: String, storage: Storage = MemStorage(File(System.getProperty("java.io.tmpdir"), "muninn-test"))): Node =
        Node(Radio(air, addr), storage).also {
            nodes.add(it)
            it.setAutoFind(false)
            it.mesh.setFriends(emptySet())
        }

    @AfterTest fun off() = nodes.forEach { it.stop() }

    private fun until(what: String, seconds: Int = 20, ok: () -> Boolean) {
        val end = System.nanoTime() + seconds * 1_000_000_000L
        while (!ok()) {
            if (System.nanoTime() > end) throw AssertionError("still waiting: $what")
            Thread.sleep(20)
        }
    }

    private fun befriend(a: Node, b: Node) {
        a.mesh.pinFriend(b.nodeId, b.mesh.pubkey)
        b.mesh.pinFriend(a.nodeId, a.mesh.pubkey)
    }
    private fun Node.knows(addr: String, other: Node) { storage.addTransportHint(other.nodeId, addr) }
    private fun Node.texts(from: Node) = storage.loadHistory(dmConv(from.nodeId)).filter { it.kind == "text" }.map { it.text }
    private val Node.radio get() = transport as Radio
    private fun Node.linkedTo(other: Node) = other.nodeId in mesh.connected()

    @Test fun `messages written while off arrive once, also after walking away and back`() {
        val a = phone(A); val b = phone(B)
        befriend(a, b)
        a.mesh.sendText(dmConv(b.nodeId), "before the flight")
        a.knows(B, b)
        a.start(); b.start()
        until("first") { b.texts(a) == listOf("before the flight") }

        air.separate(A, B)
        until("apart") { !a.linkedTo(b) && !b.linkedTo(a) }
        val id = a.mesh.sendText(dmConv(b.nodeId), "one")
        b.mesh.sendText(dmConv(a.nodeId), "two")
        air.rejoin(A, B)
        a.poke(); b.poke()
        until("back") { b.texts(a).size == 3 && a.texts(b).size == 3 }
        until("delivered") { a.storage.getMessage(id)!!.state == "delivered" }
        b.mesh.markRead(dmConv(a.nodeId))
        until("read") { a.storage.getMessage(id)!!.state == "read" }
        assertEquals(listOf("before the flight", "one"), b.texts(a).filter { it != "two" })
        assertEquals(1, a.texts(b).count { it == "two" })
    }

    @Test fun `a friend is reached through a stranger's phone, who can't write to us`() {
        val a = phone(A); val b = phone(B); val c = phone(C)
        befriend(a, b)
        air.separate(A, B)
        a.start(); b.start(); c.start()
        assertNotNull(a.connectTo(C)); assertNotNull(b.connectTo(C))
        until("route") { a.mesh.hops(b.nodeId) == 2 && b.mesh.hops(a.nodeId) == 2 }
        a.mesh.sendText(dmConv(b.nodeId), "over there")
        c.mesh.sendText(dmConv(a.nodeId), "hi from a stranger")
        until("relayed") { b.texts(a) == listOf("over there") }
        Thread.sleep(500)
        assertEquals(emptyList(), a.texts(c))
        // Once Matrix brings their key, what they sent comes too.
        a.mesh.pinFriend(c.nodeId, c.mesh.pubkey)
        until("no longer a stranger") { a.texts(c) == listOf("hi from a stranger") }
    }

    @Test fun `a copied Bluetooth address can't take over a chat`() {
        val a = phone(A); val b = phone(B)
        befriend(a, b)
        a.knows(B, b)
        a.start(); b.start()
        until("linked") { a.linkedTo(b) }
        b.stop()
        until("gone") { !a.linkedTo(b) }
        val secret = a.mesh.sendText(dmConv(b.nodeId), "for b only")
        val thief = phone(B)
        thief.start()
        a.poke()
        until("linked to the thief") { a.linkedTo(thief) }
        Thread.sleep(500)
        assertNull(a.mesh.peers[b.nodeId]!!.replacedBy)
        assertEquals(dmConv(b.nodeId), a.storage.getMessage(secret)!!.conv)
        assertEquals(emptyList(), thief.texts(a))
        assertEquals(1, a.mesh.pendingCount(b.nodeId))
    }

    @Test fun `a new phone that Matrix confirms gets the chat and what waited`() {
        val a = phone(A); val b = phone(B); val new = phone(C)
        befriend(a, b); befriend(a, new)
        a.mesh.sendText(dmConv(b.nodeId), "still coming")
        a.mesh.moveFriend(b.nodeId, new.nodeId)
        assertEquals(listOf("still coming"), a.texts(new))
        a.knows(C, new)
        a.start(); new.start()
        until("arrived") { new.texts(a) == listOf("still coming") }
        // And back to the old one.
        a.mesh.pinFriend(b.nodeId, b.mesh.pubkey)
        a.mesh.moveFriend(new.nodeId, b.nodeId)
        assertEquals(listOf("still coming"), a.texts(b))
        assertNull(a.mesh.peers[b.nodeId]!!.replacedBy)
    }

    @Test fun `the key from Matrix wins over one that somebody nearby gave out`() {
        val a = phone(A); val b = phone(B)
        a.mesh.introduce(b.nodeId, Nacl.publicKey(Nacl.newSecretKey()), "b?")
        befriend(a, b)
        assertContentEquals(b.mesh.pubkey, a.mesh.peers[b.nodeId]!!.pubkey)
        assertContentEquals(b.mesh.pubkey, a.storage.loadPeers().single().pubkey)
        a.knows(B, b)
        a.mesh.sendText(dmConv(b.nodeId), "hi")
        a.start(); b.start()
        until("arrived") { b.texts(a) == listOf("hi") }
    }

    @Test fun `our own reaction sent back isn't taken for theirs`() {
        val a = phone(A); val b = phone(B)
        befriend(a, b)
        a.knows(B, b)
        a.start(); b.start()
        val id = b.mesh.sendText(dmConv(a.nodeId), "hi")
        until("arrived") { a.texts(b) == listOf("hi") }
        fun reaction(to: String) = Body.encode(Body.B(Body.REACT, mapOf("m" to id.hex(), "e" to "👍", "to" to to)))
        val key = Nacl.beforeNm(a.mesh.pubkey, b.identity.privkey)
        fun packet(to: String) = P.encodePacket(
            P.Packet(Nacl.randomBytes(16), b.nodeId, a.nodeId, P.DEFAULT_TTL, P.F_RELIABLE, P.now(), b.mesh.pubkey, Nacl.seal(reaction(to), key)))
        val link = b.mesh.links[a.nodeId]!!
        link.send(packet(b.nodeId)) // what a sent to b, turned around
        Thread.sleep(500)
        assertEquals(emptyMap(), a.storage.getMessage(id)!!.reactions)
        link.send(packet(a.nodeId))
        until("the real one") { a.storage.getMessage(id)!!.reactions == mapOf("👍" to listOf(b.nodeId)) }
    }

    @Test fun `never searches by itself, and leaves strangers' phones alone after a while`() {
        val a = phone(A); val b = phone(B)
        a.mayRedial = { node, lastOk -> node in a.mesh.friends!! || P.now() - lastOk < 3600 }
        a.storage.upsertPeer(b.nodeId, b.mesh.pubkey, "", 0)
        a.storage.saveTransport(b.nodeId, B)
        assertFalse(a.finding)
        assertFalse(a.lonely)
        a.start()
        until("tries at first") { a.radio.dials.get() > 0 }
        assertEquals(0, a.radio.scans.get())
        a.mayRedial = { node, _ -> node in a.mesh.friends!! }
        Thread.sleep(700)
        val before = a.radio.dials.get()
        a.poke()
        Thread.sleep(1200)
        assertEquals(before, a.radio.dials.get())
        a.findPeople()
        until("searches when asked") { a.radio.scans.get() > 0 }
    }

    @Test fun `tries less often once alone for a while, until poked`() {
        val a = phone(A); val b = phone(B)
        befriend(a, b)
        a.storage.saveTransport(b.nodeId, B)
        a.lonelyAfter = 0.1
        a.start()
        Thread.sleep(300)
        assertTrue(a.lonely)
        until("backs off", 40) { a.radio.dials.get() >= 2 }
        a.lonelyAfter = 60.0
        b.start()
        a.poke()
        until("linked soon", 5) { a.linkedTo(b) }
        assertFalse(a.lonely)
    }

    private companion object {
        const val A = "AA:AA:AA:AA:AA:AA"
        const val B = "BB:BB:BB:BB:BB:BB"
        const val C = "CC:CC:CC:CC:CC:CC"
    }
}
