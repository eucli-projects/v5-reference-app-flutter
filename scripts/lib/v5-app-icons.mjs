import { spawn, spawnSync } from 'node:child_process'
import fsSync from 'node:fs'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import process from 'node:process'
import { fileURLToPath } from 'node:url'

const __filename = fileURLToPath(import.meta.url)
const __dirname = path.dirname(__filename)

export const defaultAppDir = path.resolve(__dirname, '..', '..')

export const WINDOWS_ICO_SIZES = Object.freeze([32, 16, 24, 48, 64, 128, 256])
export const ANDROID_ICON_SPECS = Object.freeze([
  { relPath: 'android/app/src/main/res/mipmap-mdpi/ic_launcher.png', size: 48 },
  { relPath: 'android/app/src/main/res/mipmap-hdpi/ic_launcher.png', size: 72 },
  { relPath: 'android/app/src/main/res/mipmap-xhdpi/ic_launcher.png', size: 96 },
  { relPath: 'android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png', size: 144 },
  { relPath: 'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png', size: 192 },
])
export const VALID_PLATFORMS = Object.freeze(['all', 'windows', 'android', 'ios'])

const PNG_MAGIC = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
const CDP_WAIT_MS = 20_000
const CDP_POLL_MS = 100
const CDP_FETCH_MS = 5_000
const BROWSER_EXIT_GRACE_MS = 5_000

const FORBIDDEN_SVG_PATTERNS = Object.freeze([
  { pattern: /<\s*script\b/i, reason: 'SVG 不允许包含 <script> 标签' },
  { pattern: /\bon[a-z]+\s*=/i, reason: 'SVG 不允许包含内联事件属性（on*=）' },
  { pattern: /javascript\s*:/i, reason: 'SVG 不允许包含 javascript: 伪协议' },
  { pattern: /<\s*foreignObject\b/i, reason: 'SVG 不允许包含 <foreignObject> 标签' },
])

const POSIX_BROWSER_CANDIDATES = Object.freeze([
  '/usr/bin/chromium',
  '/usr/bin/chromium-browser',
  '/usr/bin/google-chrome',
  '/usr/bin/google-chrome-stable',
  '/usr/bin/microsoft-edge',
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
  '/Applications/Chromium.app/Contents/MacOS/Chromium',
])

export function validateSvgSource(rawSvg) {
  const normalized = String(rawSvg ?? '').replace(/\r\n?/g, '\n').trim()
  if (!normalized) throw new Error('SVG 代码不能为空')
  if (!/<svg\b[\s\S]*?>/i.test(normalized)) {
    throw new Error('SVG 代码缺少合法的 <svg ...> 根元素')
  }
  if (!/<\/\s*svg\s*>/i.test(normalized)) {
    throw new Error('SVG 代码缺少闭合的 </svg> 标签')
  }
  for (const rule of FORBIDDEN_SVG_PATTERNS) {
    if (rule.pattern.test(normalized)) throw new Error(rule.reason)
  }
  return `${normalized}\n`
}

export function ensurePngDimensions(pngBuffer, expectedSize, label = 'png') {
  if (!Buffer.isBuffer(pngBuffer) || pngBuffer.length < 24) {
    throw new Error(`${label}: 不是有效的 PNG 字节流（长度不足）`)
  }
  if (!pngBuffer.subarray(0, 8).equals(PNG_MAGIC)) {
    throw new Error(`${label}: PNG 文件头签名无效`)
  }
  const ihdrTag = pngBuffer.subarray(12, 16).toString('ascii')
  if (ihdrTag !== 'IHDR') {
    throw new Error(`${label}: PNG 缺少 IHDR 首块（实际 ${ihdrTag}）`)
  }
  const width = pngBuffer.readUInt32BE(16)
  const height = pngBuffer.readUInt32BE(20)
  if (width !== expectedSize || height !== expectedSize) {
    throw new Error(`${label}: PNG 尺寸不符，期望 ${expectedSize}x${expectedSize}，实际 ${width}x${height}`)
  }
  return { width, height }
}

