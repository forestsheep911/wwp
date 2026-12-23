package local.wwp.cinema

import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.datasource.BaseDataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.exoplayer.hls.HlsMediaSource
import androidx.media3.exoplayer.source.MediaSource
import java.io.ByteArrayInputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL

internal class ExpiredMediaAddress : IOException("Media address rejected")

private class DirectLoadPolicy : androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy() {
    override fun getRetryDelayMsFor(info: androidx.media3.exoplayer.upstream.LoadErrorHandlingPolicy.LoadErrorInfo): Long =
        if (info.exception is ExpiredMediaAddress) C.TIME_UNSET else super.getRetryDelayMsFor(info)
}

// ExoPlayer sees only an opaque URI. Range retries reuse this grant and cannot redirect cookies.
internal class MediaGrant(private val url: URL, private val headers: Map<String, String>,
                          private val hls: Boolean = false) {
    private val downloaded = java.util.concurrent.atomic.AtomicLong()
    fun receivedBytes(): Long = downloaded.get()

    private val handle = Uri.parse(if (hls) "wwp://playback/index.m3u8" else "wwp://playback/current")
    private val fragment = Regex("init[.]mp4|segment-[0-9]{5}[.]m4s")

    fun source(): MediaSource {
        val item = MediaItem.fromUri(handle)
        return if (hls) HlsMediaSource.Factory(androidx.media3.datasource.DataSource.Factory { Stream() }).createMediaSource(item)
        else ProgressiveMediaSource.Factory { Stream() }.setLoadErrorHandlingPolicy(DirectLoadPolicy()).createMediaSource(item)
    }

    // The WWP VOD manifest signs each sibling with the same query as the playlist.
    // Never hand credentials to the decoder or follow an arbitrary manifest address.
    private fun resolve(uri: Uri): URL {
        if (uri == handle) return url
        val name = uri.lastPathSegment.orEmpty()
        if (!hls || !fragment.matches(name) || uri.toString() != "wwp://playback/$name")
            throw IOException("Unsupported HLS resource")
        return URL(url, name + (url.query?.let { "?$it" } ?: ""))
    }

    private fun manifest(http: HttpURLConnection): InputStream {
        val data = http.inputStream.use { input ->
            val bytes = java.io.ByteArrayOutputStream()
            val block = ByteArray(8192)
            while (true) {
                val count = input.read(block)
                if (count < 0) break
                if (bytes.size() + count > 4 * 1024 * 1024) throw IOException("Playlist too large")
                bytes.write(block, 0, count)
            }
            bytes.toString("UTF-8")
        }
        if (!data.startsWith("#EXTM3U")) throw IOException("Unexpected playlist")
        val clean = data.lineSequence().joinToString("\n") { line ->
            when {
                line.startsWith("#EXT-X-MAP:URI=\"init.mp4") -> "#EXT-X-MAP:URI=\"init.mp4\""
                line.contains("URI=") -> throw IOException("Unsupported HLS reference")
                line.startsWith("#") || line.isBlank() -> line
                fragment.matches(line.substringBefore('?')) -> line.substringBefore('?')
                else -> throw IOException("Unexpected segment")
            }
        }.toByteArray()
        return ByteArrayInputStream(clean)
    }

    private inner class Stream : BaseDataSource(true) {
        private var connection: HttpURLConnection? = null
        private var input: InputStream? = null
        private var remaining = C.LENGTH_UNSET.toLong()
        private var current = handle
        override fun getUri() = current
        private fun connect(initial: URL, from: Long, end: String): HttpURLConnection {
            var target = initial
            repeat(5) { hop ->
                val http = target.openConnection() as HttpURLConnection
                connection = http
                http.instanceFollowRedirects = false
                http.connectTimeout = 12000
                http.readTimeout = 18000
                http.useCaches = false
                headers.forEach { (name,value) -> http.setRequestProperty(name, value) }
                http.setRequestProperty("Accept-Encoding", "identity")
                if (!hls || from > 0 || end.isNotEmpty()) http.setRequestProperty("Range", "bytes=$from-$end")
                if (http.responseCode !in listOf(301, 302, 303, 307, 308)) return http
                val location = http.getHeaderField("Location")
                http.disconnect()
                connection = null
                if (hop == 4 || hls || headers.isNotEmpty() || location.isNullOrBlank())
                    throw IOException("Invalid media redirect")
                val next = runCatching { target.toURI().resolve(location) }.getOrNull()
                    ?: throw IOException("Invalid media redirect")
                val local = BuildConfig.CATALOG_TEST && initial.host == "127.0.0.1" &&
                    next.host == initial.host && next.port == initial.port && next.scheme == "http"
                val host = next.host?.lowercase().orEmpty()
                val allowed = host == initial.host.lowercase() || host.endsWith(".notion.so") ||
                    host.endsWith(".notion.site") || host.endsWith(".notion-static.com") ||
                    host.endsWith(".notionusercontent.com") ||
                    (host.startsWith("prod-files-secure.s3.") && host.endsWith(".amazonaws.com"))
                if (next.userInfo != null || next.fragment != null || (!local &&
                    (next.scheme != "https" || !allowed || next.port !in listOf(-1, 443))))
                    throw IOException("Disallowed media redirect")
                target = next.toURL()
            }
            throw IOException("Too many media redirects")
        }

        override fun open(dataSpec: DataSpec): Long {
            transferInitializing(dataSpec)
            current = dataSpec.uri
            val from = dataSpec.position
            val end = if (dataSpec.length == C.LENGTH_UNSET.toLong()) "" else (from + dataSpec.length - 1).toString()
            val http = connect(resolve(current), from, end)
            when (http.responseCode) {
                206 -> if (http.getHeaderField("Content-Range")?.startsWith("bytes $from-") != true)
                    throw IOException("Invalid media range")
                200 -> if (from != 0L) throw IOException("Seeking unsupported")
                401, 403, 410 -> throw ExpiredMediaAddress()
                else -> throw IOException("Media request failed")
            }
            remaining = if (dataSpec.length >= 0) dataSpec.length else http.contentLengthLong
            input = if (hls && current == handle) manifest(http).also { remaining = it.available().toLong() } else http.inputStream
            transferStarted(dataSpec)
            return remaining
        }
        override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
            if (length == 0) return 0
            if (remaining == 0L) return C.RESULT_END_OF_INPUT
            val count = if (remaining < 0) length else minOf(length.toLong(), remaining).toInt()
            val n = requireNotNull(input).read(buffer,offset,count)
            if (n < 0 && remaining > 0) throw IOException("Incomplete media")
            if (n > 0) {
                if (remaining > 0) remaining -= n
                if (!hls || current != handle) downloaded.addAndGet(n.toLong())
                bytesTransferred(n)
            }
            return n
        }
        override fun close() {
            try { input?.close() } finally {
                connection?.disconnect()
                connection = null
                if (input != null) { input = null; transferEnded() }
            }
        }
    }
}
