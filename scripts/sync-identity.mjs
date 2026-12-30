import { existsSync } from 'node:fs'
import { readFile, writeFile } from 'node:fs/promises'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

// The app version follows the DSH version: whatever the DSH release is named,
// pre-release suffix included, the app carries the same version. This script
// is the one place that propagates that decision to every file that has to
// repeat it, so a DSH bump is a one-line edit plus this script.
//
//   node scripts/sync-identity.mjs           rewrite the files
//   node scripts/sync-identity.mjs --check   fail when they are out of date

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')

/** bumpPatch turns 0.2.2-rc.5 into 0.2.3: the exclusive upper bound. */
export function bumpPatch(version) {
  const [core] = version.split('-')
  const [major, minor, patch] = core.split('.').map(Number)
  if (![major, minor, patch].every(Number.isInteger)) throw new Error(`Invalid version ${version}`)
  return `${major}.${minor}.${patch + 1}`
}

export function runtimeId(fields) {
  return `dsh-${fields.dsh}-node-${fields.node}-host-${fields.version}-${fields.platform}-${fields.arch}`
}

function goConstants(version, appMin, appMaxExclusive, dsh, protocol) {
  return [
    [/^(\tApp\s*= )"[^"]*"$/m, `$1"${version}"`],
    [/^(\tProtocol\s*= )\d+$/m, `$1${protocol}`],
    [/^(\tDSH\s*= )"[^"]*"$/m, `$1"${dsh}"`],
    [/^(\tAppMin\s*= )"[^"]*"$/m, `$1"${appMin}"`],
    [/^(\tAppMaxExclusive\s*= )"[^"]*"$/m, `$1"${appMaxExclusive}"`],
  ]
}

// The peer packages that track the DSH release version. Matching by prefix
// would rewrite any future @deepseek-ai/dsh-* package that versions itself
// independently, so only the packages known to follow DSH are listed here.
const DSH_VERSIONED_PEERS = ['dsh-cmdline', 'dsh-tool-ask-user']

function hostPackage(text, version, appMin, appMaxExclusive, dsh) {
  let next = text.replace(/\n  "version": "[^"]*",/, `\n  "version": "${version}",`)
  next = next.replace(/"engines": \{ "node": "[^"]*", "dsh": "[^"]*" \}/, `"engines": { "node": ">=24", "dsh": "${dsh}" }`)
  next = next.replace(
    /"appCompatibility": \{ "min": "[^"]*", "maxExclusive": "[^"]*" \}/,
    `"appCompatibility": { "min": "${appMin}", "maxExclusive": "${appMaxExclusive}" }`,
  )
  for (const name of DSH_VERSIONED_PEERS) {
    next = next.replace(new RegExp(`"@deepseek-ai/${name}": "[^"]*"`, 'g'), `"@deepseek-ai/${name}": "${dsh}"`)
  }
  return next
}

function manifest(text, fields) {
  const m = JSON.parse(text)
  m.id = runtimeId(fields)
  m.dsh = fields.dsh
  m.node = fields.node
  m.hostVersion = fields.version
  m.appMin = fields.appMin
  m.appMaxExclusive = fields.appMaxExclusive
  return `${JSON.stringify(m, null, 2)}\n`
}

function runtimePackage(text, dsh) {
  return text.replace(/"@deepseek-ai\/dsh": "[^"]*"/, `"@deepseek-ai/dsh": "${dsh}"`)
}

export async function syncIdentity(root, { check = false } = {}) {
  const versions = JSON.parse(await readFile(join(root, 'versions.json'), 'utf8'))
  const version = versions.dsh
  const appMin = version
  const appMaxExclusive = bumpPatch(version)
  const fields = { dsh: versions.dsh, node: versions.nodeRuntime, version, platform: 'win32', arch: 'x64', appMin, appMaxExclusive }

  const updatedVersions = {
    ...versions,
    version,
    appCompatibility: { min: appMin, maxExclusive: appMaxExclusive },
  }

  const jobs = [
    ['versions.json', () => `${JSON.stringify(updatedVersions, null, 2)}\n`],
    ['mygo.json', async text => {
      const mygo = JSON.parse(text)
      mygo.version = version
      return `${JSON.stringify(mygo, null, 2)}\n`
    }],
    ['internal/version/version.go', text => {
      let next = text
      for (const [pattern, replacement] of goConstants(version, appMin, appMaxExclusive, versions.dsh, versions.protocolVersion)) {
        if (!pattern.test(next)) throw new Error(`version.go lost the constant matched by ${pattern}`)
        next = next.replace(pattern, replacement)
      }
      return next
    }],
    ['resources/host/package.json', text => hostPackage(text, version, appMin, appMaxExclusive, versions.dsh)],
    ['runtime/host/package.json', text => hostPackage(text, version, appMin, appMaxExclusive, versions.dsh)],
    ['resources/runtime/host/package.json', text => hostPackage(text, version, appMin, appMaxExclusive, versions.dsh)],
    ['runtime/package.json', text => runtimePackage(text, versions.dsh)],
    ['runtime/manifest.json', text => manifest(text, fields)],
    ['resources/runtime/manifest.json', text => manifest(text, fields)],
  ]

  const changed = []
  for (const [path, update] of jobs) {
    const full = join(root, path)
    if (!existsSync(full)) continue
    const before = await readFile(full, 'utf8')
    // Preserve the file's line endings: Windows checkouts use CRLF, while
    // JSON.stringify and the template literals above emit LF. Without this,
    // --check reports a false drift on Windows runners.
    const eol = before.includes('\r\n') ? '\r\n' : '\n'
    const updated = await update(before)
    const after = eol === '\r\n' ? updated.replace(/\r?\n/g, '\r\n') : updated
    if (after === before) continue
    changed.push(path)
    if (!check) await writeFile(full, after)
  }
  if (check && changed.length > 0) {
    throw new Error(`Identity out of sync (expected app version ${version}, following DSH): ${changed.join(', ')}`)
  }
  return { version, appMin, appMaxExclusive, changed }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const result = await syncIdentity(root, { check: process.argv.includes('--check') })
  const verb = process.argv.includes('--check') ? 'in sync' : 'updated'
  console.log(`App ${result.version} (DSH ${result.version}, range ${result.appMin} <= app < ${result.appMaxExclusive}) ${verb}` +
    (result.changed.length ? `: ${result.changed.join(', ')}` : ''))
}
