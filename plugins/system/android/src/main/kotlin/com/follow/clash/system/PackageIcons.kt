package com.follow.clash.system

import android.content.Context
import android.graphics.Bitmap
import android.graphics.drawable.Drawable
import android.os.Build
import androidx.core.graphics.drawable.toBitmap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

internal class PackageIcons(context: Context) {
    private val manager = context.packageManager

    // A directory per package, so a new version replaces only that package's icon file.
    private val directory by lazy { File(context.cacheDir, "package_icons") }

    suspend fun fileOf(packageName: String): String {
        directory.mkdirs()
        return try {
            val updated = manager.getPackageInfo(packageName, 0).lastUpdateTime
            val own = File(directory, packageName)
            val icon = File(own, "$updated.webp")
            if (!icon.exists()) {
                own.deleteRecursively()
                own.mkdirs()
                save(manager.getApplicationIcon(packageName), icon)
            }
            icon.absolutePath
        } catch (_: Exception) {
            val fallback = File(directory, "default_icon.webp")
            if (!fallback.exists()) save(manager.defaultActivityIcon, fallback)
            fallback.absolutePath
        }
    }

    private suspend fun save(drawable: Drawable, file: File) {
        val bitmap = withContext(Dispatchers.Default) {
            drawable.toBitmap(width = 128, height = 128)
        }
        // Callers trust any file that exists, so only a complete one may take its name.
        val partial = File.createTempFile(file.name, ".tmp", file.parentFile)
        try {
            @Suppress("DEPRECATION")
            val format = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Bitmap.CompressFormat.WEBP_LOSSY
            } else {
                Bitmap.CompressFormat.WEBP
            }
            val written = FileOutputStream(partial).use { fos ->
                bitmap.compress(format, 90, fos)
            }
            if (!written || !partial.renameTo(file)) {
                throw IOException("could not write ${file.name}")
            }
        } finally {
            partial.delete()
            if (!bitmap.isRecycled) bitmap.recycle()
        }
    }
}
