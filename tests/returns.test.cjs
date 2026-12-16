// Run with node --test tests/returns.test.cjs. No server or network needed.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

// Run the same formatters and tile builder the page uses, without starting the UI.
const source = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
function section(start, end) {
  const i = source.indexOf(start), j = source.indexOf(end, i);
  assert.ok(i >= 0 && j > i, start);
  return source.slice(i, j);
}
const code = section('const money = ', 'const qty = ') + section('let euroHistory = ', 'function clockText()');
function portfolio() {
  const env = vm.createContext({
    cur: 'EUR', M: [{ symbol: 'EURUSD=X', price: 1.5 }],
    S: { total: 172.5, deposited: 155, transactions: [
      { type: 'deposit', date: '2026-01-05', amount: 180 },
      { type: 'withdraw', date: '2026-01-06', amount: 25 },
      { type: 'dividend', date: '2026-01-06', amount: 10 },
    ] },
  });
  vm.runInContext(code, env);
  vm.runInContext("euroHistory = { today: '2026-01-07', rates: {'2026-01-05': 1.2, '2026-01-06': 1.25} }", env);
  return env;
}

test('a dollar gain and a currency-adjusted loss can appear together', () => {
  const env = portfolio();
  const [, main, adjusted] = env.totalReturnTile();
  assert.match(main, /\+€11\.67.*\+11\.29%/);
  assert.match(adjusted, /Currency-adjusted return.*−€15\.00.*−11\.54%/);
  env.M[0].price = 1;
  const [, updated, comparison] = env.totalReturnTile();
  assert.match(updated, /\+€17\.50.*\+11\.29%/);
  assert.match(comparison, /\+€42\.50.*\+32\.69%/);
  env.cur = 'USD';
  const [, amount, rate] = env.totalReturnTile();
  assert.match(amount, /\+\$17\.50/);
  assert.match(rate, /\+11\.29%/);
  assert.doesNotMatch(rate, /adjusted/);
});

test('missing history leaves the dollar result converted at spot', () => {
  const env = portfolio();
  env.S.total = 124;
  vm.runInContext('euroHistory = null', env);
  const [, main, adjusted] = env.totalReturnTile();
  assert.match(main, /−€20\.67.*−20\.00%/);
  assert.match(adjusted, /unavailable/);
  env.M = [];
  assert.match(env.totalReturnTile()[1], /−\$31\.00.*−20\.00%/);
});

test('zero net deposits never produce an undefined percentage', () => {
  const env = portfolio();
  env.S = { total: 0, deposited: 0, transactions: [] };
  const [, main, adjusted] = env.totalReturnTile();
  assert.match(main, /€0\.00/);
  assert.match(adjusted, /€0\.00/);
  assert.doesNotMatch(main + adjusted, /%|NaN|Infinity/);
});
