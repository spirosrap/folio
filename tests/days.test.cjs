// Run with node --test tests/days.test.cjs. The band at the top of every page on a day that isn't an ordinary trading
// day. The cases are the server's market_days() for those moments, on Athens time.
process.env.TZ = 'Europe/Athens';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
const i = source.indexOf('function offDayH('), j = source.indexOf('\nfunction render()', i);
assert.ok(i > 0 && j > i);
const env = vm.createContext({ esc: s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;'), ic: () => '', words: a => a.length < 2 ? a.join('') : a.slice(0, -1).join(', ') + ' and ' + a.at(-1) });
vm.runInContext(source.slice(i, j), env);
const text = h => h.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
const C = {"2027-01-01 19:05": {"now": 1798823100.0, "days": {"markets": [{"key": "xetra", "name": "Xetra", "open": false, "opens": 1799049600, "closes": 1799080200, "today": "shut", "why": "New Year's Day", "after": 1799049600}, {"key": "us", "name": "New York", "open": false, "opens": 1799073000, "closes": 1799096400, "today": "shut", "why": "New Year's Day", "after": 1799073000}], "off": {"line": "Closed for New Year's Day", "brief": "Closed", "next": [{"say": "Xetra opens", "t": 1799049600}, {"say": "New York", "t": 1799073000}]}}}, "2026-12-31 12:00": {"now": 1798711200.0, "days": {"markets": [{"key": "xetra", "name": "Xetra", "open": false, "opens": 1799049600, "closes": 1799080200, "today": "shut", "why": "New Year's Eve", "after": 1799049600}, {"key": "us", "name": "New York", "open": false, "opens": 1798727400, "closes": 1798750800, "today": "usual", "why": null, "after": 1799073000}], "off": {"line": "Xetra closed for New Year's Eve", "brief": "Xetra closed", "next": [{"say": "opens", "t": 1799049600}]}}}, "2026-12-24 12:00": {"now": 1798106400.0, "days": {"markets": [{"key": "xetra", "name": "Xetra", "open": false, "opens": 1798444800, "closes": 1798475400, "today": "shut", "why": "Christmas Eve", "after": 1798444800}, {"key": "us", "name": "New York", "open": false, "opens": 1798122600, "closes": 1798135200, "today": "short", "why": "Christmas Eve", "after": 1798468200}], "off": {"line": "Xetra closed for Christmas Eve; New York closes early", "brief": "Xetra closed", "next": [{"say": "New York closes", "t": 1798135200}, {"say": "Xetra opens", "t": 1798444800}]}}}, "2026-12-30 12:00": {"now": 1798624800.0, "days": {"markets": [{"key": "xetra", "name": "Xetra", "open": true, "opens": 1798617600, "closes": 1798635600, "today": "short", "why": "the last trading day of the year", "after": 1799049600}, {"key": "us", "name": "New York", "open": false, "opens": 1798641000, "closes": 1798664400, "today": "usual", "why": null, "after": 1798727400}], "off": {"line": "Xetra closes early today", "brief": "Xetra closes early today", "next": [{"say": "closes", "t": 1798635600}]}}}, "2027-01-09 11:00 us": {"now": 1799485200.0, "days": {"markets": [{"key": "us", "name": "New York", "open": false, "opens": 1799677800, "closes": 1799701200, "today": "shut", "why": "the weekend", "after": 1799677800}], "off": {"line": "Closed for the weekend", "brief": "Closed", "next": [{"say": "opens", "t": 1799677800}]}}}};
const band = k => text(env.offDayH(C[k].days, C[k].now));

test('shut everywhere: the holiday, the next market day and each opening', () => {
  const t = band('2027-01-01 19:05');
  assert.match(t, /^Markets closed · New Year's Day Next market day: Monday, January 4 · Xetra opens 10:00 (AM )?· New York (04:30 PM|16:30)/);
  assert.match(t, /opens in 2 days 14 h$/);
});

test('shut in one place, trading as usual in the other', () => {
  const t = band('2026-12-31 12:00');
  assert.match(t, /^Xetra closed today · New Year's Eve Next market day for Xetra: Monday, January 4 · opens 10:00/);
  assert.match(t, /New York trades as usual today/);
  assert.match(t, /Xetra opens in 3 days 22 h$/);
});

test('a short session still to come is not a market day to wait for', () => {
  const t = band('2026-12-24 12:00');
  assert.match(t, /^Xetra closed today · Christmas Eve Next market day for Xetra: Monday, December 28/);
  assert.match(t, /New York closes early today: (04:30 PM|16:30) to (08:00 PM|20:00)/);
});

test('a short day says when it ends and the next market day after it', () => {
  assert.match(band('2026-12-30 12:00'), /^Xetra closes early today, at (03:00 PM|15:00) · the last trading day of the year Next market day for Xetra: Monday, January 4 · opens 10:00 (AM )?closes in 3 h 0 min$/);
});

test('one exchange, the weekend; and an ordinary day has no band', () => {
  assert.match(band('2027-01-09 11:00 us'), /^Markets closed · weekend Next market day: Monday, January 11 · opens (04:30 PM|16:30) opens in 2 days 5 h$/);
  assert.equal(env.offDayH({ markets: [], off: null }), '');
  assert.equal(env.offDayH(undefined), '');
});
