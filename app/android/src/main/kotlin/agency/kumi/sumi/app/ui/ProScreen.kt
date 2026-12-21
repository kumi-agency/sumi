package agency.kumi.sumi.app.ui

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.pro.ProStore
import agency.kumi.sumi.app.reader.ProFeature
import agency.kumi.sumi.app.reader.ProStatus
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Create
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** What SumiApp Pro adds, its price and the button to buy it. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProScreen(store: ProStore, onBack: () -> Unit) {
    val activity = LocalContext.current.findActivity()
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.pro_title)) },
                navigationIcon = {
                    IconButton(onClick = onBack, modifier = Modifier.testTag("pro-back")) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.back))
                    }
                },
            )
        },
    ) { padding ->
        Column(
            Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState()),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(
                Modifier.widthIn(max = 560.dp).fillMaxWidth().padding(24.dp),
                verticalArrangement = Arrangement.spacedBy(20.dp),
            ) {
                Text(stringResource(R.string.pro_intro), style = MaterialTheme.typography.bodyLarge)
                for (feature in ProFeature.entries) FeatureRow(feature)
                PurchaseSection(store, activity)
            }
        }
    }
}

@Composable
private fun FeatureRow(feature: ProFeature) {
    val (icon: ImageVector, title: Int, detail: Int) = when (feature) {
        ProFeature.TABS_AND_WINDOWS -> Triple(Icons.AutoMirrored.Filled.List, R.string.pro_feature_tabs, R.string.pro_feature_tabs_detail)
        ProFeature.FOLDER_SEARCH -> Triple(Icons.Filled.Search, R.string.pro_feature_search, R.string.pro_feature_search_detail)
        ProFeature.CUSTOM_THEMES -> Triple(Icons.Filled.Create, R.string.pro_feature_themes, R.string.pro_feature_themes_detail)
        ProFeature.EXPORT -> Triple(Icons.Filled.Share, R.string.pro_feature_export, R.string.pro_feature_export_detail)
    }
    Row(horizontalArrangement = Arrangement.spacedBy(16.dp), modifier = Modifier.semantics(mergeDescendants = true) {}) {
        Icon(icon, contentDescription = null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(24.dp))
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(stringResource(title), style = MaterialTheme.typography.titleMedium)
            Text(
                stringResource(detail),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun PurchaseSection(store: ProStore, activity: Activity?) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        when (store.status) {
            ProStatus.PURCHASED -> Unlocked(stringResource(R.string.pro_unlocked))
            ProStatus.UNLOCKED_BY_BUILD -> Unlocked(stringResource(R.string.pro_unlocked_by_build))
            ProStatus.LOCKED, ProStatus.PENDING -> {
                val price = store.price
                when {
                    price != null -> Button(
                        onClick = { activity?.let(store::buy) },
                        enabled = activity != null && store.phase != ProStore.Phase.Purchasing &&
                            store.status != ProStatus.PENDING,
                        modifier = Modifier.fillMaxWidth().testTag("pro-buy"),
                    ) {
                        Text(stringResource(R.string.pro_buy, price))
                    }
                    store.phase == ProStore.Phase.Loading ->
                        CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally))
                    else -> Button(onClick = store::refresh, modifier = Modifier.testTag("pro-retry")) {
                        Text(stringResource(R.string.pro_try_again))
                    }
                }
                Text(
                    stringResource(R.string.pro_terms),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                TextButton(
                    onClick = store::restore,
                    enabled = store.phase != ProStore.Phase.Loading && store.phase != ProStore.Phase.Purchasing,
                    modifier = Modifier.testTag("pro-restore"),
                ) {
                    Text(stringResource(R.string.pro_restore))
                }
            }
        }
        when (val phase = store.phase) {
            is ProStore.Phase.Message -> Text(
                stringResource(phase.text),
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.testTag("pro-message"),
            )
            else -> if (store.status == ProStatus.PENDING) {
                Text(
                    stringResource(R.string.pro_pending),
                    style = MaterialTheme.typography.bodyMedium,
                    modifier = Modifier.testTag("pro-message"),
                )
            }
        }
    }
}

@Composable
private fun Unlocked(text: String) {
    Row(
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.testTag("pro-unlocked").semantics(mergeDescendants = true) {},
    ) {
        Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
        Text(text, style = MaterialTheme.typography.titleMedium)
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}
