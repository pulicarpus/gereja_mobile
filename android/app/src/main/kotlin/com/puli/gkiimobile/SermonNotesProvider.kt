package com.puli.gkiimobile

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.Binder

/**
 * Read-only access to the Alkitab notes for GKII Cast (com.privatecast.sender)
 * on the same tablet, so its presenter panel can show "Lihat Catatan" under a
 * verse. Guarded twice: the caller needs the runtime permission
 * READ_SERMON_NOTES (the user is asked once) AND must be GKII Cast. Nothing
 * can be inserted, changed or deleted through this provider.
 */
class SermonNotesProvider : ContentProvider() {
    companion object {
        const val AUTHORITY = "com.puli.gkiimobile.sermonnotes"
        val ALLOWED = setOf("com.privatecast.sender")
        val COLUMNS = arrayOf("key", "nas", "title", "preacher", "date", "content", "rich_delta")
    }

    override fun onCreate() = true

    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
        val ctx = context ?: throw SecurityException("no context")
        val pkgs = ctx.packageManager.getPackagesForUid(Binder.getCallingUid())?.toSet() ?: emptySet()
        if (pkgs.none { it in ALLOWED }) throw SecurityException("Catatan GKII Mobile hanya untuk GKII Cast")
        if (uri.authority != AUTHORITY || uri.pathSegments != listOf("notes")) throw IllegalArgumentException("unknown uri")
        val prefs = ctx.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val c = MatrixCursor(COLUMNS)
        for (n in SermonNotesReader.read(prefs.all)) {
            c.addRow(arrayOf(n.key, n.nas, n.title, n.preacher, n.date, n.content, n.richDelta))
        }
        return c
    }

    override fun getType(uri: Uri): String = "vnd.android.cursor.dir/vnd.com.puli.gkiimobile.sermonnote"
    override fun insert(uri: Uri, values: ContentValues?): Uri? = throw UnsupportedOperationException("read-only")
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = throw UnsupportedOperationException("read-only")
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = throw UnsupportedOperationException("read-only")
}
