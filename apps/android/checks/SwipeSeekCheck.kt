package local.wwp.cinema

fun main() {
    val durations = listOf(1, 24, 45, 100, 180, 200, 254, 255, 256, 300, 1200, 3600, 7200)
    for (seconds in durations) {
        val duration = seconds * 1000L
        for (minutes in SwipeSeek.choices) {
            val cap = minOf(duration * 3 / 5, minutes * 60_000L)
            var previous = 0L
            for (x in 0..1024) {
                fun jump(dx: Int) = SwipeSeek.offsetMs(dx.toDouble(), 1024.0, duration, minutes)
                val current = jump(x)
                check(current in previous..cap) { "$seconds s, $minutes min, x=$x: $current outside $previous..$cap" }
                check(current == -jump(-x))
                if (x <= 20) check(current == 0L)
                if (x >= 871) check(current == cap)
                previous = current
            }
        }
    }
    check(SwipeSeek.offsetMs(880.0, 1000.0, 100_000L) == 60_000L)
    check(SwipeSeek.offsetMs(880.0, 1000.0, 7_200_000L) == 2_160_000L)
    println("PASS ${durations.size} durations × ${SwipeSeek.choices.size} limits × 1025 positions in both directions")
}
