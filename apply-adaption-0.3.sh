#!/usr/bin/env bash
# =============================================================================
# apply-adaption-0.3.sh —— dsh 0.3/0.4 系列的 loong64 增量适配
#
# 0.3.0-rc.1 起上游已原生支持 linux-x64，因此旧配方的 P14/P17/P18/P21/P22/P31 等
# 已由上游实现；本脚本只补齐「把 linux-x64 扩展成 linux-loong64」所需的差异。
#
# 跨 tag 兼容: 每个改动点可带多个候选锚点 (上游重排/新增 win-arm64 后锚点会变),
#   命中第一个即写入。上游某些结构在 0.4 起改用数据表驱动 (SUPPORTED_TARGETS 消失、
#   unpackedDesktopPaths 改查表), 这些改由 apply-adaption.sh 的 P3b/P3c 负责,
#   对应条目在本脚本里标记为 optional, 锚点不存在时静默跳过。
#
# 幂等：全部修改带 loong64-adaption3 标记。
# 用法: ./apply-adaption-0.3.sh [--check] [dsh 仓库路径]
#       --check 只做预检, 不写文件 (口径与 apply-adaption.sh --check 一致)
# =============================================================================
set -uo pipefail

CHECK=""
REPO=""
for arg in "$@"; do
  case "$arg" in
    --check) CHECK="--check" ;;
    -*) echo "错误: 未知参数 $arg" >&2; exit 2 ;;
    *) REPO="$arg" ;;
  esac
done
REPO="${REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/dsh}"
[[ -f "$REPO/package.json" ]] || { echo "错误: $REPO 不是 dsh 仓库" >&2; exit 1; }
echo "==> 增量适配: $REPO${CHECK:+ (预检模式)}"

python3 - "$REPO" "$CHECK" <<'PY_EOF'
import os, sys, re

repo = sys.argv[1]
CHECK_ONLY = sys.argv[2] == '--check'
MISS = []
HIT = []

def read(p):
    with open(os.path.join(repo, p), encoding='utf-8') as f:
        return f.read()

def write(p, s):
    if CHECK_ONLY:
        return
    with open(os.path.join(repo, p), 'w', encoding='utf-8') as f:
        f.write(s)

def rep(p, old, new=None, pid=None, count=1, optional=False):
    """old 可以是字符串或 [(old, new), ...] 候选列表; optional=True 时锚点缺失不计失败。
    传候选列表时第三参数即为 pid (无独立 new)。"""
    if pid is None and not isinstance(old, str):
        pid, new = new, None
    variants = [(old, new)] if isinstance(old, str) else list(old)
    s = read(p)
    marker = f'loong64-adaption3[{pid}]'
    if marker in s or any(n in s for _, n in variants):
        HIT.append(f'{pid} 已适配')
        return
    need = 1 if count == 'all' else int(count)
    for i, (o, n) in enumerate(variants, 1):
        if s.count(o) >= need:
            s = s.replace(o, n) if count == 'all' else s.replace(o, n, need)
            write(p, s)
            HIT.append(f'{pid} ok' + (f' (候选 {i}/{len(variants)})' if len(variants) > 1 else ''))
            return
    if optional:
        HIT.append(f'{pid} 上游结构已变, 跳过 (由其他补丁负责)')
        return
    MISS.append(f'{pid} {p} 全部候选失配')

# ---------------------------------------------------------------- 文件常量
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
rep(AUE_D, [
    ("export type DesktopAutoUpdateTarget = 'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64'",
     "export type DesktopAutoUpdateTarget = 'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64' | 'linux-loong64'  // loong64-adaption3[target-type]"),
    ("export type DesktopAutoUpdateTarget = 'mac-arm64' | 'mac-x64' | 'win-x64' | 'win-arm64' | 'linux-x64'",
     "export type DesktopAutoUpdateTarget = 'mac-arm64' | 'mac-x64' | 'win-x64' | 'win-arm64' | 'linux-x64' | 'linux-loong64'  // loong64-adaption3[target-type]"),
], 'target-type')

# 2) UPDATE_TARGETS 校验放行所有 linux-*
rep(AUE_M, [
    ("if (target !== 'linux-x64' && !UPDATE_TARGETS.has(target)) {",
     "if (!target.startsWith('linux-') && !UPDATE_TARGETS.has(target)) {  // loong64-adaption3[linux-targets]"),
    ("  if (!UPDATE_TARGETS.has(target)) {\n    throw new Error(`desktop auto-update: unsupported target ${target}`)",
     "  if (!target.startsWith('linux-') && !UPDATE_TARGETS.has(target)) {  // loong64-adaption3[linux-targets]\n    throw new Error(`desktop auto-update: unsupported target ${target}`)"),
], 'linux-targets', count='all')

