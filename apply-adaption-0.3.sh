#!/usr/bin/env bash
# =============================================================================
# apply-adaption-0.3.sh —— dsh 0.3.0-rc.1 的 loong64 增量适配
#
# 0.3.0-rc.1 已原生支持 linux-x64，因此旧配方的 P14/P17/P18/P21/P22/P31 等
# 已由上游实现；本脚本只补齐「把 linux-x64 扩展成 linux-loong64」所需的差异。
# 幂等：全部修改带 loong64-adaption3 标记。
# 用法: ./apply-adaption-0.3.sh [dsh 仓库路径]
# =============================================================================
set -uo pipefail

REPO="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/dsh}"
[[ -f "$REPO/package.json" ]] || { echo "错误: $REPO 不是 dsh 仓库" >&2; exit 1; }
echo "==> 增量适配: $REPO"

python3 - "$REPO" <<'PY_EOF'
import os, sys, re

repo = sys.argv[1]
MISS = []
HIT = []

def read(p):
    with open(os.path.join(repo, p), encoding='utf-8') as f:
        return f.read()

def write(p, s):
    with open(os.path.join(repo, p), 'w', encoding='utf-8') as f:
        f.write(s)

def rep(p, old, new, pid, count=1):
    """替换 count 次(old 出现次数必须 >= count)；已含标记则跳过。"""
    s = read(p)
    marker = f'loong64-adaption3[{pid}]'
    if marker in s or new in s:
        HIT.append(f'{pid} 已适配')
        return
    n = s.count(old)
    need = 1 if count == 'all' else int(count)
    if n < need:
        MISS.append(f'{pid} {p} 出现 {n} 次, 期望 >= {need}')
        return
    s = s.replace(old, new) if count == 'all' else s.replace(old, new, need)
    write(p, s)
    HIT.append(f'{pid} ok')

# ---------------------------------------------------------------- 1. 目标类型
AUE_D = 'apps/desktop-publisher/src/desktop-auto-update-environment.d.mts'
AUE_M = 'apps/desktop-publisher/src/desktop-auto-update-environment.mjs'
BP_D  = 'apps/desktop/scripts/desktop-build-paths.d.mts'
BP_M  = 'apps/desktop/scripts/desktop-build-paths.mjs'
PT    = 'apps/desktop/scripts/package-target.ts'
PR    = 'apps/desktop/scripts/prepare-runtime.ts'
PM    = 'apps/desktop/src/project-manager.ts'
MAIN  = 'apps/desktop/src/main.ts'
MUP   = 'apps/desktop/src/mandatory-update-policy.ts'
UPL   = 'apps/desktop/scripts/desktop-upload-plan.ts'

# 1) DesktopAutoUpdateTarget += linux-loong64
rep(AUE_D,
    "export type DesktopAutoUpdateTarget = 'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64'",
    "export type DesktopAutoUpdateTarget = 'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64' | 'linux-loong64'  // loong64-adaption3[target-type]",
    'target-type')

# 2) UPDATE_TARGETS 校验放行所有 linux-*
rep(AUE_M,
    "if (target !== 'linux-x64' && !UPDATE_TARGETS.has(target)) {",
    "if (!target.startsWith('linux-') && !UPDATE_TARGETS.has(target)) {  // loong64-adaption3[linux-targets]",
    'linux-targets', count='all')

# 3) 该文件里的 JSDoc 目标联合类型统一补 loong64
s = read(AUE_M)
if 'loong64-adaption3[jsdoc]' not in s:
    old = "'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64'"
    if old in s:
        s = s.replace(old, "'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64' | 'linux-loong64'")
        s = s.rstrip('\n') + '\n// loong64-adaption3[jsdoc]\n'
        write(AUE_M, s)
        HIT.append('jsdoc ok')
    else:
        MISS.append('jsdoc 未找到联合类型')

# 4) DesktopBuildTarget += linux-loong64
rep(BP_D,
    "export type DesktopBuildTarget = DesktopAutoUpdateTarget | 'linux-x64'",
    "export type DesktopBuildTarget = DesktopAutoUpdateTarget | 'linux-x64' | 'linux-loong64'  // loong64-adaption3[build-target]",
    'build-target')

# 5) desktopTargetPlatform 条件类型支持 loong64
rep(BP_D,
    "  readonly platform: T extends 'linux-x64' ? 'linux' : T extends 'win-x64' ? 'win32' : 'darwin'",
    "  readonly platform: T extends 'linux-x64' | 'linux-loong64' ? 'linux' : T extends 'win-x64' ? 'win32' : 'darwin'  // loong64-adaption3[platform-type]",
    'platform-type')
