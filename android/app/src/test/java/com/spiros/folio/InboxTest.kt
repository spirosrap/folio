package com.spiros.folio

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class InboxTest {
    private val json = """{"version":"19.0","total":1000.0,"dayChange":7.3,"dayPct":0.73,"pl":-12.5,"market":"open","asOf":1798132665,"holdings":[],
        "now":1798133000,"seen":1798132000,"notify":"all","notes":[
          {"id":"aa11bb22cc","t":1798132900,"kind":"move","title":"AAA is up 5.2% today","body":"Now $10.52.","symbol":"AAA","tone":"up","key":"move:AAA:x","link":"#/inbox/aa11bb22cc"},
          {"id":"0011223344","t":1798131000,"kind":"summary","title":"The day closed up 0.7%","body":null,"symbol":null,"tone":"up","key":"s","link":"#/inbox/0011223344"},
          {"id":"NOT-AN-ID');alert(1)//","t":1798132950,"kind":"alert","title":"x","body":"y"}]}"""

    @Test fun notesComeWithTheFigures() {
        val g = Glance.parse(json)
        assertEquals(listOf("aa11bb22cc", "0011223344"), g.notes.map { it.id })  // an id that is not Folio's is dropped
        assertEquals("#/inbox/aa11bb22cc", g.notes[0].link)
        assertEquals("", g.notes[1].body)
        assertEquals(1798132000L, g.seen)
        assertEquals("all", g.notify)
    }

    @Test fun onlyNewNotesNotReadElsewhereShow() {
        val g = Glance.parse(json)
        assertEquals(listOf("aa11bb22cc"), Inbox.fresh(g, emptyList()).map { it.id })  // the other was read in Folio already
        assertEquals(emptyList<Note>(), Inbox.fresh(g, listOf("aa11bb22cc")))
        assertTrue(Inbox.readElsewhere(1798131000, g.seen))
        assertFalse(Inbox.readElsewhere(1798132900, g.seen))
    }

    @Test fun whereToAskFromNext() {
        val g = Glance.parse(json)
        assertEquals(1798133000L, Inbox.nextSince(null, g.copy(notes = emptyList())))  // a first look starts from Folio's clock
        assertEquals(1798132900L, Inbox.nextSince(1798132000, g))  // then from the newest note seen
        assertEquals(1798132999L, Inbox.nextSince(1798132999, g))  // never backwards
    }

    @Test fun anOlderFolioStillReads() {
        val g = Glance.parse("""{"total":1.0,"holdings":[]}""")
        assertEquals(emptyList<Note>(), g.notes)
        assertEquals("alerts", g.notify)
    }
}
