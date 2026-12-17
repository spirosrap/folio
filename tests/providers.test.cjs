const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
const section = source.slice(source.indexOf('let aiConfig ='), source.indexOf('// ================= appearance:'));

test('the inline scripts parse together', () => {
  for (const m of source.matchAll(/<script>([\s\S]*?)<\/script>/g)) new vm.Script(m[1]);
});

test('settings switch changes new requests, keeps authors, and handles a missing CLI', async () => {
  const buttons = ['claude', 'codex'].map(provider => ({
    dataset: { provider }, setAttribute(k, v) { this[k] = v; },
    querySelector(k) { return this[k] ||= {}; }
  }));
  const elements = { lkAI: { querySelectorAll: () => buttons } };
  const config = { provider: 'claude', choices: {
    claude: { available: true, model: 'Claude Opus 5.5' },
    codex: { available: true, model: 'test-model' }
  }};
  const calls = [];
  const env = vm.createContext({
    $: id => elements[id] ||= {}, document: { querySelectorAll: () => [] },
    IN: { one: {} }, paKey: '', AI: null, LN: null, RS: null, PU: null, lnErr: '',
    renderPages() {}, toast(message, bad) { assert.ok(!bad, message); },
    post(path, body, method) { calls.push({ path, provider: body.provider, method }); return { ...config, provider: body.provider }; },
    config,
  });
  vm.runInContext(section + '\napplyAI(config);', env);
  assert.equal(buttons[0]['aria-pressed'], true);
  await elements.lkAI.onclick({ target: { closest: () => buttons[1] } });
  assert.equal(buttons[1]['aria-pressed'], true);
  assert.match(elements.aiQ.placeholder, /^Ask Codex/);
  assert.equal(elements.aiCompany.textContent, 'OpenAI');
  assert.equal(vm.runInContext('aiAuthor({})', env), 'Claude');
  assert.equal(vm.runInContext('aiAuthor({provider:"codex"})', env), 'Codex');
  vm.runInContext('aiPost("/api/import", {text: "test"})', env);
  assert.deepEqual(calls, [{ path: '/api/ai', provider: 'codex', method: 'PUT' }, { path: '/api/import', provider: 'codex', method: undefined }]);
  config.choices.codex.available = false;
  vm.runInContext('applyAI(config)', env);
  assert.equal(buttons[1].disabled, true);
  assert.equal(elements.aiCompany.textContent, 'Anthropic');
});