export function encodePngIco(entries) {
  if (!Array.isArray(entries) || entries.length === 0) {
    throw new Error('ICO 编码至少需要一个尺寸条目')
  }
  const headerSize = 6
  const dirEntrySize = 16
  let dataOffset = headerSize + entries.length * dirEntrySize
  let totalBytes = dataOffset
  for (const item of entries) {
    ensurePngDimensions(item.png, item.size, `ico(${item.size})`)
    totalBytes += item.png.length
  }

  const out = Buffer.alloc(totalBytes)
  out.writeUInt16LE(0, 0)
  out.writeUInt16LE(1, 2)
  out.writeUInt16LE(entries.length, 4)

  entries.forEach((item, index) => {
    const dirPos = headerSize + index * dirEntrySize
    const dimByte = item.size >= 256 ? 0 : item.size
    out[dirPos] = dimByte
    out[dirPos + 1] = dimByte
    out[dirPos + 2] = 0
    out[dirPos + 3] = 0
    out.writeUInt16LE(1, dirPos + 4)
    out.writeUInt16LE(32, dirPos + 6)
    out.writeUInt32LE(item.png.length, dirPos + 8)
    out.writeUInt32LE(dataOffset, dirPos + 12)
    item.png.copy(out, dataOffset)
    dataOffset += item.png.length
  })
  return out
}

export function resolveIconBrowserExecutable(env = process.env) {
  const explicit = [env.FAST_WINDOW_CDP_BROWSER, env.CHROME_PATH, env.EDGE_PATH]
  for (const candidate of explicit) {
    if (candidate && fsSync.existsSync(candidate)) return candidate
  }
  const winCandidates = [
    env['PROGRAMFILES(X86)'] && path.join(env['PROGRAMFILES(X86)'], 'Microsoft/Edge/Application/msedge.exe'),
    env.PROGRAMFILES && path.join(env.PROGRAMFILES, 'Microsoft/Edge/Application/msedge.exe'),
    env.PROGRAMFILES && path.join(env.PROGRAMFILES, 'Google/Chrome/Application/chrome.exe'),
    env['PROGRAMFILES(X86)'] && path.join(env['PROGRAMFILES(X86)'], 'Google/Chrome/Application/chrome.exe'),
    env.LOCALAPPDATA && path.join(env.LOCALAPPDATA, 'Google/Chrome/Application/chrome.exe'),
  ]
  for (const candidate of [...winCandidates, ...POSIX_BROWSER_CANDIDATES]) {
    if (candidate && fsSync.existsSync(candidate)) return candidate
  }
  return null
}

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms))
}

async function fetchJsonWithTimeout(url, timeoutMs) {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), timeoutMs)
  try {
    const res = await fetch(url, { cache: 'no-store', signal: controller.signal })
    if (!res.ok) throw new Error(`HTTP ${res.status}: ${url}`)
    return await res.json()
  } finally {
    clearTimeout(timer)
  }
}

async function waitForBrowserPort(profileDir) {
  const activeFile = path.join(profileDir, 'DevToolsActivePort')
  const deadline = Date.now() + CDP_WAIT_MS
  while (Date.now() < deadline) {
    if (fsSync.existsSync(activeFile)) {
      const firstLine = fsSync.readFileSync(activeFile, 'utf8').split(/\r?\n/)[0]?.trim()
      const port = Number(firstLine)
      if (Number.isInteger(port) && port > 0 && port <= 65535) return port
    }
    await sleep(CDP_POLL_MS)
  }
  throw new Error('等待无头浏览器 DevToolsActivePort 超时')
}

async function waitForPageWsUrl(port) {
  const deadline = Date.now() + CDP_WAIT_MS
  let lastError = null
  while (Date.now() < deadline) {
    try {
      const targets = await fetchJsonWithTimeout(`http://127.0.0.1:${port}/json/list`, CDP_FETCH_MS)
      const page = Array.isArray(targets)
        ? targets.find(item => item.type === 'page' && item.webSocketDebuggerUrl)
        : null
      if (page) return page.webSocketDebuggerUrl
    } catch (error) {
      lastError = error
    }
    await sleep(CDP_POLL_MS)
  }
  throw new Error(`等待 CDP 页面目标超时${lastError ? `: ${lastError.message}` : ''}`)
}

