import ts from 'typescript';
import { readdir, readFile, writeFile, mkdir } from 'node:fs/promises';
import { resolve } from 'node:path';
import { spawnSync } from 'node:child_process';

const root = resolve('.test-build');
for (const folder of ['core', 'models']) {
  await mkdir(`${root}/${folder}`, { recursive: true });
  for (const file of await readdir(`entry/src/main/ets/${folder}`)) {
    if (!file.endsWith('.ets')) continue;
    const source = await readFile(`entry/src/main/ets/${folder}/${file}`, 'utf8');
    const result = ts.transpileModule(source, {
      fileName: file.replace(/\.ets$/, '.ts'),
      compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ES2022, strict: true },
      reportDiagnostics: true
    });
    const errors = (result.diagnostics || []).filter(d => d.category === ts.DiagnosticCategory.Error);
    if (errors.length) throw new Error(ts.formatDiagnosticsWithColorAndContext(errors, {
      getCanonicalFileName: x => x, getCurrentDirectory: () => process.cwd(), getNewLine: () => '\n'
    }));
    const output = result.outputText.replace(/(from\s+['"])(\.{1,2}\/[^'"]+)(['"])/g, (_, before, path, after) => before + (path.endsWith('.js') ? path : path + '.js') + after);
    await writeFile(`${root}/${folder}/${file.replace(/\.ets$/, '.js')}`, output);
    await writeFile(`${root}/${folder}/${file.replace(/\.ets$/, '.ts')}`, source);
  }
}
const sourceFiles = [];
for (const folder of ['core', 'models']) {
  for (const file of await readdir(`${root}/${folder}`)) if (file.endsWith('.ts')) sourceFiles.push(`${root}/${folder}/${file}`);
}
const program = ts.createProgram(sourceFiles, { noEmit: true, strict: true, target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ES2022, moduleResolution: ts.ModuleResolutionKind.Bundler });
const diagnostics = ts.getPreEmitDiagnostics(program);
if (diagnostics.length) {
  console.error(ts.formatDiagnosticsWithColorAndContext(diagnostics, { getCanonicalFileName: x => x, getCurrentDirectory: () => process.cwd(), getNewLine: () => '\n' }));
  process.exit(1);
}
console.log('Pure core TypeScript strict check passed (not a native ArkTS compiler).');
const tests = (await readdir('tests')).filter(x => x.endsWith('.test.mjs')).map(x => 'tests/' + x);
const result = spawnSync(process.execPath, ['--test', ...tests], { stdio: 'inherit' });
process.exit(result.status ?? 1);
