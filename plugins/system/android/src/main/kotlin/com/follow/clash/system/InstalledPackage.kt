package com.follow.clash.system

import org.json.JSONObject

/** As `Package` in `lib/models/package.dart` reads it. */
internal data class InstalledPackage(
    val packageName: String,
    val label: String,
    val system: Boolean,
    val internet: Boolean,
    val lastUpdateTime: Long,
) {
    fun json(): JSONObject = JSONObject()
        .put("packageName", packageName)
        .put("label", label)
        .put("system", system)
        .put("internet", internet)
        .put("lastUpdateTime", lastUpdateTime)
}
