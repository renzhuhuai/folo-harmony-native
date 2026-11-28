// Run from repository root: node entry/src/main/ets/services/test-services.mjs
// Behavioral tests use mocks; they do not validate native SDK signatures/runtime.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import ts from 'typescript';

const root = path.resolve(import.meta.dirname, '..');
const cache = new Map();
const storage = new Map();
let puts = 0;
let activeFlushes = 0;
let maxFlushes = 0;
const store = {
  async has(key) { return storage.has(key); },
  async get(key, fallback) { return storage.get(key) ?? fallback; },
  async put(key, value) { puts++; storage.set(key, value); },
  async flush() {
    activeFlushes++;
    maxFlushes = Math.max(maxFlushes, activeFlushes);
    await new Promise(resolve => setTimeout(resolve, 2));
    activeFlushes--;
  }
};
let requests = [];
let destroyed = 0;
let response = () => ({ responseCode: 200, result: 'ok' });
const assets = new Map();
let assetFailure = false;
const asset = {
  Tag: { ALIAS: 1, SECRET: 2, ACCESSIBILITY: 3, SYNC_TYPE: 4, CONFLICT_RESOLUTION: 5, RETURN_TYPE: 6, RETURN_LIMIT: 7 },
  Accessibility: { DEVICE_UNLOCKED: 2 }, SyncType: { NEVER: 0 },
  ConflictResolution: { OVERWRITE: 0 }, ReturnType: { ALL: 0 },
  async add(attrs) {
    if (assetFailure) throw { code: 24000001, message: 'secret-sentinel' };
    assets.set(new TextDecoder().decode(attrs.get(1)), attrs.get(2).slice());
  },
  async query(query) {
    if (assetFailure) throw { code: 24000001, message: 'secret-sentinel' };
    const value = assets.get(new TextDecoder().decode(query.get(1)));
    if (!value) throw { code: 24000002 };
    return [new Map([[2, value.slice()]])];
  },
  async remove(query) {
    if (assetFailure) throw { code: 24000001, message: 'secret-sentinel' };
    const alias = new TextDecoder().decode(query.get(1));
    if (!assets.delete(alias)) throw { code: 24000002 };
  }
};
const kits = {
  '@kit.NetworkKit': { http: {
    RequestMethod: { GET: 'GET', POST: 'POST' }, HttpDataType: { STRING: 0 },
    createHttp() { return {
      async request(url, options) { requests.push({ url, options }); return await response(url, options); },
      destroy() { destroyed++; }
    }; }
  } },
  '@kit.ArkTS': {
    url: { URL: { parseURL: value => new URL(value) } },
    util: {
      TextEncoder: class { encodeInto(text) { return new TextEncoder().encode(text); } },
      TextDecoder: { create: (encoding, options) => ({ decodeToString: data => new TextDecoder(encoding, options).decode(data) }) }
    }
  },
  '@kit.ArkData': { preferences: { MAX_VALUE_LENGTH: 16 * 1024 * 1024, async getPreferences() { return store; } } },
  '@kit.AssetStoreKit': { asset }, '@kit.AbilityKit': {}, '@kit.BasicServicesKit': {}
};
function load(file) {
  const absolute = path.resolve(file.endsWith('.ets') ? file : file + '.ets');
  if (cache.has(absolute)) return cache.get(absolute).exports;
  const source = fs.readFileSync(absolute, 'utf8');
  const compiled = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
    fileName: absolute.replace(/\.ets$/, '.ts'), reportDiagnostics: true
  });
  assert.equal((compiled.diagnostics ?? []).filter(d => d.category === ts.DiagnosticCategory.Error).length, 0);
  const module = { exports: {} };
  cache.set(absolute, module);
  const req = name => name.startsWith('.') ? load(path.resolve(path.dirname(absolute), name)) : kits[name] ?? createRequire(import.meta.url)(name);
  new Function('require', 'module', 'exports', compiled.outputText)(req, module, module.exports);
  return module.exports;
}
const { HttpClient } = load(path.join(root, 'services/HttpClient'));
const { FeedService } = load(path.join(root, 'services/FeedService'));
const { LibraryRepository } = load(path.join(root, 'services/LibraryRepository'));
const { SecretVault } = load(path.join(root, 'services/SecretVault'));
const { AiService } = load(path.join(root, 'services/AiService'));
const { createDemoSnapshot } = load(path.join(root, 'models/Models'));
const client = new HttpClient();
const friendly = error => error.message.indexOf('secret-sentinel') < 0;

