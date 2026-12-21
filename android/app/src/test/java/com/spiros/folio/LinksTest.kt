package com.spiros.folio

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LinksTest {
    @Test fun theQrCodeOfFoliosSettings() {
        assertEquals(PairLink("http://box.example.ts.net:8791", "012345"), Links.parse("http://box.example.ts.net:8791/pair?c=012345"))
        assertEquals(PairLink("http://10.0.0.5:8800", "999999"), Links.parse(" http://10.0.0.5:8800/pair?c=999999\n"))
    }

    @Test fun theAppsOwnLink() {
        assertEquals(PairLink("http://box:8791", "123456"), Links.parse("folio://pair?base=http%3A%2F%2Fbox%3A8791&c=123456"))
        assertEquals(PairLink("http://box:8791", ""), Links.parse("folio://pair?base=box"))
    }

    @Test fun otherCodesAreNotFolios() {
        assertNull(Links.parse("WIFI:S:home;T:WPA;P:secret;;"))
        assertNull(Links.parse("mailto:someone@example.com"))
        assertNull(Links.parse("folio://pair?c=123456"))
    }

    @Test fun addressesAsTyped() {
        assertEquals("http://box:8791", Links.base("box"))
        assertEquals("http://box:8800", Links.base("box:8800"))
        assertEquals("http://box:8791", Links.base("http://box:8791/"))
        assertEquals("https://box.example.ts.net", Links.base("https://box.example.ts.net/anything"))
        assertNull(Links.base("ftp://box"))
        assertNull(Links.base("  "))
        assertEquals("box", Links.host("http://box:8791"))
    }

    @Test fun codesKeepTheirDigits() {
        assertEquals("123456", Links.digits("123 456"))
        assertEquals("123456", Links.digits("1234567"))
    }
}