# 2b) UPDATE_TARGETS 集合直接登记 loong64 (0.4 起部分函数仍走 has() 校验)
s = read(AUE_M)
m = re.search(r"const UPDATE_TARGETS = new Set\(\[[^\]]*\]\)(?:[^\n]*)", s)
if m is None:
    MISS.append('update-set 未找到 UPDATE_TARGETS 定义')
elif 'linux-loong64' in m.group(0):
    HIT.append('update-set 已适配')
else:
    s = s[:m.start()] + m.group(0).replace('])', ", 'linux-loong64'])  // loong64-adaption3[update-set]") + s[m.end():]
    write(AUE_M, s)
    HIT.append('update-set ok')

# 2c) 官网安装包 contentType 表补 linux-loong64 (0.4 新增的表结构; 0.3 系无该表, 跳过)
WI = 'apps/desktop-publisher/src/desktop-website-installer.ts'
if not os.path.exists(os.path.join(repo, WI)):
    HIT.append('wi-content-type 无该文件, 跳过')
else:
    s = read(WI)
    anchor = "    'linux-x64': 'application/octet-stream',\n"
    if 'linux-loong64' in s:
        HIT.append('wi-content-type 已适配')
    elif anchor in s:
        write(WI, s.replace(anchor, anchor + "    'linux-loong64': 'application/octet-stream',  // loong64-adaption3[wi-content-type]\n", 1))
        HIT.append('wi-content-type ok')
    else:
        # 0.3 系该文件用 windows?exe:dmg 二分支, 没有按 target 的 contentType 表; 且 0.3 不收 linux 上传
        HIT.append('wi-content-type 上游 0.3 结构不同(无 contentType 表), 跳过')

# 3) 该文件里的 JSDoc 目标联合类型统一补 loong64 (就地替换, 幂等由"旧串不存在"保证)
old_s = read(AUE_M)
s = old_s
for o, n in [
    ("'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64'",
     "'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64' | 'linux-loong64'"),
    ("'mac-arm64' | 'mac-x64' | 'win-x64' | 'win-arm64' | 'linux-x64'",
     "'mac-arm64' | 'mac-x64' | 'win-x64' | 'win-arm64' | 'linux-x64' | 'linux-loong64'"),
]:
    if o in s:
        s = s.replace(o, n)
if s != old_s:
    write(AUE_M, s)
    HIT.append('jsdoc ok')
else:
    HIT.append('jsdoc 已适配/无需改动')

# 4) DesktopBuildTarget += linux-loong64
rep(BP_D,
    "export type DesktopBuildTarget = DesktopAutoUpdateTarget | 'linux-x64'",
    "export type DesktopBuildTarget = DesktopAutoUpdateTarget | 'linux-x64' | 'linux-loong64'  // loong64-adaption3[build-target]",
    'build-target')

# 5) desktopTargetPlatform 条件类型支持 loong64
rep(BP_D, [
    ("  readonly platform: T extends 'linux-x64' ? 'linux' : T extends 'win-x64' ? 'win32' : 'darwin'",
     "  readonly platform: T extends 'linux-x64' | 'linux-loong64' ? 'linux' : T extends 'win-x64' ? 'win32' : 'darwin'  // loong64-adaption3[platform-type]"),
    ("  readonly platform: T extends 'linux-x64' ? 'linux' : T extends 'win-x64' | 'win-arm64' ? 'win32' : 'darwin'",
     "  readonly platform: T extends 'linux-x64' | 'linux-loong64' ? 'linux' : T extends 'win-x64' | 'win-arm64' ? 'win32' : 'darwin'  // loong64-adaption3[platform-type]"),
], 'platform-type')

rep(BP_D,
    "  readonly arch: T extends 'mac-arm64' ? 'arm64' : 'x64'",
    "  readonly arch: T extends 'mac-arm64' ? 'arm64' : T extends 'linux-loong64' ? 'loong64' : 'x64'  // loong64-adaption3[arch-type]",
    'arch-type', optional=("${string}-${infer Arch}" in read(BP_D)))

# 6) SUPPORTED_TARGETS (0.4 起改为 TARGETS 常量表, 由 apply-adaption.sh P3b 负责)
rep(BP_M,
    "const SUPPORTED_TARGETS = new Set(['mac-arm64', 'mac-x64', 'win-x64', 'linux-x64'])",
    "const SUPPORTED_TARGETS = new Set(['mac-arm64', 'mac-x64', 'win-x64', 'linux-x64', 'linux-loong64'])  // loong64-adaption3[supported]",
    'supported', optional=('const TARGETS = /** @type {const} */' in read(BP_M)))

