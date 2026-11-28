import { readFile, readdir } from 'node:fs/promises';
import assert from 'node:assert/strict';

const parse = async file => JSON.parse(await readFile(file, 'utf8'));
const app = await parse('AppScope/app.json5');
const profile = await parse('build-profile.json5');
const module = (await parse('entry/src/main/module.json5')).module;
assert.equal(app.app.bundleName, 'io.github.renzhuhuai.ripplereader');
assert.equal(module.type, 'entry');
assert.equal(module.mainElement, 'EntryAbility');
assert.deepEqual(module.requestPermissions, [{ name: 'ohos.permission.INTERNET' }]);
assert.equal(profile.app.signingConfigs.length, 0);
assert.equal(profile.app.products[0].compatibleSdkVersion, '26.0.0');
const pages = await parse('entry/src/main/resources/base/profile/main_pages.json');
assert.deepEqual(pages.src, ['pages/Index']);
const ui = await readFile('entry/src/main/ets/pages/Index.ets', 'utf8');
assert.ok(!ui.includes('Web({'), 'UI must stay native');
for (const token of ['backgroundBlurStyle', 'reduceTransparency', 'runAi', 'refreshFeeds', 'starred']) assert.ok(ui.includes(token));
for (const folder of ['core', 'models', 'services', 'pages', 'components', 'entryability']) {
  for (const file of await readdir(`entry/src/main/ets/${folder}`)) {
    if (!file.endsWith('.ets')) continue;
    const content = await readFile(`entry/src/main/ets/${folder}/${file}`, 'utf8');
    assert.ok(!/\b(?:as\s+any|:\s*any|:\s*unknown)\b/.test(content), `${file} contains unsupported broad types`);
    assert.ok(!/sk-[a-zA-Z0-9]{20,}/.test(content), `${file} contains a probable API secret`);
  }
}
console.log('Project configuration and native UI structure checks passed.');
console.log('These checks do not replace hvigor / ArkTS compilation or device testing.');
