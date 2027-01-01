"""Market days: the holidays and short days of New York and Xetra, where today stands, the Coming up entries and the
inbox's note. Dates are checked against the exchanges' published calendars. Runs on Athens time; no network needed."""
import os
import time
import unittest
from datetime import date, datetime
from unittest.mock import patch

os.environ["TZ"] = "Europe/Athens"
time.tzset()

import server as f  # noqa: E402


def at(s):
    return datetime.strptime(s, "%Y-%m-%d %H:%M").timestamp()


def hm(t):
    return datetime.fromtimestamp(t).strftime("%a %H:%M")


class CalendarTests(unittest.TestCase):
    def test_easter(self):
        self.assertEqual(f._easter(2026), date(2026, 4, 5))
        self.assertEqual(f._easter(2027), date(2027, 3, 28))
        self.assertEqual(f._easter(2030), date(2030, 4, 21))

    def test_new_york_holidays(self):
        full, short = f._us_year(2026)
        self.assertEqual(sorted(full), [date(2026, 1, 1), date(2026, 1, 19), date(2026, 2, 16), date(2026, 4, 3), date(2026, 5, 25), date(2026, 6, 19),
                                        date(2026, 7, 3), date(2026, 9, 7), date(2026, 11, 26), date(2026, 12, 25)])
        self.assertEqual(sorted(short), [date(2026, 11, 27), date(2026, 12, 24)])
        full, short = f._us_year(2027)
        self.assertEqual(sorted(full), [date(2027, 1, 1), date(2027, 1, 18), date(2027, 2, 15), date(2027, 3, 26), date(2027, 5, 31), date(2027, 6, 18),
                                        date(2027, 7, 5), date(2027, 9, 6), date(2027, 11, 25), date(2027, 12, 24)])
        self.assertEqual(sorted(short), [date(2027, 11, 26)])  # July 3 is a Saturday, and Christmas Eve is the holiday
        self.assertNotIn(date(2021, 12, 31), f._us_year(2021)[0])  # New Year's Day 2022 on a Saturday isn't moved back
        self.assertNotIn(date(2022, 12, 31), f._us_year(2022)[0])
        self.assertIn(date(2023, 1, 2), f._us_year(2023)[0])  # on a Sunday it moves to the Monday
        self.assertIn(date(2029, 7, 3), f._us_year(2029)[1])  # a Tuesday before Independence Day closes early

    def test_xetra_holidays(self):
        full, short = f._xetra_year(2026)
        self.assertEqual(sorted(full), [date(2026, 1, 1), date(2026, 4, 3), date(2026, 4, 6), date(2026, 5, 1), date(2026, 12, 24), date(2026, 12, 25), date(2026, 12, 31)])
        self.assertEqual(short, {date(2026, 12, 30): "the last trading day of the year"})  # Boxing Day 2026 is a Saturday
        full, short = f._xetra_year(2027)
        self.assertEqual(sorted(full), [date(2027, 1, 1), date(2027, 3, 26), date(2027, 3, 29), date(2027, 12, 24), date(2027, 12, 31)])
        self.assertEqual(list(short), [date(2027, 12, 30)])

    def test_a_day_and_the_next_session(self):
        self.assertEqual(f.trading_day("xetra", date(2026, 12, 31))[::2], (None, "New Year's Eve"))
        o, c, why = f.trading_day("xetra", date(2026, 12, 30))
        self.assertEqual((hm(o), hm(c), why), ("Wed 10:00", "Wed 15:00", "the last trading day of the year"))
        o, c, why = f.trading_day("us", date(2026, 12, 24))
        self.assertEqual((hm(o), hm(c), why), ("Thu 16:30", "Thu 20:00", "Christmas Eve"))
        self.assertEqual(f.trading_day("us", date(2027, 1, 2))[2], "the weekend")
        o, c, _ = f.next_session("us", at("2027-01-01 12:00"))
        self.assertEqual(datetime.fromtimestamp(o).strftime("%Y-%m-%d %H:%M"), "2027-01-04 16:30")
        o, c, _ = f.next_session("xetra", at("2026-12-30 14:00"))  # on now
        self.assertEqual((hm(o), hm(c)), ("Wed 10:00", "Wed 15:00"))
        self.assertEqual(f.clock(at("2027-01-01 12:00")), {"opens": int(at("2027-01-04 16:30"))})
        self.assertEqual(f.clock(at("2026-12-24 17:00")), {"closes": int(at("2026-12-24 20:00")), "short": True})

    def test_which_exchange(self):
        self.assertEqual([f.market_of(s) for s in ("FUND.DE", "ABC", "BRK-B", "BTC-USD", "^GSPC", "VOD.L", "EURUSD=X")], ["xetra", "us", "us", None, None, None, None])
        self.assertEqual(f.held_markets(["ABC", "FUND.DE"]), ["xetra", "us"])
        self.assertEqual(f.held_markets([]), ["us"])
        self.assertEqual(f.held_markets(["BTC-USD"]), ["us"])


