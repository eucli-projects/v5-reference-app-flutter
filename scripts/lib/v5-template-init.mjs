import fs from 'node:fs/promises'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { syncV5AppIcons, validateSvgSource } from './v5-app-icons.mjs'
import { parseSemverStrict } from './v5-app-package-manifest.mjs'
import { assertVersionConsistency } from './v5-app-versioning.mjs'

const __filename = fileURLToPath(import.meta.url)
const __dirname = path.dirname(__filename)

export const defaultRepoRoot = path.resolve(__dirname, '..', '..')

export const TEMPLATE_APP_ID = 'v5-reference-app-flutter'
export const TEMPLATE_DART_PACKAGE = 'v5_reference_app_flutter'
export const TEMPLATE_DISPLAY_NAME = 'v5 Reference App Flutter'
export const TEMPLATE_IDENTIFIER = 'com.fastwindow.v5_reference_app_flutter'
export const TEMPLATE_IOS_IDENTIFIER = 'com.fastwindow.v5ReferenceAppFlutter'
export const TEMPLATE_ENV_PREFIX = 'V5_REFERENCE_APP_FLUTTER'

const KEBAB_ID_RE = /^[a-z][a-z0-9]*(?:-[a-z0-9]+)*$/
const DART_PKG_RE = /^[a-z][a-z0-9_]*$/
const IDENTIFIER_RE = /^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)+$/
const IOS_IDENTIFIER_RE = /^[a-zA-Z][a-zA-Z0-9-]*(?:\.[a-zA-Z][a-zA-Z0-9-]*)+$/
const ENV_PREFIX_RE = /^[A-Z][A-Z0-9_]*$/

const SKIP_DIRS = new Set([
  '.git',
  '.dart_tool',
  '.tmp',
  'build',
  'dist-app',
  'ephemeral',
  'node_modules',
  '.gradle',
])

const SKIP_FILES = new Set([
  'CHANGELOG.md',
  'docs/template-guide.md',
  'eucli-templates.json',
  'assets/icon.svg',
  'pubspec.lock',
  'scripts/init-from-template.mjs',
  'scripts/lib/v5-template-init.mjs',
  'scripts/tests/v5-template-init.test.mjs',
])

const TEXT_EXTENSIONS = new Set([
  '.dart',
  '.cpp',
  '.cc',
  '.h',
  '.rc',
  '.manifest',
  '.cmake',
  '.txt',
  '.kt',
  '.kts',
  '.xml',
  '.plist',
  '.pbxproj',
  '.xcscheme',
  '.swift',
  '.go',
  '.mod',
  '.mjs',
  '.js',
  '.json',
  '.yaml',
  '.yml',
  '.toml',
  '.md',
  '.ps1',
  '.sh',
])

const KOTLIN_SOURCE_REL = 'android/app/src/main/kotlin/com/fastwindow/v5_reference_app_flutter/MainActivity.kt'

function toLowerCamel(kebabId) {
  return kebabId.replace(/-([a-z0-9])/g, (_, ch) => ch.toUpperCase())
}

function preserveLineEndings(original, updated) {
  const eol = original.includes('\r\n') ? '\r\n' : '\n'
  return updated.replace(/\r\n?/g, '\n').replace(/\n/g, eol)
}

