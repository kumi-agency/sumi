package agency.kumi.sumi.app.pro

import agency.kumi.sumi.app.reader.PurchaseRecord
import android.app.Activity

/** The Pro product as the store offers it to this user. */
class ProOffer(
    /** The price in the user's currency, as Google Play formats it ("$6.99"). */
    val formattedPrice: String,
    /** What the store needs to start the purchase. */
    val handle: Any,
)

/** What came back from the store's purchase screen. */
sealed interface PurchaseUpdate {
    data class Purchases(val purchases: List<PurchaseRecord>) : PurchaseUpdate
    data object Cancelled : PurchaseUpdate

    /** Google Play says this account owns Pro already. */
    data object AlreadyOwned : PurchaseUpdate
    data class Failed(val code: Int) : PurchaseUpdate
}

/**
 * The store, behind an interface so that [ProStore] can be tested without
 * Google Play. [PlayBillingGateway] is the real one.
 */
interface BillingGateway {
    /** Called on the main thread when a purchase screen ends or a purchase changes. */
    var onPurchasesUpdated: ((PurchaseUpdate) -> Unit)?

    /** Connects to the store. False when billing is not available on this device. */
    suspend fun connect(): Boolean

    /** The Pro product, or `null` when the store does not offer it. */
    suspend fun proOffer(): ProOffer?

    /** The purchases this account owns, or `null` when the store could not be asked. */
    suspend fun purchases(): List<PurchaseRecord>?

    /** Opens the store's purchase screen. False when it could not be opened. */
    fun launchPurchase(activity: Activity, offer: ProOffer): Boolean

    suspend fun acknowledge(token: String): Boolean
}
