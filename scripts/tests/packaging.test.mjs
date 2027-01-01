import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import crypto from 'node:crypto'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import test from 'node:test'
import { inflateRawSync } from 'node:zlib'
import { assertArtifactCovered, needsPubGet } from '../build-windows.mjs'
import {
  buildRuntimeManifest,
  buildV5AppPackage,
  loadAppConfig,
  rootDir,
  stageV5AppPackage,
} from '../lib/v5-app-packaging.mjs'
import { normalizeV5AppBuildConfig, normalizeV5AppManifest } from '../lib/v5-app-package-manifest.mjs'
import {
  assertVersionConsistency,
  bumpSemver,
  readAllVersions,
  writeAllVersions,
} from '../lib/v5-app-versioning.mjs'
import { packZipDirectory } from '../lib/v5-app-zip.mjs'

function extractZipEntries(zipBuffer) {
  const entries = new Map()
  let offset = 0
  while (offset + 4 <= zipBuffer.length) {
    const sig = zipBuffer.readUInt32LE(offset)
    if (sig !== 0x04034b50) break
    const flags = zipBuffer.readUInt16LE(offset + 6)
    const method = zipBuffer.readUInt16LE(offset + 8)
    const compressedSize = zipBuffer.readUInt32LE(offset + 18)
    const uncompressedSize = zipBuffer.readUInt32LE(offset + 22)
    const nameLen = zipBuffer.readUInt16LE(offset + 26)
    const extraLen = zipBuffer.readUInt16LE(offset + 28)
    const nameStart = offset + 30
    const name = zipBuffer.subarray(nameStart, nameStart + nameLen).toString('utf8')
    const dataStart = nameStart + nameLen + extraLen
    const compressed = zipBuffer.subarray(dataStart, dataStart + compressedSize)
    const data = method === 8 ? inflateRawSync(compressed) : compressed
    assert.equal(data.length, uncompressedSize, `ZIP 条目解压长度不匹配: ${name}`)
    entries.set(name, { data, flags })
    offset = dataStart + compressedSize
  }
  return entries
}

async function createSampleFixture(tmp) {
  const appDir = path.join(tmp, 'repo')
  const buildOut = path.join(appDir, 'build', 'out')
  await fs.mkdir(path.join(buildOut, 'data'), { recursive: true })
  await fs.mkdir(path.join(appDir, 'assets'), { recursive: true })
  await fs.writeFile(path.join(appDir, 'release.json'), JSON.stringify({ version: '0.1.0' }))
  await fs.writeFile(path.join(buildOut, 'v5_reference_app_flutter.exe'), 'MZ-new-binary')
  await fs.writeFile(path.join(buildOut, 'data', 'icudtl.dat'), 'icu-new')
  await fs.writeFile(path.join(appDir, 'assets', 'icon.svg'), '<svg/>')

  const manifest = normalizeV5AppManifest(
    {
      type: 'desktop-app',
      id: 'v5-reference-app-flutter',
      name: 'v5 Reference App Flutter',
      description: 'test',
      versionSource: 'release.json',
      package: { windowsExecutable: 'v5_reference_app_flutter.exe', icon: 'assets/icon.svg' },
      commands: [
        { id: 'open-overview', title: '打开概览页' },
        { id: 'open-settings', title: '打开设置页' },
      ],
      reservedNameExemptions: [{ name: 'data', reason: 'Flutter runtime assets' }],
    },
    { appDir, expectedId: 'v5-reference-app-flutter', manifestPath: path.join(appDir, 'fw-app.json') },
  )
  const build = normalizeV5AppBuildConfig(
    {
      profiles: {
        release: {
          build: { command: 'node', args: ['-e', '0'] },
          stageDir: 'dist-app/v5-windows',
          files: [
            { from: 'build/out/v5_reference_app_flutter.exe', to: 'v5_reference_app_flutter.exe' },
            { from: 'build/out/data', to: 'data' },
            { from: 'assets/icon.svg', to: 'assets/icon.svg' },
          ],
        },
        dev: {
          build: { command: 'node', args: ['-e', '0'] },
          stageDir: 'dist-app/v5-windows-dev',
          files: [
            { from: 'build/out/v5_reference_app_flutter.exe', to: 'v5_reference_app_flutter.exe' },
            { from: 'build/out/data', to: 'data' },
            { from: 'assets/icon.svg', to: 'assets/icon.svg' },
          ],
        },
      },
    },
    { buildPath: path.join(appDir, 'fw-app.build.json'), reservedNameExemptions: manifest.reservedNameExemptions },
  )
  return { appDir, config: { ...manifest, ...build } }
}

