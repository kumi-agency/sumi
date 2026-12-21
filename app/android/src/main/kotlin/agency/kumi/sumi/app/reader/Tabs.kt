package agency.kumi.sumi.app.reader

/**
 * Tabs of open files (SumiApp Pro), kept as a list of documents in the
 * order they were opened. A file has one tab: opening it again shows its
 * tab with the file read again.
 */
object Tabs {
    /**
     * The tabs after [opened] is shown in place of [current]. With tabs,
     * a new file gets a tab after the current one, and a file that has a
     * tab takes the place of its old reading. Without, there are none.
     */
    fun opened(
        tabs: List<ReaderDocument>,
        current: ReaderDocument?,
        opened: ReaderDocument,
        enabled: Boolean,
    ): List<ReaderDocument> {
        if (!enabled) return emptyList()
        val base = if (tabs.isEmpty() && current != null) listOf(current) else tabs
        val existing = base.indexOfFirst { it.identity == opened.identity }
        if (existing >= 0) return base.toMutableList().also { it[existing] = opened }
        val after = current?.let { now -> base.indexOfFirst { it.identity == now.identity } } ?: -1
        return base.toMutableList().also { it.add(if (after >= 0) after + 1 else it.size, opened) }
    }

    /**
     * The tab to show when the tab of [closing] closes: the one after it,
     * or else the one before; `null` when it was the only one.
     */
    fun after(tabs: List<ReaderDocument>, closing: ReaderDocument): ReaderDocument? {
        val index = tabs.indexOfFirst { it.identity == closing.identity }
        if (index < 0) return null
        return tabs.getOrNull(index + 1) ?: tabs.getOrNull(index - 1)
    }
}