await assert.rejects(client.request('http://host.test', 'GET'));
await assert.rejects(client.request('https://name:password@host.test', 'GET'));
await assert.rejects(client.request('https://host.test/#secret', 'GET'));
await assert.rejects(client.request('https://host.test', 'GET', '', 'injected\r\nheader'));
assert.equal(requests.length, 0);
assert.equal(await client.request('https://host.test/feed', 'GET'), 'ok');
assert.equal(requests[0].options.maxRedirects, 0);
assert.equal(requests[0].options.maxLimit, 2097152);
assert.equal(requests[0].options.usingCache, false);
assert.equal(requests[0].options.extraData, undefined);
assert.equal(requests[0].options.header.Authorization, undefined);
assert.equal(destroyed, 1);
response = () => ({ responseCode: 302, result: 'secret-sentinel' });
await assert.rejects(client.request('https://host.test', 'POST', '{}', 'key'), friendly);
assert.equal(requests.length, 2); // no follow-up call to a redirect target
assert.equal(destroyed, 2);
response = () => { throw { code: 2300028, message: 'secret-sentinel' }; };
await assert.rejects(client.request('https://host.test', 'GET'), /超时/);
assert.equal(destroyed, 3);
response = () => ({ responseCode: 500, result: 'secret-sentinel' });
await assert.rejects(client.request('https://host.test', 'GET'), friendly);
response = () => ({ responseCode: 200, result: '中'.repeat(800000) });
await assert.rejects(client.request('https://host.test', 'GET'), /2 MiB/);
const demo = createDemoSnapshot();
response = () => ({ responseCode: 200, result: '<rss><channel><title>Test</title><item><title>Article</title><link>https://host.test/a</link><description>Hello</description></item></channel></rss>' });
assert.equal((await new FeedService().fetch(demo.feeds[0])).articles.length, 1);

const vault = new SecretVault({});
assert.equal(await vault.read(), '');
await vault.write('safe-key');
assert.equal(await vault.read(), 'safe-key');
await assert.rejects(vault.write('bad\nkey'));
assetFailure = true;
await assert.rejects(vault.write('replacement'), friendly);
await assert.rejects(vault.read(), friendly);
await assert.rejects(vault.clear(), friendly);
assetFailure = false;
assert.equal(await vault.read(), 'safe-key');

const ai = new AiService(vault);
const beforeAction = requests.length;
assert.equal(requests.length, beforeAction); // construction is offline
const settings = { ...demo.ai, translationModel: 'translate', summaryModel: 'summary' };
const article = { ...demo.articles[0], paragraphs: ['First paragraph', '', 'Last paragraph'] };
const progress = [];
response = (_, options) => {
  assert.equal(options.header.Authorization, 'Bearer safe-key');
  const body = JSON.parse(options.extraData);
  assert.equal(body.model, 'translate');
  assert.match(body.messages[0].content, /untrusted/);
  return { responseCode: 200, result: JSON.stringify({ choices: [{ message: { content: '译文' }, finish_reason: 'stop' }] }) };
};
assert.deepEqual(await ai.translate(article, settings, (done, total) => progress.push([done, total])), ['译文', '', '译文']);
assert.deepEqual(progress, [[0, 3], [1, 3], [2, 3], [3, 3]]);
assert.equal(requests.length - beforeAction, 2);
const beforeLimit = requests.length;
await assert.rejects(ai.translate({ ...article, paragraphs: ['ok', 'x'.repeat(8001)] }, settings));
assert.equal(requests.length, beforeLimit); // all inputs checked before first request
response = (_, options) => {
  assert.equal(JSON.parse(options.extraData).model, 'summary');
  return { responseCode: 200, result: JSON.stringify({ choices: [{ message: { content: '摘要' } }] }) };
};
assert.equal(await ai.summarize(article, settings), '摘要');
response = () => ({ responseCode: 200, result: '{bad secret-sentinel' });
await assert.rejects(ai.summarize(article, settings), friendly);
response = () => ({ responseCode: 200, result: JSON.stringify({ choices: [{ message: { content: 'partial' }, finish_reason: 'length' }] }) });
await assert.rejects(ai.translate(article, settings));
response = () => ({ responseCode: 200, result: '{"data":[{"id":"b"},{"id":"a"},{"id":"a"}]}' });
assert.deepEqual(await ai.models(settings), ['a', 'b']);
await vault.clear();
assert.equal(await vault.read(), '');
await vault.clear(); // missing record is idempotent

