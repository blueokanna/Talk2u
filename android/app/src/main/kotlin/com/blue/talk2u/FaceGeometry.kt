package com.blue.talk2u

/** Maps a normalized detector box into the mirrored, display-oriented view.
 * ML Kit already rotates its coordinates. Camera2 supplies sensor coordinates. */
internal fun mirroredFace(
    left: Double, top: Double, right: Double, bottom: Double, rotation: Int, smile: Float? = null,
): Map<String, Double>? {
    val l = left.coerceIn(0.0, 1.0)
    val r = right.coerceIn(0.0, 1.0)
    val t = top.coerceIn(0.0, 1.0)
    val b = bottom.coerceIn(0.0, 1.0)
    if (l >= r || t >= b) return null
    val x = (l + r) / 2
    val y = (t + b) / 2
    val (screenX, screenY) = when (rotation) {
        0 -> (1 - x) to y
        90 -> y to x
        180 -> x to (1 - y)
        270 -> (1 - y) to (1 - x)
        else -> return null
    }
    return buildMap {
        put("centerX", screenX)
        put("centerY", screenY)
        put("area", (r - l) * (b - t))
        if (smile != null) put("smile", smile.toDouble())
    }
}