test('loads real v5-reference-app-flutter manifest with data exemption and consistent versions', async () => {
  const version = await assertVersionConsistency()
  const versions = await readAllVersions()
  assert.equal(versions.releaseJson, version)
  assert.equal(versions.pubspecYaml, version)
  assert.equal(versions.hasTemplateSelf, true)
  assert.equal(versions.templatesSelf, version)

  const config = await loadAppConfig()
  assert.equal(config.type, 'desktop-app')
  assert.equal(config.id, 'v5-reference-app-flutter')
  assert.equal(config.executable, 'v5_reference_app_flutter.exe')
  assert.deepEqual(
    config.commands.map(c => c.id),
    ['open-overview', 'open-settings'],
  )
  assert.deepEqual(
    config.reservedNameExemptions.map(item => item.name),
    ['data'],
  )

  const runtimeManifest = buildRuntimeManifest(config, version)
  assert.deepEqual(runtimeManifest.reservedNameExemptions, config.reservedNameExemptions)
})

test('versioning enforces SSOT for both template repos (with self) and downstream repos (without self), preserves CRLF, and rejects no-op bumps', async () => {
  assert.equal(bumpSemver('0.1.0', 'patch'), '0.1.1')
  assert.equal(bumpSemver('0.1.0', 'minor'), '0.2.0')
  assert.equal(bumpSemver('0.1.0', 'major'), '1.0.0')
  assert.throws(() => bumpSemver('0.1.0', 'bogus'), /不支持的升版级别/)

  const tmp = await fs.mkdtemp(path.join(os.tmpdir(), 'fw-ref-ver-'))
  try {
    // Template repo with CRLF pubspec.yaml + self
    await fs.writeFile(path.join(tmp, 'release.json'), JSON.stringify({ version: '0.1.0' }))
    await fs.writeFile(path.join(tmp, 'pubspec.yaml'), 'name: v5_reference_app_flutter\r\nversion: 0.1.0+1\r\n')
    await fs.writeFile(
      path.join(tmp, 'eucli-templates.json'),
      JSON.stringify({ schemaVersion: 1, self: { name: 'v5-reference-app-flutter', version: '0.1.0' }, templates: {} }),
    )

    assert.equal(await assertVersionConsistency(tmp), '0.1.0')
    await assert.rejects(() => writeAllVersions('0.1.0', { baseDir: tmp }), /拒绝无变化升版/)

    const dry = await writeAllVersions('0.1.1', { baseDir: tmp, dryRun: true })
    assert.equal(dry.version, '0.1.1')
    assert.equal(dry.pubspecVersion, '0.1.1+2')
    assert.equal(await assertVersionConsistency(tmp), '0.1.0')

    await writeAllVersions('0.1.1', { baseDir: tmp, dryRun: false })
    assert.equal(await assertVersionConsistency(tmp), '0.1.1')
    const updatedPubspec = await fs.readFile(path.join(tmp, 'pubspec.yaml'), 'utf8')
    assert.ok(updatedPubspec.includes('version: 0.1.1+2\r\n'), '应保留原 CRLF 行尾而非产生混杂换行')

    // Downstream repo WITHOUT self in eucli-templates.json works cleanly
    await fs.writeFile(
      path.join(tmp, 'eucli-templates.json'),
      JSON.stringify({ schemaVersion: 1, templates: { 'v5-reference-app-flutter': '0.1.0' } }),
    )
    assert.equal(await assertVersionConsistency(tmp), '0.1.1')
    const downstreamBump = await writeAllVersions('0.2.0', { baseDir: tmp, dryRun: false })
    assert.deepEqual(downstreamBump.files, ['release.json', 'pubspec.yaml'])
    assert.equal(await assertVersionConsistency(tmp), '0.2.0')

    // Drift detection
    await fs.writeFile(path.join(tmp, 'release.json'), JSON.stringify({ version: '9.9.9' }))
    await assert.rejects(() => assertVersionConsistency(tmp), /版本声明不一致/)
  } finally {
    await fs.rm(tmp, { recursive: true, force: true })
  }
})

