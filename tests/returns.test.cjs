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
const code = section('const money = ', 'const qty = ') + section('function totalReturnTile()', 'function clockText()');
function portfolio() {
  const env = vm.createContext({
    cur: 'EUR', M: [{ symbol: 'EURUSD=X', price: 1.5 }],
    S: { total: 172.5, deposited: 155 },
  });
  vm.runInContext(code, env);
  return env;
}

test('Overview shows one return and keeps the dollar percentage across currency changes', () => {
  const env = portfolio();
  const tile = env.totalReturnTile();
  assert.equal(tile[0], 'Total return');
  assert.match(tile[1], /\+€11\.67/);
  assert.match(tile[2], /\+11\.29%/);
  assert.doesNotMatch(tile.join(' '), /adjusted/i);
  assert.equal(tile.join(' ').split('€').length - 1, 1);
  env.M[0].price = 1;
  const [, updated, percent] = env.totalReturnTile();
  assert.match(updated, /\+€17\.50/);
  assert.equal(percent, tile[2]);
  env.cur = 'USD';
  const [, amount, rate] = env.totalReturnTile();
  assert.match(amount, /\+\$17\.50/);
  assert.equal(rate, tile[2]);
});

test('a loss uses spot alone and falls back to dollars without a quote', () => {
  const env = portfolio();
  env.S.total = 124;
  const [, amount, rate] = env.totalReturnTile();
  assert.match(amount, /−€20\.67/);
  assert.match(rate, /−20\.00%/);
  env.M = [];
  const [, fallback, percent] = env.totalReturnTile();
  assert.match(fallback, /−\$31\.00/);
  assert.equal(percent, rate);
});

test('zero net deposits never produce an undefined percentage', () => {
  const env = portfolio();
  env.S = { total: 0, deposited: 0 };
  const [, amount, detail] = env.totalReturnTile();
  assert.match(amount, /€0\.00/);
  assert.doesNotMatch(amount + detail, /%|NaN|Infinity/);
});
