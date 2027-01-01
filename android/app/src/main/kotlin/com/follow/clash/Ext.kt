package com.follow.clash

import android.app.Application
import android.content.Context.MODE_PRIVATE
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import com.follow.clash.models.SharedState
import com.follow.clash.models.StoredState
import com.google.gson.Gson
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import java.io.File

private val Application.flutterPreferences
    get() = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)

val Application.storedState: StoredState
    get() = storedStateFrom(
        kept = runCatching { File(filesDir, "service.json").readText() }.getOrNull(),
        former = runCatching { flutterPreferences.getString("flutter.sharedState", null) }.getOrNull(),
    )

/** [kept] is the host's, and [former] what an app from before it wrote one left. */
internal fun storedStateFrom(kept: String?, former: String?): StoredState {
    val old = former?.let(::parsed)
    val setup = old?.get("setupParams")?.takeIf { it.isJsonObject }?.asJsonObject
    val legacySetup = setup?.let {
        JsonObject().apply {
            for (key in listOf("selection", "options", "tailscaleInbound")) setup.get(key)?.let { add(key, it) }
        }
    }
    val shared = kept?.let(::parsed)?.let(::shared) ?: old?.let(::shared) ?: SharedState()
    return StoredState(shared, legacySetup)
}

private fun parsed(text: String): JsonObject? = runCatching { JsonParser.parseString(text).asJsonObject }.getOrNull()

private fun shared(state: JsonObject): SharedState? =
    runCatching { Gson().fromJson(state, SharedState::class.java) }.getOrNull()

private var lastToast: Toast? = null

fun Application.showToast(text: String?) {
    if (text.isNullOrEmpty()) return
    Handler(Looper.getMainLooper()).post {
        lastToast?.cancel()
        lastToast = Toast.makeText(this, text, Toast.LENGTH_LONG).apply {
            show()
        }
    }
}

inline fun <reified T : FlutterPlugin> FlutterEngine.plugin(): T? {
    return plugins.get(T::class.java) as T?
}
