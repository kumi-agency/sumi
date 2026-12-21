package agency.kumi.sumi.app.pro

import agency.kumi.sumi.app.BuildConfig
import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.ProStatus
import agency.kumi.sumi.app.reader.PurchaseRecord
import android.app.Activity
import android.content.Context
import androidx.annotation.StringRes
import androidx.annotation.VisibleForTesting
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch

/**
 * SumiApp Pro in Google Play: its price, whether it is unlocked, buying it
 * and finding an earlier purchase. One store for the whole process; the
 * screens read its state.
 */
class ProStore(
    private val gateway: BillingGateway,
    private val buildUnlocked: Boolean,
    private val scope: CoroutineScope,
) {
    sealed interface Phase {
        data object Idle : Phase
        data object Loading : Phase
        data object Purchasing : Phase
        data class Message(@StringRes val text: Int) : Phase
    }

    var status: ProStatus by mutableStateOf(if (buildUnlocked) ProStatus.UNLOCKED_BY_BUILD else ProStatus.LOCKED)
        private set

    /** The price in the user's currency, once Google Play has given it. */
    var price: String? by mutableStateOf(null)
        private set

    var phase: Phase by mutableStateOf(Phase.Idle)
        private set

    val isUnlocked: Boolean get() = status.isUnlocked

    private var offer: ProOffer? = null

    init {
        gateway.onPurchasesUpdated = { update -> scope.launch { handle(update) } }
    }

    /** Asks Google Play for the price and this account's purchases. Called when the app starts and comes back. */
    fun refresh() {
        if (buildUnlocked) return
        scope.launch { load(showProgress = false) }
    }

    /** For someone who bought Pro and does not see it unlocked: asks Google Play again and says what it found. */
    fun restore() {
        if (buildUnlocked) return
        scope.launch {
            if (load(showProgress = true) && !status.isUnlocked) {
                phase = Phase.Message(R.string.pro_nothing_to_restore)
            }
        }
    }

    fun buy(activity: Activity) {
        val offer = offer ?: return
        if (phase == Phase.Purchasing || status.isUnlocked) return
        phase = Phase.Purchasing
        if (!gateway.launchPurchase(activity, offer)) phase = Phase.Message(R.string.pro_store_unavailable)
    }

    /** True when Google Play answered. */
    private suspend fun load(showProgress: Boolean): Boolean {
        if (phase == Phase.Loading || phase == Phase.Purchasing) return false
        if (showProgress || offer == null) phase = Phase.Loading
        if (!gateway.connect()) {
            phase = Phase.Message(R.string.pro_store_unavailable)
            return false
        }
        val purchases = gateway.purchases()
        if (purchases != null) apply(purchases)
        if (offer == null) {
            offer = gateway.proOffer()
            price = offer?.formattedPrice
        }
        phase = if (purchases == null || (offer == null && !status.isUnlocked)) {
            Phase.Message(R.string.pro_store_unavailable)
        } else {
            Phase.Idle
        }
        return purchases != null
    }

    private suspend fun handle(update: PurchaseUpdate) {
        when (update) {
            is PurchaseUpdate.Purchases -> {
                apply(update.purchases)
                phase = when (status) {
                    ProStatus.PENDING -> Phase.Message(R.string.pro_pending)
                    else -> Phase.Idle
                }
            }
            PurchaseUpdate.Cancelled -> phase = Phase.Idle
            PurchaseUpdate.AlreadyOwned -> {
                phase = Phase.Idle
                gateway.purchases()?.let { apply(it) }
            }
            is PurchaseUpdate.Failed -> phase = Phase.Message(R.string.pro_purchase_failed)
        }
    }

    private suspend fun apply(purchases: List<PurchaseRecord>) {
        status = ProStatus.resolve(buildUnlocked, purchases)
        for (purchase in ProStatus.toAcknowledge(purchases)) gateway.acknowledge(purchase.token)
    }

    companion object {
        @Volatile
        private var instance: ProStore? = null

        /** Makes the store for tests; the app uses Google Play. */
        @VisibleForTesting
        var gatewayFactory: (Context) -> BillingGateway = { PlayBillingGateway(it) }

        /** Unlocks Pro in tests as a build with `sumiProUnlocked=true` would. */
        @VisibleForTesting
        var buildUnlockedOverride: Boolean? = null

        fun get(context: Context): ProStore = instance ?: synchronized(this) {
            instance ?: ProStore(
                gatewayFactory(context.applicationContext),
                buildUnlockedOverride ?: BuildConfig.PRO_UNLOCKED,
                MainScope(),
            ).also { instance = it }
        }

        /** Forgets the store, so that the next [get] makes a new one (tests). */
        @VisibleForTesting
        fun reset() {
            instance = null
        }
    }
}
