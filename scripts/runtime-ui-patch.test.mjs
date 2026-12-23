import assert from 'node:assert/strict'
import { mkdtemp, mkdir, readFile, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import test from 'node:test'
import { FROM, TO, FROM_EN, TO_EN, applyUiTextPatch } from './runtime-ui-patch.mjs'

test('runtime ui patch rewrites the chat client copy and is idempotent', async (t) => {
  const root = await mkdtemp(join(tmpdir(), 'dsh-ui-patch-'))
  t.after(() => rm(root, { recursive: true, force: true }))
  const client = join(root, 'node_modules', '@deepseek-ai', 'dsh-client-ui-chat', 'lib', 'client.js')
  await mkdir(join(client, '..'), { recursive: true })
  await writeFile(client, `a:"${FROM}",b:"${FROM}，用时 {duration}",c:"${FROM_EN}",d:"${FROM_EN} for {duration} ···"`)

  const first = await applyUiTextPatch(root)
  assert.equal(first.changed.length, 1)
  assert.equal(first.changed[0].count, 4)
  const text = await readFile(client, 'utf8')
  assert.ok(!text.includes(FROM))
  assert.ok(!text.includes(FROM_EN))
  assert.equal(text, `a:"${TO}",b:"${TO}，用时 {duration}",c:"${TO_EN}",d:"${TO_EN} for {duration} ···"`)

  const second = await applyUiTextPatch(root)
  assert.equal(second.changed.length, 0)
  assert.equal(second.already, 1)
})

test('runtime ui patch refuses to pass silently when the copy is gone', async (t) => {
  const root = await mkdtemp(join(tmpdir(), 'dsh-ui-patch-'))
  t.after(() => rm(root, { recursive: true, force: true }))
  await mkdir(join(root, 'node_modules', '@deepseek-ai'), { recursive: true })
  await assert.rejects(() => applyUiTextPatch(root), /found no/)
})