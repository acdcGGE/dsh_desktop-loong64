# DSH 组合模型研究

## 结论

surface 由 profile 决定，不由固定入口决定。dsh-mygo 的 profile 组合 `@deepseek-ai/dsh-base` + `@deepseek-ai/dsh-web-app` + `@dsh-mygo/host`：DSH 提供 agent runtime 与 web 界面，自有 bundle 只负责启动入口。

## profile 组成

`$DSH_HOME/profiles/<name>`：

| 文件 | 作用 |
| --- | --- |
| `package.json` | 插件依赖 + `dsh.profile.bundles` 有序列表 |
| `cordis.patch.yml` | 用户 patch 层 |
| `node_modules/` | profile 级插件 |

组合顺序：bundle patch 列表（按 `dsh.profile.bundles` 顺序）→ 用户 `cordis.patch.yml` → 启动器 overlay（`--patch`）。每层都是 insert / override / disable 行，按行 id 覆盖，后写者胜。`runProfile()` 负责组合 patch、创建 Cordis app、提供 `profileContext`，返回 `ctx` 与 shutdown 控制器；`dsh` CLI 与桌面入口共用它。

## bundle 形态

普通 npm 包，manifest 声明 patch：

```json
{ "dsh": { "bundle": { "patch": "./cordis.patch.yml" } } }
```

`dsh-base` 只有 patch；`dsh-web-app` 还有 `lib/index.js` 提供 web 服务。`@dsh-mygo/host` 注册启动入口，拿到 profile 后起 web server，并把 `dsh web: <url>` 打到 stderr。

## 对 dsh-mygo 的含义

- 壳不加载任何界面代码，只等 Host 输出 URL。
- 插件覆盖全：磁盘上的 `@deepseek-ai` 客户端包基本都是 `platform: web`，web 表面能看到全部。
- 每个启动的 overlay 用 `--patch web.patch.yml` 注入，不改写用户 profile。