export function resolveInitConfig(raw = {}) {
  const id = String(raw.id ?? '').trim()
  if (!id) throw new Error('必须提供新应用 ID（--id）')
  if (!KEBAB_ID_RE.test(id)) {
    throw new Error(`应用 ID 必须是小写 kebab-case（如 my-app），收到：${id}`)
  }
  if (id === TEMPLATE_APP_ID) {
    throw new Error(`应用 ID 不能沿用模板默认值 ${TEMPLATE_APP_ID}`)
  }

  const name = String(raw.name ?? '').trim()
  if (!name) throw new Error('必须提供新应用显示名称（--name）')
  if (name === TEMPLATE_DISPLAY_NAME) {
    throw new Error(`应用显示名称不能沿用模板默认值 ${TEMPLATE_DISPLAY_NAME}`)
  }

  if (raw.svg === undefined || raw.svg === null || String(raw.svg).trim() === '') {
    throw new Error('必须传入新应用的 SVG 代码（--svg / --svg-file / --svg-stdin），拒绝沿用模板默认图标')
  }
  const svg = validateSvgSource(raw.svg)

  const snakeId = id.replaceAll('-', '_')
  const dartPackage = String(raw.dartPackage ?? '').trim() || snakeId
  if (!DART_PKG_RE.test(dartPackage)) {
    throw new Error(`Dart 包名必须是小写字母/数字/下划线（如 ${snakeId}），收到：${dartPackage}`)
  }
  if (dartPackage === TEMPLATE_DART_PACKAGE) {
    throw new Error(`Dart 包名不能沿用模板默认值 ${TEMPLATE_DART_PACKAGE}`)
  }

  const description = String(raw.description ?? '').trim() || `${name}（FastWindow v5 跨端 Flutter 应用）`

  const identifier = String(raw.identifier ?? '').trim() || `com.fastwindow.${dartPackage}`
  if (!IDENTIFIER_RE.test(identifier)) {
    throw new Error(`桌面/Android 标识必须是反域名格式（如 com.fastwindow.${dartPackage}），收到：${identifier}`)
  }
  if (identifier === TEMPLATE_IDENTIFIER) {
    throw new Error(`桌面/Android 标识不能沿用模板默认值 ${TEMPLATE_IDENTIFIER}`)
  }

  const idSegments = identifier.split('.')
  const defaultIosId = [...idSegments.slice(0, -1), toLowerCamel(id)].join('.')
  const iosIdentifier = String(raw.iosIdentifier ?? '').trim() || defaultIosId
  if (!IOS_IDENTIFIER_RE.test(iosIdentifier)) {
    throw new Error(`iOS Bundle 标识格式不合法（如 ${defaultIosId}），收到：${iosIdentifier}`)
  }
  if (iosIdentifier === TEMPLATE_IOS_IDENTIFIER) {
    throw new Error(`iOS Bundle 标识不能沿用模板默认值 ${TEMPLATE_IOS_IDENTIFIER}`)
  }

  const envPrefix = String(raw.envPrefix ?? '').trim() || snakeId.toUpperCase()
  if (!ENV_PREFIX_RE.test(envPrefix)) {
    throw new Error(`环境变量前缀必须是大写下划线格式（如 ${snakeId.toUpperCase()}），收到：${envPrefix}`)
  }
  if (envPrefix === TEMPLATE_ENV_PREFIX) {
    throw new Error(`环境变量前缀不能沿用模板默认值 ${TEMPLATE_ENV_PREFIX}`)
  }

  const version = parseSemverStrict(raw.version ?? '0.1.0')
  if (!version) {
    throw new Error(`--version 必须是严格三段式语义化版本（x.y.z），收到：${String(raw.version)}`)
  }

  return {
    id,
    name,
    description,
    dartPackage,
    identifier,
    iosIdentifier,
    envPrefix,
    version,
    svg,
  }
}

function isTextFilePath(relPath) {
  const base = path.basename(relPath)
  if (
    base === 'CMakeLists.txt' ||
    base === '.gitleaks.toml' ||
    base === '.golangci.yml' ||
    base === '.gitattributes' ||
    base === '.gitignore'
  ) {
    return true
  }
  return TEXT_EXTENSIONS.has(path.extname(base).toLowerCase())
}

async function collectRepoTextFiles(rootDir, currentDir = rootDir, out = []) {
  const entries = await fs.readdir(currentDir, { withFileTypes: true })
  for (const entry of entries) {
    if (entry.isDirectory()) {
      if (SKIP_DIRS.has(entry.name)) continue
      await collectRepoTextFiles(rootDir, path.join(currentDir, entry.name), out)
      continue
    }
    if (!entry.isFile()) continue
    const fullPath = path.join(currentDir, entry.name)
    const relPath = path.relative(rootDir, fullPath).replaceAll('\\', '/')
    if (SKIP_FILES.has(relPath)) continue
    if (relPath === 'ios/Flutter/flutter_export_environment.sh' || relPath === 'ios/Flutter/Generated.xcconfig') {
      continue
    }
    if (!isTextFilePath(relPath)) continue
    out.push({ relPath, fullPath })
  }
  return out
}