test('bump-app-version.mjs CLI supports --help, --check, --dry-run and rejects conflicting flags', () => {
  const help = spawnSync(process.execPath, ['scripts/bump-app-version.mjs', '--help'], { cwd: rootDir, encoding: 'utf8' })
  assert.equal(help.status, 0)
  assert.match(help.stdout, /--patch/)

  const check = spawnSync(process.execPath, ['scripts/bump-app-version.mjs', '--check'], { cwd: rootDir, encoding: 'utf8' })
  assert.equal(check.status, 0)
  assert.equal(JSON.parse(check.stdout).ok, true)

  const conflict = spawnSync(process.execPath, ['scripts/bump-app-version.mjs', '--check', '--dry-run'], { cwd: rootDir, encoding: 'utf8' })
  assert.notEqual(conflict.status, 0)
})

test('windows/CMakeLists.txt configures JNI disable, native_assets.json exclude, and idempotent Directory.Build.targets', async () => {
  const cmake = await fs.readFile(path.join(rootDir, 'windows', 'CMakeLists.txt'), 'utf8')
  assert.match(cmake, /set\(CMAKE_DISABLE_FIND_PACKAGE_JNI TRUE\)[\s\S]*include\(flutter\/generated_plugins\.cmake\)/)
  assert.match(cmake, /PATTERN "native_assets\.json" EXCLUDE/)
  assert.match(cmake, /Directory\.Build\.targets/)
  assert.match(cmake, /NOT _FW_EXISTING_DIR_BUILD_TARGETS STREQUAL _FW_DIR_BUILD_TARGETS/)
})

test('needsPubGet validates lock freshness, metadata presence, and resolved plugin symlinks without false-stale loops', async () => {
  const tmp = await fs.mkdtemp(path.join(os.tmpdir(), 'fw-ref-pubget-'))
  try {
    await fs.writeFile(path.join(tmp, 'pubspec.yaml'), 'name: v5_reference_app_flutter\n')
    await fs.writeFile(path.join(tmp, 'pubspec.lock'), 'packages: {}\n')
    await fs.mkdir(path.join(tmp, 'windows', 'flutter'), { recursive: true })
    await fs.writeFile(
      path.join(tmp, 'windows', 'flutter', 'generated_plugins.cmake'),
      'list(APPEND FLUTTER_PLUGIN_LIST\n  sample_plugin\n)\n',
    )
    assert.equal(await needsPubGet(tmp), true)

    await fs.mkdir(path.join(tmp, '.dart_tool'), { recursive: true })
    await fs.writeFile(path.join(tmp, '.dart_tool', 'package_config.json'), '{}')
    await fs.writeFile(path.join(tmp, '.dart_tool', 'version'), '3.47.6')
    await fs.writeFile(path.join(tmp, '.flutter-plugins-dependencies'), '{}')
    const pDir = path.join(tmp, 'windows', 'flutter', 'ephemeral', '.plugin_symlinks', 'sample_plugin', 'windows')
    await fs.mkdir(pDir, { recursive: true })
    await fs.writeFile(path.join(pDir, 'CMakeLists.txt'), '# ok\n')

    const now = new Date()
    const older = new Date(now.getTime() - 10_000)
    await fs.utimes(path.join(tmp, 'pubspec.yaml'), older, older)
    await fs.utimes(path.join(tmp, 'pubspec.lock'), older, older)
    // Simulate Flutter 3.47 skipping rewrite of .flutter-plugins-dependencies when plugins unchanged
    await fs.utimes(path.join(tmp, '.flutter-plugins-dependencies'), new Date(now.getTime() - 20_000), new Date(now.getTime() - 20_000))
    await fs.utimes(path.join(tmp, '.dart_tool', 'package_config.json'), now, now)
    await fs.utimes(path.join(tmp, '.dart_tool', 'version'), now, now)
    assert.equal(await needsPubGet(tmp), false)

    // Missing .flutter-plugins-dependencies triggers pub get
    await fs.rm(path.join(tmp, '.flutter-plugins-dependencies'))
    assert.equal(await needsPubGet(tmp), true)

    // Restoring file and bumping pubspec.lock triggers pub get
    await fs.writeFile(path.join(tmp, '.flutter-plugins-dependencies'), '{}')
    assert.equal(await needsPubGet(tmp), false)
    const newer = new Date(now.getTime() + 5_000)
    await fs.utimes(path.join(tmp, 'pubspec.lock'), newer, newer)
    assert.equal(await needsPubGet(tmp), true)
  } finally {
    await fs.rm(tmp, { recursive: true, force: true })
  }
})