# 7) JSDoc 联合类型 + 返回 arch
old_s = read(BP_M)
s = old_s
for o, n in [
    ("'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64'",
     "'mac-arm64' | 'mac-x64' | 'win-x64' | 'linux-x64' | 'linux-loong64'"),
    ("'mac-arm64' | 'mac-x64' | 'win-x64' | 'win-arm64' | 'linux-x64'",
     "'mac-arm64' | 'mac-x64' | 'win-x64' | 'win-arm64' | 'linux-x64' | 'linux-loong64'"),
]:
    if o in s:
        s = s.replace(o, n)
if s != old_s:
    write(BP_M, s)
    HIT.append('jsdoc2 ok')
else:
    HIT.append('jsdoc2 已适配/无需改动')
rep(BP_M,
    " * @returns {{ platform: 'darwin' | 'win32' | 'linux', arch: 'arm64' | 'x64' }} Platform and architecture of the prepared payload.",
    " * @returns {{ platform: 'darwin' | 'win32' | 'linux', arch: 'arm64' | 'x64' | 'loong64' }} Platform and architecture of the prepared payload.  // loong64-adaption3[jsdoc3]",
    'jsdoc3', optional=True)

# 8) 目标映射表 (0.4 起为单行 2 空格缩进; 若已由 P3b 写入则直接跳过)
if 'linux-loong64' in read(BP_M):
    HIT.append('map 已由 P3b 提供')
else:
    rep(BP_M, [
        ("    'linux-x64': { platform: 'linux', arch: 'x64' },",
         "    'linux-x64': { platform: 'linux', arch: 'x64' },\n    'linux-loong64': { platform: 'linux', arch: 'loong64' },  // loong64-adaption3[map]"),
        ("  'linux-x64': { platform: 'linux', arch: 'x64' },",
         "  'linux-x64': { platform: 'linux', arch: 'x64' },\n  'linux-loong64': { platform: 'linux', arch: 'loong64' },  // loong64-adaption3[map]"),
    ], 'map')

# 9) unpackedDesktopPaths 走 linux 分支 (0.4 起改查表, 由 P3c 负责)
rep(BP_M,
    "  if (target === 'win-x64' || target === 'linux-x64') {",
    "  if (target === 'win-x64' || target.startsWith('linux-')) {  // loong64-adaption3[unpacked]",
    'unpacked', optional=('const directories = {' in read(BP_M)))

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

# 11b) 构建主机校验: loong64 主机允许打 linux-loong64
rep(PT, [
    ("  if (target.platform === 'linux' && (hostPlatform !== 'linux' || hostArch !== 'x64')) {\n    throw new Error('desktop package: linux-x64 requires a Linux x64 build host')",
     "  if (target.platform === 'linux' && (hostPlatform !== 'linux'\n    || (hostArch !== 'x64' && !(hostArch === 'loong64' && name === 'linux-loong64')))) {  // loong64-adaption3[linux-host]\n    throw new Error('desktop package: linux-x64 requires a Linux x64 build host')"),
], 'linux-host')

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

# 16) desktop-upload-plan TARGETS 补 loong64 (0.4 起该文件被合并, 缺失时跳过)
if not os.path.exists(os.path.join(repo, UPL)):
    HIT.append('upload-targets 上游已无该文件, 跳过')
elif "linux-loong64" not in read(UPL):
    anchor = "  'linux-x64': { platform: 'linux', arch: 'x64' },\n"
    if anchor in read(UPL):
        s = read(UPL)
        s = s.replace(anchor, anchor + "  'linux-loong64': { platform: 'linux', arch: 'loong64' },  // loong64-adaption3[upload-targets]\n", 1)
        write(UPL, s)
        HIT.append('upload-targets ok')
    else:
        HIT.append('upload-targets 上游结构已变, 跳过')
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
rep(PM, [
    ("    dependencies: desktopCorePackageOverrides(packageSet),\n    dsh: { profile: { bundles: [...DESKTOP_BUNDLES] } },",
     """    dependencies: {
      ...desktopCorePackageOverrides(packageSet),
      // loong64-adaption3[ripgrep-dep]: linux-loong64 目标注入 ripgrep shim
      ...(process.env.DSH_DESKTOP_TARGET_PLATFORM === 'linux' && process.env.DSH_DESKTOP_TARGET_ARCH === 'loong64'
        ? { '@vscode/ripgrep-linux-loong64': `file:${RIPGREP_LOONG64_SHIM}` }
        : {}),
    },
    dsh: { profile: { bundles: [...DESKTOP_BUNDLES] } },"""),
], 'ripgrep-dep')

print()
for h in HIT: print('  [ok]', h)
for m in MISS: print('  [失配]', m)
print()
if CHECK_ONLY:
    print(f'==> 预检结果: {len(HIT)} 项可命中, {len(MISS)} 项失配')
else:
    print(f'==> 增量适配完成: {len(HIT)} 项成功, {len(MISS)} 项失配')
sys.exit(1 if MISS else 0)
PY_EOF
