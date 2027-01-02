import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'
import { ensurePngDimensions } from '../lib/v5-app-icons.mjs'
import { assertVersionConsistency, writeAllVersions } from '../lib/v5-app-versioning.mjs'
import {
  TEMPLATE_APP_ID,
  initFromV5Template,
  resolveInitConfig,
} from '../lib/v5-template-init.mjs'

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')

const CUSTOM_SVG = [
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" role="img" aria-label="Aurora Pilot">',
  '  <rect x="6" y="6" width="52" height="52" rx="14" fill="#D498AD" />',
  '  <path d="M18 42L32 18L46 42H18Z" fill="none" stroke="#FFFFFF" stroke-width="4" stroke-linejoin="round" />',
  '</svg>',
].join('\n')

const SKIP_COPY_DIRS = new Set(['.git', '.dart_tool', '.tmp', 'build', 'dist-app', 'ephemeral', 'node_modules'])

async function copyTemplateSnapshot(sourceDir, destDir) {
  await fs.mkdir(destDir, { recursive: true })
  const entries = await fs.readdir(sourceDir, { withFileTypes: true })
  for (const entry of entries) {
    if (SKIP_COPY_DIRS.has(entry.name)) continue
    const src = path.join(sourceDir, entry.name)
    const dst = path.join(destDir, entry.name)
    if (entry.isDirectory()) {
      await copyTemplateSnapshot(src, dst)
    } else if (entry.isFile()) {
      await fs.copyFile(src, dst)
    }
  }
}

test('resolveInitConfig enforces SVG & strict identities and derives clean cross-platform defaults', () => {
  assert.throws(() => resolveInitConfig({ id: 'aurora-pilot', name: 'Aurora Pilot' }), /SVG/)
  assert.throws(
    () => resolveInitConfig({ id: TEMPLATE_APP_ID, name: 'Aurora Pilot', svg: CUSTOM_SVG }),
    /不能沿用模板默认/,
  )
  assert.throws(
    () => resolveInitConfig({ id: 'Bad_ID', name: 'Aurora Pilot', svg: CUSTOM_SVG }),
    /kebab-case/,
  )

  const resolved = resolveInitConfig({
    id: 'aurora-pilot',
    name: 'Aurora Pilot',
    svg: CUSTOM_SVG,
  })
  assert.equal(resolved.id, 'aurora-pilot')
  assert.equal(resolved.dartPackage, 'aurora_pilot')
  assert.equal(resolved.identifier, 'com.fastwindow.aurora_pilot')
  assert.equal(resolved.iosIdentifier, 'com.fastwindow.auroraPilot')
  assert.equal(resolved.envPrefix, 'AURORA_PILOT')
  assert.equal(resolved.version, '0.1.0')
})

test('initFromV5Template protects already-initialized repos and leaves disk untouched on --dry-run', async t => {
  const tmpRoot = await fs.mkdtemp(path.join(os.tmpdir(), 'fw-flutter-init-guard-'))
  t.after(() => fs.rm(tmpRoot, { recursive: true, force: true }))

  await copyTemplateSnapshot(REPO_ROOT, tmpRoot)
  const config = resolveInitConfig({ id: 'aurora-pilot', name: 'Aurora Pilot', svg: CUSTOM_SVG })

  const pubspecBefore = await fs.readFile(path.join(tmpRoot, 'pubspec.yaml'), 'utf8')
  const dry = await initFromV5Template({
    targetDir: tmpRoot,
    config,
    dryRun: true,
    rasterize: async () => {
      throw new Error('dry-run must not rasterize')
    },
  })
  assert.equal(dry.dryRun, true)
  assert.ok(dry.updatedFiles.length > 20)
  assert.equal(dry.movedFiles.length, 1)
  assert.equal(await fs.readFile(path.join(tmpRoot, 'pubspec.yaml'), 'utf8'), pubspecBefore)

  await fs.writeFile(
    path.join(tmpRoot, 'eucli-templates.json'),
    `${JSON.stringify({ schemaVersion: 1, templates: { 'v5-reference-app-flutter': '0.1.0' } }, null, 2)}\n`,
    'utf8',
  )
  await assert.rejects(
    () => initFromV5Template({ targetDir: tmpRoot, config, dryRun: true }),
    /sync-app-icons/,
  )
})

