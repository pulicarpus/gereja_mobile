package com.puli.gkiimobile

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.ObjectOutputStream
import java.util.Base64

class SermonNotesReaderTest {
    private val prefix = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu"

    @Before fun setUp() {
        SermonNotesReader.base64 = { Base64.getMimeDecoder().decode(it) }
    }

    private fun jsonList(vararg v: String) = "$prefix!" + org.json.JSONArray(v.toList()).toString()
    private fun legacyList(vararg v: String): String {
        val b = ByteArrayOutputStream()
        ObjectOutputStream(b).use { it.writeObject(ArrayList(v.toList())) }
        return prefix + Base64.getEncoder().encodeToString(b.toByteArray())
    }

    private val v3 = """{"format":"bible-note-v3","nas":"Wahyu 21:4","title":"Air Mata","preacher":"","date":"05 December 2026","content":"Isi","richDelta":[{"insert":"Tebal","attributes":{"bold":true}},{"insert":"\n"}]}"""

    @Test fun readsOnlyTheActiveAccountAndSkipsDeleted() {
        val all = mapOf(
            SermonNotesReader.OWNER_KEY to "user_akunA",
            "flutter.BIBLE_V2_user_akunA_notes" to jsonList("N1", "N2", "N3"),
            "flutter.BIBLE_V2_user_akunA_deleted" to jsonList("N3"),
            "flutter.BIBLE_V2_user_akunA_note_N1" to v3,
            "flutter.BIBLE_V2_user_akunA_note_N2" to "Yohanes 3:16~|~Lama~|~Pdt~|~01 Jan~|~ ~|~Isi~|~lanjut",
            "flutter.BIBLE_V2_user_akunA_note_N3" to v3,
            "flutter.BIBLE_V2_user_akunB_notes" to jsonList("X"),
            "flutter.BIBLE_V2_user_akunB_note_X" to v3,
        )
        val n = SermonNotesReader.read(all)
        assertEquals(listOf("N1", "N2"), n.map { it.key })
        assertEquals("Wahyu 21:4", n[0].nas)
        assertEquals("Air Mata", n[0].title)
        assertTrue(n[0].richDelta!!.contains("\"bold\":true"))
        assertEquals("Yohanes 3:16", n[1].nas)
        assertEquals("Isi~|~lanjut", n[1].content)
        assertNull(n[1].richDelta)
    }

    @Test fun legacyListEncodingAndGuest() {
        val all = mapOf(
            SermonNotesReader.OWNER_KEY to "guest",
            "flutter.BIBLE_V2_guest_notes" to legacyList("G1"),
            "flutter.BIBLE_V2_guest_note_G1" to v3,
        )
        assertEquals(listOf("G1"), SermonNotesReader.read(all).map { it.key })
    }

    @Test fun noOwnerOrBadOwnerGivesNothing() {
        val notes = mapOf("flutter.BIBLE_V2_user_a_notes" to jsonList("N1"), "flutter.BIBLE_V2_user_a_note_N1" to v3)
        assertTrue(SermonNotesReader.read(notes).isEmpty())
        for (bad in listOf("", "user_a_note_", "user_../x", "user_a b")) {
            assertTrue(bad, SermonNotesReader.read(notes + (SermonNotesReader.OWNER_KEY to bad)).isEmpty())
        }
        assertTrue(SermonNotesReader.stringList("garbage").isEmpty())
        assertTrue(SermonNotesReader.stringList("$prefix!not json").isEmpty())
    }
}
