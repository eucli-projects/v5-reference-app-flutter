import process from 'node:process'
import { buildV5AppPackage, loadAppConfig } from './lib/v5-app-packaging.mjs'
import { assertVersionConsistency } from './lib/v5-app-versioning.mjs'

function readValue(argv, index, flag) {
  const value = argv[index + 1]
  if (value === undefined || value.startsWith('-')) {
    throw new Error(`参数 ${flag} 缺少取值`)
  }
  return value.trim()
}

function parseArgs(argv) {
  const out = { noBuild: false, outDir: '', stageDir: '' }
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i]
    if (arg === '--no-build') {
      out.noBuild = true
    } else if (arg === '--out-dir') {
      out.outDir = readValue(argv, i, arg)
      i += 1
    } else if (arg === '--stage-dir') {
      out.stageDir = readValue(argv, i, arg)
      i += 1
    } else {
      throw new Error(`未知参数: ${arg}`)
    }
  }
  return out
}

async function main() {
  const opts = parseArgs(process.argv.slice(2))
  await assertVersionConsistency()
  const config = await loadAppConfig()
  const result = await buildV5AppPackage(config, opts)
  console.log(JSON.stringify(result, null, 2))
}

main().catch(error => {
  console.error(`[package-app] ${error.message}`)
  process.exit(1)
})