rep(BP_D,
    "  readonly arch: T extends 'mac-arm64' ? 'arm64' : 'x64'",
    "  readonly arch: T extends 'mac-arm64' ? 'arm64' : T extends 'linux-loong64' ? 'loong64' : 'x64'  // loong64-adaption3[arch-type]",
    'arch-type')

# 6) SUPPORTED_TARGETS
rep(BP_M,
    "const SUPPORTED_TARGETS = new Set(['mac-arm64', 'mac-x64', 'win-x64', 'linux-x64'])",
    "const SUPPORTED_TARGETS = new Set(['mac-arm64', 'mac-x64', 'win-x64', 'linux-x64', 'linux-loong64'])  // loong64-adaption3[supported]",
    'supported')

# 7) JSDoc 联合类型 + 返回 arch
s = read(BP_M)
if 'loong64-adaption3[jsdoc2]' not in s:
    old = "'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64'"
    if old in s:
        s = s.replace(old, "'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64' | 'linux-loong64'")
        s = s.rstrip('\n') + '\n// loong64-adaption3[jsdoc2]\n'
        write(BP_M, s)
        HIT.append('jsdoc2 ok')
    else:
        MISS.append('jsdoc2 未找到')
rep(BP_M,
    " * @returns {{ platform: 'darwin' | 'win32' | 'linux', arch: 'arm64' | 'x64' }} Platform and architecture of the prepared payload.",
    " * @returns {{ platform: 'darwin' | 'win32' | 'linux', arch: 'arm64' | 'x64' | 'loong64' }} Platform and architecture of the prepared payload.  // loong64-adaption3[jsdoc3]",
    'jsdoc3')

# 8) 目标映射表
rep(BP_M,
    "    'linux-x64': { platform: 'linux', arch: 'x64' },",
    "    'linux-x64': { platform: 'linux', arch: 'x64' },\n    'linux-loong64': { platform: 'linux', arch: 'loong64' },  // loong64-adaption3[map]",
    'map')

# 9) unpackedDesktopPaths 走 linux 分支
rep(BP_M,
    "  if (target === 'win-x64' || target === 'linux-x64') {",
    "  if (target === 'win-x64' || target.startsWith('linux-')) {  // loong64-adaption3[unpacked]",
    'unpacked')

# 10) package-target: arch 联合 + builderArch 允许空串
rep(PT,
    "  readonly arch: 'arm64' | 'x64'\n  readonly builderPlatform: '--mac' | '--win' | '--linux'\n  readonly builderArch: '--arm64' | '--x64'",
    "  readonly arch: 'arm64' | 'x64' | 'loong64'  // loong64-adaption3[pt-arch]\n  readonly builderPlatform: '--mac' | '--win' | '--linux'\n  readonly builderArch: '--arm64' | '--x64' | ''  // loong64-adaption3[pt-builder-arch]",
    'pt-arch')

# 11) TARGETS 增加 linux-loong64
s = read(PT)
if "linux-loong64" not in s:
    m = re.search(r"\n  'linux-x64': \{[^}]*\},\n", s)
    if m:
        entry = ("  // loong64-adaption3[targets]: electron-builder CLI 不认 --loong64, 留空交由 process.arch\n"
                 "  'linux-loong64': { name: 'linux-loong64', platform: 'linux', arch: 'loong64', builderPlatform: '--linux', builderArch: '' },\n")
        s = s[:m.end()] + entry + s[m.end():]
        write(PT, s)
        HIT.append('targets ok')
    else:
        MISS.append('targets 未找到 linux-x64 条目')
else:
    HIT.append('targets 已存在')

# 12) builderArch 为空时不传旗标
# 上游 0.3 已自带空 builderArch 处理, 只在缺失时补
if "builderArch === ''" in read(PT):
    HIT.append('builder-arch-arg 上游已支持 (空旗标跳过)')
else:
    rep(PT,
        "    target.builderArch,",
        "    ...(target.builderArch === '' ? [] : [target.builderArch]),  // loong64-adaption3[builder-arch-arg]",
        'builder-arch-arg')

