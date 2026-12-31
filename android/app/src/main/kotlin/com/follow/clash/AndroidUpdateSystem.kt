package com.follow.clash

import android.app.Activity
import android.app.Application.ActivityLifecycleCallbacks
import android.app.DownloadManager
import android.content.Context
import android.os.Bundle
import com.follow.clash.models.SystemDownload
import com.follow.clash.plugins.AppDownloadManager
import com.follow.clash.plugins.AppPackageInstaller
import kotlinx.coroutines.delay
import java.io.File

private const val POLL_MILLIS = 500L

internal class AndroidUpdateSystem(application: Context) : UpdateSystem {
    private val downloads = AppDownloadManager(application)
    private val installer by lazy { AppPackageInstaller(application) { ResumedActivity.current } }

    /** The system's own numbers of the downloads. */
    private val numbers = mutableMapOf<String, Long>()

    override suspend fun download(
        id: String,
        work: SystemDownload,
        moved: (received: Long, total: Long?) -> Unit,
    ): Finished {
        val file = File(work.path)
        val number = synchronized(numbers) {
            downloads.enqueue(work.url, file, title = file.name, work.userAgent).also { numbers[id] = it }
        }
        while (true) {
            delay(POLL_MILLIS)
            val state = downloads.query(number) ?: return Finished(Outcome.FAILED, message = "the download is gone")
            moved(state.received, state.total.takeIf { it > 0 })
            when (state.status) {
                DownloadManager.STATUS_SUCCESSFUL -> return Finished(Outcome.OK)
                DownloadManager.STATUS_FAILED -> return Finished(Outcome.FAILED, state.reason)
            }
        }
    }

    override fun keepOnly(ids: Set<String>) = synchronized(numbers) {
        numbers.keys.retainAll(ids)
        downloads.keepOnly(numbers.values.toSet())
    }

    override suspend fun install(apk: File) = installer.install(apk)
}

/** Only from there can the user be asked: the system silently shows nothing an app starts behind another. */
internal object ResumedActivity : ActivityLifecycleCallbacks {
    @Volatile
    var current: Activity? = null
        private set

    override fun onActivityResumed(activity: Activity) {
        current = activity
    }

    override fun onActivityPaused(activity: Activity) {
        if (current === activity) current = null
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
    override fun onActivityStarted(activity: Activity) = Unit
    override fun onActivityStopped(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit
}
