package com.spiros.folio

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Locale
import java.util.TimeZone

/** An off day from Folio's glance, written on the phone's clock. Made-up holdings; Athens time. */
class OffTest {
    private val athens = TimeZone.getTimeZone("Europe/Athens")
    private val newYearsDayNoon = 1798797600L  // Friday 1 January 2027, 12:00 in Athens

    private fun glance(off: String) = Glance.parse(
        """{"total":1000,"dayChange":0,"dayPct":0,"market":"closed","asOf":1798711654,"holdings":[{"symbol":"AAA.DE","value":500,"dayPct":0}],"off":$off}""")

    @Test fun shutEverywhere() {
        val g = glance("""{"line":"Closed for New Year's Day","brief":"Closed","next":[{"say":"Xetra opens","t":1799049600},{"say":"New York","t":1799073000}]}""")
        assertEquals("Closed for New Year's Day · Xetra opens Mon 10:00 · New York 16:30", Words.off(g.off!!, newYearsDayNoon, athens, Locale.US))
        assertEquals(listOf("Xetra opens Mon 10:00"), Words.offTimes(g.off!!, newYearsDayNoon, 1, athens, Locale.US))
        assertEquals(g, Glance.parse(g.toJson()))
    }

    @Test fun todaysTimeGoesWithoutTheDay() {
        val g = glance("""{"line":"Xetra closes early today","brief":"Xetra closes early today","next":[{"say":"closes","t":1798797600}]}""")
        assertEquals("Xetra closes early today · closes 12:00", Words.off(g.off!!, newYearsDayNoon - 3600, athens, Locale.US))
    }

    @Test fun anOrdinaryDayHasNone() {
        assertNull(Glance.parse("""{"total":1,"asOf":1,"holdings":[]}""").off)
        assertNull(glance("null").off)
        assertEquals(true, Words.sameDay(newYearsDayNoon, newYearsDayNoon + 11 * 3600, athens))
        assertEquals(false, Words.sameDay(newYearsDayNoon, newYearsDayNoon + 12 * 3600 + 1, athens))
    }
}
