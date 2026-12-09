# Profile 与 Bundle

profile 是 `$DSH_HOME/profiles/<name>` 下的目录，决定 DSH 加载哪些 bundle；默认名 `mygo`（`-profile` 可改）。

```text
profiles/mygo/
├─ package.json            # dsh.profile.bundles: base + web-app + mygo host
├─ cordis.patch.yml        # 用户 patch（默认空）
└─ node_modules/@dsh-mygo/host
```

| bundle | 来源 | 作用 |
| --- | --- | --- |
| `@deepseek-ai/dsh-base` | runtime | agent runtime 基础能力 |
| `@deepseek-ai/dsh-web-app` | runtime | Host 的 web 界面（壳加载的就是它） |
| `@dsh-mygo/host` | 应用自带（`host/`） | 启动入口：拿 profile、起 web server、输出 `dsh web: <url>` |

壳不参与界面：HTML/JS 由 `dsh-web-app` 提供。

## 播种与升级

`host.EnsureProfile(dshHome, bundleDir, profile)` 在启动 Host 前执行：

- profile 不存在：在 staging 目录建 `package.json`（bundles = base + web-app + mygo host）、空 patch，复制 Host bundle，原子改名到位。
- 已存在：只同步应用自有的 `@dsh-mygo/host` 副本（按内容指纹，不是版本号）；内容不同先备份成 `.host-backup-*` 再替换，失败回滚。用户 manifest、patch、设置、凭据、session log 不动。
- 失败：不启动 Host，错误经 `startup.Prepare` 返回，壳显示失败页。

`host.EnsureWebBundle(profileDir)` 保证 `dsh.profile.bundles` 里有 `@deepseek-ai/dsh-web-app`，缺则补一次，不覆盖用户字段。

## 兼容性

Host bundle 与 runtime 的 `dsh` 版本需对齐（`engines.dsh`）；应用与 bundle 用 `appMin <= app < appMaxExclusive` + `protocolVersion` 精确匹配；不一致时拒绝启动并说明原因，不改写用户 profile。

## 失败模式与测试

profile 缺失→用自带 bundle 播种（失败不启动）；web bundle 缺失→`EnsureWebBundle` 补上（补不上失败页）；bundle 内容不同→备份替换、失败回滚；版本不兼容→拒绝启动并提示换 runtime。

`host/profile_test.go`：播种、不覆盖已有 profile、bundle 升级与回滚、`EnsureWebBundle` 幂等。相关：[DSH 组合研究](../research/dsh-composition.md)、[宿主监督](host-supervisor.md)、[运行时管理](runtime-manager.md)。
