package agency.kumi.sumi.app.pro

import agency.kumi.sumi.app.reader.ProProduct
import agency.kumi.sumi.app.reader.PurchaseRecord
import android.app.Activity

/** A store in memory: it answers at once, and its purchase screen is [complete]d by the test. */
class FakeBillingGateway(
    var available: Boolean = true,
    var price: String? = "$6.99",
    val owned: MutableList<PurchaseRecord> = mutableListOf(),
) : BillingGateway {
    override var onPurchasesUpdated: ((PurchaseUpdate) -> Unit)? = null

    val acknowledged = mutableListOf<String>()
    var launches = 0
        private set

    override suspend fun connect(): Boolean = available

    override suspend fun proOffer(): ProOffer? = price?.let { ProOffer(it, ProProduct.ID) }

    override suspend fun purchases(): List<PurchaseRecord>? = if (available) owned.toList() else null

    override fun launchPurchase(activity: Activity, offer: ProOffer): Boolean {
        launches++
        return available
    }

    override suspend fun acknowledge(token: String): Boolean {
        acknowledged += token
        owned.replaceAll { if (it.token == token) it.copy(isAcknowledged = true) else it }
        return true
    }

    /** Ends the purchase screen as Google Play would after the user paid (or started a pending payment). */
    fun complete(state: PurchaseRecord.State = PurchaseRecord.State.PURCHASED) {
        val purchase = PurchaseRecord(listOf(ProProduct.ID), state, isAcknowledged = false, token = "token-${owned.size + 1}")
        owned += purchase
        onPurchasesUpdated?.invoke(PurchaseUpdate.Purchases(listOf(purchase)))
    }

    fun cancel() {
        onPurchasesUpdated?.invoke(PurchaseUpdate.Cancelled)
    }

    /** Google Play takes the purchase back (a refund): it is no longer listed. */
    fun refund() {
        owned.clear()
    }

    companion object {
        fun purchased(acknowledged: Boolean = true) =
            PurchaseRecord(listOf(ProProduct.ID), PurchaseRecord.State.PURCHASED, acknowledged, "token-0")
    }
}
