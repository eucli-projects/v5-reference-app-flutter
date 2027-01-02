import fs from 'node:fs/promises'
import path from 'node:path'
import process from 'node:process'
import { fileURLToPath } from 'node:url'
import { rootDir, run } from './lib/v5-app-packaging.mjs'

const BUILD_FLAG_BY_PROFILE = { release: '--release', dev: '--debug' }
const OUTPUT_DIR_BY_PROFILE = { release: 'Release', dev: 'Debug' }
const DEV_IGNORED_SYMBOL_EXTS = new Set(['.pdb', '.ilk', '.exp', '.lib'])

function parseArgs(argv) {
  const out = { profile: 'release' }
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i]
    if (arg === '--profile') {
      const value = argv[i + 1]
      if (value === undefined || value.startsWith('-')) {
        throw new Error('参数 --profile 缺少取值')
      }
      const profile = value.trim()
      if (!(profile in BUILD_FLAG_BY_PROFILE)) throw new Error(`未知 profile: ${profile}`)
      out.profile = profile
      i += 1
      continue
    }
    throw new Error(`未知参数: ${arg}`)
  }
  return out
}

export function collectCoveredEntryNames(files, prefix) {
  const covered = new Set()
  for (const file of files) {
    const from = String(file?.from || '').replaceAll('\\', '/')
    if (!from.startsWith(prefix)) continue
    covered.add(from.slice(prefix.length).split('/')[0])
  }
  return covered
}

export async function assertArtifactCovered(
  outDir,
  profile,
  { configPath = path.join(rootDir, 'fw-app.build.json'), baseDir = rootDir } = {},
) {
  const buildConfig = JSON.parse(await fs.readFile(configPath, 'utf8'))
  const profileConfig = buildConfig.profiles?.[profile]
  if (!profileConfig) throw new Error(`fw-app.build.json 缺少 profile: ${profile}`)
  const prefix = `${path.relative(baseDir, outDir).replaceAll('\\', '/')}/`
  const covered = collectCoveredEntryNames(profileConfig.files || [], prefix)
  const actualEntries = (await fs.readdir(outDir, { withFileTypes: true }))
    .map(entry => entry.name)
    .filter(name => !(profile === 'dev' && DEV_IGNORED_SYMBOL_EXTS.has(path.extname(name).toLowerCase())))

  const missingInConfig = actualEntries.filter(name => !covered.has(name)).sort()
  if (missingInConfig.length > 0) {
    throw new Error(
      `构建产物存在未登记到 fw-app.build.json (${profile}) 的顶层条目: ${missingInConfig.join(', ')}`,
    )
  }

  for (const name of covered) {
    const full = path.join(outDir, name)
    const exists = await fs.access(full).then(() => true).catch(() => false)
    if (!exists) {
      throw new Error(`fw-app.build.json (${profile}) 声明了不存在的构建产物: ${prefix}${name}`)
    }
  }
}

function extractGeneratedWindowsPlugins(cmakeContent) {
  const plugins = []
  for (const listName of ['FLUTTER_PLUGIN_LIST', 'FLUTTER_FFI_PLUGIN_LIST']) {
    const match = cmakeContent.match(new RegExp(`list\\(APPEND\\s+${listName}\\s*([\\s\\S]*?)\\)`, 'm'))
    if (!match) continue
    for (const token of match[1].split(/\s+/)) {
      const name = token.trim()
      if (name && !name.startsWith('#')) plugins.push(name)
    }
  }
  return plugins
}

export async function needsPubGet(baseDir = rootDir) {
  const pkgConfigPath = path.join(baseDir, '.dart_tool', 'package_config.json')
  const dartToolVersionPath = path.join(baseDir, '.dart_tool', 'version')
  const pluginsDepsPath = path.join(baseDir, '.flutter-plugins-dependencies')
  const symlinksDir = path.join(baseDir, 'windows', 'flutter', 'ephemeral', '.plugin_symlinks')
  const generatedPluginsPath = path.join(baseDir, 'windows', 'flutter', 'generated_plugins.cmake')
  try {
    const [pkgStat, versionStat, pluginsDepsStat, yamlStat, lockStat, symlinksStat] = await Promise.all([
      fs.stat(pkgConfigPath),
      fs.stat(dartToolVersionPath),
      fs.stat(pluginsDepsPath),
      fs.stat(path.join(baseDir, 'pubspec.yaml')),
      fs.stat(path.join(baseDir, 'pubspec.lock')),
      fs.stat(symlinksDir),
    ])
    if (!symlinksStat.isDirectory() || !pluginsDepsStat.isFile()) return true
    // `.flutter-plugins-dependencies` is intentionally left untouched by Flutter 3.47+ when the
    // resolved plugin list does not change, so only check its presence; use `package_config.json`
    // and `.dart_tool/version` (unconditionally rewritten by `flutter pub get`) for freshness.
    const newestInputMs = Math.max(yamlStat.mtimeMs, lockStat.mtimeMs)
    if (pkgStat.mtimeMs < newestInputMs || versionStat.mtimeMs < newestInputMs) {
      return true
    }
    const generatedCmake = await fs.readFile(generatedPluginsPath, 'utf8')
    const plugins = extractGeneratedWindowsPlugins(generatedCmake)
    for (const pluginName of plugins) {
      const targetCmake = path.join(symlinksDir, pluginName, 'windows', 'CMakeLists.txt')
      const targetStat = await fs.stat(targetCmake)
      if (!targetStat.isFile()) return true
    }
    return false
  } catch {
    return true
  }
}

async function main() {
  const { profile } = parseArgs(process.argv.slice(2))
  if (await needsPubGet(rootDir)) {
    await run('flutter', ['pub', 'get', '--enforce-lockfile'], rootDir)
  }
  await run('flutter', ['build', 'windows', BUILD_FLAG_BY_PROFILE[profile], '--no-pub'], rootDir)

  const outDir = path.join(rootDir, 'build', 'windows', 'x64', 'runner', OUTPUT_DIR_BY_PROFILE[profile])
  await assertArtifactCovered(outDir, profile)
  console.log(JSON.stringify({ ok: true, profile, outDir }))
}

if (process.argv[1] && path.resolve(process.argv[1]) === path.resolve(fileURLToPath(import.meta.url))) {
  main().catch(error => {
    console.error(`[build-windows] ${error.message}`)
    process.exit(1)
  })
}
