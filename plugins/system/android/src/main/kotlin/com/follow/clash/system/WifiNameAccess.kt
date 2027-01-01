package com.follow.clash.system

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.edit
import com.follow.clash.system.generated.AndroidError
import com.follow.clash.system.generated.WifiNamePermission

private val FOREGROUND = listOf(
    Manifest.permission.ACCESS_FINE_LOCATION,
    Manifest.permission.ACCESS_COARSE_LOCATION,
)

private val BACKGROUND = listOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION)

/** Android 10 takes both in one dialog; later ones refuse that, and answer the second with a settings page. */
internal fun nextLocationQuestion(sdk: Int, foreground: Boolean, background: Boolean): List<String>? = when {
    !foreground -> if (sdk == Build.VERSION_CODES.Q) FOREGROUND + BACKGROUND else FOREGROUND
    sdk >= Build.VERSION_CODES.Q && !background -> BACKGROUND
    else -> null
}

// Android wants a rationale neither before the first question nor after a permanent refusal; how that
// moved across the question, and a refusal remembered from an earlier one, tell the two apart.
internal fun isRefusedForGood(rationaleBefore: Boolean, rationaleAfter: Boolean, refusedEarlier: Boolean): Boolean =
    !rationaleAfter && (rationaleBefore || refusedEarlier)

internal class WifiNameAccess(
    private val context: Context,
    private val requests: ActivityRequests,
    private val foregroundCode: Int,
    private val backgroundCode: Int,
) {
    private val refusals = context.getSharedPreferences("wifi_ssid_denied_permissions", Context.MODE_PRIVATE)

    fun check(): WifiNamePermission {
        look()
        return if (question() == null) WifiNamePermission.GRANTED else WifiNamePermission.DENIED
    }

    suspend fun request(): WifiNamePermission {
        val first = question() ?: return check()
        var rationales = ask(first)
        if (first == FOREGROUND && question() == BACKGROUND) rationales = ask(BACKGROUND)
        look()
        val missing = question()?.first() ?: return WifiNamePermission.GRANTED
        return refusal(missing, missing in rationales)
    }

    /** Answers which of [names] Android wanted a rationale for before the question. */
    private suspend fun ask(names: List<String>): Set<String> {
        val rationales = requests.activity?.let { activity -> names.filterTo(mutableSetOf()) { rationale(activity, it) } }
        val code = if (names == BACKGROUND) backgroundCode else foregroundCode
        if (requests.ask(code, names) !is Outcome.Answered) throw unavailable()
        return rationales.orEmpty()
    }

    private fun refusal(name: String, rationaleBefore: Boolean): WifiNamePermission {
        val rationaleAfter = rationale(requests.activity ?: throw unavailable(), name)
        val forGood = isRefusedForGood(rationaleBefore, rationaleAfter, refusals.getBoolean(name, false))
        if (rationaleBefore || rationaleAfter) refusals.edit { putBoolean(name, true) }
        return if (forGood) WifiNamePermission.PERMANENTLY_DENIED else WifiNamePermission.DENIED
    }

    private fun look() {
        LocationGrants.refresh()
        val granted = refusals.all.keys.filter(::holds)
        if (granted.isNotEmpty()) refusals.edit { granted.forEach(::remove) }
    }

    private fun question() = nextLocationQuestion(
        Build.VERSION.SDK_INT,
        foreground = holds(Manifest.permission.ACCESS_FINE_LOCATION),
        background = holds(Manifest.permission.ACCESS_BACKGROUND_LOCATION),
    )

    private fun holds(name: String) =
        ContextCompat.checkSelfPermission(context, name) == PackageManager.PERMISSION_GRANTED

    private fun rationale(activity: Activity, name: String) =
        ActivityCompat.shouldShowRequestPermissionRationale(activity, name)

    private fun unavailable() = AndroidError("UNAVAILABLE", "No activity to ask from")
}
