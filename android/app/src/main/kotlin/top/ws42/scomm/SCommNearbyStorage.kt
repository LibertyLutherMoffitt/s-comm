// SPDX-FileCopyrightText: 2026 Joshua Hammer
// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT

package top.ws42.scomm

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.muninn.core.AppEvent
import com.muninn.core.FileRecord
import com.muninn.core.GroupRow
import com.muninn.core.Identity
import com.muninn.core.Json
import com.muninn.core.OutboxEntry
import com.muninn.core.P
import com.muninn.core.PeerRow
import com.muninn.core.Storage
import com.muninn.core.StoredMessage
import com.muninn.core.hex
import java.io.File
import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * What Nearby keeps on this phone. From Muninn's AndroidStorage, without what
 * s-comm's chats don't have (groups, files, games, linked devices), and with
 * [key] over the texts and the secret key. Who wrote when is not encrypted.
 */
class SCommNearbyStorage(ctx: Context, private val key: SecretKey) : SQLiteOpenHelper(ctx, FILE, null, 1), Storage {
    // Never written to: files aren't accepted.
    override val filesDir: File = File(ctx.cacheDir, "nearby")
    private val lock = Any()

    private fun seal(plain: ByteArray): ByteArray {
        val c = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key) }
        return c.iv + c.doFinal(plain)
    }
    private fun open(sealed: ByteArray): ByteArray {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
            .apply { init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, sealed, 0, IV_BYTES)) }
        return c.doFinal(sealed, IV_BYTES, sealed.size - IV_BYTES)
    }
    private fun seal(text: String) = seal(text.toByteArray())
    private fun openText(sealed: ByteArray) = String(open(sealed))

    override fun onConfigure(db: SQLiteDatabase) {
        db.enableWriteAheadLogging()
        db.setForeignKeyConstraintsEnabled(true)
    }

    override fun onCreate(db: SQLiteDatabase) {
        SCHEMA.split(";").map { it.trim() }.filter { it.isNotEmpty() }.forEach(db::execSQL)
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {}

    // Enough to know a packet that was sent twice. Older ones are still known
    // by their message.
    override fun onOpen(db: SQLiteDatabase) {
        db.execSQL("DELETE FROM seen WHERE ts < ?", arrayOf<Any?>(now() - 30 * 24 * 3600L))
    }

    private inline fun <T> w(f: (SQLiteDatabase) -> T): T = synchronized(lock) { f(writableDatabase) }
    private fun now() = P.now()

    private fun <T> query(sql: String, args: Array<Any?> = emptyArray(), row: (Cursor) -> T): List<T> = w { db ->
        db.rawQuery(sql, args.map { it?.toString() }.toTypedArray()).use { c ->
            val out = ArrayList<T>()
            while (c.moveToNext()) out.add(row(c))
            out
        }
    }

    // bind blobs properly (rawQuery only takes strings): use compiled statements for blob lookups
    private fun <T> queryBlob(sql: String, blob: ByteArray, row: (Cursor) -> T): List<T> = w { db ->
        db.rawQueryWithFactory({ _, masterQuery, editTable, q ->
            q.bindBlob(1, blob)
            android.database.sqlite.SQLiteCursor(masterQuery, editTable, q)
        }, sql, null, "").use { c ->
            val out = ArrayList<T>()
            while (c.moveToNext()) out.add(row(c))
            out
        }
    }

    override fun getSetting(key: String): String? =
        query("SELECT value FROM settings WHERE key = ?", arrayOf<Any?>(key)) { it.getString(0) }.firstOrNull()

    override fun setSetting(key: String, value: String) = w { db ->
        db.execSQL("INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            arrayOf<Any?>(key, value))
    }

    // ---- identity ---------------------------------------------------------

    override fun getIdentity(): Identity? =
        query("SELECT privkey, node_id, display_name, name_ts FROM identity") {
            Identity(open(it.getBlob(0)), it.getString(1), it.getString(2) ?: "", it.getLong(3))
        }.firstOrNull()

    override fun createIdentity(privkey: ByteArray, name: String): Identity {
        val id = Identity(privkey, P.randomNodeId(), name, if (name.isNotEmpty()) now() else 0)
        w { db ->
            db.insert("identity", null, ContentValues().apply {
                put("id", 0); put("privkey", seal(privkey)); put("node_id", id.nodeId)
                put("display_name", name); put("name_ts", id.nameTs); put("created_at", now())
            })
        }
        return id
    }

    override fun setDisplayName(name: String, nameTs: Long) {
        w { it.execSQL("UPDATE identity SET display_name = ?, name_ts = ? WHERE id = 0", arrayOf<Any?>(name, nameTs)) }
    }

    // ---- peers --------------------------------------------------------------

    override fun upsertPeer(nodeId: String, pubkey: ByteArray, name: String, nameTs: Long) = w { db ->
        db.execSQL(
            "INSERT INTO peers (node_id, pubkey, name, name_ts, first_seen, last_seen) VALUES (?,?,?,?,?,?) " +
                "ON CONFLICT(node_id) DO UPDATE SET name = excluded.name, name_ts = excluded.name_ts",
            arrayOf<Any?>(nodeId, pubkey, name, nameTs, now(), now()),
        )
    }

    override fun setPeerOverride(nodeId: String, name: String?) = w { db ->
        db.execSQL("UPDATE peers SET override = ? WHERE node_id = ?", arrayOf<Any?>(name?.ifEmpty { null }, nodeId))
    }

    override fun setPeerKey(nodeId: String, pubkey: ByteArray) = w { db ->
        db.execSQL("UPDATE peers SET pubkey = ?, replaced_by = NULL WHERE node_id = ?", arrayOf<Any?>(pubkey, nodeId))
    }

    override fun touchPeer(nodeId: String) = w { db ->
        db.execSQL("UPDATE peers SET last_seen = ? WHERE node_id = ?", arrayOf<Any?>(now(), nodeId))
    }

    override fun loadPeers() = query("SELECT node_id, pubkey, name, name_ts, override, last_seen, replaced_by FROM peers") {
        PeerRow(it.getString(0), it.getBlob(1), it.getString(2) ?: "", it.getLong(3), it.getString(4), it.getLong(5), it.getString(6))
    }

    override fun migratePeer(old: String, new: String): List<OutboxEntry> = w { db ->
        db.beginTransaction()
        try {
            db.execSQL("UPDATE messages SET conv = ? WHERE conv = ?", arrayOf<Any?>("dm:$new", "dm:$old"))
            db.execSQL("UPDATE messages SET sender = ? WHERE sender = ?", arrayOf<Any?>(new, old))
            db.execSQL("UPDATE OR IGNORE recipients SET node_id = ? WHERE node_id = ?", arrayOf<Any?>(new, old))
            db.execSQL("UPDATE OR IGNORE reactions SET node_id = ? WHERE node_id = ?", arrayOf<Any?>(new, old))
            db.execSQL("DELETE FROM transports WHERE node_id = ?", arrayOf<Any?>(old))
            db.execSQL("UPDATE peers SET replaced_by = ? WHERE node_id = ?", arrayOf<Any?>(new, old))
            val out = db.rawQuery("SELECT packet_id, dst, body, ts, msg_id, attempts FROM outbox WHERE dst = ?", arrayOf(old)).use { c ->
                val l = ArrayList<OutboxEntry>()
                while (c.moveToNext()) l.add(OutboxEntry(c.getBlob(0), c.getString(1), open(c.getBlob(2)), c.getLong(3),
                    if (c.isNull(4)) null else c.getBlob(4), c.getInt(5)))
                l
            }
            db.execSQL("DELETE FROM outbox WHERE dst = ?", arrayOf<Any?>(old))
            db.setTransactionSuccessful()
            out
        } finally {
            db.endTransaction()
        }
    }

    // ---- forgetting -----------------------------------------------------------

    override fun deleteConversation(conv: String): List<String> = w { db ->
        db.beginTransaction()
        try {
            val sub = "(SELECT msg_id FROM messages WHERE conv = ?)"
            db.execSQL("DELETE FROM reactions WHERE msg_id IN $sub", arrayOf<Any?>(conv))
            db.execSQL("DELETE FROM outbox WHERE msg_id IN $sub", arrayOf<Any?>(conv))
            db.execSQL("DELETE FROM recipients WHERE msg_id IN $sub", arrayOf<Any?>(conv))
            db.execSQL("DELETE FROM messages WHERE conv = ?", arrayOf<Any?>(conv))
            db.setTransactionSuccessful()
            emptyList()
        } finally {
            db.endTransaction()
        }
    }

    override fun forgetPeer(nodeId: String): List<String> {
        val paths = deleteConversation("dm:$nodeId")
        w { db ->
            db.execSQL("DELETE FROM transports WHERE node_id = ?", arrayOf<Any?>(nodeId))
            db.execSQL("DELETE FROM outbox WHERE dst = ?", arrayOf<Any?>(nodeId))
            db.execSQL("DELETE FROM relay_store WHERE dst = ?", arrayOf<Any?>(nodeId))
            db.execSQL("DELETE FROM peers WHERE node_id = ?", arrayOf<Any?>(nodeId))
        }
        return paths
    }

    // ---- transports ---------------------------------------------------------

    override fun saveTransport(nodeId: String, addr: String) = w { db ->
        db.execSQL(
            "INSERT INTO transports (node_id, addr, last_ok) VALUES (?,?,?) " +
                "ON CONFLICT(node_id, addr) DO UPDATE SET last_ok = excluded.last_ok",
            arrayOf<Any?>(nodeId, addr, now()),
        )
    }

    override fun addTransportHint(nodeId: String, addr: String) = w { db ->
        db.insertWithOnConflict("transports", null, ContentValues().apply {
            put("node_id", nodeId); put("addr", addr.uppercase()); put("last_ok", 0L)
        }, SQLiteDatabase.CONFLICT_IGNORE) != -1L
    }

    override fun loadTransports() = query("SELECT node_id, addr, last_ok FROM transports ORDER BY last_ok DESC") {
        Triple(it.getString(0), it.getString(1), it.getLong(2))
    }

    // ---- what s-comm's chats don't have ------------------------------------------

    override fun deleteGroup(groupId: ByteArray) = emptyList<String>()
    override fun saveGroup(groupId: ByteArray, name: String, version: Int, members: List<String>, left: Boolean) {}
    override fun loadGroups() = emptyList<GroupRow>()
    override fun mergeIds(mapping: Map<String, String>) = 0
    override fun reown(account: String, device: String) = 0
    override fun deleteFileRecord(fileId: ByteArray) {}
    override fun saveFile(f: FileRecord) {}
    override fun loadFiles() = emptyList<FileRecord>()
    override fun saveAppEvent(ev: AppEvent) = false
    override fun loadAppEvents(session: String) = emptyList<AppEvent>()
    override fun listAppSessions(conv: String?) = emptyList<String>()
    override fun search(query: String, limit: Int) = emptyList<StoredMessage>()

    // ---- messages -------------------------------------------------------------

    override fun saveMessage(m: StoredMessage, recipients: List<String>, read: Boolean?): Boolean = w { db ->
        db.beginTransaction()
        try {
            val id = db.insertWithOnConflict("messages", null, ContentValues().apply {
                put("msg_id", m.msgId); put("conv", m.conv); put("sender", m.sender); put("ts", m.ts)
                put("kind", m.kind); put("text", seal(m.text)); put("reply_to", m.replyTo)
                put("meta", if (m.meta.isEmpty()) null else seal(Json.write(m.meta)))
                put("read_local", if (read ?: recipients.isNotEmpty()) 1 else 0)
            }, SQLiteDatabase.CONFLICT_IGNORE)
            if (id != -1L) for (r in recipients)
                db.execSQL("INSERT OR IGNORE INTO recipients (msg_id, node_id) VALUES (?,?)", arrayOf<Any?>(m.msgId, r))
            db.setTransactionSuccessful()
            id != -1L
        } finally {
            db.endTransaction()
        }
    }

    /** Runs an UPDATE and returns whether it changed anything. Muninn asks for
     *  changes() afterwards, which another connection can answer: always 0. */
    private fun update(db: SQLiteDatabase, sql: String, vararg args: Any) = db.compileStatement(sql).use { st ->
        args.forEachIndexed { i, arg ->
            when (arg) {
                is ByteArray -> st.bindBlob(i + 1, arg)
                is Long -> st.bindLong(i + 1, arg)
                else -> st.bindString(i + 1, arg as String)
            }
        }
        st.executeUpdateDelete() > 0
    }

    override fun markDelivered(msgId: ByteArray, nodeId: String) = w { db ->
        update(db, "UPDATE recipients SET delivered_at = ? WHERE msg_id = ? AND node_id = ? AND delivered_at IS NULL", now(), msgId, nodeId)
    }

    override fun markRead(msgId: ByteArray, nodeId: String) = w { db ->
        update(db, "UPDATE recipients SET read_at = ?, delivered_at = COALESCE(delivered_at, ?) " +
            "WHERE msg_id = ? AND node_id = ? AND read_at IS NULL", now(), now(), msgId, nodeId)
    }

    override fun markReadIds(ids: List<ByteArray>): List<String> {
        val convs = sortedSetOf<String>()
        for (id in ids) {
            val c = queryBlob("SELECT conv FROM messages WHERE msg_id = ? AND read_local = 0", id) { it.getString(0) }.firstOrNull() ?: continue
            w { it.execSQL("UPDATE messages SET read_local = 1 WHERE msg_id = ?", arrayOf<Any?>(id)) }
            convs.add(c)
        }
        return convs.toList()
    }

    override fun settingsWithPrefix(prefix: String): Map<String, String> =
        query("SELECT key, value FROM settings WHERE substr(key, 1, ?) = ?", arrayOf<Any?>(prefix.length.toString(), prefix)) {
            it.getString(0) to it.getString(1)
        }.toMap()

    override fun markReadLocal(conv: String): List<Pair<ByteArray, String>> {
        val rows = query("SELECT msg_id, sender FROM messages WHERE conv = ? AND read_local = 0 AND kind = 'text'",
            arrayOf<Any?>(conv)) { it.getBlob(0) to it.getString(1) }
        w { it.execSQL("UPDATE messages SET read_local = 1 WHERE conv = ?", arrayOf<Any?>(conv)) }
        return rows
    }

    override fun unreadCounts(): Map<String, Int> =
        query("SELECT conv, COUNT(*) FROM messages WHERE read_local = 0 AND kind = 'text' GROUP BY conv") {
            it.getString(0) to it.getInt(1)
        }.toMap()

    override fun editMessage(msgId: ByteArray, sender: String, text: String) = w { db ->
        update(db, "UPDATE messages SET text = ?, edited_at = ? WHERE msg_id = ? AND sender = ? AND deleted = 0", seal(text), now(), msgId, sender)
    }

    override fun deleteMessage(msgId: ByteArray, sender: String) = w { db ->
        update(db, "UPDATE messages SET text = ?, deleted = 1 WHERE msg_id = ? AND sender = ?", seal(""), msgId, sender)
    }

    override fun setReaction(msgId: ByteArray, nodeId: String, emoji: String, on: Boolean) = w { db ->
        if (on) db.execSQL("INSERT OR IGNORE INTO reactions (msg_id, node_id, emoji, ts) VALUES (?,?,?,?)",
            arrayOf<Any?>(msgId, nodeId, emoji, now()))
        else db.execSQL("DELETE FROM reactions WHERE msg_id = ? AND node_id = ? AND emoji = ?", arrayOf<Any?>(msgId, nodeId, emoji))
    }

    private fun msgRow(c: Cursor) = StoredMessage(
        msgId = c.getBlob(0), conv = c.getString(1), sender = c.getString(2), ts = c.getLong(3),
        kind = c.getString(4), text = openText(c.getBlob(5)), replyTo = if (c.isNull(6)) null else c.getBlob(6),
        meta = if (c.isNull(7)) emptyMap() else Json.obj(openText(c.getBlob(7))), edited = !c.isNull(8),
        deleted = c.getInt(9) != 0, readLocal = c.getInt(10) != 0, editedAt = if (c.isNull(8)) null else c.getLong(8),
    )

    private fun hydrate(m: StoredMessage): StoredMessage {
        val st = queryBlob("SELECT node_id, delivered_at, read_at FROM recipients WHERE msg_id = ?", m.msgId) {
            it.getString(0) to when { !it.isNull(2) -> "read"; !it.isNull(1) -> "delivered"; else -> "sent" }
        }.toMap()
        val re = LinkedHashMap<String, MutableList<String>>()
        queryBlob("SELECT node_id, emoji FROM reactions WHERE msg_id = ? ORDER BY ts", m.msgId) { it.getString(0) to it.getString(1) }
            .forEach { (n, e) -> re.getOrPut(e) { ArrayList() }.add(n) }
        return m.copy(status = st, reactions = re)
    }

    override fun getMessage(msgId: ByteArray): StoredMessage? =
        queryBlob("$MSG_SELECT WHERE msg_id = ?", msgId, ::msgRow).firstOrNull()?.let(::hydrate)

    override fun loadHistory(conv: String, limit: Int): List<StoredMessage> =
        query("$MSG_SELECT WHERE conv = ? ORDER BY ts DESC, rowid DESC LIMIT ?", arrayOf<Any?>(conv, limit), ::msgRow)
            .reversed().map(::hydrate)

    override fun lastMessages(): Map<String, StoredMessage> =
        query("$MSG_SELECT WHERE rowid IN (SELECT MAX(rowid) FROM messages GROUP BY conv)", emptyArray(), ::msgRow)
            .associateBy { it.conv }

    // ---- outbox ------------------------------------------------------------------

    override fun outboxAdd(e: OutboxEntry) = w { db ->
        db.execSQL("INSERT OR IGNORE INTO outbox (packet_id, dst, body, ts, msg_id, attempts, created_at) VALUES (?,?,?,?,?,0,?)",
            arrayOf<Any?>(e.packetId, e.dst, seal(e.body), e.ts, e.msgId, now()))
    }

    override fun outboxAck(packetId: ByteArray): Pair<String, ByteArray?>? {
        val row = queryBlob("SELECT dst, msg_id FROM outbox WHERE packet_id = ?", packetId) {
            it.getString(0) to (if (it.isNull(1)) null else it.getBlob(1))
        }.firstOrNull() ?: return null
        w { it.execSQL("DELETE FROM outbox WHERE packet_id = ?", arrayOf<Any?>(packetId)) }
        return row
    }

    override fun outboxLoad() = query("SELECT packet_id, dst, body, ts, msg_id, attempts FROM outbox ORDER BY created_at") {
        OutboxEntry(it.getBlob(0), it.getString(1), open(it.getBlob(2)), it.getLong(3), if (it.isNull(4)) null else it.getBlob(4), it.getInt(5))
    }

    override fun claimSeen(packetId: ByteArray) = w { db ->
        db.insertWithOnConflict("seen", null, ContentValues().apply { put("packet_id", packetId); put("ts", now()) },
            SQLiteDatabase.CONFLICT_IGNORE) != -1L
    }

    // ---- relay -----------------------------------------------------------------------

    override fun relayPut(packetId: ByteArray, dst: String, frame: ByteArray) = w { db ->
        db.execSQL("INSERT OR IGNORE INTO relay_store (packet_id, dst, frame, created_at) VALUES (?,?,?,?)",
            arrayOf<Any?>(packetId, dst, frame, now()))
    }

    override fun relayTake(dst: String): List<ByteArray> = w { db ->
        val out = db.rawQuery("SELECT frame FROM relay_store WHERE dst = ? ORDER BY created_at", arrayOf(dst)).use { c ->
            val l = ArrayList<ByteArray>(); while (c.moveToNext()) l.add(c.getBlob(0)); l
        }
        db.execSQL("DELETE FROM relay_store WHERE dst = ?", arrayOf<Any?>(dst))
        out
    }

    override fun relayExpire(maxAgeSec: Long, maxRows: Int) = w { db ->
        db.execSQL("DELETE FROM relay_store WHERE created_at < ?", arrayOf<Any?>(now() - maxAgeSec))
        db.execSQL("DELETE FROM relay_store WHERE packet_id NOT IN (SELECT packet_id FROM relay_store ORDER BY created_at DESC LIMIT ?)",
            arrayOf<Any?>(maxRows))
    }

    companion object {
        const val FILE = "nearby.db"
        private const val IV_BYTES = 12

        private const val MSG_SELECT =
            "SELECT msg_id, conv, sender, ts, kind, text, reply_to, meta, edited_at, deleted, read_local FROM messages"

        private val SCHEMA = """
            CREATE TABLE identity (id INTEGER PRIMARY KEY CHECK (id = 0), privkey BLOB NOT NULL, node_id TEXT NOT NULL,
                display_name TEXT NOT NULL DEFAULT '', name_ts INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
            CREATE TABLE peers (node_id TEXT PRIMARY KEY, pubkey BLOB NOT NULL, name TEXT, name_ts INTEGER NOT NULL DEFAULT 0,
                override TEXT, first_seen INTEGER, last_seen INTEGER, replaced_by TEXT);
            CREATE TABLE transports (node_id TEXT NOT NULL, addr TEXT NOT NULL, last_ok INTEGER NOT NULL, PRIMARY KEY (node_id, addr));
            CREATE TABLE messages (msg_id BLOB PRIMARY KEY, conv TEXT NOT NULL, sender TEXT NOT NULL, ts INTEGER NOT NULL,
                kind TEXT NOT NULL, text BLOB NOT NULL, reply_to BLOB, meta BLOB, edited_at INTEGER,
                deleted INTEGER NOT NULL DEFAULT 0, read_local INTEGER NOT NULL DEFAULT 0);
            CREATE INDEX idx_messages_conv ON messages(conv, ts);
            CREATE TABLE recipients (msg_id BLOB NOT NULL REFERENCES messages(msg_id) ON DELETE CASCADE, node_id TEXT NOT NULL,
                delivered_at INTEGER, read_at INTEGER, PRIMARY KEY (msg_id, node_id));
            CREATE TABLE reactions (msg_id BLOB NOT NULL, node_id TEXT NOT NULL, emoji TEXT NOT NULL, ts INTEGER NOT NULL,
                PRIMARY KEY (msg_id, node_id, emoji));
            CREATE TABLE outbox (packet_id BLOB PRIMARY KEY, dst TEXT NOT NULL, body BLOB NOT NULL, ts INTEGER NOT NULL,
                msg_id BLOB, attempts INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL);
            CREATE TABLE seen (packet_id BLOB PRIMARY KEY, ts INTEGER NOT NULL);
            CREATE TABLE relay_store (packet_id BLOB PRIMARY KEY, dst TEXT NOT NULL, frame BLOB NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)
        """.trimIndent()
    }
}
