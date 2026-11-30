import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import test from 'node:test';
import { checkRelease } from './check-release.mjs';

function fixture(t) {
  const root = mkdtempSync(join(tmpdir(), 'nodeql-release-test-'));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const bundle = join(root, 'bundle');
  mkdirSync(bundle);
  function put(name, contents = 'fixture') {
    const path = join(bundle, name);
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, contents);
    return path;
  }
  return { root, bundle, put };
}

test('accepts normal workshop assets without modifying files', (t) => {
  const { bundle, put } = fixture(t);
  const path = put('assets/solution.md', 'An intentional teaching solution.');
  put('assets/translations/en.json', '{"title":"NodeQL"}');
  const digest = () => createHash('sha256').update(readFileSync(path)).digest('hex');
  const before = digest();
  const report = checkRelease(bundle);
  assert.equal(report.passed, true);
  assert.equal(report.filesInspected, 2);
  assert.equal(report.targetModified, false);
  assert.equal(digest(), before);
});

for (const [name, contents] of [
  ['.env', 'API_TOKEN=TEST_ONLY'],
  ['.env.production', 'PASSWORD=TEST_ONLY'],
  ['signing.p12', 'fixture'],
  ['key.properties', 'fixture'],
  ['id_ed25519', 'fixture'],
  ['signing.pem', '-----BEGIN PRIVATE KEY-----\nTEST_ONLY'],
  ['app.macos-arm64.symbols', 'fixture'],
  ['app.windows-x64.pdb', 'fixture'],
  ['App.dSYM/Contents/Resources/DWARF/App', 'fixture'],
  ['app.obfuscation.json', '[]'],
  ['.blarc', '{}'],
]) {
  test(`rejects shipping ${name} without printing its contents`, (t) => {
    const { bundle, put } = fixture(t);
    put(name, contents);
    const report = checkRelease(bundle);
    assert.equal(report.passed, false);
    assert.ok(report.findings.length > 0);
    assert.equal(JSON.stringify(report).includes('TEST_ONLY'), false);
  });
}

test('BLA detects embedded source in standalone and inline maps', (t) => {
  const { bundle, put } = fixture(t);
  const map = JSON.stringify({ version: 3, sources: ['private.dart'], sourcesContent: ['PRIVATE_SOURCE'] });
  put('bundle.js.map', map);
  put('inline.js', `//# sourceMappingURL=data:application/json;base64,${Buffer.from(map).toString('base64')}`);
  const report = checkRelease(bundle);
  assert.equal(report.passed, false);
  assert.equal(report.findings.filter((f) => f.kind === 'embedded-source-text').length, 2);
  assert.equal(JSON.stringify(report).includes('PRIVATE_SOURCE'), false);
});

test('rejects unresolved source map references and incomplete BLA scans', (t) => {
  const { bundle, put } = fixture(t);
  put('reference.js', '//# sourceMappingURL=https://example.invalid/private.map');
  put('large.js', 'a'.repeat(2 * 1024 * 1024 + 1));
  const report = checkRelease(bundle);
  assert.equal(report.passed, false);
  assert.ok(report.findings.some((f) => f.kind === 'unverified-map-reference'));
  assert.ok(report.limitations.some((f) => f.reason === 'read-size-limit'));
});

test('accepts internal framework aliases and rejects external or dangling links', (t) => {
  const { root, bundle, put } = fixture(t);
  const target = put('Versions/A/Resources/Info.plist');
  symlinkSync(target, join(bundle, 'Info.plist'));
  assert.equal(checkRelease(bundle).passed, true);
  const outside = join(root, 'outside.txt');
  writeFileSync(outside, 'fixture');
  symlinkSync(outside, join(bundle, 'outside.txt'));
  assert.equal(checkRelease(bundle).passed, false);
  symlinkSync(join(root, 'missing'), join(bundle, 'dangling'));
  assert.throws(() => checkRelease(bundle));
});

test('refuses empty bundles, missing native binaries, and non-native substitutes', (t) => {
  const { bundle, put } = fixture(t);
  assert.throws(() => checkRelease(bundle), /empty/);
  put('app.so', 'This is not a binary.');
  assert.throws(() => checkRelease(bundle, { nativePaths: ['missing.so'] }));
  assert.throws(() => checkRelease(bundle, { nativePaths: ['app.so'] }));
  assert.throws(() => checkRelease(bundle, { nativePaths: ['../outside'] }));
});

test('CLI exits unsuccessfully for leaks and keeps reports out of the bundle', (t) => {
  const { root, bundle, put } = fixture(t);
  put('.env', 'API_TOKEN=TEST_ONLY');
  const cli = fileURLToPath(new URL('./check-release.mjs', import.meta.url));
  const run = (...args) => spawnSync(process.execPath, [cli, bundle, ...args], { encoding: 'utf8' });
  const result = run();
  assert.equal(result.status, 1);
  assert.equal(JSON.parse(result.stdout).passed, false);
  const inBundle = run('--report', join(bundle, 'report.json'));
  assert.equal(inBundle.status, 1);
  assert.match(inBundle.stderr, /outside the shipping bundle/);
  const output = join(root, 'reports', 'release.json');
  const saved = run('--report', output);
  assert.equal(saved.status, 1);
  assert.equal(JSON.parse(readFileSync(output, 'utf8')).passed, false);
  symlinkSync(bundle, join(root, 'alias'), 'junction');
  assert.match(run('--report', join(root, 'alias', 'new', 'report.json')).stderr, /outside the shipping bundle/);
  const secret = put('signing.key', '-----BEGIN PRIVATE KEY-----\nTEST_ONLY');
  const linkedReport = join(root, 'linked-report.json');
  symlinkSync(secret, linkedReport);
  assert.equal(run('--report', linkedReport).status, 1);
  assert.match(readFileSync(secret, 'utf8'), /TEST_ONLY/);
  assert.equal(JSON.parse(readFileSync(linkedReport, 'utf8')).passed, false);
});
