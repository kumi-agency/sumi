package agency.kumi.sumi.app

import agency.kumi.sumi.app.pro.FakeBillingGateway
import agency.kumi.sumi.app.pro.ProStore
import android.content.Context
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** The SumiApp Pro screen, buying from a store in memory in place of Google Play. */
@RunWith(AndroidJUnit4::class)
class ProAppTest {
    @get:Rule
    val compose = createEmptyComposeRule()

    private val context: Context get() = ApplicationProvider.getApplicationContext()
    private lateinit var gateway: FakeBillingGateway

    @Before
    fun useAStoreInMemory() {
        gateway = FakeBillingGateway()
        ProStore.reset()
        ProStore.buildUnlockedOverride = null
        ProStore.gatewayFactory = { gateway }
    }

    private fun string(id: Int, vararg args: Any): String = context.getString(id, *args)

    private fun waitForTag(tag: String) {
        compose.waitUntil(10_000) { compose.onAllNodes(hasTestTag(tag)).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test
    fun listsTheFeaturesAndBuysPro() {
        ActivityScenario.launch(MainActivity::class.java).use {
            compose.onNodeWithContentDescription(string(R.string.pro_title)).performClick()
            for (title in listOf(R.string.pro_feature_tabs, R.string.pro_feature_search, R.string.pro_feature_themes, R.string.pro_feature_export)) {
                compose.waitUntil(10_000) { compose.onAllNodes(hasText(string(title), substring = true)).fetchSemanticsNodes().isNotEmpty() }
            }
            waitForTag("pro-buy")
            compose.onNodeWithText(string(R.string.pro_buy, "$6.99")).performScrollTo().assertIsDisplayed().performClick()
            assertEquals(1, gateway.launches)

            gateway.complete()
            waitForTag("pro-unlocked")
            compose.onNodeWithTag("pro-buy").assertDoesNotExist()
            assertEquals(listOf("token-1"), gateway.acknowledged)

            // Back to the home screen, whose Pro button now shows Pro is unlocked.
            compose.onNodeWithTag("pro-back").performClick()
            compose.onNodeWithText(string(R.string.home_empty_title)).assertIsDisplayed()
        }
    }

    @Test
    fun anEarlierPurchaseIsFoundAtLaunch() {
        gateway.owned += FakeBillingGateway.purchased()
        ActivityScenario.launch(MainActivity::class.java).use {
            compose.onNodeWithTag("pro").performClick()
            waitForTag("pro-unlocked")
            compose.onNodeWithText(string(R.string.pro_unlocked), substring = true).performScrollTo().assertIsDisplayed()
        }
    }

    @Test
    fun aBuildWithProUnlockedNeedsNoPurchase() {
        ProStore.buildUnlockedOverride = true
        gateway.available = false
        ActivityScenario.launch(MainActivity::class.java).use {
            compose.onNodeWithTag("pro").performClick()
            waitForTag("pro-unlocked")
            compose.onNodeWithText(string(R.string.pro_unlocked_by_build), substring = true).performScrollTo().assertIsDisplayed()
            compose.onNodeWithTag("pro-restore").assertDoesNotExist()
        }
    }
}
