import process from 'node:process'
import { assertVersionConsistency, bumpSemver, writeAllVersions } from './lib/v5-app-versioning.mjs'

const HELP_TEXT = `用法：node scripts/bump-app-version.mjs [选项]

选项：
  --check             仅校验各版本清单一致性并输出当前版本
  --patch             补丁升版（默认级别）
  --minor             次版本升版
  --major             主版本升版
  --bump <level>      指定升版级别（patch | minor | major）
  --to <x.y.z>        指定目标三段式版本号（同 --version）
  --version <x.y.z>   指定目标三段式版本号
  --dry-run           仅预览变更清单，不写盘
  -h, --help          显示本帮助
`

function readValue(argv, index, flag) {
  const value = argv[index + 1]
  if (value === undefined || value.startsWith('-')) {
    throw new Error(`参数 ${flag} 缺少取值`)
  }
  return value.trim()
}

function parseArgs(argv) {
  const out = { check: false, dryRun: false, help: false, bump: '', version: '' }
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i]
    if (arg === '-h' || arg === '--help') out.help = true
    else if (arg === '--check') out.check = true
    else if (arg === '--dry-run') out.dryRun = true
    else if (arg === '--patch' || arg === '--minor' || arg === '--major') {
      if (out.bump) throw new Error('不可重复指定升版级别')
      out.bump = arg.slice(2)
    } else if (arg === '--bump') {
      if (out.bump) throw new Error('不可重复指定升版级别')
      out.bump = readValue(argv, i, arg)
      i += 1
    } else if (arg === '--to' || arg === '--version') {
      if (out.version) throw new Error('不可重复指定目标版本号')
      out.version = readValue(argv, i, arg)
      i += 1
    } else {
      throw new Error(`未知参数: ${arg}`)
    }
  }
  if (out.check && (out.dryRun || out.bump || out.version)) {
    throw new Error('--check 不能与升版或 --dry-run 参数组合使用')
  }
  if (out.bump && out.version) {
    throw new Error('不能同时指定升版级别与目标版本号')
  }
  return out
}

async function main() {
  const opts = parseArgs(process.argv.slice(2))
  if (opts.help) {
    process.stdout.write(HELP_TEXT)
    return
  }
  const current = await assertVersionConsistency()
  if (opts.check) {
    console.log(JSON.stringify({ ok: true, version: current }))
    return
  }
  const target = opts.version || bumpSemver(current, opts.bump || 'patch')
  const result = await writeAllVersions(target, { dryRun: opts.dryRun })
  console.log(JSON.stringify(result, null, 2))
}

main().catch(error => {
  console.error(`[bump-app-version] ${error.message}`)
  process.exit(1)
})
