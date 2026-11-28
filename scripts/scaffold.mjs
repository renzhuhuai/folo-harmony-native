import { writeFile, mkdir } from 'node:fs/promises';

const files = {
  'AppScope/app.json5': { app: { bundleName: 'io.github.renzhuhuai.ripplereader', vendor: 'Ripple Reader contributors', versionCode: 10000, versionName: '0.1.0', icon: '$media:app_icon', label: '$string:app_name' } },
  'AppScope/resources/base/element/string.json': { string: [{ name: 'app_name', value: '涟读' }] },
  'oh-package.json5': { modelVersion: '26.0.0', name: 'ripple-reader-harmony', version: '0.1.0', description: 'Native ArkTS RSS reader with BYOK AI', dependencies: {}, devDependencies: {} },
  'hvigor/hvigor-config.json5': { modelVersion: '26.0.0', dependencies: {}, execution: {}, logging: {}, debugging: {}, nodeOptions: {} },
  'build-profile.json5': { app: { signingConfigs: [], products: [{ name: 'default', targetSdkVersion: '26.0.0', compatibleSdkVersion: '26.0.0', runtimeOS: 'HarmonyOS', buildOption: { strictMode: { caseSensitiveCheck: true, useNormalizedOHMUrl: true } } }], buildModeSet: [{ name: 'debug' }, { name: 'release' }] }, modules: [{ name: 'entry', srcPath: './entry', targets: [{ name: 'default', applyToProducts: ['default'] }] }] },
  'entry/build-profile.json5': { apiType: 'stageMode', buildOption: {}, buildOptionSet: [{ name: 'release', arkOptions: { obfuscation: { ruleOptions: { enable: false, files: ['./obfuscation-rules.txt'] } } } }], targets: [{ name: 'default' }] },
  'entry/oh-package.json5': { name: 'entry', version: '0.1.0', description: 'Ripple native reader', main: '', author: '', license: 'AGPL-3.0-only', dependencies: {} },
  'entry/src/main/module.json5': { module: { name: 'entry', type: 'entry', description: '$string:module_desc', mainElement: 'EntryAbility', deviceTypes: ['phone', 'tablet', '2in1'], deliveryWithInstall: true, installationFree: false, pages: '$profile:main_pages', abilities: [{ name: 'EntryAbility', srcEntry: './ets/entryability/EntryAbility.ets', description: '$string:module_desc', icon: '$media:app_icon', label: '$string:app_name', startWindowIcon: '$media:app_icon', startWindowBackground: '$color:start_window_background', exported: true, skills: [{ entities: ['entity.system.home'], actions: ['action.system.home'] }] }], requestPermissions: [{ name: 'ohos.permission.INTERNET' }] } },
  'entry/src/main/resources/base/element/string.json': { string: [{ name: 'app_name', value: '涟读' }, { name: 'module_desc', value: '原生 RSS 阅读与自选模型 AI 助手' }] },
  'entry/src/main/resources/base/element/color.json': { color: [{ name: 'start_window_background', value: '#F4F7FB' }] },
  'entry/src/main/resources/base/profile/main_pages.json': { src: ['pages/Index'] }
};
for (const [path, value] of Object.entries(files)) {
  await writeFile(path, JSON.stringify(value, null, 2) + '\n', { flag: 'wx' });
}
await writeFile('hvigorfile.ts', "import { appTasks } from '@ohos/hvigor-ohos-plugin';\nexport default { system: appTasks, plugins: [] };\n", { flag: 'wx' });
await writeFile('entry/hvigorfile.ts', "import { hapTasks } from '@ohos/hvigor-ohos-plugin';\nexport default { system: hapTasks, plugins: [] };\n", { flag: 'wx' });
await writeFile('entry/obfuscation-rules.txt', '# Add project obfuscation rules here.\n', { flag: 'wx' });
const icon = `<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256"><defs><linearGradient id="b" x2="1" y2="1"><stop stop-color="#d7f4ef"/><stop offset="1" stop-color="#b5b4fa"/></linearGradient><linearGradient id="g" x2="1" y2="1"><stop stop-color="#ffffff" stop-opacity=".95"/><stop offset="1" stop-color="#fff" stop-opacity=".35"/></linearGradient></defs><rect width="256" height="256" rx="64" fill="url(#b)"/><rect x="44" y="45" width="168" height="166" rx="53" fill="url(#g)" stroke="#fff" stroke-width="2"/><path d="M87 166V88h27c31 0 49 13 49 37 0 19-12 31-32 35l35 29" fill="none" stroke="#32675f" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/><circle cx="178" cy="75" r="12" fill="#fff" fill-opacity=".85"/></svg>`;
for (const path of ['AppScope/resources/base/media/app_icon.svg', 'entry/src/main/resources/base/media/app_icon.svg']) {
  await writeFile(path, icon, { flag: 'wx' });
}
console.log('Created HarmonyOS project configuration and original icon.');
