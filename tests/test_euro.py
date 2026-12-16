"""Run with python3 -m unittest discover -s tests. No network or personal ledger needed."""
from datetime import date, timedelta
import unittest
from unittest.mock import patch

import server


class EuroReturnTests(unittest.TestCase):
    def setUp(self):
        self.today = date.today().isoformat()
        friday = date.today() - timedelta(days=(date.today().weekday() - 4) % 7 + 7)
        self.friday, self.sunday, self.monday = [(friday + timedelta(days=d)).isoformat() for d in (0, 2, 3)]
        daily = patch.object(server, "daily", return_value={"rows": [
            (self.friday, 1.20, 1.20), (self.monday, 1.25, 1.25), (self.today, 2.0, 2.0),
        ]})
        self.daily = daily.start()
        self.addCleanup(daily.stop)

    def test_cash_flows_use_their_own_dates(self):
        txs = [
            {"type": "deposit", "date": self.friday, "amount": 120},
            {"type": "deposit", "date": self.sunday, "amount": 60},
            {"type": "buy", "date": self.monday},
            {"type": "withdraw", "date": self.monday, "amount": 25},
            {"type": "dividend", "date": self.monday, "amount": 4},
        ]
        for spot in (1.1, 1.4):
            put, start = server.euro_basis(txs, spot)
            self.assertAlmostEqual(put, 100 + 50 - 20)
            self.assertEqual(start, 1.2)
        self.assertEqual(server.euro_history()["rates"][self.sunday], 1.2)

    def test_today_uses_the_same_live_rate_as_the_portfolio(self):
        txs = [{"type": "deposit", "date": self.today, "amount": 110}]
        put, start = server.euro_basis(txs, 1.1)
        self.assertAlmostEqual(put, 100)
        self.assertEqual(start, 1.1)
        self.assertNotIn(self.today, server.euro_history()["rates"])

    def test_missing_history_never_substitutes_spot_for_a_past_deposit(self):
        txs = [{"type": "deposit", "date": "2001-01-01", "amount": 120}]
        with self.assertRaises(server.Bad):
            server.euro_basis(txs, 1.1)
        self.daily.return_value = {"rows": []}
        with self.assertRaises(server.Bad):
            server.euro_history()
