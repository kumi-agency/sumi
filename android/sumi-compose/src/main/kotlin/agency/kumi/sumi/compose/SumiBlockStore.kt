package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.Block
import agency.kumi.sumi.ffi.StreamPatch

/**
 * A list of blocks kept up to date by applying [StreamPatch]es in order.
 *
 * Not thread safe: apply patches from one thread.
 */
class SumiBlockStore(blocks: List<Block> = emptyList()) {
    private val list = ArrayList(blocks)

    /** The current blocks. */
    val blocks: List<Block> get() = list

    /** Number of leading blocks that will never change again, except through a revision. */
    var frozenCount: Int = 0
        private set

    /** Sequence number of the last applied patch. */
    var lastSeq: ULong = 0u
        private set

    /**
     * Applies [patch]. Returns `false`, and changes nothing, if the patch is
     * out of order.
     */
    fun apply(patch: StreamPatch): Boolean {
        val keep = patch.unchangedPrefixLen.toInt()
        if (patch.seq <= lastSeq || keep > list.size) return false
        lastSeq = patch.seq
        list.subList(keep, list.size).clear()
        list.addAll(patch.tail)
        frozenCount = minOf(patch.frozenLen.toInt(), list.size)
        for (revised in patch.revised) {
            for (i in 0 until frozenCount) {
                if (list[i].id == revised.id) {
                    list[i] = revised
                    break
                }
            }
        }
        return true
    }
}
