package agency.kumi.sumi.app.reader

/**
 * SumiApp Pro: one purchase in Google Play that unlocks the Pro features.
 * Builds from source can unlock it with a Gradle property instead; the
 * README says how.
 */
object ProProduct {
    /** The one-time product in Play Console. */
    const val ID = "agency.kumi.sumi.app.pro"
}

/** The features that SumiApp Pro unlocks, in the order the Pro screen lists them. */
enum class ProFeature { TABS_AND_WINDOWS, FOLDER_SEARCH, CUSTOM_THEMES, EXPORT }

/** A purchase as Google Play reports it, without Play Billing types, so that the rules below can be tested on the JVM. */
data class PurchaseRecord(
    val products: List<String>,
    val state: State,
    val isAcknowledged: Boolean,
    val token: String,
) {
    enum class State { PURCHASED, PENDING, OTHER }

    val isPro: Boolean get() = ProProduct.ID in products
}

/** Whether Pro is unlocked, and why. */
enum class ProStatus {
    LOCKED,

    /** Bought, but the payment is not complete yet (cash at a shop, for instance). */
    PENDING,

    /** Bought in Google Play with this Google account. */
    PURCHASED,

    /** Built from source with Pro switched on. */
    UNLOCKED_BY_BUILD;

    val isUnlocked: Boolean get() = this == PURCHASED || this == UNLOCKED_BY_BUILD

    companion object {
        /**
         * Pro is unlocked by the build, or by a completed purchase of the Pro
         * product. Google Play stops listing a purchase once it is refunded
         * or cancelled, so a purchase that is listed counts.
         */
        fun resolve(buildUnlocked: Boolean, purchases: List<PurchaseRecord>): ProStatus = when {
            buildUnlocked -> UNLOCKED_BY_BUILD
            purchases.any { it.isPro && it.state == PurchaseRecord.State.PURCHASED } -> PURCHASED
            purchases.any { it.isPro && it.state == PurchaseRecord.State.PENDING } -> PENDING
            else -> LOCKED
        }

        /**
         * Completed purchases of Pro that still need acknowledging. Google
         * Play refunds a purchase that is not acknowledged within three days.
         */
        fun toAcknowledge(purchases: List<PurchaseRecord>): List<PurchaseRecord> =
            purchases.filter { it.isPro && it.state == PurchaseRecord.State.PURCHASED && !it.isAcknowledged }
    }
}
