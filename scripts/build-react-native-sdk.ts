import { mkdir, readdir, rm } from 'node:fs/promises'
import { dirname, join, relative } from 'node:path'
import { transformSync } from 'oxc-transform'

/*
 * File by file, like react-native-builder-bob, never bundled: Metro must see every import and
 * every require as written, or an optional peer (expo-device, AsyncStorage) would not be found in
 * the app's bundle. Lowered to ES2019 without helpers, so the output runs whatever Babel setup the
 * app has; declarations come from the source itself (isolatedDeclarations).
 */
const PACKAGE_DIR = join(import.meta.dir, '..', 'packages', 'react-native')
const SRC_DIR = join(PACKAGE_DIR, 'src')
const OUT_DIR = join(PACKAGE_DIR, 'dist')

async function sources(dir: string): Promise<string[]> {
  const entries = await readdir(dir, { withFileTypes: true })
  const nested = await Promise.all(
    entries.map((entry) =>
      entry.isDirectory()
        ? sources(join(dir, entry.name))
        : Promise.resolve([join(dir, entry.name)]),
    ),
  )
  return nested.flat().filter((path) => path.endsWith('.ts'))
}

await rm(OUT_DIR, { recursive: true, force: true })

let bytes = 0
for (const path of await sources(SRC_DIR)) {
  const name = relative(SRC_DIR, path)
  const result = transformSync(path, await Bun.file(path).text(), {
    lang: 'ts',
    sourceType: 'module',
    target: 'es2019',
    assumptions: { setPublicClassFields: true },
    typescript: { declaration: {}, rewriteImportExtensions: 'rewrite' },
  })
  if (result.errors.length > 0) throw new AggregateError(result.errors, `${name} did not transform`)
  if (/\bfrom\s*["']@oxc-project\/runtime|babelHelpers\./.test(result.code)) {
    throw new Error(`${name} needs a runtime helper: avoid the syntax that asked for it`)
  }
  const out = join(OUT_DIR, name.replace(/\.ts$/, '.js'))
  await mkdir(dirname(out), { recursive: true })
  await Bun.write(out, result.code)
  const declaration = (result.declaration ?? '').replace(
    /(from\s+["']\.{1,2}\/[\w./-]+)\.ts(["'])/g,
    '$1.js$2',
  )
  await Bun.write(out.replace(/\.js$/, '.d.ts'), declaration)
  bytes += result.code.length
}
console.log(`[react-native-sdk] built ${String(bytes)} B of JavaScript into dist/`)