test('build-windows.mjs passes --no-pub to flutter build windows', async () => {
  const src = await fs.readFile(path.join(rootDir, 'scripts', 'build-windows.mjs'), 'utf8')
  assert.match(src, /'build',\s*'windows',\s*BUILD_FLAG_BY_PROFILE\[profile\],\s*'--no-pub'/)
})

test('flat portable upgrade preserves user-data/window-bounds, produces deterministic UTF-8 ZIP, and rolls back on collision', async () => {
  const tmp = await fs.mkdtemp(path.join(os.tmpdir(), 'fw-ref-stage-'))
  try {
    const { appDir, config } = await createSampleFixture(tmp)
    const stageDir = path.join(appDir, 'dist-app', 'v5-windows')

    await fs.mkdir(path.join(stageDir, 'data'), { recursive: true })
    await fs.mkdir(path.join(stageDir, 'user-data'), { recursive: true })
    await fs.writeFile(path.join(stageDir, 'v5_reference_app_flutter.exe'), 'MZ-old-binary')
    await fs.writeFile(path.join(stageDir, 'data', 'icudtl.dat'), 'icu-old')
    await fs.writeFile(path.join(stageDir, 'window-bounds.json'), '{"x":10,"y":20}')
    await fs.writeFile(path.join(stageDir, 'user-data', 'keep.txt'), 'user-asset')

    const staged = await stageV5AppPackage(config, { noBuild: true, profile: 'release' })
    assert.equal(staged.executablePath, path.join(stageDir, 'v5_reference_app_flutter.exe'))
    assert.equal(await fs.readFile(path.join(stageDir, 'v5_reference_app_flutter.exe'), 'utf8'), 'MZ-new-binary')
    assert.equal(await fs.readFile(path.join(stageDir, 'data', 'icudtl.dat'), 'utf8'), 'icu-new')
    assert.equal(await fs.readFile(path.join(stageDir, 'window-bounds.json'), 'utf8'), '{"x":10,"y":20}')
    assert.equal(await fs.readFile(path.join(stageDir, 'user-data', 'keep.txt'), 'utf8'), 'user-asset')

    const outDir1 = path.join(tmp, 'out1')
    const outDir2 = path.join(tmp, 'out2')
    const pkg1 = await buildV5AppPackage(config, { noBuild: true, outDir: outDir1 })
    const pkg2 = await buildV5AppPackage(config, { noBuild: true, outDir: outDir2 })
    assert.equal(pkg1.zipName, 'v5-reference-app-flutter-0.1.0-windows.zip')
    assert.equal(pkg1.sha256, pkg2.sha256, '固定时间戳 ZIP 应逐字节可复现')

    const zipBytes = await fs.readFile(pkg1.zipPath)
    const actualSha = crypto.createHash('sha256').update(zipBytes).digest('hex')
    assert.equal(pkg1.sha256, actualSha)

    const entries = extractZipEntries(zipBytes)
    assert.deepEqual(
      [...entries.keys()],
      ['assets/icon.svg', 'data/icudtl.dat', 'fw-app.json', 'v5_reference_app_flutter.exe'],
    )
    assert.equal(entries.has('user-data/keep.txt'), false)

    // UTF-8 filename flag + code-point sort test
    const utf8Src = path.join(tmp, 'utf8-zip-src')
    await fs.mkdir(utf8Src, { recursive: true })
    await fs.writeFile(path.join(utf8Src, '说明.txt'), '中文内容')
    await fs.writeFile(path.join(utf8Src, 'B.txt'), 'upper')
    await fs.writeFile(path.join(utf8Src, 'a.txt'), 'lower')
    const utf8Zip = path.join(tmp, 'utf8.zip')
    packZipDirectory(utf8Src, utf8Zip)
    const utf8Entries = extractZipEntries(await fs.readFile(utf8Zip))
    assert.deepEqual([...utf8Entries.keys()], ['B.txt', 'a.txt', '说明.txt'])
    assert.equal(utf8Entries.get('说明.txt').flags & 0x0800, 0x0800)

    await assert.rejects(() => buildV5AppPackage(config, { noBuild: true, profile: 'dev' }), /只允许 release/)

    // Rollback on collision preserves previous files
    const rollbackStage = path.join(tmp, 'rollback-stage')
    await fs.mkdir(rollbackStage, { recursive: true })
    await fs.writeFile(path.join(rollbackStage, 'v5_reference_app_flutter.exe'), 'MZ-before-rollback')
    await fs.writeFile(path.join(rollbackStage, 'data'), 'conflicting-file-where-dir-expected')

    await assert.rejects(
      () => stageV5AppPackage(config, { noBuild: true, profile: 'release', stageDir: rollbackStage }),
      /拒绝覆盖目录/,
    )
    assert.equal(await fs.readFile(path.join(rollbackStage, 'v5_reference_app_flutter.exe'), 'utf8'), 'MZ-before-rollback')
  } finally {
    await fs.rm(tmp, { recursive: true, force: true })
  }
})

