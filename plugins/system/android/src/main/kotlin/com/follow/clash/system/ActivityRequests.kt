package com.follow.clash.system

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat
import com.follow.clash.common.GlobalState
import com.follow.clash.common.RequestCodes
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.PluginRegistry
import kotlinx.coroutines.CompletableDeferred

internal sealed interface Outcome {
    data class Answered(val granted: Set<String>) : Outcome

    /** The user was never asked: no activity, or the system did not show the question. */
    data object NoActivity : Outcome

    /** The activity went before the user answered. */
    data object Abandoned : Outcome
}

/** The questions open on the activity, of which one asked again waits for the same answer. Main thread only. */
internal class ActivityRequests(
    private val show: (Activity, List<String>, Int) -> Unit = { activity, names, code ->
        ActivityCompat.requestPermissions(activity, names.toTypedArray(), code)
    },
) : PluginRegistry.RequestPermissionsResultListener, PluginRegistry.ActivityResultListener {
    private class Question(val answered: (Set<String>) -> Unit) {
        val outcome = CompletableDeferred<Outcome>()
    }

    private val questions = mutableMapOf<Int, Question>()

    private val pages = mutableMapOf<Int, CompletableDeferred<Unit>>()

    private var binding: ActivityPluginBinding? = null

    var activity: Activity? = null
        private set

    /** [answered] runs as the system answers, whether or not the asker still waits. */
    suspend fun ask(code: Int, names: List<String>, answered: (Set<String>) -> Unit = {}): Outcome {
        val question = questions[code] ?: run {
            val activity = activity ?: return Outcome.NoActivity
            val asked = Question(answered)
            questions[code] = asked
            runCatching { show(activity, names, code) }.onFailure { error ->
                questions.remove(code)
                GlobalState.log("Unable to ask for $names: $error")
                return Outcome.NoActivity
            }
            asked
        }
        return question.outcome.await()
    }

    /** Returns as the user leaves the first of [candidates] that opens, or at once when none does. */
    suspend fun visit(code: Int, candidates: List<Intent>) {
        val page = pages[code] ?: run {
            val activity = activity ?: return
            if (candidates.none { launch(activity, it, code) }) return
            CompletableDeferred<Unit>().also { pages[code] = it }
        }
        page.await()
    }

    private fun launch(activity: Activity, page: Intent, code: Int): Boolean = try {
        @Suppress("DEPRECATION")
        activity.startActivityForResult(page, code)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }

    override fun onRequestPermissionsResult(code: Int, names: Array<out String>, results: IntArray): Boolean {
        if (code !in RequestCodes.SYSTEM) return false
        val question = questions.remove(code) ?: return true
        // Android answers with nothing when it drops a question, as it does while another is up.
        if (names.isEmpty()) {
            question.outcome.complete(Outcome.NoActivity)
            return true
        }
        val granted = names.zip(results.asIterable())
            .filter { (_, result) -> result == PackageManager.PERMISSION_GRANTED }
            .mapTo(mutableSetOf()) { (name, _) -> name }
        question.answered(granted)
        question.outcome.complete(Outcome.Answered(granted))
        return true
    }

    override fun onActivityResult(code: Int, result: Int, data: Intent?): Boolean {
        if (code !in RequestCodes.SYSTEM) return false
        pages.remove(code)?.complete(Unit)
        return true
    }

    fun attach(binding: ActivityPluginBinding) {
        detach()
        this.binding = binding
        activity = binding.activity
        binding.addRequestPermissionsResultListener(this)
        binding.addActivityResultListener(this)
    }

    fun detach() {
        binding?.removeRequestPermissionsResultListener(this)
        binding?.removeActivityResultListener(this)
        binding = null
        activity = null
    }

    fun abandon() {
        val open = questions.values.toList()
        val visited = pages.values.toList()
        questions.clear()
        pages.clear()
        open.forEach { it.outcome.complete(Outcome.Abandoned) }
        visited.forEach { it.complete(Unit) }
    }
}