function replaceTextTokens(text, config) {
  const next = text
    .replaceAll(TEMPLATE_IDENTIFIER, config.identifier)
    .replaceAll(TEMPLATE_IOS_IDENTIFIER, config.iosIdentifier)
    .replaceAll(TEMPLATE_ENV_PREFIX, config.envPrefix)
    .replaceAll(TEMPLATE_DISPLAY_NAME, config.name)
    .replaceAll(TEMPLATE_APP_ID, config.id)
    .replaceAll(TEMPLATE_DART_PACKAGE, config.dartPackage)
  return preserveLineEndings(text, next)
}

function updateFwAppManifest(text, config) {
  const manifest = JSON.parse(text)
  manifest.id = config.id
  manifest.name = config.name
  manifest.description = config.description
  if (manifest.package && typeof manifest.package === 'object') {
    manifest.package.windowsExecutable = `${config.dartPackage}.exe`
    manifest.package.icon = 'assets/icon.svg'
  }
  return preserveLineEndings(text, `${JSON.stringify(manifest, null, 2)}\n`)
}

function updateVersionFileText(relPath, text, config) {
  if (relPath === 'release.json') {
    return preserveLineEndings(text, `${JSON.stringify({ version: config.version }, null, 2)}\n`)
  }
  if (relPath === 'pubspec.yaml') {
    return preserveLineEndings(
      text,
      text.replace(/^version:[ \t]*[0-9]+\.[0-9]+\.[0-9]+(?:\+[0-9]+)?[ \t]*$/m, `version: ${config.version}+1`),
    )
  }
  return text
}

function updateTemplatesManifest(text) {
  const parsed = JSON.parse(text)
  const selfName = parsed?.self?.name
  const selfVersion = parsed?.self?.version
  if (selfName !== TEMPLATE_APP_ID || typeof selfVersion !== 'string' || !selfVersion.trim()) {
    throw new Error(
      `当前目录已不是未初始化的 ${TEMPLATE_APP_ID} 模板，拒绝重复覆写（若只需更新图标，请改用 node scripts/sync-app-icons.mjs）`,
    )
  }
  const templates = { ...(parsed.templates ?? {}), [TEMPLATE_APP_ID]: selfVersion.trim() }
  const next = {
    schemaVersion: parsed.schemaVersion ?? 1,
    templates,
  }
  return {
    templateVersion: selfVersion.trim(),
    updatedText: preserveLineEndings(text, `${JSON.stringify(next, null, 2)}\n`),
  }
}

const RESIDUAL_PATTERNS = Object.freeze([
  TEMPLATE_APP_ID,
  TEMPLATE_DART_PACKAGE,
  TEMPLATE_IDENTIFIER,
  TEMPLATE_IOS_IDENTIFIER,
  TEMPLATE_ENV_PREFIX,
])

function scanResiduals(filesContentMap) {
  const hits = []
  for (const [relPath, text] of filesContentMap.entries()) {
    for (const token of RESIDUAL_PATTERNS) {
      if (text.includes(token)) {
        hits.push({ file: relPath, token })
      }
    }
  }
  return hits
}

async function removeEmptyParents(startDir, stopDir) {
  let current = path.resolve(startDir)
  const boundary = path.resolve(stopDir)
  while (current !== boundary && current.startsWith(boundary)) {
    const remaining = await fs.readdir(current).catch(() => null)
    if (!remaining || remaining.length > 0) break
    await fs.rmdir(current).catch(() => {})
    current = path.dirname(current)
  }
}

