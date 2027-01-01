import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import test from 'node:test'
import { fileURLToPath } from 'node:url'
import {
  WINDOWS_ICO_SIZES,
  encodePngIco,
  ensurePngDimensions,
  syncV5AppIcons,
  validateSvgSource,
} from '../lib/v5-app-icons.mjs'

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..')
const VALID_SVG =
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64"><rect x="6" y="6" width="52" height="52" rx="14" fill="#0F4C81"/></svg>'

function makeMinimalPng(size) {
  const buf = Buffer.alloc(24)
  Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]).copy(buf, 0)
  buf.writeUInt32BE(13, 8)
  buf.write('IHDR', 12, 4, 'ascii')
  buf.writeUInt32BE(size, 16)
  buf.writeUInt32BE(size, 20)
  return buf
}

test('validateSvgSource blocks unsafe script, event handler, javascript:, and foreignObject payloads', () => {
  assert.equal(validateSvgSource(`  ${VALID_SVG}  `), `${VALID_SVG}\n`)
  assert.throws(() => validateSvgSource(''), /不能为空/)
  assert.throws(() => validateSvgSource('<div>not svg</div>'), /<svg/)
  assert.throws(() => validateSvgSource('<svg><script>alert(1)</script></svg>'), /script/)
  assert.throws(() => validateSvgSource('<svg onload="alert(1)"></svg>'), /内联事件/)
  assert.throws(() => validateSvgSource('<svg><a href="javascript:alert(1)"/></svg>'), /javascript/)
  assert.throws(() => validateSvgSource('<svg><foreignObject/></svg>'), /foreignObject/)
})

test('encodePngIco packs multi-resolution PNG-in-ICO header and validates PNG dimensions', () => {
  const entries = WINDOWS_ICO_SIZES.map(size => ({ size, png: makeMinimalPng(size) }))
  const ico = encodePngIco(entries)
  assert.equal(ico.readUInt16LE(0), 0)
  assert.equal(ico.readUInt16LE(2), 1)
  assert.equal(ico.readUInt16LE(4), entries.length)

  assert.throws(() => ensurePngDimensions(Buffer.from('not-png'), 32), /长度不足/)
  assert.throws(() => ensurePngDimensions(makeMinimalPng(64), 32), /尺寸不符/)
})

test('syncV5AppIcons supports dry-run, platform filtering, and writes all requested outputs', async t => {
  const tmp = await fs.mkdtemp(path.join(os.tmpdir(), 'fw-icons-test-'))
  t.after(() => fs.rm(tmp, { recursive: true, force: true }))

  const iosDir = path.join(tmp, 'ios', 'Runner', 'Assets.xcassets', 'AppIcon.appiconset')
  await fs.mkdir(iosDir, { recursive: true })
  await fs.writeFile(
    path.join(iosDir, 'Contents.json'),
    JSON.stringify({
      images: [
        { size: '20x20', scale: '2x', filename: 'Icon-App-20x20@2x.png' },
        { size: '1024x1024', scale: '1x', filename: 'Icon-App-1024x1024@1x.png' },
      ],
    }),
  )

  const dry = await syncV5AppIcons({
    appDir: tmp,
    svgText: VALID_SVG,
    platform: 'all',
    dryRun: true,
    rasterize: async () => {
      throw new Error('dry-run must not rasterize')
    },
  })
  assert.equal(dry.dryRun, true)
  assert.equal(dry.files.length, 1 + 1 + 5 + 2)

  const fakeRasterize = async (_svg, sizes) => new Map(sizes.map(size => [size, makeMinimalPng(size)]))
  const winOnly = await syncV5AppIcons({
    appDir: tmp,
    svgText: VALID_SVG,
    platform: 'windows',
    dryRun: false,
    rasterize: fakeRasterize,
  })
  assert.deepEqual(winOnly.files, ['assets/icon.svg', 'windows/runner/resources/app_icon.ico'])
  assert.ok((await fs.stat(path.join(tmp, 'windows', 'runner', 'resources', 'app_icon.ico'))).size > 24)

  await assert.rejects(
    () => syncV5AppIcons({ appDir: tmp, svgText: VALID_SVG, platform: 'linux', dryRun: true }),
    /不支持的 --platform/,
  )
})

test('sync-app-icons.mjs CLI supports --help and --dry-run JSON output', () => {
  const help = spawnSync(process.execPath, ['scripts/sync-app-icons.mjs', '--help'], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
    windowsHide: true,
  })
  assert.equal(help.status, 0)
  assert.match(help.stdout, /--platform/)

  const dry = spawnSync(process.execPath, ['scripts/sync-app-icons.mjs', '--dry-run'], {
    cwd: REPO_ROOT,
    encoding: 'utf8',
    windowsHide: true,
  })
  assert.equal(dry.status, 0, dry.stderr)
  const payload = JSON.parse(dry.stdout)
  assert.equal(payload.dryRun, true)
  assert.equal(payload.files.length, 22)
})
