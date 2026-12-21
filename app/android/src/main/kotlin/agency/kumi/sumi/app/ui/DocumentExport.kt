package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.reader.ReaderDocument
import agency.kumi.sumi.ffi.renderHtml
import android.content.Context
import android.print.PrintAttributes
import android.print.PrintManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.staticCompositionLocalOf

/**
 * Export of the document being read (SumiApp Pro), as the reader's menu
 * offers it: to an HTML file, or to the system's print dialog, which also
 * saves PDF files.
 */
class DocumentExport(
    val exportHtml: (ReaderDocument) -> Unit,
    val print: (ReaderDocument) -> Unit,
)

/** The export the reader's menu offers; `null` hides it. */
val LocalDocumentExport = staticCompositionLocalOf<DocumentExport?> { null }

/** The exported file's name: the document's, with [extension] in place of its own. */
fun exportFileName(title: String, extension: String): String =
    title.substringBeforeLast('.').ifBlank { title } + "." + extension

/** Prints a document as the HTML export lays it out, light on paper, through a web view off screen. */
object DocumentPrinter {
    // The web view must live until the print dialog has read it; the next
    // print lets it go.
    private var pending: WebView? = null

    fun print(context: Context, document: ReaderDocument) {
        val name = exportFileName(document.title, "pdf").removeSuffix(".pdf")
        val html = renderHtml(document.markdown, name, forPrint = true)
        val view = WebView(context)
        pending = view
        view.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView, url: String?) {
                val manager = context.getSystemService(Context.PRINT_SERVICE) as PrintManager
                manager.print(name, view.createPrintDocumentAdapter(name), PrintAttributes.Builder().build())
            }
        }
        // Links to images next to the file stay relative; the page itself
        // loads nothing from the network but the web images it shows.
        view.loadDataWithBaseURL(null, html, "text/html", "utf-8", null)
    }
}
