#!/usr/bin/env node
// Stages the two payloads that ship beside the executable in a packaged install:
// the DSH runtime bundle (built from runtime/) and a complete pnpm package from
// the npm registry. Both land under resources/, which mygo copies next to the exe
// and the installer bundles, so a clean machine starts without any flag.
//
// Usage: node scripts/prepare-app-bundle.mjs [--force]
//   DSH_MYGO_PNPM_VERSION  pnpm version to stage (default 10.15.0; needs bin/pnpm.cjs)
import { spawnSync } from 'node:child_process'
import { existsSync } from 'node:fs'
import { cp, mkdir, readFile, rm, stat, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const PNPM_VERSION = process.env.DSH_MYGO_PNPM_VERSION ?? '10.15.0'
// runtime/ keeps the Go module and npm manifests of the bundle source; neither
// belongs inside the shipped runtime.
const excluded = new Set(['go.mod', 'package-lock.json', 'package.json', '.gitignore'])

const fail = message => {
  console.error(message)
  process.exit(1)
}

async function stageRuntime(source, target, versions) {
  const manifest = join(source, 'manifest.json')
  if (!existsSync(manifest)) fail(`runtime source is missing manifest.json: ${source}`)
  if (!existsSync(join(source, 'node', 'node.exe'))) fail(`runtime source is missing node/node.exe: ${source}`)
  // The runtime carries its own host bundle and manifest versions; a stale pair
  // would be rejected by the app at launch, so refuse to stage one.
  const built = JSON.parse(await readFile(manifest, 'utf8'))
  const hostPath = join(source, 'host', 'package.json')
  const host = existsSync(hostPath) ? JSON.parse(await readFile(hostPath, 'utf8')) : {}
  if (built.dsh !== versions.dsh || built.node !== versions.nodeRuntime || built.hostVersion !== versions.version || host.version !== versions.version) {
    fail(`runtime source is host ${built.hostVersion} / DSH ${built.dsh}, but versions.json declares host ${versions.version} / DSH ${versions.dsh}; run node scripts/sync-identity.mjs, or rebuild with node scripts/build-runtime.mjs`)
  }
  await rm(target, { recursive: true, force: true })
  await mkdir(target, { recursive: true })
  await cp(source, target, {
    recursive: true,
    filter: path => {
      if (path === source) return true
      return !excluded.has(path.slice(source.length + 1))
    },
  })
  const staged = JSON.parse(await readFile(join(target, 'manifest.json'), 'utf8'))
  if (staged.platform !== 'win32' || staged.arch !== 'x64') fail(`runtime source targets ${staged.platform}/${staged.arch}; this staging is for win32/x64`)
  console.log(`runtime staged: ${target} (${staged.id})`)
}

async function stagePnpm(target, version) {
  const url = `https://registry.npmjs.org/pnpm/-/pnpm-${version}.tgz`
  const archive = join(tmpdir(), `pnpm-${version}.tgz`)
  console.log(`download ${url}`)
  const response = await fetch(url)
  if (!response.ok) fail(`download failed: ${response.status} ${url}`)
  await writeFile(archive, Buffer.from(await response.arrayBuffer()))
  await rm(target, { recursive: true, force: true })
  await mkdir(target, { recursive: true })
  const tar = spawnSync('tar', ['-xzf', archive, '-C', target, '--strip-components=1'], { stdio: 'inherit' })
  if (tar.status !== 0) fail(`tar exit ${tar.status}; the platform tar must support --strip-components`)
  await rm(archive, { force: true })
  if (!existsSync(join(target, 'bin', 'pnpm.cjs'))) fail(`pnpm ${version} has no bin/pnpm.cjs; pick a version that does (10.x)`)
  const size = (await stat(join(target, 'dist', 'pnpm.cjs'))).size
  console.log(`pnpm staged: ${target} (${version}, dist/pnpm.cjs ${size} B)`)
}

const target = {
  runtime: join(root, 'resources', 'runtime'),
  pnpm: join(root, 'resources', 'pnpm'),
}
const force = process.argv.includes('--force')
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const versions = JSON.parse(await readFile(join(root, 'versions.json'), 'utf8'))
  if (force || !existsSync(join(target.runtime, 'manifest.json'))) {
    await stageRuntime(join(root, 'runtime'), target.runtime, versions)
  } else {
    console.log(`runtime already staged: ${target.runtime} (use --force to rebuild)`)
  }
  if (force || !existsSync(join(target.pnpm, 'bin', 'pnpm.cjs'))) {
    await stagePnpm(target.pnpm, PNPM_VERSION)
  } else {
    console.log(`pnpm already staged: ${target.pnpm} (use --force to rebuild)`)
  }
}