# 13) prepare-runtime: loong64 复用外部 Electron 发行版
s = read(PR)
if 'loong64-adaption3[electron-dist]' not in s:
    anchor = "  const { version } = require('electron/package.json') as { version: string }\n"
    if anchor in s:
        branch = anchor + """  // loong64-adaption3[electron-dist]: 官方 Electron 无 linux-loong64 构建, 复用外部发行版
  const systemDist = process.env.DSH_DESKTOP_ELECTRON_DIST
  if (platform === 'linux' && arch === 'loong64' && systemDist !== undefined && systemDist !== '') {
    rmSync(BUILD_PATHS.electron, { recursive: true, force: true })
    await packagingStep(process.env.DSH_DESKTOP_PACKAGING_RUN_DIR, 'copy:electron',
      async () => cpSync(systemDist, BUILD_PATHS.electron, { recursive: true }))
    return execFileSync(preparedElectronExecutable(BUILD_PATHS.electron, platform), ['-p', 'process.versions.node'], {
      encoding: 'utf8', env: { ...process.env, ELECTRON_RUN_AS_NODE: '1' },
    }).trim()
  }
"""
        s = s.replace(anchor, branch, 1)
        write(PR, s)
        HIT.append('electron-dist ok')
    else:
        MISS.append('electron-dist 未找到锚点')

# 14) main.ts 平台策略放行 loong64
rep(MAIN,
    "(process.arch !== 'x64' && process.arch !== 'arm64')",
    "(process.arch !== 'x64' && process.arch !== 'arm64' && process.arch !== 'loong64')  /* loong64-adaption3[main-policy] */",
    'main-policy')

# 15) mandatory-update-policy arch 联合
rep(MUP,
    "  readonly arch: 'x64' | 'arm64'",
    "  readonly arch: 'x64' | 'arm64' | 'loong64'  // loong64-adaption3[mup-arch]",
    'mup-arch')

# 16) desktop-upload-plan TARGETS 补 loong64 (satisfies Record)
s = read(UPL)
if "linux-loong64" not in s:
    anchor = "  'linux-x64': { platform: 'linux', arch: 'x64' },\n"
    if anchor in s:
        s = s.replace(anchor, anchor + "  'linux-loong64': { platform: 'linux', arch: 'loong64' },  // loong64-adaption3[upload-targets]\n", 1)
        write(UPL, s)
        HIT.append('upload-targets ok')
    else:
        MISS.append('upload-targets 未找到锚点')
else:
    HIT.append('upload-targets 已存在')

# 17) project-manager: 注入 ripgrep shim
s = read(PM)
if 'RIPGREP_LOONG64_SHIM =' in s:
    HIT.append('ripgrep-const 已由 P7a 提供')
else:
    anchor = "const PROJECT_NAME = '@deepseek-ai/dsh-desktop-runtime'"
    adapt = os.path.abspath(os.path.join(repo, '..', 'dsh_desktop-loong64'))
    if anchor in s:
        add = anchor + f"""
// loong64-adaption3[ripgrep]: @vscode/ripgrep 无 linux-loong64 包, 注入本地 shim
const RIPGREP_LOONG64_SHIM = process.env.DSH_LOONG64_RIPGREP_SHIM
  ?? '{adapt}/shims/@vscode+ripgrep-linux-loong64'"""
        s = s.replace(anchor, add, 1)
        write(PM, s)
        HIT.append('ripgrep-const ok')
    else:
        MISS.append('ripgrep-const 未找到锚点')
rep(PM,
    "    dependencies: desktopCorePackageOverrides(packageSet),\n    dsh: { profile: { bundles: [...DESKTOP_BUNDLES] } },",
    """    dependencies: {
      ...desktopCorePackageOverrides(packageSet),
      // loong64-adaption3[ripgrep-dep]: linux-loong64 目标注入 ripgrep shim
      ...(process.env.DSH_DESKTOP_TARGET_PLATFORM === 'linux' && process.env.DSH_DESKTOP_TARGET_ARCH === 'loong64'
        ? { '@vscode/ripgrep-linux-loong64': `file:${RIPGREP_LOONG64_SHIM}` }
        : {}),
    },
    dsh: { profile: { bundles: [...DESKTOP_BUNDLES] } },""",
    'ripgrep-dep')

print()
for h in HIT: print('  [ok]', h)
for m in MISS: print('  [失配]', m)
print()
print(f'==> 增量适配完成: {len(HIT)} 项成功, {len(MISS)} 项失配')
sys.exit(1 if MISS else 0)
PY_EOF