class TodayTests(unittest.TestCase):
    def off(self, when, keys=("xetra", "us")):
        o = f.market_days(at(when), list(keys))["off"]
        return o and (o["line"], o["brief"], [(n["say"], hm(n["t"])) for n in o["next"]])

    def test_an_ordinary_day_has_nothing_to_say(self):
        self.assertIsNone(self.off("2027-01-05 12:00"))
        self.assertIsNone(self.off("2027-01-08 23:30"))  # Friday night, after the close: still Friday

    def test_shut_everywhere(self):
        self.assertEqual(self.off("2027-01-01 12:00"), ("Closed for New Year's Day", "Closed", [("Xetra opens", "Mon 10:00"), ("New York", "Mon 16:30")]))
        self.assertEqual(self.off("2027-01-09 00:10"), ("Closed for the weekend", "Closed", [("Xetra opens", "Mon 10:00"), ("New York", "Mon 16:30")]))
        self.assertEqual(self.off("2027-01-09 12:00", ["us"]), ("Closed for the weekend", "Closed", [("opens", "Mon 16:30")]))

    def test_shut_in_one_place(self):
        self.assertEqual(self.off("2026-12-31 12:00"), ("Xetra closed for New Year's Eve", "Xetra closed", [("opens", "Mon 10:00")]))
        d = f.market_days(at("2026-12-31 12:00"), ["xetra", "us"])["markets"]
        self.assertEqual([(m["name"], m["today"], m["open"]) for m in d], [("Xetra", "shut", False), ("New York", "usual", False)])

    def test_a_short_day(self):
        self.assertEqual(self.off("2026-12-30 12:00"), ("Xetra closes early today", "Xetra closes early today", [("closes", "Wed 15:00")]))
        self.assertEqual(self.off("2026-12-30 16:00")[2], [("opens", "Mon 10:00")])  # after the early close, the next opening
        self.assertEqual(self.off("2026-12-24 12:00"), ("Xetra closed for Christmas Eve; New York closes early", "Xetra closed",
                                                        [("New York closes", "Thu 20:00"), ("Xetra opens", "Mon 10:00")]))


class ComingUpTests(unittest.TestCase):
    def test_closures_ahead(self):
        got = f.days_ahead(at("2026-12-21 12:00"), ["xetra", "us"], 14)
        rows = [(e["kind"], e["day"], e["until"], e["markets"], e["why"]) for e in got]
        self.assertEqual(rows, [
            ("closed", "2026-12-24", "2026-12-24", ["Xetra"], "Christmas Eve"),
            ("short", "2026-12-24", "2026-12-24", ["New York"], "Christmas Eve"),
            ("closed", "2026-12-25", "2026-12-25", ["Xetra", "New York"], "Christmas Day"),
            ("short", "2026-12-30", "2026-12-30", ["Xetra"], "the last trading day of the year"),
            ("closed", "2026-12-31", "2026-12-31", ["Xetra"], "New Year's Eve"),
            ("closed", "2027-01-01", "2027-01-01", ["Xetra", "New York"], "New Year's Day"),
        ])
        self.assertEqual([(o["name"], hm(o["t"])) for o in got[2]["opens"]], [("Xetra", "Mon 10:00"), ("New York", "Mon 16:30")])
        self.assertEqual(hm(got[1]["t"]), "Thu 20:00")

    def test_days_in_a_row_come_as_one(self):
        got = f.days_ahead(at("2027-03-24 12:00"), ["xetra"], 10)
        self.assertEqual([(e["day"], e["until"], e["why"]) for e in got], [("2027-03-26", "2027-03-29", "Good Friday, Easter Monday")])
        self.assertEqual(hm(got[0]["opens"][0]["t"]), "Tue 10:00")


