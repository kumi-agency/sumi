package agency.kumi.sumi.compose

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TableColumnWidthsTest {
    @Test
    fun naturalWidthsWhenTheTableFits() {
        val widths = tableColumnWidths(intArrayOf(40, 100), intArrayOf(30, 60), available = 300, maxColumn = 500)
        assertArrayEquals(intArrayOf(40, 100), widths)
    }

    @Test
    fun longColumnsWrapFirst() {
        // Only the second column can shrink much, so it gives up most space.
        val widths = tableColumnWidths(intArrayOf(50, 400), intArrayOf(40, 100), available = 300, maxColumn = 1000)
        assertTrue(widths.sum() <= 300)
        assertTrue(widths[0] >= 40)
        assertTrue(widths[1] >= 100)
        assertTrue(50 - widths[0] < 400 - widths[1])
    }

    @Test
    fun minimumsWhenNothingFits() {
        val widths = tableColumnWidths(intArrayOf(200, 200, 200), intArrayOf(120, 150, 90), available = 300, maxColumn = 1000)
        assertArrayEquals(intArrayOf(120, 150, 90), widths)
    }

    @Test
    fun columnsAreCapped() {
        val widths = tableColumnWidths(intArrayOf(900, 50), intArrayOf(80, 50), available = 2000, maxColumn = 300)
        assertArrayEquals(intArrayOf(300, 50), widths)
        // A word longer than the cap is broken instead of widening the column.
        val long = tableColumnWidths(intArrayOf(900), intArrayOf(600), available = 2000, maxColumn = 300)
        assertEquals(300, long[0])
    }

    @Test
    fun unboundedWidth() {
        val widths = tableColumnWidths(intArrayOf(10, 20), intArrayOf(5, 5), available = Int.MAX_VALUE, maxColumn = 100)
        assertArrayEquals(intArrayOf(10, 20), widths)
    }
}
