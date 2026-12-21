package agency.kumi.sumi.app

import agency.kumi.sumi.app.reader.ProProduct
import agency.kumi.sumi.app.reader.ProStatus
import agency.kumi.sumi.app.reader.PurchaseRecord
import agency.kumi.sumi.app.reader.PurchaseRecord.State
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ProAccessTest {
    private fun purchase(state: State, product: String = ProProduct.ID, acknowledged: Boolean = true, token: String = "t") =
        PurchaseRecord(listOf(product), state, acknowledged, token)

    @Test
    fun lockedWithoutAPurchase() {
        assertEquals(ProStatus.LOCKED, ProStatus.resolve(false, emptyList()))
        assertFalse(ProStatus.LOCKED.isUnlocked)
    }

    @Test
    fun aCompletedPurchaseUnlocksPro() {
        val status = ProStatus.resolve(false, listOf(purchase(State.PURCHASED)))
        assertEquals(ProStatus.PURCHASED, status)
        assertTrue(status.isUnlocked)
    }

    @Test
    fun aPendingPurchaseDoesNotUnlockProYet() {
        val status = ProStatus.resolve(false, listOf(purchase(State.PENDING)))
        assertEquals(ProStatus.PENDING, status)
        assertFalse(status.isUnlocked)
    }

    @Test
    fun otherProductsAndStatesDoNotUnlockPro() {
        assertEquals(ProStatus.LOCKED, ProStatus.resolve(false, listOf(purchase(State.PURCHASED, product = "other"))))
        assertEquals(ProStatus.LOCKED, ProStatus.resolve(false, listOf(purchase(State.OTHER))))
    }

    @Test
    fun theBuildSwitchUnlocksProWithoutAPurchase() {
        assertEquals(ProStatus.UNLOCKED_BY_BUILD, ProStatus.resolve(true, emptyList()))
        assertTrue(ProStatus.UNLOCKED_BY_BUILD.isUnlocked)
    }

    @Test
    fun onlyCompletedUnacknowledgedProPurchasesAreAcknowledged() {
        val purchases = listOf(
            purchase(State.PURCHASED, acknowledged = false, token = "new"),
            purchase(State.PURCHASED, acknowledged = true, token = "done"),
            purchase(State.PENDING, acknowledged = false, token = "pending"),
            purchase(State.PURCHASED, product = "other", acknowledged = false, token = "other"),
        )
        assertEquals(listOf("new"), ProStatus.toAcknowledge(purchases).map { it.token })
    }
}
