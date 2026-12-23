import { spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { existsSync } from 'node:fs'
import { copyFile, mkdir, readFile, readdir, writeFile } from 'node:fs/promises'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const digest = bytes => createHash('sha256').update(bytes).digest('hex')

// releaseHeader is the logo block every release page opens with. GitHub keeps
// <p align="center"> in release bodies but not every wrapper it accepts in
// markdown, so each line is its own centered paragraph: the logo, then the
// version, the platform and the bundled versions.
export function releaseHeader(identity, platform) {
  const logo = `https://raw.githubusercontent.com/${identity.repository}/wails-shell/resources/icon.png`
  return [
    `<p align="center"><img src="${logo}" width="128" height="128" alt="dsh-mygo"></p>`,
    `<p align="center"><strong>dsh-mygo ${identity.version}</strong></p>`,
    `<p align="center">DeepSeek Harness 桌面壳 · ${platform}</p>`,
    `<p align="center">Node ${identity.nodeRuntime} · DSH ${identity.dsh} · 自带 pnpm</p>`,
  ].join('\n\n')
}

// Only these named inputs become attachments. Never copy the signing directory
// or development environment wholesale into a distributable folder.
export async function prepareRelease(root) {
  const identity = JSON.parse(await readFile(join(root, 'versions.json'), 'utf8'))
  // The app version follows the DSH version, pre-release suffix included.
  if (!/^\d+\.\d+\.\d+(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$/.test(identity.version)) throw new Error('Invalid release version')
  const app = join(root, 'build/windows-amd64')
  // The installer ships the runtime and pnpm beside the executable: a clean
  // machine has no store entry, and without these the shell would exit with
  // "no DSH runtime is selected" on first start.
  const runtimeManifestPath = join(app, 'runtime/manifest.json')
  if (!existsSync(runtimeManifestPath)) throw new Error('The app installer must ship the DSH runtime beside the executable')
  const bundled = JSON.parse(await readFile(runtimeManifestPath, 'utf8'))
  if (bundled.dsh !== identity.dsh || bundled.node !== identity.nodeRuntime || bundled.hostVersion !== identity.version ||
      bundled.platform !== 'win32' || bundled.arch !== 'x64' || bundled.protocolVersion !== identity.protocolVersion) {
    throw new Error('Bundled runtime does not match the release identity')
  }
  if (!existsSync(join(app, 'pnpm/bin/pnpm.cjs'))) throw new Error('The app installer must ship the bundled pnpm')
  const host = JSON.parse(await readFile(join(app, 'host/package.json'), 'utf8'))
  const compatibility = identity.appCompatibility
  if (host.version !== identity.version || host.engines?.dsh !== identity.dsh || host.dshMygo?.protocolVersion !== identity.protocolVersion ||
      host.dshMygo?.appCompatibility?.min !== compatibility?.min || host.dshMygo?.appCompatibility?.maxExclusive !== compatibility?.maxExclusive) {
    throw new Error('Release identity does not match the packaged Host bundle')
  }
  const installer = `dsh-mygo-${identity.version}-windows-x64-setup.exe`
  // The same runtime the installer carries is also published as a standalone
  // bundle with its catalog, so in-app "check for online versions" has a
  // matching entry instead of falling back to an older release.
  const runtimeSource = join(root, 'build/runtime')
  const catalogPath = join(runtimeSource, 'runtime-catalog.json')
  let runtimeAsset = ''
  let haveRuntimeAsset = false
  if (existsSync(catalogPath)) {
    const catalog = JSON.parse(await readFile(catalogPath, 'utf8'))
    const entry = (catalog.runtimes ?? []).find(candidate => candidate.id === bundled.id)
    if (!entry) throw new Error('The runtime catalog has no entry for the bundled runtime')
    runtimeAsset = entry.asset
    const assetPath = join(runtimeSource, runtimeAsset)
    if (!existsSync(assetPath)) throw new Error(`The runtime catalog names a missing asset: ${runtimeAsset}`)
    const bytes = await readFile(assetPath)
    if (digest(bytes) !== entry.sha256 || bytes.length !== entry.size) throw new Error('The runtime archive does not match its catalog entry')
    haveRuntimeAsset = true
  }
  const allowed = [installer, 'dsh-mygo-signing.cer', 'START_HERE.zh-CN.md', 'RELEASE_NOTES.md', 'SHA256SUMS.txt',
    ...(haveRuntimeAsset ? [runtimeAsset, 'runtime-catalog.json'] : [])]
  const output = join(root, 'build/release', `v${identity.version}`)
  await mkdir(output, { recursive: true })
  if ((await readdir(output)).some(name => !allowed.includes(name))) throw new Error('Unexpected file in release output; use an empty release directory')
  await copyFile(join(app, `dsh-mygo Setup ${identity.version} amd64.exe`), join(output, installer))
  if (haveRuntimeAsset) {
    await copyFile(join(runtimeSource, runtimeAsset), join(output, runtimeAsset))
    await copyFile(catalogPath, join(output, 'runtime-catalog.json'))
  }
  const certificate = await readFile(join(root, '.signing/dsh-mygo.cer'))
  await writeFile(join(output, 'dsh-mygo-signing.cer'), certificate)
  await copyFile(join(root, 'docs/getting-started.md'), join(output, 'START_HERE.zh-CN.md'))
  const fingerprint = digest(certificate).toUpperCase().match(/../g).join(':')
  const patchNotes = identity.version === '0.1.2' ? `## 0.1.2 变更

- 应用改为单一 Wails（WebView2）壳：窗口托管 Host 自己的 web 应用，原生自绘界面全部移除。
- \`resources/host\` 删除原生客户端的 stdio 协议栈（channel/transport/server 及挂载模块与测试）。
- 安装标识改为 \`com.acdcgge.dshmygo\`，发布仓库指向 \`acdcGGE/dsh_desktop-loong64\`；**旧版需先卸载再安装**。
- 窗口与任务栏图标改为显式传入的高清头像，不再显示通用空白图标。
- 安装包自带 runtime（Node ${identity.nodeRuntime} + DSH ${identity.dsh}）与 pnpm，装完即可用，不再需要单独下载运行时。
- 窗口菜单加入 Runtime 切换/安装/下载/删除、安全模式，以及首次启动失败时的恢复提示。
- 文档按当前形态重写，路线图、文件结构与过时协议描述不再重复。

` : identity.version === '0.1.1' ? `## 0.1.1 修复

- 修复模型清单被打包过滤后，magpie/pi-ai 模型插件无法加载、再次启动失败的问题。
- 升级时同步应用自有 Host 包，保留旧副本与用户的模型、凭据、会话和草稿。
- 增加打包后真实 provider 导入检查，并按版本精确校验安装器。

` : ''
  await writeFile(join(output, 'RELEASE_NOTES.md'), `${releaseHeader(identity, 'Windows x64')}

Windows x64 桌面壳：窗口是 Host 自己的 web 应用。安装包自带 Node ${identity.nodeRuntime}、DSH ${identity.dsh} 与 pnpm，装完直接可用；已装过其他运行时的用户可在「界面 → Runtime」里切换。

应用版本跟随 DSH 版本发布：本版 \`${identity.version}\` 对应 DSH \`${identity.dsh}\`，两者始终一致。

${patchNotes}
## 开始使用

1. 下载并运行 \`${installer}\`，安装后从开始菜单打开 dsh-mygo。
2. 首次启动使用安装包自带的 runtime（\`<安装目录>\\runtime\`）；想换版本可在「界面 → Runtime」安装 \`.tgz\` 或从在线目录下载。
3. 在界面里选择项目文件夹、保存自己的 API key，再发送第一条消息。
4. 完整说明见附件 \`START_HERE.zh-CN.md\`；文件 SHA256 见 \`SHA256SUMS.txt\`。

## 本版包含

- 应用与 DSH 运行时同包安装；运行时仍按独立 bundle 维护，可在菜单里替换或删除。
- 覆盖安装后自动丢弃上一版留下的、已无法启动的 Runtime 记录（外部 DSH 只从列表移除，不删文件），首次打开即回到随包 runtime。
- 随包 runtime 已内置文案补丁（dsh-patcher 1.1）：「深度求索中」显示为「少女祈祷中」，英文 "Deep diving" 显示为 "Girl praying"；重新构建 runtime 时自动应用。
- 「关于 dsh-mygo」改为独立窗口：标题栏左上角与正文首行显示 logo，所有文字居中。
${haveRuntimeAsset ? `- 同一份运行时以 \`${runtimeAsset}\` 独立发布，并附 \`runtime-catalog.json\`：菜单「检查在线版本」可直接发现并安装本版运行时。` : ''}
- 窗口托管 Host 的 web 应用：会话、模型、插件、审批、设置都在界面里。
- 启动失败、超时与 Host 退出显示错误页；首次启动失败会提示以安全模式重启。
- 日志写入 \`logs/shell.log\`。
- Host 侧能力随 DSH 版本提供（历史、模型、审批、子代理等），不在本壳内单独实现。

## 测试版范围

- 通过公开 GitHub Releases 分发，Windows x64；macOS、自动更新及后台跨会话交互留待后续版本。
- 运行时随安装包内置；离线环境也可用本地 \`.tgz\` 导入其他版本。
- 模型对话需要网络和有效 API key，费用由自己的 DeepSeek 账户承担。「已配置」不代表认证已验证。
- 凭据由 DSH 保存在本机，使用加密系统密钥库属于后续工作。
- 安装包使用自签名证书，Windows 可能显示 Unknown publisher/SmartScreen 提示。附件证书仅含公钥，无需为测试而导入系统信任。
- 验收使用开发机隔离数据目录；干净 Windows VM 与付费模型回合仍需测试者实际验证。

公开签名证书 SHA256 指纹：\`${fingerprint}\`。
`)
  const lines = []
  for (const name of allowed.filter(name => name !== 'SHA256SUMS.txt')) lines.push(`${digest(await readFile(join(output, name)))}  ${name}`)
  await writeFile(join(output, 'SHA256SUMS.txt'), `${lines.join('\n')}\n`)
  return output
}

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..')
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const verified = spawnSync(process.execPath, [join(root, 'scripts/verify-signatures.mjs')], { cwd: root, stdio: 'inherit' })
  if (verified.status !== 0) process.exit(verified.status ?? 1)
  console.log(`Release assets ready: ${await prepareRelease(root)}`)
}
