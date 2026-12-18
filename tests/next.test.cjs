// Run with node --test tests/next.test.cjs. No server or network needed.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

// Run the Next page's own model, without starting the UI.
const source = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
function section(start, end) {
  const i = source.indexOf(start), j = source.indexOf(end, i);
  assert.ok(i >= 0 && j > i, start);
  return source.slice(i, j);
}
const code = 'let NX = null, NS = null, nxM = null, AI = null;\n' + section("const BROAD = '^GSPC'", 'const waitWords') + section('function nxCands()', '// about when the i-th buy')
  + '\nfunction model(nx, ns) { NX = nx; NS = ns; const m = nxModel(); return { ...m, name: wayName(m, m.way), rule: wayRule(m, m.way) }; }';

// Two made-up holdings worth `a` and `b` out of 1000; the last few buys all went to BBB.
function model(a, { target = {}, plan = null, watch = false } = {}) {
  const pos = [['AAA', a], ['BBB', 1000 - a]].map(([symbol, value]) => ({ symbol, value, cost: 500, price: 10, avgCost: 10 }));
  const names = ['AAA', 'BBB', '^GSPC'], m = [[4e-4, 1e-4, 1e-4], [1e-4, 4e-4, 1e-4], [1e-4, 1e-4, 1e-4]];
  const env = vm.createContext({
    S: { positions: pos, total: 1000, invested: 1000, cost: 1000, cash: 0, plan }, colors: {},
    priceOf: () => 10, held: k => pos.find(p => p.symbol === k), esc: s => s, usd: String, many: (n, w) => `${n} ${w}s`, words: l => l.join(' and '), aiAuthor: () => 'AI', clamp: (x, l, h) => Math.min(h, Math.max(l, x)),
  });
  vm.runInContext(code, env);
  return env.model({ cands: pos.map(p => ({ symbol: p.symbol, held: true, price: 10 })), cov: { names, m }, habit: { typical: 100, recent: { BBB: 1 }, recentDays: 4 } },
    { budget: 100, way: null, broad: watch, ideas: [], own: {}, target, bets: [] });
}

test('a target set on the page is suggested even when the holdings already sit on it', () => {
  const m = model(500, { target: { AAA: 50, BBB: 50 } });
  assert.equal(m.way, 'mix');
  assert.match(m.start.why, /sit on your target mix/);
  assert.deepEqual({ ...m.plans.mix.parts }, { AAA: 50, BBB: 50 });
});

test('a little off the target, the reason names what is short', () => {
  const m = model(480, { target: { AAA: 50, BBB: 50 } });
  assert.equal(m.way, 'mix');
  assert.match(m.start.why, /AAA has slipped 2\.0 points below its target share of 50%/);
});

test('a target comes before calming the swings', () => {
  assert.equal(model(500, { watch: true }).way, 'calm');
  assert.equal(model(500, { watch: true, target: { AAA: 50, BBB: 50 } }).way, 'mix');
});

test('a target set on the Plan page counts as one', () => {
  assert.equal(model(500, { plan: { targets: { AAA: 50, BBB: 50 } } }).way, 'mix');
});

test('without a target, a mix close to the money put in still carries on as before', () => {
  assert.equal(model(500).way, 'habit');
  assert.equal(model(400).way, 'mix');
});

test('the name says whether there is a gap to close', () => {
  const target = { AAA: 50, BBB: 50 };
  for (const a of [500, 490, 510]) assert.equal(model(a, { target }).name, 'Stay on your target');
  assert.match(model(500, { target }).rule, /stays where you set it/);
  for (const a of [480, 520, 300]) assert.equal(model(a, { target }).name, 'Toward your target');
  assert.match(model(480, { target }).rule, /furthest below/);
  assert.equal(model(400).name, 'Back to your mix');
});
