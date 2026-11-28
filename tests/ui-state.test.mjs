import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve, dirname } from 'node:path';
import ts from 'typescript';

// Exercise the real controller methods without claiming to render ArkUI.
function controller() {
  const cache = new Map();
  const kits = {
    '@kit.AbilityKit': {},
    '@kit.NetworkKit': { http: {} },
    '@kit.ArkTS': { util: {} },
    '@kit.ArkData': { preferences: {} },
    '@kit.AssetStoreKit': { asset: {} },
    '@kit.BasicServicesKit': {}
  };
  function load(path) {
    const file = path.endsWith('.ets') ? path : path + '.ets';
    if (cache.has(file)) return cache.get(file).exports;
    let source = readFileSync(file, 'utf8');
    if (file.endsWith('/pages/Index.ets')) {
      source = source.slice(0, source.indexOf('\n  @Builder')) + '\n}\nexport { Index };\n';
      source = source.replace(/^@(?:Entry|Component)\s*$/gm, '').replace(/@State\s+/g, '').replace('struct Index {', 'class Index {');
    }
    const result = ts.transpileModule(source, {
      fileName: file.replace(/\.ets$/, '.ts'),
      compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
      reportDiagnostics: true
    });
    assert.equal((result.diagnostics || []).filter(d => d.category === ts.DiagnosticCategory.Error).length, 0);
    const module = { exports: {} };
    cache.set(file, module);
    const require = name => name.startsWith('.') ? load(resolve(dirname(file), name)) : kits[name];
    new Function('require', 'module', 'exports', result.outputText)(require, module, module.exports);
    return module.exports;
  }
  const Index = load(resolve('entry/src/main/ets/pages/Index')).Index;
  const app = new Index();
  app.loaded = true;
  return app;
}

test('leaving demo blocks writes and hides data while real library loads', async () => {
  const app = controller();
  app.demo = true;
  let release;
  app.initialize = () => new Promise(resolve => { release = resolve; });
  const leaving = app.endDemo();
  assert.equal(app.demo, false);
  assert.equal(app.loaded, false);
  assert.equal(app.busy, true);
  let writes = 0;
  app.repository = { save: async () => { writes++; } };
  await assert.rejects(app.persist(app.library), /不可用/);
  assert.equal(writes, 0);
  release();
  await leaving;
  assert.equal(app.busy, false);
});

test('unstar after unsubscribe removes orphan only after successful persistence', async () => {
  const app = controller();
  const article = { id: 'a', feedId: 'removed', feedTitle: 'Old', title: 'Saved', url: '', author: '', publishedAt: 0, paragraphs: ['text'], read: true, starred: true, translations: [], summary: '' };
  app.library.articles = [article];
  app.selectedArticle = 'a';
  app.repository = { save: async next => { assert.equal(next.articles.length, 0); } };
  await app.toggleStar(article);
  assert.equal(app.library.articles.length, 0);
  assert.equal(app.selectedArticle, '');
});

test('failed persistence retains original library and releases mutation lock', async () => {
  const app = controller();
  const original = app.library;
  app.repository = { save: async () => { throw new Error('disk unavailable'); } };
  const next = structuredClone(original);
  next.reader.fontSize = 25;
  await assert.rejects(app.persist(next), /disk unavailable/);
  assert.equal(app.library, original);
  assert.equal(app.busy, false);
});

test('delayed remove callback and billable AI actions respect load and busy guards', async () => {
  const app = controller();
  const article = { id: 'a', feedId: 'f', feedTitle: 'Feed', title: 'Article', url: '', author: '', publishedAt: 0, paragraphs: ['text'], read: true, starred: false, translations: [], summary: '' };
  const feed = { id: 'f', title: 'Feed', url: 'https://example.com/rss', color: '#000000' };
  app.library.feeds = [feed];
  app.library.articles = [article];
  app.selectedArticle = 'a';
  app.hasKey = true;
  let requests = 0;
  app.aiService = { summarize: async () => { requests++; return 'summary'; } };
  app.writable = false;
  await app.runAi(false);
  assert.equal(requests, 0);
  app.writable = true;
  app.busy = true;
  await app.confirmRemoveFeed(feed);
  assert.equal(app.library.feeds.length, 1);
});
