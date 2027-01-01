package com.follow.clash.plugins

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.os.Build
import androidx.core.content.IntentCompat
import com.follow.clash.Finished
import com.follow.clash.Outcome
import com.follow.clash.common.Components
import com.follow.clash.common.registerReceiverCompat
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.coroutineContext

/** Lives as long as the process: the system may answer long after the app's screen is gone. */
internal class AppPackageInstaller(
    private val application: Context,
    private val resumedActivity: () -> Activity?,
) {
    private val waiting = ConcurrentHashMap<Int, CompletableDeferred<Finished>>()

    private val installStatusReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val session = intent?.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1) ?: return
            val finished = waiting[session] ?: return
            val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                confirm(intent)?.let(finished::complete)
                return
            }
            val result = when (status) {
                PackageInstaller.STATUS_SUCCESS -> Outcome.OK
                PackageInstaller.STATUS_FAILURE_ABORTED -> Outcome.ABORTED
                else -> Outcome.FAILED
            }
            val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
            finished.complete(Finished(result, message = "$status $message"))
        }
    }

    init {
        application.registerReceiverCompat(installStatusReceiver, IntentFilter(INSTALL_STATUS_ACTION))
    }

    private fun mayInstall(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || application.packageManager.canRequestPackageInstalls()

    suspend fun install(apk: File): Finished = withContext(Dispatchers.IO) {
        if (!mayInstall()) return@withContext Finished(Outcome.NEEDS_PERMISSION)
        val installer = application.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL,
        ).apply { setAppPackageName(application.packageName) }
        val session = installer.createSession(params)
        val finished = CompletableDeferred<Finished>()
        waiting[session] = finished
        try {
            installer.openSession(session).use {
                write(apk, it)
                it.commit(installStatusIntent(session).intentSender)
            }
            finished.await()
        } finally {
            waiting.remove(session)
            runCatching { installer.abandonSession(session) }
        }
    }

    private suspend fun write(apk: File, session: PackageInstaller.Session) = apk.inputStream().use { input ->
        session.openWrite(apk.name, 0, apk.length()).use { output ->
            val piece = ByteArray(1 shl 16)
            while (true) {
                coroutineContext.ensureActive()
                val read = input.read(piece)
                if (read < 0) break
                output.write(piece, 0, read)
            }
            session.fsync(output)
        }
    }

    private fun installStatusIntent(session: Int): PendingIntent {
        val intent = Intent(INSTALL_STATUS_ACTION).setPackage(application.packageName)
        // The installer writes the status into the intent's extras.
        val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            PendingIntent.FLAG_MUTABLE
        } else {
            0
        }
        return PendingIntent.getBroadcast(
            application,
            session,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or mutable,
        )
    }

    /** Null once the user is asked. */
    private fun confirm(intent: Intent): Finished? {
        val confirmation = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_INTENT, Intent::class.java)
            ?: return Finished(Outcome.FAILED, message = "nothing to confirm with")
        val activity = resumedActivity() ?: return Finished(Outcome.NO_WINDOW, message = "the app is not in front")
        confirmation.flags = confirmation.flags and URI_GRANT_FLAGS.inv()
        return runCatching { activity.startActivity(confirmation) }.exceptionOrNull()
            ?.let { Finished(Outcome.FAILED, message = it.toString()) }
    }

    internal companion object {
        const val INSTALL_STATUS_ACTION = "${Components.PACKAGE_NAME}.action.INSTALL_STATUS"
        const val URI_GRANT_FLAGS =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
    }
}
