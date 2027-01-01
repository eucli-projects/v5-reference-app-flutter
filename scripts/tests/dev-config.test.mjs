import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import test from 'node:test'
import { loadDevConfig, parseDevConfig } from '../lib/dev-config.mjs'

test('parseDevConfig accepts valid namespaced outputs and BOM UTF-8, and fails fast on invalid structures', () => {
  const valid = parseDevConfig(
    '\uFEFF{"$comment":"local","outputs":{"packageStageDir":"custom/stage","packageOutDir":"custom/out"}}',
  )
  assert.deepEqual(valid, { packageStageDir: 'custom/stage', packageOutDir: 'custom/out' })
  assert.deepEqual(parseDevConfig('{}'), { packageStageDir: '', packageOutDir: '' })

  assert.throws(() => parseDevConfig('{broken'), /解析/)
  assert.throws(() => parseDevConfig('[]'), /必须是 JSON 对象/)
  assert.throws(() => parseDevConfig('null'), /必须是 JSON 对象/)
  assert.throws(() => parseDevConfig('{"unknown":1}'), /不支持的顶层字段/)
  assert.throws(() => parseDevConfig('{"$comment":123}'), /\$comment 必须是字符串/)
  assert.throws(() => parseDevConfig('{"outputs":[]}'), /outputs 必须是 JSON 对象/)
  assert.throws(() => parseDevConfig('{"outputs":{"typo":"x"}}'), /不支持的字段/)
  assert.throws(() => parseDevConfig('{"outputs":{"packageOutDir":"   "}}'), /不能为空字符串/)
  assert.throws(() => parseDevConfig('{"outputs":{"packageStageDir":42}}'), /必须是字符串/)
})

test('loadDevConfig reads strictly from target appDir and defaults to empty when absent', async t => {
  const tmp = await fs.mkdtemp(path.join(os.tmpdir(), 'fw-dev-cfg-'))
  t.after(() => fs.rm(tmp, { recursive: true, force: true }))

  assert.deepEqual(loadDevConfig(tmp), { packageStageDir: '', packageOutDir: '' })

  await fs.mkdir(path.join(tmp, 'dev'), { recursive: true })
  await fs.writeFile(
    path.join(tmp, 'dev', 'dev.local.json'),
    JSON.stringify({ outputs: { packageStageDir: 'my-stage', packageOutDir: 'my-out' } }),
    'utf8',
  )
  assert.deepEqual(loadDevConfig(tmp), { packageStageDir: 'my-stage', packageOutDir: 'my-out' })
})
