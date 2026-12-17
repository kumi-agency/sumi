package agency.kumi.sumi.compose

import agency.kumi.sumi.ffi.Block
import agency.kumi.sumi.ffi.CodeToken
import agency.kumi.sumi.ffi.StreamPatch
import agency.kumi.sumi.ffi.StyledText
import agency.kumi.sumi.ffi.TextEdit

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
        val edit = patch.textEdit
        if (edit != null && (keep == 0 || list[keep - 1].id != edit.blockId)) return false
        lastSeq = patch.seq
        list.subList(keep, list.size).clear()
        if (edit != null) list[keep - 1] = list[keep - 1].applying(edit)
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

/** This block after a streaming text edit: only the end of its text changes. */
fun Block.applying(edit: TextEdit): Block {
    val raw = text.raw
    val kept = raw.length - edit.removeUtf16.toInt()
    val newRaw = if (edit.insert.isEmpty()) raw.substring(0, kept) else raw.substring(0, kept) + edit.insert
    val update = edit.tokens ?: return copy(text = StyledText(newRaw, edit.spans))
    val old = codeTokens.orEmpty()
    // Tokens are sorted by start: keep those that start before the update.
    var cut = old.size
    while (cut > 0 && old[cut - 1].utf16Start >= update.fromUtf16) cut--
    val tokens = ArrayList<CodeToken>(cut + update.tokens.size)
    tokens.addAll(old.subList(0, cut))
    tokens.addAll(update.tokens)
    return copy(text = StyledText(newRaw, edit.spans), codeTokens = tokens)
}