export async function initFromV5Template({
  targetDir = defaultRepoRoot,
  config,
  dryRun = false,
  rasterize,
} = {}) {
  const resolvedDir = path.resolve(targetDir)
  const resolvedConfig = resolveInitConfig(config)

  const templatesPath = path.join(resolvedDir, 'eucli-templates.json')
  const templatesRaw = await fs.readFile(templatesPath, 'utf8')
  const { templateVersion, updatedText: templatesUpdated } = updateTemplatesManifest(templatesRaw)

  const files = await collectRepoTextFiles(resolvedDir)
  const plannedWrites = new Map()
  const finalContents = new Map()

  plannedWrites.set('eucli-templates.json', {
    fullPath: templatesPath,
    content: templatesUpdated,
  })

  const kotlinDestRel = `android/app/src/main/kotlin/${resolvedConfig.identifier.split('.').join('/')}/MainActivity.kt`
  let kotlinMove = null

  for (const { relPath, fullPath } of files) {
    const original = await fs.readFile(fullPath, 'utf8')
    let updated = replaceTextTokens(original, resolvedConfig)
    if (relPath === 'fw-app.json') {
      updated = updateFwAppManifest(updated, resolvedConfig)
    }
    updated = updateVersionFileText(relPath, updated, resolvedConfig)

    if (relPath === KOTLIN_SOURCE_REL && kotlinDestRel !== KOTLIN_SOURCE_REL) {
      kotlinMove = {
        fromRel: KOTLIN_SOURCE_REL,
        fromFull: fullPath,
        toRel: kotlinDestRel,
        toFull: path.join(resolvedDir, ...kotlinDestRel.split('/')),
        content: updated,
      }
      finalContents.set(kotlinDestRel, updated)
      continue
    }

    finalContents.set(relPath, updated)
    if (updated !== original) {
      plannedWrites.set(relPath, { fullPath, content: updated })
    }
  }

  const residualTemplateHits = scanResiduals(finalContents)
  if (residualTemplateHits.length > 0) {
    const sample = residualTemplateHits
      .slice(0, 8)
      .map(item => `${item.file} (${item.token})`)
      .join('、')
    throw new Error(`模板替换后仍有残留标识：${sample}`)
  }

  const updatedFiles = [
    ...Array.from(plannedWrites.keys()),
    ...(kotlinMove ? [kotlinMove.toRel] : []),
  ].sort()

  if (dryRun) {
    const iconPreview = await syncV5AppIcons({
      appDir: resolvedDir,
      svgText: resolvedConfig.svg,
      dryRun: true,
    })
    return {
      targetDir: resolvedDir,
      dryRun: true,
      templateVersion,
      config: { ...resolvedConfig, svg: `<svg:${resolvedConfig.svg.length}B>` },
      updatedFiles,
      movedFiles: kotlinMove ? [{ from: kotlinMove.fromRel, to: kotlinMove.toRel }] : [],
      iconFiles: iconPreview.files,
      residualTemplateHits,
    }
  }

  for (const { fullPath, content } of plannedWrites.values()) {
    await fs.writeFile(fullPath, content, 'utf8')
  }

  if (kotlinMove) {
    await fs.mkdir(path.dirname(kotlinMove.toFull), { recursive: true })
    await fs.writeFile(kotlinMove.toFull, kotlinMove.content, 'utf8')
    await fs.rm(kotlinMove.fromFull, { force: true })
    await removeEmptyParents(
      path.dirname(kotlinMove.fromFull),
      path.join(resolvedDir, 'android', 'app', 'src', 'main', 'kotlin'),
    )
  }

  const iconResult = await syncV5AppIcons({
    appDir: resolvedDir,
    svgText: resolvedConfig.svg,
    dryRun: false,
    ...(rasterize ? { rasterize } : {}),
  })

  const checkedVersion = await assertVersionConsistency(resolvedDir)

  return {
    targetDir: resolvedDir,
    dryRun: false,
    templateVersion,
    config: { ...resolvedConfig, svg: `<svg:${resolvedConfig.svg.length}B>` },
    updatedFiles,
    movedFiles: kotlinMove ? [{ from: kotlinMove.fromRel, to: kotlinMove.toRel }] : [],
    iconFiles: iconResult.written,
    versionCheck: { version: checkedVersion },
    residualTemplateHits,
  }
}
