package agency.kumi.sumi.app.reader

import android.net.Uri

/**
 * Finds images next to a document of an opened folder, such as
 * `![](images/a.png)`.
 */
class LocalImages(
    /** The document the image links are written in; images of different documents are told apart by it. */
    val base: String,
    private val find: (String) -> Uri?,
) {
    /** The content URI of the image [url], or `null` when it is not a file of the folder. Blocks. */
    fun uri(url: String): Uri? = find(url)

    override fun equals(other: Any?): Boolean = other is LocalImages && other.base == base

    override fun hashCode(): Int = base.hashCode()
}