test('initFromV5Template end-to-end renames template snapshot, moves MainActivity.kt, regenerates icons, and passes downstream Go & version checks', async t => {
  const tmpRoot = await fs.mkdtemp(path.join(os.tmpdir(), 'fw-flutter-init-e2e-'))
  t.after(() => fs.rm(tmpRoot, { recursive: true, force: true }))

  await copyTemplateSnapshot(REPO_ROOT, tmpRoot)
  const beforeTemplates = JSON.parse(await fs.readFile(path.join(tmpRoot, 'eucli-templates.json'), 'utf8'))
  const beforeIco = await fs.readFile(path.join(tmpRoot, 'windows', 'runner', 'resources', 'app_icon.ico'))

  const result = await initFromV5Template({
    targetDir: tmpRoot,
    dryRun: false,
    config: {
      id: 'aurora-pilot',
      name: 'Aurora Pilot',
      description: '极光跨端测试应用',
      version: '0.2.0',
      svg: CUSTOM_SVG,
    },
  })
  assert.equal(result.dryRun, false)
  assert.equal(result.residualTemplateHits.length, 0)
  assert.equal(result.versionCheck.version, '0.2.0')

  // 1. eucli-templates.json drops `self`, records upstream template version, and downstream version bump succeeds!
  const afterTemplates = JSON.parse(await fs.readFile(path.join(tmpRoot, 'eucli-templates.json'), 'utf8'))
  assert.equal(afterTemplates.self, undefined)
  assert.equal(afterTemplates.templates['v5-reference-app-flutter'], beforeTemplates.self.version)
  assert.equal(await assertVersionConsistency(tmpRoot), '0.2.0')
  const bumped = await writeAllVersions('0.2.1', { baseDir: tmpRoot, dryRun: false })
  assert.equal(bumped.version, '0.2.1')
  assert.deepEqual(bumped.files, ['release.json', 'pubspec.yaml'])
  assert.equal(await assertVersionConsistency(tmpRoot), '0.2.1')

  // 2. MainActivity.kt moved cleanly & old directory removed
  const movedKotlin = path.join(tmpRoot, 'android', 'app', 'src', 'main', 'kotlin', 'com', 'fastwindow', 'aurora_pilot', 'MainActivity.kt')
  const oldKotlin = path.join(tmpRoot, 'android', 'app', 'src', 'main', 'kotlin', 'com', 'fastwindow', 'v5_reference_app_flutter', 'MainActivity.kt')
  assert.match(await fs.readFile(movedKotlin, 'utf8'), /^package com\.fastwindow\.aurora_pilot/m)
  await assert.rejects(() => fs.access(oldKotlin))

  // 3. Windows / Android / iOS icons regenerated from custom SVG
  const afterIco = await fs.readFile(path.join(tmpRoot, 'windows', 'runner', 'resources', 'app_icon.ico'))
  assert.equal(afterIco.equals(beforeIco), false)
  const androidPng = await fs.readFile(path.join(tmpRoot, 'android', 'app', 'src', 'main', 'res', 'mipmap-xxxhdpi', 'ic_launcher.png'))
  ensurePngDimensions(androidPng, 192, 'android-xxxhdpi')
  const iosPng = await fs.readFile(path.join(tmpRoot, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset', 'Icon-App-1024x1024@1x.png'))
  ensurePngDimensions(iosPng, 1024, 'ios-1024')

  // 4. Renamed .dev-tools Go module builds and passes unit tests cleanly
  const goTest = spawnSync('go', ['-C', '.dev-tools', 'test', '-count=1', './cmd/verify-ssot', './cmd/verify-build-cache', './cmd/verify-visual-tokens', './cmd/verify-path-centralization'], {
    cwd: tmpRoot,
    encoding: 'utf8',
    windowsHide: true,
  })
  assert.equal(goTest.status, 0, `customized .dev-tools test failed:\n${goTest.stderr || goTest.stdout}`)
})

test('init-from-template.mjs CLI supports --help, missing SVG rejection, and --dry-run JSON', () => {
  const help = spawnSync(process.execPath, ['scripts/init-from-template.mjs', '--help'], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
    windowsHide: true,
  })
  assert.equal(help.status, 0)
  assert.match(help.stdout, /--svg/)

  const missingSvg = spawnSync(
    process.execPath,
    ['scripts/init-from-template.mjs', '--id', 'aurora-pilot', '--name', 'Aurora Pilot', '--dry-run'],
    { cwd: REPO_ROOT, encoding: 'utf8', windowsHide: true },
  )
  assert.notEqual(missingSvg.status, 0)
  assert.match(missingSvg.stderr, /SVG/)

  const dry = spawnSync(
    process.execPath,
    ['scripts/init-from-template.mjs', '--id', 'aurora-pilot', '--name', 'Aurora Pilot', '--svg', CUSTOM_SVG, '--dry-run'],
    { cwd: REPO_ROOT, encoding: 'utf8', windowsHide: true },
  )
  assert.equal(dry.status, 0, dry.stderr)
  const payload = JSON.parse(dry.stdout)
  assert.equal(payload.dryRun, true)
  assert.equal(payload.config.id, 'aurora-pilot')
  assert.equal(payload.iconFiles.length, 22)
})
