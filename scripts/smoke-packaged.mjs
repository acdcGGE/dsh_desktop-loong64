import { spawn, spawnSync } from 'node:child_process'
import { existsSync, readdirSync, readFileSync } from 'node:fs'
import { mkdtemp, readFile, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { windowsReleaseFiles } from './signing.mjs'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const appDir = join(root, 'build', 'windows-amd64')
const [exe, installerPath] = windowsReleaseFiles(root)
const runtimeDir = resolve(process.env.DSH_MYGO_RUNTIME_DIR ?? join(root, 'runtime'))

if (process.platform !== 'win32') {
  console.error('smoke-packaged currently targets the Windows x64 package')
  process.exit(2)
}

const versions = JSON.parse(await readFile(join(root, 'versions.json'), 'utf8'))
if (!existsSync(installerPath)) {
  console.error(`Packaged installer is missing in ${appDir}`)
  console.error('Run: go tool mygo build')
  process.exit(2)
}
const required = [exe, installerPath, join(appDir, 'host', 'package.json'), join(appDir, 'runtime', 'manifest.json'), join(appDir, 'pnpm', 'bin', 'pnpm.cjs')]
for (const path of required) {
  if (!existsSync(path)) {
    console.error(`Packaged app is incomplete: missing ${path}`)
    console.error('Run: go tool mygo build')
    process.exit(2)
  }
}

const host = JSON.parse(await readFile(join(appDir, 'host', 'package.json'), 'utf8'))
if (host.version !== versions.version || host.engines?.dsh !== versions.dsh) {
  console.error(`Host bundle mismatch: ${JSON.stringify(host)}`)
  process.exit(2)
}

const runtimeManifest = join(runtimeDir, 'manifest.json')
if (!existsSync(runtimeManifest)) {
  console.error(`Runtime bundle is missing at ${runtimeDir}`)
  console.error('Run: node scripts/build-runtime.mjs')
  process.exit(2)
}
const manifest = JSON.parse(await readFile(runtimeManifest, 'utf8'))
if (manifest.dsh !== versions.dsh || manifest.hostVersion !== versions.version || manifest.protocolVersion !== versions.protocolVersion) {
  console.error(`Runtime bundle does not match versions.json: ${JSON.stringify(manifest)}`)
  process.exit(2)
}

let failures = 0
const pass = (message) => console.log(`✓ ${message}`)
const fail = (message) => {
  console.error(`✗ ${message}`)
  failures++
}

if (process.env.DSH_MYGO_REQUIRE_SIGNATURE !== '0') {
  const checked = spawnSync(process.execPath, [join(root, 'scripts', 'verify-signatures.mjs'), exe, installerPath], {
    cwd: root,
    stdio: 'inherit',
  })
  if (checked.status === 0) pass('packaged artifacts are Authenticode-signed')
  else fail('packaged artifact signatures')
} else {
  console.log('- signature check skipped (DSH_MYGO_REQUIRE_SIGNATURE=0)')
}

const work = await mkdtemp(join(tmpdir(), 'dsh-mygo-smoke-'))
const setupHome = join(work, 'setup-home')
const setupLogs = join(work, 'setup-logs')
const setupState = join(work, 'setup-state')
const runtimeHome = join(work, 'runtime-home')
const dshHome = join(work, 'dsh-home')
const logs = join(work, 'logs')
const logsAgain = join(work, 'logs-again')
const uiState = join(work, 'ui-state')

try {
  const first = await runApp(['-runtime-home', runtimeHome, '-dsh-home', setupHome, '-log-dir', setupLogs, '-ui-state-dir', setupState], setupLogs)
  try {
    const setupLogPath = join(setupLogs, 'shell.log')
    await waitFor(() => existsSync(setupLogPath) && readFileSync(setupLogPath, 'utf8').includes('web surface ready'), 120000, 'bundled runtime web surface')
    pass('bundled runtime started the Host without any runtime flag')
    if (!existsSync(join(setupHome, 'profiles', 'mygo', 'package.json'))) fail('bundled launch did not seed a profile')
    else pass('bundled runtime seeded the mygo profile')
    const storeState = join(runtimeHome, 'state.json')
    let selection = ''
    if (existsSync(storeState)) {
      try {
        selection = String(JSON.parse(readFileSync(storeState, 'utf8')).selected ?? '')
      } catch {
        selection = 'unreadable'
      }
    }
    if (selection === '') pass('bundled launch left the runtime store unselected')
    else fail(`bundled launch wrote a store selection (${selection})`)
  } finally {
    await stopApp(first)
  }

  const second = await runApp(
    ['-runtime-dir', runtimeDir, '-dsh-home', dshHome, '-log-dir', logs, '-ui-state-dir', uiState],
    logs,
  )
  let hostPid = 0
  try {
    await waitFor(() => existsSync(join(dshHome, 'profiles', 'mygo', 'package.json')), 30000, 'profile seed')
    pass('explicit runtime seeded the mygo profile')
    const logPath = join(logs, 'shell.log')
    await waitFor(() => existsSync(logPath) && readFileSync(logPath, 'utf8').includes('web surface ready'), 120000, 'web surface')
    pass('shell reached the web surface')
    await waitFor(() => hasSessionLog(dshHome), 120000, 'session log')
    pass('explicit runtime created a session')
    if (second.child.exitCode !== null) fail('application exited before the process-tree check')
    else {
      hostPid = readHostPid(logPath)
      if (hostPid) pass(`found the host process (pid ${hostPid})`)
      else fail('could not read the host pid from the shell log')
    }
  } catch (error) {
    fail(error.message)
  } finally {
    await stopApp(second)
  }
  if (hostPid) {
    try {
      await waitFor(() => !processAlive(hostPid), 10000, 'host exit after app kill')
      pass('host process tree exited with the app')
    } catch (error) {
      fail(error.message)
    }
  }

  const resumedLogPath = join(logsAgain, 'shell.log')
  const third = await runApp(
    ['-runtime-dir', runtimeDir, '-dsh-home', dshHome, '-log-dir', logsAgain, '-ui-state-dir', uiState],
    logsAgain,
  )
  try {
    await waitFor(() => existsSync(resumedLogPath) && readFileSync(resumedLogPath, 'utf8').includes('web surface ready'), 120000, 'second launch web surface')
    pass('second launch reached the web surface on the same runtime')
  } catch (error) {
    fail(error.message)
  } finally {
    await stopApp(third)
  }
} catch (error) {
  fail(error.message)
} finally {
  await rm(work, { recursive: true, force: true })
}

process.exit(failures === 0 ? 0 : 1)

function runApp(args, logDir) {
  // A packaged app must not depend on user-installed tools, but DSH 0.3 does
  // capture the shell environment through PowerShell when it seeds a session,
  // so the run gets the always-present system directories and nothing else.
  const systemRoot = process.env.SystemRoot ?? 'C:\\Windows'
  const path = [
    join(systemRoot, 'System32'),
    systemRoot,
    join(systemRoot, 'System32', 'WindowsPowerShell', 'v1.0'),
  ].join(';')
  const child = spawn(exe, args, {
    env: { ...process.env, PATH: path },
    stdio: ['ignore', 'pipe', 'pipe'],
  })
  let output = ''
  child.stdout.on('data', (chunk) => {
    output += chunk
  })
  child.stderr.on('data', (chunk) => {
    output += chunk
  })
  return Promise.resolve({ child, logDir, output: () => output })
}

async function stopApp(handle) {
  handle.child.kill()
  await waitFor(() => handle.child.exitCode !== null, 10000, 'app exit').catch(() => {
    spawnSync('taskkill', ['/PID', String(handle.child.pid), '/T', '/F'], { windowsHide: true, stdio: 'ignore' })
  })
}

function hasSessionLog(directory) {
  try {
    return readdirSync(directory, { recursive: true }).some((name) => {
      const file = String(name)
      return file.endsWith('.jsonl') || file.endsWith('.jsonl.zstd')
    })
  } catch {
    return false
  }
}

function delay(milliseconds) {
  return new Promise((resolve) => setTimeout(resolve, milliseconds))
}

async function waitFor(check, timeout, label) {
  const deadline = Date.now() + timeout
  while (Date.now() < deadline) {
    if (check()) return
    await delay(200)
  }
  throw new Error(`Timed out waiting for ${label}`)
}

function readHostPid(logPath) {
  try {
    const match = readFileSync(logPath, 'utf8').match(/host started[:\s]+pid=(\d+)/)
    return match ? Number(match[1]) : 0
  } catch {
    return 0
  }
}

function processAlive(pid) {
  const result = spawnSync(
    'powershell',
    ['-NoProfile', '-Command', `Get-Process -Id ${pid} -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id`],
    { encoding: 'utf8', windowsHide: true },
  )
  return result.status === 0 && result.stdout.trim() !== ''
}
