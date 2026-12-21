package agency.kumi.sumi.app.pro

import agency.kumi.sumi.app.reader.ProProduct
import agency.kumi.sumi.app.reader.PurchaseRecord
import android.app.Activity
import android.content.Context
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClient.ProductType
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume

/** Google Play Billing (Play Billing Library 8). */
class PlayBillingGateway(context: Context) : BillingGateway {
    override var onPurchasesUpdated: ((PurchaseUpdate) -> Unit)? = null

    private val client: BillingClient = BillingClient.newBuilder(context.applicationContext)
        .setListener { result, purchases -> onPurchasesUpdated?.invoke(update(result, purchases)) }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        // The library connects again by itself when Google Play drops the
        // connection.
        .enableAutoServiceReconnection()
        .build()

    private var ready = false
    private var attempt: CompletableDeferred<Boolean>? = null

    override suspend fun connect(): Boolean {
        if (ready) return true
        // Callers that come while a connection is being made wait for it; a
        // failed one is tried again by the next caller.
        attempt?.let { return it.await() }
        val current = CompletableDeferred<Boolean>()
        attempt = current
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(billingResult: BillingResult) {
                val ok = billingResult.responseCode == BillingResponseCode.OK
                if (ok) ready = true
                if (attempt === current) attempt = null
                current.complete(ok)
            }

            override fun onBillingServiceDisconnected() {
                // Reconnecting is left to the library.
            }
        })
        return current.await()
    }

    override suspend fun proOffer(): ProOffer? {
        val params = QueryProductDetailsParams.newBuilder()
            .setProductList(
                listOf(
                    QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(ProProduct.ID)
                        .setProductType(ProductType.INAPP)
                        .build(),
                ),
            )
            .build()
        val details: ProductDetails? = suspendCancellableCoroutine { continuation ->
            client.queryProductDetailsAsync(params) { billingResult, result ->
                val found = if (billingResult.responseCode == BillingResponseCode.OK) {
                    result.productDetailsList.firstOrNull { it.productId == ProProduct.ID }
                } else {
                    null
                }
                continuation.resume(found)
            }
        }
        val price = details?.oneTimePurchaseOfferDetails?.formattedPrice ?: return null
        return ProOffer(price, details)
    }

    override suspend fun purchases(): List<PurchaseRecord>? {
        val params = QueryPurchasesParams.newBuilder().setProductType(ProductType.INAPP).build()
        return suspendCancellableCoroutine { continuation ->
            client.queryPurchasesAsync(params) { billingResult, purchases ->
                continuation.resume(
                    if (billingResult.responseCode == BillingResponseCode.OK) purchases.map(::record) else null,
                )
            }
        }
    }

    override fun launchPurchase(activity: Activity, offer: ProOffer): Boolean {
        val details = offer.handle as ProductDetails
        val params = BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(
                listOf(BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(details).build()),
            )
            .build()
        return client.launchBillingFlow(activity, params).responseCode == BillingResponseCode.OK
    }

    override suspend fun acknowledge(token: String): Boolean {
        val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build()
        return suspendCancellableCoroutine { continuation ->
            client.acknowledgePurchase(params) { billingResult ->
                continuation.resume(billingResult.responseCode == BillingResponseCode.OK)
            }
        }
    }

    private fun update(result: BillingResult, purchases: List<Purchase>?): PurchaseUpdate = when (result.responseCode) {
        BillingResponseCode.OK -> PurchaseUpdate.Purchases(purchases.orEmpty().map(::record))
        BillingResponseCode.USER_CANCELED -> PurchaseUpdate.Cancelled
        BillingResponseCode.ITEM_ALREADY_OWNED -> PurchaseUpdate.AlreadyOwned
        else -> PurchaseUpdate.Failed(result.responseCode)
    }

    private fun record(purchase: Purchase) = PurchaseRecord(
        products = purchase.products,
        state = when (purchase.purchaseState) {
            Purchase.PurchaseState.PURCHASED -> PurchaseRecord.State.PURCHASED
            Purchase.PurchaseState.PENDING -> PurchaseRecord.State.PENDING
            else -> PurchaseRecord.State.OTHER
        },
        isAcknowledged = purchase.isAcknowledged,
        token = purchase.purchaseToken,
    )
}
