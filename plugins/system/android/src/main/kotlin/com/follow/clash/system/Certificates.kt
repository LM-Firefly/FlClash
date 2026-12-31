package com.follow.clash.system

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.MediaStore
import android.provider.Settings
import android.security.KeyChain
import androidx.annotation.RequiresApi
import com.follow.clash.system.generated.AndroidCertificatesApi
import com.follow.clash.system.generated.CaLocation
import com.follow.clash.system.generated.RootInstall
import com.follow.clash.system.generated.UserInstall
import io.flutter.plugin.common.BinaryMessenger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.IOException

internal class Certificates(
    private val messenger: BinaryMessenger,
    private val context: Context,
    private val currentActivity: () -> Activity?,
) : AndroidCertificatesApi {
    init {
        AndroidCertificatesApi.setUp(messenger, this)
    }

    fun close() = AndroidCertificatesApi.setUp(messenger, null)

    override suspend fun locate(der: ByteArray): CaLocation =
        withContext(Dispatchers.IO) { SystemCaStore.locate(der) }

    override suspend fun installAsRoot(der: ByteArray): RootInstall =
        withContext(Dispatchers.IO) { SystemCaStore.install(context, der) }

    override suspend fun removeAsRoot(der: ByteArray): Boolean =
        withContext(Dispatchers.IO) { SystemCaStore.remove(context, der) }

    override suspend fun hasRootAccess(): Boolean =
        withContext(Dispatchers.IO) { SystemCaStore.hasRootAccess(context) }

    // From Android 11 an app can no longer hand a CA certificate to the
    // installer; the user picks the saved file under Settings instead.
    override suspend fun installForUser(der: ByteArray, name: String, fileName: String): UserInstall {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            val installer = KeyChain.createInstallIntent()
                .putExtra(KeyChain.EXTRA_CERTIFICATE, der)
                .putExtra(KeyChain.EXTRA_NAME, name)
            return if (open(installer)) UserInstall.PROMPTED else UserInstall.UNAVAILABLE
        }
        withContext(Dispatchers.IO) { saveToDownloads(der, fileName) }
        return UserInstall.SAVED
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun saveToDownloads(data: ByteArray, fileName: String) {
        val resolver = context.contentResolver
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val existing = resolver.query(
            collection,
            arrayOf(MediaStore.MediaColumns._ID),
            "${MediaStore.MediaColumns.DISPLAY_NAME} = ?",
            arrayOf(fileName),
            null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) ContentUris.withAppendedId(collection, cursor.getLong(0)) else null
        }
        val uri = existing ?: resolver.insert(
            collection,
            ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, "application/x-x509-ca-cert")
            },
        ) ?: throw IOException("Unable to create $fileName in Downloads")
        resolver.openOutputStream(uri, "wt")?.use { it.write(data) }
            ?: throw IOException("Unable to write $fileName in Downloads")
    }

    // The list of user certificates is a Settings screen without a public
    // action on every ROM, so the security screen stands in for it.
    override fun openSettings(userCredentials: Boolean): Boolean {
        val pages = listOf(
            "com.android.settings.TRUSTED_CREDENTIALS_USER",
            Settings.ACTION_SECURITY_SETTINGS,
            Settings.ACTION_SETTINGS,
        )
        return pages.drop(if (userCredentials) 0 else 1).any { open(Intent(it)) }
    }

    private fun open(page: Intent): Boolean {
        val from = currentActivity() ?: context.also { page.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
        return try {
            from.startActivity(page)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: SecurityException) {
            false
        }
    }
}