test('manifest validation rejects unexempted reserved dirs, traversal, and duplicates; assertArtifactCovered catches drift', async () => {
  const tmp = await fs.mkdtemp(path.join(os.tmpdir(), 'fw-ref-manifest-neg-'))
  try {
    const baseBuild = files => ({
      profiles: {
        release: { build: { command: 'node', args: ['-e', '0'] }, stageDir: 'dist-app/r', files },
        dev: { build: { command: 'node', args: ['-e', '0'] }, stageDir: 'dist-app/d', files },
      },
    })
    for (const reserved of ['data/icudtl.dat', 'webview2/cache', 'package/bin.dll']) {
      assert.throws(
        () => normalizeV5AppBuildConfig(baseBuild([{ from: 'a', to: reserved }]), { buildPath: 'fw-app.build.json' }),
        /不允许写入保留目录/,
      )
    }
    assert.throws(
      () => normalizeV5AppBuildConfig(baseBuild([{ from: '../secret', to: 'a.dll' }]), { buildPath: 'fw-app.build.json' }),
      /不安全/,
    )
    assert.throws(
      () => normalizeV5AppBuildConfig(baseBuild([{ from: 'a', to: 'fw-app.json' }]), { buildPath: 'fw-app.build.json' }),
      /不能覆盖 fw-app\.json/,
    )

    const outDir = path.join(tmp, 'build', 'out')
    await fs.mkdir(outDir, { recursive: true })
    await fs.writeFile(path.join(outDir, 'v5_reference_app_flutter.exe'), 'exe')
    await fs.writeFile(path.join(outDir, 'extra.dll'), 'dll')
    const cfgPath = path.join(tmp, 'fw-app.build.json')
    await fs.writeFile(
      cfgPath,
      JSON.stringify({
        profiles: {
          release: { files: [{ from: 'build/out/v5_reference_app_flutter.exe', to: 'v5_reference_app_flutter.exe' }] },
          dev: { files: [{ from: 'build/out/v5_reference_app_flutter.exe', to: 'v5_reference_app_flutter.exe' }] },
        },
      }),
    )
    await assert.rejects(
      () => assertArtifactCovered(outDir, 'release', { configPath: cfgPath, baseDir: tmp }),
      /未登记到 fw-app\.build\.json/,
    )

    await fs.rm(path.join(outDir, 'extra.dll'))
    await fs.writeFile(path.join(outDir, 'v5_reference_app_flutter.pdb'), 'pdb')
    await assertArtifactCovered(outDir, 'dev', { configPath: cfgPath, baseDir: tmp })
    await assert.rejects(
      () => assertArtifactCovered(outDir, 'release', { configPath: cfgPath, baseDir: tmp }),
      /未登记到 fw-app\.build\.json/,
    )

    await fs.rm(path.join(outDir, 'v5_reference_app_flutter.pdb'))
    await fs.rm(path.join(outDir, 'v5_reference_app_flutter.exe'))
    await assert.rejects(
      () => assertArtifactCovered(outDir, 'release', { configPath: cfgPath, baseDir: tmp }),
      /声明了不存在的构建产物/,
    )
  } finally {
    await fs.rm(tmp, { recursive: true, force: true })
  }
})