const repository = new LibraryRepository({});
assert.equal((await repository.load()).articles.length, 0);
const first = repository.save(demo);
demo.articles[0].title = 'Later state';
const second = repository.save(demo);
await Promise.all([first, second]);
assert.equal((await repository.load()).articles[0].title, 'Later state');
assert.equal(maxFlushes, 1);
const starred = { ...demo, articles: demo.articles.map(a => ({ ...a, starred: true })) };
await repository.save(starred);
assert.equal((await repository.load()).articles[0].starred, true);
await repository.save({ ...starred, feeds: [] });
assert.equal((await repository.load()).articles[0].starred, true);
await assert.rejects(repository.save({ ...demo, feeds: [] }));
const savedBeforeLimit = storage.get('snapshot');
const huge = { ...demo, articles: demo.articles.map(a => ({ ...a, paragraphs: Array(40).fill('中'.repeat(65536)) })) };
await assert.rejects(repository.save(huge), /2 MiB/);
assert.equal(storage.get('snapshot'), savedBeforeLimit);
// Parser output boundaries remain persistable, including historical timestamps.
const parserCompatible = {
  ...demo,
  articles: [{
    ...demo.articles[0], publishedAt: Date.parse('1965-01-02T00:00:00Z'),
    paragraphs: ['x'.repeat(262144), ...Array(511).fill('short paragraph')],
    translations: []
  }]
};
await repository.save(parserCompatible);
const historical = await repository.load();
assert.equal(historical.articles[0].paragraphs.length, 512);
assert.equal(historical.articles[0].paragraphs[0].length, 262144);
assert.equal(historical.articles[0].publishedAt, parserCompatible.articles[0].publishedAt);
assert.ok(historical.articles[0].publishedAt < 0);
const goodCache = storage.get('snapshot');
for (const invalidArticle of [
  { ...parserCompatible.articles[0], paragraphs: Array(513).fill('short') },
  { ...parserCompatible.articles[0], paragraphs: ['x'.repeat(262145)] },
  { ...parserCompatible.articles[0], publishedAt: -8640000000000001 },
  { ...parserCompatible.articles[0], publishedAt: 8640000000000001 }
]) {
  await assert.rejects(repository.save({ ...demo, articles: [invalidArticle] }));
  assert.equal(storage.get('snapshot'), goodCache);
}
// Adversarial persisted JSON must fail without writing or automatic defaults.
for (const bad of ['null', '{}', '{"version":1,"feeds":null}', '[]', '{invalid']) {
  const isolated = loadFreshRepository();
  storage.set('snapshot', bad);
  const beforePuts = puts;
  await assert.rejects(isolated.load());
  await assert.rejects(isolated.save(demo));
  assert.equal(storage.get('snapshot'), bad);
  assert.equal(puts, beforePuts);
}
function loadFreshRepository() {
  cache.delete(path.join(root, 'services/LibraryRepository.ets'));
  return new (load(path.join(root, 'services/LibraryRepository')).LibraryRepository)({});
}
console.log('Service behavior checks passed: HTTPS/redirect/header safety, limits, cleanup, redaction, vault failures, AI alignment, queued persistence, and corrupt-cache preservation.');