async function cdpEval(wsUrl, expression) {
  const socket = new WebSocket(wsUrl)
  let nextId = 1
  const pending = new Map()
  try {
    await new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('连接 CDP WebSocket 超时')), CDP_WAIT_MS)
      socket.addEventListener('open', () => {
        clearTimeout(timer)
        resolve()
      }, { once: true })
      socket.addEventListener('error', () => {
        clearTimeout(timer)
        reject(new Error('连接 CDP WebSocket 失败'))
      }, { once: true })
    })

    socket.addEventListener('message', event => {
      const msg = JSON.parse(String(event.data))
      if (typeof msg.id === 'number' && pending.has(msg.id)) {
        const entry = pending.get(msg.id)
        pending.delete(msg.id)
        clearTimeout(entry.timer)
        if (msg.error) entry.reject(new Error(msg.error.message || JSON.stringify(msg.error)))
        else entry.resolve(msg.result || {})
      }
    })

    const send = (method, params = {}) =>
      new Promise((resolve, reject) => {
        const id = nextId++
        const timer = setTimeout(() => {
          pending.delete(id)
          reject(new Error(`${method} 超时`))
        }, CDP_WAIT_MS)
        pending.set(id, { resolve, reject, timer })
        socket.send(JSON.stringify({ id, method, params }))
      })

    await send('Runtime.enable')
    const res = await send('Runtime.evaluate', {
      expression,
      awaitPromise: true,
      returnByValue: true,
    })
    if (res.exceptionDetails) {
      throw new Error(res.exceptionDetails.exception?.description || res.exceptionDetails.text || 'SVG 光栅化异常')
    }
    return res.result?.value
  } finally {
    for (const entry of pending.values()) clearTimeout(entry.timer)
    try {
      socket.close()
    } catch {
      // Ignore already closed socket.
    }
  }
}

function buildRasterizeExpression(svgBase64, sizes) {
  return `(async () => {
    const svgUrl = 'data:image/svg+xml;base64,' + ${JSON.stringify(svgBase64)}
    const sizes = ${JSON.stringify(sizes)}
    const img = new Image()
    await new Promise((resolve, reject) => {
      img.onload = () => resolve()
      img.onerror = () => reject(new Error('浏览器无法解码传入的 SVG 图像，请检查 SVG 语法与 xmlns 属性'))
      img.src = svgUrl
    })
    if (!(img.naturalWidth > 0) && !(img.naturalHeight > 0)) {
      throw new Error('SVG 渲染尺寸为 0，请确保根 <svg> 包含有效 viewBox 或宽高')
    }
    const output = {}
    for (const size of sizes) {
      const canvas = document.createElement('canvas')
      canvas.width = size
      canvas.height = size
      const ctx = canvas.getContext('2d')
      if (!ctx) throw new Error('浏览器 2D Canvas 上下文创建失败')
      ctx.clearRect(0, 0, size, size)
      ctx.imageSmoothingEnabled = true
      ctx.imageSmoothingQuality = 'high'
      ctx.drawImage(img, 0, 0, size, size)
      const dataUrl = canvas.toDataURL('image/png')
      output[String(size)] = dataUrl.replace(/^data:image\\/png;base64,/, '')
    }
    return output
  })()`
}

export async function rasterizeSvgWithBrowser(svgText, sizes, options = {}) {
  const browserPath = options.browserExecutable || resolveIconBrowserExecutable()
  if (!browserPath) {
    throw new Error('未找到可用的 Chromium/Edge 可执行文件用于 SVG 光栅化；可通过 FAST_WINDOW_CDP_BROWSER 指定路径')
  }

  const profileDir = await fs.mkdtemp(path.join(os.tmpdir(), 'v5-flutter-icon-raster-'))
  const child = spawn(
    browserPath,
    [
      '--headless=new',
      '--disable-gpu',
      '--disable-extensions',
      '--no-first-run',
      '--no-default-browser-check',
      '--no-proxy-server',
      '--remote-allow-origins=*',
      '--remote-debugging-port=0',
      `--user-data-dir=${path.resolve(profileDir)}`,
      '--window-size=1024,1024',
      'about:blank',
    ],
    { stdio: 'ignore', windowsHide: true },
  )
  let exited = false
  const exitedPromise = new Promise(resolve => {
    child.once('exit', () => {
      exited = true
      resolve()
    })
  })

  try {
    const port = await waitForBrowserPort(profileDir)
    const wsUrl = await waitForPageWsUrl(port)
    const svgBase64 = Buffer.from(svgText, 'utf8').toString('base64')
    const encodedBySize = await cdpEval(wsUrl, buildRasterizeExpression(svgBase64, [...sizes]))

    const result = new Map()
    for (const size of sizes) {
      const b64 = encodedBySize?.[String(size)]
      if (typeof b64 !== 'string' || !b64) {
        throw new Error(`SVG 光栅化缺少 ${size}x${size} PNG 输出`)
      }
      const png = Buffer.from(b64, 'base64')
      ensurePngDimensions(png, size, `raster(${size})`)
      result.set(size, png)
    }
    return result
  } finally {
    if (!exited && child.pid) {
      if (process.platform === 'win32') {
        spawnSync('taskkill', ['/PID', String(child.pid), '/T', '/F'], { stdio: 'ignore', windowsHide: true })
      } else {
        try {
          child.kill('SIGKILL')
        } catch {
          // Ignore already exited process.
        }
      }
    }
    await Promise.race([exitedPromise, sleep(BROWSER_EXIT_GRACE_MS)])
    await fs.rm(profileDir, { recursive: true, force: true }).catch(() => {})
  }
}