class NoteTests(unittest.TestCase):
    def note(self, when, symbols=("FUND.DE", "ABC")):
        got = []
        with patch.object(f, "load", lambda: {"transactions": []}), patch.object(f, "replay", lambda tx: ({s: {} for s in symbols},)), \
                patch.object(f, "emit", lambda kind, key, title, body="", *a, **k: got.append((kind, key, title, body)) or "id"):
            f.days_note(at(when))
        return got[0] if got else None

    def test_shut_everywhere(self):
        kind, key, title, body = self.note("2027-01-01 08:05")
        self.assertEqual((kind, title, body), ("days", "Markets are closed today for New Year's Day", "Xetra opens again Monday 4 January at 10:00, New York at 16:30."))
        self.assertEqual(self.note("2027-01-02 09:00")[1], key)  # the weekend after it is the same stretch, noted once
        self.assertEqual(self.note("2027-01-09 08:05")[2:], ("Markets are closed for the weekend", "Xetra opens again Monday 11 January at 10:00, New York at 16:30."))

    def test_a_holiday_after_the_weekend_is_named(self):
        self.assertEqual(self.note("2027-01-16 08:05")[3], "Xetra opens again Monday 18 January at 10:00; New York Tuesday 19 January at 16:30, after Martin Luther King Jr. Day.")
        self.assertEqual(self.note("2027-03-26 08:05")[2:], ("Markets are closed today for Good Friday", "New York opens again Monday 29 March at 16:30; Xetra Tuesday 30 March at 10:00, after Easter Monday."))

    def test_shut_in_one_place(self):
        self.assertEqual(self.note("2026-12-31 08:05")[2:], ("Xetra is closed today for New Year's Eve",
                         "It opens again Monday 4 January at 10:00, after New Year's Day. New York trades until 23:00 today, then is closed tomorrow for New Year's Day; it opens again Monday 4 January at 16:30."))
        self.assertEqual(self.note("2026-11-26 08:05")[2:], ("New York is closed today for Thanksgiving",
                         "It opens again tomorrow at 16:30, for a short session to 20:00. Xetra trades as usual today, 10:00 to 18:30."))

    def test_a_short_day_and_the_day_before_a_holiday(self):
        self.assertEqual(self.note("2026-12-30 08:05")[1:], ("days:2026-12-30", "Xetra closes early today, at 15:00",
                         "It's the last trading day of the year. It is closed tomorrow for New Year's Eve and opens again Monday 4 January at 10:00. New York trades as usual today, 16:30 to 23:00."))
        self.assertEqual(self.note("2026-12-23 08:05")[2:], ("Xetra is closed tomorrow for Christmas Eve",
                         "Its last session before then ends today at 18:30. It opens again Monday 28 December at 10:00, after Christmas Day. New York trades as usual today, 16:30 to 23:00."))

    def test_only_what_you_hold(self):
        self.assertEqual(self.note("2026-12-31 08:05", ("ABC",))[2:], ("New York is closed tomorrow for New Year's Day",
                         "Its last session before then ends today at 23:00. It opens again Monday 4 January at 16:30."))  # Xetra's holiday isn't yours
        self.assertEqual(self.note("2027-01-09 08:05", ("ABC",))[2:], ("New York is closed for the weekend", "It opens again Monday 11 January at 16:30."))

    def test_not_before_eight_nor_on_an_ordinary_day(self):
        self.assertIsNone(self.note("2027-01-01 07:55"))
        self.assertIsNone(self.note("2027-01-05 08:05"))


if __name__ == "__main__":
    unittest.main()
