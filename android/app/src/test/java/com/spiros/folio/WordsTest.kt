package com.spiros.folio

import org.junit.Assert.assertEquals
import org.junit.Test

class WordsTest {
    @Test fun amountsAsFolioWritesThem() {
        assertEquals("$2,228", Words.money(2228.41))
        assertEquals("$6.88", Words.money(6.88))
        assertEquals("−$61.75", Words.money(-61.75))
        assertEquals("+$6.88", Words.signed(6.884))
        assertEquals("−$1,200.50", Words.signed(-1200.5))
        assertEquals("$0.00", Words.signed(0.001))
        assertEquals("+0.31%", Words.pct(0.3121))
        assertEquals("−2.60%", Words.pct(-2.6))
    }

    @Test fun theGlanceRoundTrips() {
        val json = """{"version":"18.1","total":2228.41,"dayChange":6.88,"dayPct":0.31,"cash":0,"invested":2228.41,"pl":-87.46,"market":"open","asOf":1797859100,
            "holdings":[{"symbol":"VUAA.DE","value":660.36,"dayPct":0.8},{"symbol":"TSLA","value":565.1,"dayPct":0}]}"""
        val g = Glance.parse(json)
        assertEquals(2, g.holdings.size)
        assertEquals("VUAA.DE", g.holdings[0].symbol)
        assertEquals("+$6.88 (+0.31%) today", Words.today(g))
        assertEquals(g, Glance.parse(g.toJson()))
    }
}
