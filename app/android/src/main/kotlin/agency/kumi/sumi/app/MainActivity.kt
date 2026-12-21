package agency.kumi.sumi.app

import agency.kumi.sumi.app.pro.ProStore
import agency.kumi.sumi.app.reader.OpenRequest
import agency.kumi.sumi.app.ui.SumiApp
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels

class MainActivity : ComponentActivity() {
    private val viewModel: ReaderViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        viewModel.start(OpenRequest.from(intent), restored = savedInstanceState != null)
        val pro = ProStore.get(this)
        // Purchases made on another device, approved later or refunded.
        pro.refresh()
        setContent { SumiApp(viewModel, pro) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        OpenRequest.from(intent)?.let { viewModel.open(it, fromOtherApp = true) }
    }

    override fun onRestart() {
        super.onRestart()
        // The file may have changed while another app was in front.
        viewModel.reload()
        ProStore.get(this).refresh()
    }
}
