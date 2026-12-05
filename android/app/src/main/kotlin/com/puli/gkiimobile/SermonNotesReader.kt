package com.puli.gkiimobile

import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.ObjectInputStream

/**
 * Reads the Bible notes of the account that last opened the Alkitab on this
 * device, straight from Flutter's SharedPreferences map (read-only).
 *
 * Storage (see lib/bible_local_store.dart):
 *  flutter.GKII_CAST_NOTES_OWNER      -> "user_<uid>" | "guest" (set by the app)
 *  flutter.BIBLE_V2_<owner>_notes     -> string list of note keys
 *  flutter.BIBLE_V2_<owner>_deleted   -> string list of deleted keys
 *  flutter.BIBLE_V2_<owner>_note_<k>  -> JSON bible-note-v2/v3, or legacy "~|~" text
 */
object SermonNotesReader {
    const val OWNER_KEY = "flutter.GKII_CAST_NOTES_OWNER"
    private const val LIST_PREFIX = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu"
    private val OWNER = Regex("^(guest|user_[A-Za-z0-9_-]{1,128})$")

    data class Note(
        val key: String,
        val nas: String,
        val title: String,
        val preacher: String,
        val date: String,
        val content: String,
        /** Quill Delta ops as JSON text, or null for plain notes. */
        val richDelta: String?,
    )

    /** Base64 decoder for the legacy list encoding (injectable for JVM tests). */
    var base64: (String) -> ByteArray = { Base64.decode(it, Base64.DEFAULT) }

    fun read(all: Map<String, *>): List<Note> {
        val owner = all[OWNER_KEY] as? String ?: return emptyList()
        if (!OWNER.matches(owner)) return emptyList()
        val prefix = "flutter.BIBLE_V2_${owner}_"
        val keys = stringList(all[prefix + "notes"])
        val deleted = stringList(all[prefix + "deleted"]).toSet()
        val out = ArrayList<Note>()
        for (k in keys) {
            if (k in deleted) continue
            val raw = all[prefix + "note_" + k] as? String ?: continue
            parse(k, raw)?.let { out.add(it) }
        }
        return out
    }

    /** Both list encodings of shared_preferences_android (JSON and legacy Java serialization). */
    fun stringList(v: Any?): List<String> {
        if (v is Set<*>) return v.filterIsInstance<String>()
        val s = v as? String ?: return emptyList()
        if (!s.startsWith(LIST_PREFIX)) return emptyList()
        return try {
            if (s.startsWith("$LIST_PREFIX!")) {
                val a = JSONArray(s.substring(LIST_PREFIX.length + 1))
                (0 until a.length()).mapNotNull { a.opt(it) as? String }
            } else {
                val bytes = base64(s.substring(LIST_PREFIX.length))
                ObjectInputStream(ByteArrayInputStream(bytes)).use { (it.readObject() as? List<*>)?.filterIsInstance<String>() ?: emptyList() }
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    fun parse(key: String, raw: String): Note? {
        if (raw.trimStart().startsWith("{")) {
            try {
                val o = JSONObject(raw)
                val f = o.optString("format")
                if (f == "bible-note-v2" || f == "bible-note-v3") {
                    val nas = o.opt("nas") as? String ?: return null
                    val delta = o.optJSONArray("richDelta")?.toString()
                    return Note(
                        key, nas, o.opt("title") as? String ?: "", o.opt("preacher") as? String ?: "",
                        o.opt("date") as? String ?: "", o.opt("content") as? String ?: "", delta,
                    )
                }
            } catch (e: Exception) {
                // not JSON: legacy text below
            }
        }
        val p = raw.split("~|~")
        if (p.isEmpty() || p[0].isBlank()) return null
        return Note(
            key, p[0], p.getOrElse(1) { "" }.ifEmpty { "Tanpa Judul" }, p.getOrElse(2) { "" }, p.getOrElse(3) { "" },
            if (p.size > 5) p.subList(5, p.size).joinToString("~|~") else "", null,
        )
    }
}
