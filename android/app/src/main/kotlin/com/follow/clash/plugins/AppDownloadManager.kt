package com.follow.clash.plugins

import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import androidx.core.net.toUri
import java.io.File

internal class AppDownloadManager(
    private val application: Context,
) {
    private val downloadManager: DownloadManager
        get() = requireNotNull(
            application.getSystemService(DownloadManager::class.java),
        )

    // The system download service keeps going while this app is in the
    // background, where its own network access may be cut off.
    fun enqueue(
        url: String,
        destination: File,
        title: String,
        userAgent: String,
    ): Long {
        destination.delete()
        val request = DownloadManager.Request(url.toUri())
            .setDestinationUri(Uri.fromFile(destination))
            .setTitle(title)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
            .addRequestHeader("User-Agent", userAgent)
        return downloadManager.enqueue(request)
    }

    fun query(id: Long): DownloadState? {
        val query = DownloadManager.Query().setFilterById(id)
        return downloadManager.query(query)?.use { cursor ->
            if (!cursor.moveToFirst()) {
                return@use null
            }
            fun column(name: String) = cursor.getColumnIndexOrThrow(name)
            DownloadState(
                status = cursor.getInt(column(DownloadManager.COLUMN_STATUS)),
                reason = cursor.getInt(column(DownloadManager.COLUMN_REASON)),
                received = cursor.getLong(column(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)),
                total = cursor.getLong(column(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)),
            )
        }
    }

    // A query only sees the downloads this app started, which are all updates;
    // removing one deletes its file too.
    fun keepOnly(kept: Set<Long>) {
        val ids = downloadManager.query(DownloadManager.Query())?.use { cursor ->
            val column = cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_ID)
            buildList { while (cursor.moveToNext()) add(cursor.getLong(column)) }
        }.orEmpty() - kept
        if (ids.isNotEmpty()) {
            downloadManager.remove(*ids.toLongArray())
        }
    }
}

/** [reason] is the HTTP status where the server refused, and [total] is negative until it is known. */
internal data class DownloadState(val status: Int, val reason: Int, val received: Long, val total: Long)
