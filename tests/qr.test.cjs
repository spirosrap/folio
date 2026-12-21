// Run with node --test tests/qr.test.cjs. Decodes the page's own QR codes with zbarimg when it is installed.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { execFileSync, spawnSync } = require('node:child_process');

const source = fs.readFileSync(path.join(__dirname, '..', 'index.html'), 'utf8');
const i = source.indexOf('// A QR code for a short text'), j = source.indexOf('// ---------- end of devices');
assert.ok(i > 0 && j > i);
const env = vm.createContext({ TextEncoder });
vm.runInContext(source.slice(i, j), env);

const has = cmd => spawnSync('sh', ['-c', `command -v ${cmd}`]).status === 0;
const tools = has('zbarimg') && has('magick');

test('sizes follow the length, up to version 10', () => {
  assert.equal(env.qrMatrix('a').length, 21);
  assert.equal(env.qrMatrix('x'.repeat(62)).length, 33);   // version 4 holds 62 bytes at medium correction
  assert.equal(env.qrMatrix('x'.repeat(63)).length, 37);
  assert.equal(env.qrMatrix('x'.repeat(213)).length, 57);
  assert.throws(() => env.qrMatrix('x'.repeat(214)));
});

test('every size reads back as the text it was made from', { skip: !tools && 'zbarimg or magick missing' }, () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'folio-qr-'));
  try {
    const texts = ['http://folio.example:8791/pair?c=012345', 'http://10.0.0.20:8791/pair?c=999999', 'Folio ✓ €',
      ...[1, 15, 30, 50, 70, 90, 110, 140, 170, 200, 213].map(n => 'http://host-' + 'a'.repeat(Math.max(0, n - 12)))].map(t => t.slice(0, 213));
    for (const [k, t] of texts.entries()) {
      const svg = path.join(dir, `${k}.svg`), png = path.join(dir, `${k}.png`);
      fs.writeFileSync(svg, env.qrSvg(t));
      execFileSync('magick', ['-density', '300', svg, '-resize', '600x600', png]);
      const got = execFileSync('zbarimg', ['--raw', '-q', png]).toString().replace(/\n$/, '');
      assert.equal(got, t, `version for ${t.length} bytes`);
    }
  } finally { fs.rmSync(dir, { recursive: true, force: true }); }
});
