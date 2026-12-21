package agency.kumi.sumi.app.pro

import agency.kumi.sumi.app.R
import agency.kumi.sumi.app.reader.ProStatus
import agency.kumi.sumi.app.reader.PurchaseRecord
import android.app.Activity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner

/** [ProStore] against a store in memory. Robolectric only provides an activity for the purchase screen. */
@RunWith(RobolectricTestRunner::class)
class ProStoreTest {
    private val activity: Activity by lazy { Robolectric.buildActivity(Activity::class.java).setup().get() }

    // The fake answers at once, so everything runs before each call returns.
    private fun store(gateway: FakeBillingGateway, buildUnlocked: Boolean = false) =
        ProStore(gateway, buildUnlocked, CoroutineScope(Dispatchers.Unconfined))

    @Test
    fun loadsThePriceAndStaysLocked() {
        val store = store(FakeBillingGateway())
        store.refresh()
        assertEquals("$6.99", store.price)
        assertEquals(ProStatus.LOCKED, store.status)
        assertEquals(ProStore.Phase.Idle, store.phase)
    }

    @Test
    fun buyingUnlocksProAndAcknowledgesThePurchase() {
        val gateway = FakeBillingGateway()
        val store = store(gateway)
        store.refresh()
        store.buy(activity)
        assertEquals(ProStore.Phase.Purchasing, store.phase)
        assertEquals(1, gateway.launches)

        gateway.complete()
        assertEquals(ProStatus.PURCHASED, store.status)
        assertEquals(ProStore.Phase.Idle, store.phase)
        assertEquals(listOf("token-1"), gateway.acknowledged)
    }

    @Test
    fun cancellingThePurchaseScreenChangesNothing() {
        val gateway = FakeBillingGateway()
        val store = store(gateway)
        store.refresh()
        store.buy(activity)
        gateway.cancel()
        assertEquals(ProStatus.LOCKED, store.status)
        assertEquals(ProStore.Phase.Idle, store.phase)
    }

    @Test
    fun aPendingPaymentSaysSoAndUnlocksLater() {
        val gateway = FakeBillingGateway()
        val store = store(gateway)
        store.refresh()
        store.buy(activity)
        gateway.complete(PurchaseRecord.State.PENDING)
        assertEquals(ProStatus.PENDING, store.status)
        assertEquals(ProStore.Phase.Message(R.string.pro_pending), store.phase)
        assertTrue(gateway.acknowledged.isEmpty())

        // The payment completes while the app is away; it asks again when it comes back.
        gateway.owned.replaceAll { it.copy(state = PurchaseRecord.State.PURCHASED) }
        store.refresh()
        assertEquals(ProStatus.PURCHASED, store.status)
        assertEquals(listOf("token-1"), gateway.acknowledged)
    }

    @Test
    fun findsAnEarlierPurchaseAndLosesItAfterARefund() {
        val gateway = FakeBillingGateway(owned = mutableListOf(FakeBillingGateway.purchased()))
        val store = store(gateway)
        store.refresh()
        assertEquals(ProStatus.PURCHASED, store.status)
        assertTrue("an acknowledged purchase is left alone", gateway.acknowledged.isEmpty())

        gateway.refund()
        store.refresh()
        assertEquals(ProStatus.LOCKED, store.status)
    }

    @Test
    fun restoreSaysWhenThereIsNothingToRestore() {
        val store = store(FakeBillingGateway())
        store.restore()
        assertEquals(ProStore.Phase.Message(R.string.pro_nothing_to_restore), store.phase)
    }

    @Test
    fun saysWhenGooglePlayIsNotAvailable() {
        val gateway = FakeBillingGateway(available = false)
        val store = store(gateway)
        store.refresh()
        assertNull(store.price)
        assertEquals(ProStore.Phase.Message(R.string.pro_store_unavailable), store.phase)

        gateway.available = true
        store.refresh()
        assertEquals("$6.99", store.price)
        assertEquals(ProStore.Phase.Idle, store.phase)
    }

    @Test
    fun theBuildSwitchUnlocksProWithoutGooglePlay() {
        val gateway = FakeBillingGateway(available = false)
        val store = store(gateway, buildUnlocked = true)
        store.refresh()
        assertEquals(ProStatus.UNLOCKED_BY_BUILD, store.status)
        assertEquals(ProStore.Phase.Idle, store.phase)
    }
}
