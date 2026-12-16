package com.follow.clash.service.models

data class Traffic(
    val up: Long,
    val down: Long,
)

private val Long.formatBytes: String
    get() {
        val units = arrayOf("B", "KB", "MB", "GB", "TB")
        var value = toDouble()
        var unit = 0
        while (value >= 1024 && unit < units.lastIndex) {
            value /= 1024
            unit++
        }
        return if (unit == 0) {
            "${value.toLong()}${units[unit]}"
        } else {
            "%.1f${units[unit]}".format(value)
        }
    }

val Traffic.speedText: String
    get() = "${up.formatBytes}/s↑  ${down.formatBytes}/s↓"

// The status chip holds only a few characters, so it drops the trailing "B".
private val chipUnits = arrayOf("B", "K", "M", "G", "T")

private val Long.chipBytes: String
    get() {
        var value = toDouble()
        var unit = 0
        while (value >= 1024 && unit < chipUnits.lastIndex) {
            value /= 1024
            unit++
        }
        val text = if (unit == 0) value.toLong().toString() else "%.0f".format(value)
        return "$text${chipUnits[unit]}"
    }

val Traffic.chipSpeedText: String
    get() = "${(up + down).chipBytes}/s"