export async function loadIosIconSpecs(appDir) {
  const iconSetDir = path.join(appDir, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
  const contentsPath = path.join(iconSetDir, 'Contents.json')
  if (!fsSync.existsSync(contentsPath)) return []
  const data = JSON.parse(await fs.readFile(contentsPath, 'utf8'))
  const byFile = new Map()
  for (const image of data.images || []) {
    if (!image?.filename || !image?.size || !image?.scale) continue
    const base = Number(String(image.size).split('x')[0])
    const scale = Number(String(image.scale).replace(/x$/i, ''))
    const px = Math.round(base * scale)
    if (!Number.isInteger(px) || px <= 0) continue
    const relPath = `ios/Runner/Assets.xcassets/AppIcon.appiconset/${image.filename}`
    if (!byFile.has(relPath)) {
      byFile.set(relPath, { relPath, size: px })
    }
  }
  return Array.from(byFile.values()).sort((a, b) => (a.relPath < b.relPath ? -1 : a.relPath > b.relPath ? 1 : 0))
}

export async function syncV5AppIcons({
  appDir = defaultAppDir,
  svgText,
  platform = 'all',
  dryRun = false,
  rasterize = rasterizeSvgWithBrowser,
} = {}) {
  if (!VALID_PLATFORMS.includes(platform)) {
    throw new Error(`不支持的 --platform 取值: ${platform}（可选：${VALID_PLATFORMS.join(', ')}）`)
  }
  const resolvedAppDir = path.resolve(appDir)
  const normalizedSvg = validateSvgSource(svgText)

  const wantWindows = platform === 'all' || platform === 'windows'
  const wantAndroid = platform === 'all' || platform === 'android'
  const wantIos = platform === 'all' || platform === 'ios'

  const iosSpecs = wantIos ? await loadIosIconSpecs(resolvedAppDir) : []
  const androidSpecs = wantAndroid ? [...ANDROID_ICON_SPECS] : []

  const neededSizes = new Set()
  if (wantWindows) WINDOWS_ICO_SIZES.forEach(s => neededSizes.add(s))
  androidSpecs.forEach(spec => neededSizes.add(spec.size))
  iosSpecs.forEach(spec => neededSizes.add(spec.size))
  const sortedSizes = Array.from(neededSizes).sort((a, b) => a - b)

  const plannedFiles = [
    'assets/icon.svg',
    ...(wantWindows ? ['windows/runner/resources/app_icon.ico'] : []),
    ...androidSpecs.map(s => s.relPath),
    ...iosSpecs.map(s => s.relPath),
  ]

  if (dryRun) {
    return {
      appDir: resolvedAppDir,
      platform,
      dryRun: true,
      files: plannedFiles,
      sizes: sortedSizes,
    }
  }

  const pngBySize = await rasterize(normalizedSvg, sortedSizes)
  for (const size of sortedSizes) {
    const buf = pngBySize.get(size)
    if (!buf) throw new Error(`光栅化结果缺少 ${size}x${size} PNG`)
    ensurePngDimensions(buf, size, `sync(${size})`)
  }

  const outputs = [['assets/icon.svg', Buffer.from(normalizedSvg, 'utf8')]]
  if (wantWindows) {
    const icoBuf = encodePngIco(WINDOWS_ICO_SIZES.map(size => ({ size, png: pngBySize.get(size) })))
    outputs.push(['windows/runner/resources/app_icon.ico', icoBuf])
  }
  for (const spec of [...androidSpecs, ...iosSpecs]) {
    outputs.push([spec.relPath, pngBySize.get(spec.size)])
  }

  const written = []
  for (const [relPath, content] of outputs) {
    const fullPath = path.join(resolvedAppDir, ...relPath.split('/'))
    await fs.mkdir(path.dirname(fullPath), { recursive: true })
    await fs.writeFile(fullPath, content)
    written.push({ file: relPath, bytes: content.length })
  }

  return {
    appDir: resolvedAppDir,
    platform,
    dryRun: false,
    files: plannedFiles,
    sizes: sortedSizes,
    written,
  }
}
