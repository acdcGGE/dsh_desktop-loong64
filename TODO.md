# 待办

按版本记录尚未处理、需要在后续 rc 落地的事项。已完成的直接删掉。

## 下一个 rc 处理

### 1. 抬 `oxc-resolver` / `@oxc-resolver/binding-linux-loong64-gnu`（用户 2026-12-30 决定：下个版本抬）

现状：上游 `pnpm-lock.yaml` 钉 `oxc-resolver@11.20.0`，随之钉的是同版本绑定
`@oxc-resolver/binding-*@11.20.0`，其中 **没有 loong64 变体**（11.20.0 时代还没发这个平台）。
镜像 `registry.loongnix.cn:5873` 上 loong64 绑定只从 11.24.2 起才有（11.24.2 / 11.25.0 / 11.25.1）。

要点（动手前先确认，别只改绑定版本）：
- `oxc-resolver` 运行时按**自身版本号**去 require `@oxc-resolver/binding-<platform>`，
  所以绑定版本必须与主包版本严格一致。只把绑定抬到 11.24.x 而主包留在 11.20.0 会直接 require 失败。
  正确处理是把 `oxc-resolver` 本体一起抬到 >= 11.24.2（建议镜像上最新的 11.25.x）。
- 落地方式二选一：
  1. 在 `pnpm-workspace.yaml` 加 `overrides`（本配方已有该文件的剥离/补丁处理，注意不要和现有补丁冲突）；
  2. 在 `patches/` 里加一个改 `pnpm-lock.yaml` 的补丁，像现有 loong64 补充补丁那样按上游 tag 选择。
  优先 1：overrides 不依赖 lock 文本结构，上游改 lock 也不会整段失配。
- 抬之前先查 `oxc-resolver` 的 peer/依赖方（lock 里 `publint`、`tsdown`/`rolldown` 一类工具声明
  `oxc-resolver: '>=11.0.0'`）是否接受 11.25.x；`>=11.0.0` 这种范围是安全的。
- 验收：`pnpm install --frozen-lockfile` 后 `node -e "require('oxc-resolver')"` 能起；
  再跑一次 `pnpm run build:lib` + `build:desktop` 全链；最后确认 `install-loong64-bindings.py`
  的缺失清单少一项（从 6 项降到 5 项）。

### 2. Electron 44.x（跟踪，不阻塞）

本配方用 `darkyzhou/electron-loong64` 的 v43.7.7；上游 `apps/desktop/package.json` 声明 `^44.11.5`。
上游仓库出 44.x 的 loong64 发行版后，更新 `DSH_DESKTOP_ELECTRON_DIST` 指向并重打包即可，
不需要改补丁链。

## 暂不处理

- 其余 5 项缺 loong64 构建的受管依赖（`@trycua/cua-driver`、`@anthropic-ai/claude-agent-sdk`、
  `jscpd`、`@reflink/reflink`、`@ubjs/node`）：镜像上连非 loong64 版本的对应包都缺，属上游可选能力，
  不影响启动与主流程，保持现状。
