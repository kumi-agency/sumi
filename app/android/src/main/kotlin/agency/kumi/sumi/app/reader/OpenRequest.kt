package agency.kumi.sumi.app.reader

import android.content.Intent
import android.net.Uri
import androidx.core.content.IntentCompat

/** What another app asked the reader to show. */
sealed interface OpenRequest {
    /** A file, by its content URI. */
    data class Document(val uri: Uri) : OpenRequest

    /** Text shared as it is, with the subject it was shared with, if any. */
    data class Text(val text: String, val title: String?) : OpenRequest

    companion object {
        /** The request [intent] makes: Open with (`VIEW`) or Share (`SEND`). `null` for anything else. */
        fun from(intent: Intent?): OpenRequest? {
            intent ?: return null
            return when (intent.action) {
                Intent.ACTION_VIEW -> intent.data?.let(::Document)
                Intent.ACTION_SEND -> {
                    val stream = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
                    if (stream != null) return Document(stream)
                    val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
                    if (text.isNullOrBlank()) return null
                    Text(text, intent.getStringExtra(Intent.EXTRA_SUBJECT)?.takeIf { it.isNotBlank() })
                }
                else -> null
            }
        }
    }
}
