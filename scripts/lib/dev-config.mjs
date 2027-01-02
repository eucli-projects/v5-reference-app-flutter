import fssync from 'node:fs'
import path from 'node:path'

const ALLOWED_TOP_KEYS = new Set(['$comment', 'outputs'])
const ALLOWED_OUTPUT_KEYS = new Set(['packageStageDir', 'packageOutDir'])

function assertPlainObject(value, label) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    throw new Error(`${label} 必须是 JSON 对象`)
  }
  return value
}

function validateOptionalNonEmptyString(value, label) {
  if (value === undefined) return ''
  if (typeof value !== 'string') {
    throw new Error(`${label} 必须是字符串`)
  }
  const trimmed = value.trim()
  if (!trimmed) {
    throw new Error(`${label} 不能为空字符串`)
  }
  return trimmed
}

export function parseDevConfig(rawText, label = 'dev/dev.local.json') {
  const clean = String(rawText ?? '').replace(/^\uFEFF/, '')
  let parsed
  try {
    parsed = JSON.parse(clean)
  } catch (error) {
    throw new Error(`解析 ${label} 失败: ${error.message}`)
  }

  const root = assertPlainObject(parsed, label)
  for (const key of Object.keys(root)) {
    if (!ALLOWED_TOP_KEYS.has(key)) {
      throw new Error(`${label} 包含不支持的顶层字段: ${key}`)
    }
  }
  if (root.$comment !== undefined && typeof root.$comment !== 'string') {
    throw new Error(`${label}.$comment 必须是字符串`)
  }

  const outputs = root.outputs === undefined ? {} : assertPlainObject(root.outputs, `${label}.outputs`)
  for (const key of Object.keys(outputs)) {
    if (!ALLOWED_OUTPUT_KEYS.has(key)) {
      throw new Error(`${label}.outputs 包含不支持的字段: ${key}`)
    }
  }

  return {
    packageStageDir: validateOptionalNonEmptyString(outputs.packageStageDir, `${label}.outputs.packageStageDir`),
    packageOutDir: validateOptionalNonEmptyString(outputs.packageOutDir, `${label}.outputs.packageOutDir`),
  }
}

export function loadDevConfig(appDir) {
  const filePath = path.join(appDir, 'dev', 'dev.local.json')
  if (!fssync.existsSync(filePath)) {
    return { packageStageDir: '', packageOutDir: '' }
  }
  const raw = fssync.readFileSync(filePath, 'utf8')
  return parseDevConfig(raw, 'dev/dev.local.json')
}
