import test from 'node:test'
import assert from 'node:assert/strict'
import { mkdtemp, mkdir, readFile, writeFile, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { syncIdentity } from './sync-identity.mjs'

test('syncIdentity only rewrites peers that track the DSH version', async () => {
  const root = await mkdtemp(join(tmpdir(), 'dsh-id-'))
  try {
    await mkdir(join(root, 'resources/host'), { recursive: true })
    await writeFile(join(root, 'versions.json'), JSON.stringify({
      version: '0.3.0-rc.3', dsh: '0.3.0-rc.5', nodeRuntime: '24.0.0', protocolVersion: 1,
    }, null, 2) + '\n')
    await writeFile(join(root, 'resources/host/package.json'),
      '{\n' +
      '  "version": "0.3.0-rc.3",\n' +
      '  "engines": { "node": ">=24", "dsh": "0.3.0-rc.3" },\n' +
      '  "dshMygo": {\n' +
      '    "protocolVersion": 1,\n' +
      '    "appCompatibility": { "min": "0.3.0-rc.3", "maxExclusive": "0.3.1" }\n' +
      '  },\n' +
      '  "peerDependencies": {\n' +
      '    "@deepseek-ai/dsh-cmdline": "0.3.0-rc.3",\n' +
      '    "@deepseek-ai/dsh-tool-ask-user": "0.3.0-rc.3",\n' +
      '    "@deepseek-ai/dsh-future": "1.2.3"\n' +
      '  }\n' +
      '}\n')
    const result = await syncIdentity(root)
    assert.equal(result.version, '0.3.0-rc.5')
    const host = await readFile(join(root, 'resources/host/package.json'), 'utf8')
    assert.match(host, /"@deepseek-ai\/dsh-cmdline": "0\.3\.0-rc\.5"/)
    assert.match(host, /"@deepseek-ai\/dsh-tool-ask-user": "0\.3\.0-rc\.5"/)
    assert.match(host, /"@deepseek-ai\/dsh-future": "1\.2\.3"/)
  } finally {
    await rm(root, { recursive: true, force: true })
  }
})
