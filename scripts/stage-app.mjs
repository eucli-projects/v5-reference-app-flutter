import process from 'node:process'
import { loadAppConfig, stageV5AppPackage } from './lib/v5-app-packaging.mjs'

function readValue(argv, index, flag) {
  const value = argv[index + 1]
  if (value === undefined || value.startsWith('-')) {
    throw new Error(`参数 ${flag} 缺少取值`)
  }
  return value.trim()
}

function parseArgs(argv) {
  const out = { profile: 'release', noBuild: false, stageDir: '' }
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i]
    if (arg === '--no-build') {
      out.noBuild = true
    } else if (arg === '--profile') {
      out.profile = readValue(argv, i, arg)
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
  const config = await loadAppConfig()
  const result = await stageV5AppPackage(config, opts)
  console.log(JSON.stringify(result, null, 2))
}

main().catch(error => {
  console.error(`[stage-app] ${error.message}`)
  process.exit(1)
})
