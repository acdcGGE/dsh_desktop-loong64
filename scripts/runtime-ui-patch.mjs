// Applies the 「深度求索中」→「少女祈祷中」 UI text patch to the DSH runtime.
// Only the client bundles that ship display copy are touched:
//   - @deepseek-ai/dsh-client-ui-chat/lib/client.js  (chat.deepDiving / chat.deepDivingFor)
//   - @deepseek-ai/dsh-orb/.../transcript-model.js   (thinking renderer)
//   - skins/verdandi/hooks.mjs                       (status regex: append the new label)
import { readdir, readFile, writeFile } from 'node:fs/promises'
import { join } from 'node:path'

export const FROM = '深度求索中'
export const TO = '少女祈祷中'
const TARGET_SUFFIXES = [
  'dsh-client-ui-chat/lib/client.js',
  'dsh-orb/dist/helper/assets/transcript-model.js',
]
const SKIN_OLD = '/^(深度求索中|Deep diving)/i'
const SKIN_NEW = '/^(深度求索中|少女祈祷中|Deep diving)/i'

async function walkJs(dir, out = []) {
  let entries
  try {
    entries = await readdir(dir, { withFileTypes: true })
  } catch {
    return out
  }
  for (const entry of entries) {
    const path = join(dir, entry.name)
    if (entry.isDirectory()) await walkJs(path, out)
    else if (entry.isFile() && /\.(js|mjs|cjs)$/i.test(entry.name)) out.push(path)
  }
  return out
}

export async function applyUiTextPatch(runtimeDir) {
  const modules = join(runtimeDir, 'node_modules', '@deepseek-ai')
  const changed = []
  let already = 0
  for (const file of await walkJs(modules)) {
    const normalized = file.replaceAll('\\', '/')
    const text = await readFile(file, 'utf8')
    if (TARGET_SUFFIXES.some((suffix) => normalized.endsWith(suffix))) {
      const count = text.split(FROM).length - 1
      if (count === 0) {
        if (text.includes(TO)) already += 1
        continue
      }
      await writeFile(file, text.split(FROM).join(TO), 'utf8')
      changed.push({ file: normalized, count })
    } else if (/skins\/verdandi\/hooks\.mjs$/i.test(normalized)) {
      if (!text.includes(SKIN_OLD)) continue
      await writeFile(file, text.split(SKIN_OLD).join(SKIN_NEW), 'utf8')
      changed.push({ file: normalized, count: 1 })
    }
  }
  if (changed.length === 0 && already === 0) {
    throw new Error(`UI text patch found no "${FROM}" under ${modules}`)
  }
  return { changed, already }
}