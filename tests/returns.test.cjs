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
const code = section('const money = ', 'const qty = ') + section('function euroReturn(spot)', 'function clockText()');
function portfolio() {
  const env = vm.createContext({
    cur: 'EUR', M: [{ symbol: 'EURUSD=X', price: 1.5 }],
    S: { total: 172.5, deposited: 155 }, euroLoading: false,
    euroRate: () => undefined,
    cashFlow: t => t.type === 'deposit' ? t.amount : t.type === 'withdraw' ? -t.amount : 0,
  });
  vm.runInContext(code, env);
  return env;
}

test('without dated rates Overview converts the dollar return at spot and keeps the dollar percentage', () => {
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

// Two deposits: $100 at 1.25 (€80) and $55 at 1.10 (€50), so €130 went in. Today $172.50 at 1.50 is €115.
function dated(env, rates = { '2026-01-05': 1.25, '2026-03-02': 1.1 }) {
  env.S.transactions = [
    { type: 'deposit', date: '2026-01-05', amount: 100 },
    { type: 'buy', date: '2026-01-05', amount: 999 },
    { type: 'deposit', date: '2026-03-02', amount: 55 },
  ];
  env.euroRate = d => rates[d];
  return env;
}

test('the euro return is the investment part plus the currency part', () => {
  const env = dated(portfolio());
  const r = env.euroReturn(1.5);
  assert.ok(Math.abs(r.paid - 130) < 1e-9);
  assert.ok(Math.abs(r.gain - -15) < 1e-9);
  assert.ok(Math.abs(r.investments - 17.5 / 1.5) < 1e-9);
  assert.ok(Math.abs(r.investments + r.currency - r.gain) < 1e-9);
  const [k, amount, split, tip] = env.totalReturnTile();
  assert.equal(k, 'Total return');
  assert.match(amount, /−€15\.00/);
  assert.match(amount, /−11\.54%/);
  assert.match(split, /Investments.*\+€11\.67/);
  assert.match(split, /Currency.*−€26\.67/);
  assert.match(tip, /dates/);
});

test('a withdrawal comes off at its own date rate', () => {
  const env = dated(portfolio());
  env.S.transactions.push({ type: 'withdraw', date: '2026-06-01', amount: 20 });
  env.euroRate = d => ({ '2026-01-05': 1.25, '2026-03-02': 1.1, '2026-06-01': 1.25 })[d];
  env.S.deposited = 135; env.S.total = 152.5;
  const r = env.euroReturn(1.5);
  assert.ok(Math.abs(r.paid - 114) < 1e-9);
  assert.ok(Math.abs(r.investments + r.currency - (152.5 / 1.5 - 114)) < 1e-9);
});

test('a missing dated rate falls back to spot, and dollars ignore dated rates', () => {
  const env = dated(portfolio(), { '2026-01-05': 1.25 });
  const [, amount, detail, tip] = env.totalReturnTile();
  assert.match(amount, /\+€11\.67/);
  assert.match(detail, /of deposits/);
  assert.match(tip, /unavailable/);
  const full = dated(portfolio());
  full.cur = 'USD';
  const [, usd, rate] = full.totalReturnTile();
  assert.match(usd, /\+\$17\.50/);
  assert.match(rate, /\+11\.29%/);
  full.cur = 'EUR'; full.M = [];
  assert.match(full.totalReturnTile()[1], /\+\$17\.50/);
});
