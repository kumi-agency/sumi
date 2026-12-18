package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.DataUrl
import agency.kumi.sumi.app.reader.readAtMost
import agency.kumi.sumi.compose.SumiImage
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private sealed interface ImageState {
    data object Loading : ImageState

    class Loaded(val bitmap: ImageBitmap) : ImageState

    data object Failed : ImageState
}

/**
 * An image of a document: web images over HTTPS and `data:` URLs. Images
 * that cannot be shown, including files next to the document, which the
 * app is given no access to, show their alternative text.
 */
@Composable
fun DocumentImage(image: SumiImage, modifier: Modifier) {
    val density = LocalDensity.current
    val maxWidth = with(density) { LocalConfiguration.current.screenWidthDp.dp.roundToPx() }.coerceIn(256, 2048)
    var state by remember(image.url, maxWidth) { mutableStateOf<ImageState>(ImageState.Loading) }
    LaunchedEffect(image.url, maxWidth) {
        val bitmap = DocumentImages.load(image.url, maxWidth)
        state = if (bitmap != null) ImageState.Loaded(bitmap.asImageBitmap()) else ImageState.Failed
    }
    when (val shown = state) {
        ImageState.Loading -> Box(modifier)
        is ImageState.Loaded -> {
            val bitmap = shown.bitmap
            Image(
                bitmap = bitmap,
                // The modifier from Sumi carries the alternative text.
                contentDescription = null,
                contentScale = ContentScale.Fit,
                modifier = modifier
                    .wrapContentWidth(Alignment.Start)
                    // One image pixel per dp, as browsers draw images.
                    .widthIn(max = bitmap.width.dp)
                    .aspectRatio(bitmap.width.toFloat() / bitmap.height),
            )
        }
        ImageState.Failed -> Text(
            image.alt.ifBlank { stringResource(R.string.image) },
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
            modifier = modifier,
        )
    }
}

/** Loads and caches the images of documents. */
object DocumentImages {
    private const val MAX_BYTES = 20 * 1024 * 1024
    private const val MAX_HEIGHT = 8192

    private val cache = object : LruCache<String, Bitmap>((Runtime.getRuntime().maxMemory() / 8).toInt()) {
        override fun sizeOf(key: String, value: Bitmap): Int = value.byteCount
    }

    /** The image at [url], at most about [maxWidth] pixels wide, or `null` when it cannot be shown. */
    suspend fun load(url: String, maxWidth: Int): Bitmap? {
        val key = "$maxWidth $url"
        cache.get(key)?.let { return it }
        val bitmap = withContext(Dispatchers.IO) {
            try {
                bytes(url)?.let { decode(it, maxWidth) }
            } catch (e: Exception) {
                null
            } catch (e: OutOfMemoryError) {
                null
            }
        }
        if (bitmap != null) cache.put(key, bitmap)
        return bitmap
    }

    private fun bytes(url: String): ByteArray? = when (url.substringBefore(':').lowercase()) {
        "https" -> download(url)
        "data" -> DataUrl.bytes(url)
        else -> null
    }

    private fun download(url: String): ByteArray? {
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 10_000
            connection.readTimeout = 20_000
            connection.setRequestProperty("Accept", "image/*")
            if (connection.responseCode != HttpURLConnection.HTTP_OK) return null
            if (connection.contentLengthLong > MAX_BYTES) return null
            return connection.inputStream.use { it.readAtMost(MAX_BYTES) }
        } finally {
            connection.disconnect()
        }
    }

    private fun decode(bytes: ByteArray, maxWidth: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= maxWidth || bounds.outHeight / sample > MAX_HEIGHT) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
    }
}
