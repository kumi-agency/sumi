package agency.kumi.sumi.demo

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
                val context = LocalContext.current
                val reply = remember { DemoContent.reply(context) }
                var page by rememberSaveable { mutableIntStateOf(0) }
                Scaffold { padding ->
                    Column(Modifier.padding(padding)) {
                        TabRow(selectedTabIndex = page) {
                            Tab(page == 0, onClick = { page = 0 }, text = { Text("Streaming") })
                            Tab(page == 1, onClick = { page = 1 }, text = { Text("Long document") })
                        }
                        when (page) {
                            0 -> StreamingPage(reply)
                            else -> LongDocumentPage(reply)
                        }
                    }
                }
            }
        }
    }
}
