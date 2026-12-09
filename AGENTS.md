# AGENTS.md

面向 AI 编码代理的项目指南。请先阅读本文件再动手改代码。

## 项目概述

`github.com/jun3372/weaver` 是一个基于组件（component）的轻量级 Go 应用框架（Go 1.27，见 go.mod；生成代码使用 `reflect.TypeFor`，规范以 1.27 语言特性为准，如泛型方法），文档与注释以中文为主。源自 `github.com/ServiceWeaver/weaver` 的重写/衍生版本，**不要假设 ServiceWeaver 的 API 在此可用**——部分文件（如 `runtime/codegen/listeners.go`、`runtime/codegen/graph.go`、`internal/files`）仍保留 Google LLC Apache-2.0 头部，属于遗留代码，扩展前先确认是否仍在使用。

核心能力：
- 基于接口的组件 + 依赖注入（`weaver.Ref[T]`）
- 配置注入（`weaver.WithConfig[T]` + `conf:` tag），基于 Viper 支持热更新
- 服务组件：`weaver.Listener[H]`（`H` 为 `http.Handler` / `weaver.TCPHandler` / `weaver.UDPPacketHandler` 或聚合接口 `weaver.Handler`）+ `conf:` tag，框架托管监听、连接管理与优雅关闭并自动 Serve，用户实现 handler 或经 `Handler()`/`Mux()` 注入；同一组件同一协议只能声明一个 Listener
- 生命周期钩子（`Init` / `Start` / `Shutdown`），Start 异步启动（失败会中止应用并作为 `Run` 的返回值上报）；Shutdown 按依赖反向拓扑排序（被依赖者最后关闭）。Shutdown 兼容两种签名：`Shutdown(context.Context) error` 与 `Shutdown() error`（无 context 版本，components/ 官方组件的写法），框架优先识别前者，二者不会在同一类型上共存
- 配置校验钩子：配置类型实现 `Validate() error` 后，注入与热更新前自动校验，失败保留旧值
- 进程内测试辅助 `weaver.Test(t, Override[I](fake), Conf(key, cfg))`，`Get[I]()` 取组件，测试结束自动关闭
- 基于 `log/slog` 的日志（`weaver.Implements[T]` 自带 `Logger(ctx)`，自动注入 trace/span ID）
- OpenTelemetry trace 上下文透传
- `weaver generate` 代码生成 CLI（cobra 实现）

## 常用命令

```bash
# 构建 / 静态检查 / 测试（提交前必须全部通过）
go build ./...
go vet ./...
go test ./...

# 代码生成：组件接口变更后必须重新生成（先安装本地 CLI，勿用 go run 临时执行）
go install github.com/jun3372/weaver/cmd/weaver@latest
weaver generate <包路径>

# 项目脚手架与组件实现生成
weaver init [dir]        # 初始化完整可运行项目
weaver make <pkg> <接口名>  # 为组件接口生成实现结构体
```

- 无 Makefile；GitHub Actions 中 `ci.yml` 负责 CI 质量门禁，`release.yml` 监听 `v*` Tag，复用 CI 后构建六平台 CLI、生成版本差异说明并发布 GitHub Release。
- 测试位置：`widget_test.go`（根包，覆盖组件 panic 与配置热更新竞态，须用 `go test -race` 才能暴露竞争）、`examples/hello/main_test.go`、`runtime/logger/logger_test.go`。改完 `examples/hello` 相关代码务必跑它，否则测试不会暴露问题。
- `weaver generate` 会写入 `weaver_gen.go`（含 `//go:build !ignoreWeaverGen`），生成失败时优先检查组件接口是否满足代码生成器要求。

## 目录结构

| 路径 | 职责 |
|---|---|
| `weaver.go` | 公共 API：`Main`、`Run[T,P]`、`Implements[T]`、`WithConfig[T]`、`Ref[T]`、`Exit` |
| `server.go` | `Listener[H]` 的内部服务端：HTTP / TCP / UDP 托管实现（非导出），配置注入、长驻 `serve` 并优雅关闭 |
| `widget.go` | DI 容器（unexported `widget`）：反射实例化组件、注入 Ref/Config/Logger/服务组件配置、并发启动、优雅关闭（startWG barrier + 依赖拓扑排序） |
| `test.go` | 进程内测试辅助 `weaver.Test` / `TestApp` / `Override` / `Conf` |
| `version/` | 版本信息，`-version` 标志或 `SERVICE_VERSION=true` 环境变量输出 |
| `cmd/weaver/` | cobra CLI：`init`（项目脚手架）、`make`（组件实现生成）、`generate`（注册代码生成）、`version`；根命令 `-version` |
| `internal/config` | 系统配置结构体，配置 tag 为 `["weaver", "config", "conf"]` |
| `internal/defaults` | `default` tag 解析与填充（`Apply`） |
| `internal/generate` | 代码生成引擎 |
| `internal/reflection` | `Type[T]`、`ComponentName[T]` 等反射工具 |
| `internal/files` | 原子文件写入（遗留代码） |
| `runtime/codegen` | 组件注册表：`Register` / `Registered` / `Find`，由生成的 `init()` 填充 |
| `runtime/logger` | slog 封装（`New(opts...)`），含 trace/span ID 常量 |
| `examples/hello` | 最小示例，含 `main_test.go`，配置文件 `weaver.yaml` / `weaver.toml` |
| `examples/demo` | wechat 组件示例，演示 `Config()` 与具名 `WithConfig` 字段两种注入方式 |
| `examples/http` | 单进程 HTTP/TCP/UDP 三服务示例，演示服务组件与配置热更新（`etc/weaver.yaml`） |
| `examples/ddd` | 标准 DDD 四层示例（User/Order + GORM SQLite），演示领域端口、同包仓储组件与统一 HTTP 信封。**独立 module**（replace 指回本地），构建/测试须在 `examples/ddd` 内执行，或经本地 `go.work` 联调 |
| `examples/template` | 在 `init()` 中手动注册代码生成结果（无 `weaver_gen.go`）的写法 |

依赖方向：根包 → `runtime/codegen` + `runtime/logger` + `internal/*`；生成的 `weaver_gen.go` → `runtime/codegen.Register`。

## 编码约定

- **错误处理**：统一用 `github.com/pkg/errors`（`errors.Errorf` / `errors.New`）并附带上下文包装；`runtime/codegen` 注册表用标准库 + `%w`，保持所在文件既有风格。
- **日志**：业务/组件代码用 `Logger(ctx)`；不要引入第三方日志库。示例与内部代码中存在中文日志消息，新增日志可沿用中文。
- **注释**：中英混用，新增注释建议中文，与 README 一致。
- **提交信息**：遵循 conventional commits（`feat:`、`fix:`、`refactor:`、`docs:`、`chore:`），参考 `git log` 既有风格。
- **配置 tag**：组件配置字段使用 `conf:` tag（等价于 `weaver:` / `config:`）。

## 配置系统

### 默认值（default tag）

结构体字段可通过 `default:"..."` tag 声明默认值，支持类型：string / bool / 各整数 / float32,64 / time.Duration / 嵌套 struct（递归）/ 指针 struct（非 nil 时递归）。slice / map / chan / func 不支持。

```go
type HTTPOption struct {
    Addr            string        // 无默认
    ShutdownTimeout time.Duration `default:"5s"`
    ReadTimeout     time.Duration `default:"30s"`
    MaxHeaderBytes  int           `default:"1048576"`
}
```

### 环境变量覆盖

环境变量可覆盖配置文件，命名规则：
- **组件配置**：`{prefix}_{topLevelKey}_{fieldPath}`，如默认前缀下 `http.readTimeout` → `WEAVER_HTTP_READTIMEOUT`
- **系统配置**：剥掉 "weaver" 顶层，如 `weaver.logger.level` → `WEAVER_LOGGER_LEVEL`
- **前缀本身**：通过 `SERVICE_ENV_PREFIX` 环境变量覆盖，默认 `WEAVER`。如 `SERVICE_ENV_PREFIX=MYAPP` 时，组件 env 变为 `MYAPP_HTTP_ADDR`

唯一解析路径：配置注入链（viper.UnmarshalKey 读文件 → `applyEnvVars` 反射读 env 覆盖 → `defaults.Apply` 填 default tag）。
框架不注册任何 viper env 绑定（无 `AutomaticEnv` / `BindEnv`），env 命名的映射关系由 `applyEnvVars` 单点维护。

### 优先级

**环境变量 > 配置文件 > default tag**。三者正交，缺省才回退下一层。

### HTTP 路由前缀

`HTTPOption.Prefix` 字段配置 HTTP 路由前缀：空或 "/" 表示根路径，否则规范化为 `/xxx/` 形式挂载 handler。

```yaml
http:
  Addr: ":8080"
  Prefix: "/api/v1"  # handler 挂载到 /api/v1/ 下
```

### 破坏性变更（v0.1.8）

`HTTPOption` / `TCPOption` / `UDPOption` 原语义："零值取框架硬编码默认，负值关闭"。
新语义："零值或负值均关闭，要默认就别写字段（由 `default` tag 填）"。

影响：
- 用户代码里显式写 `ReadTimeout: 0` 想取默认 30s 的，会变成关闭超时
- `ActiveTimeout: 0`（原"取默认 60s"）变成"关闭活跃清扫"
- `timeoutOr` / `maxHeaderBytesOr` 两个 helper 已删除

### 安全性修复（v0.1.14）

- **Shutdown 双签名兼容**：widget 此前只识别 `Shutdown(context.Context) error`，导致 components/ 全部官方组件（均为 `Shutdown() error`）的关闭逻辑静默失效、连接不释放。现两种签名均会被调用（ctx 版优先）。
- **组件初始化日志脱敏**：14 个 DSN 型组件的 Debug 日志不再整体打印配置结构体（会外泄 DSN 中的口令），改为打印 `redactDSN` 处理后的 DSN（隐去 userinfo，保留 scheme/host）。
- **UDP 对端表上限**：`UDPOption` 新增 `MaxPeers`（`default:"10000"`），超限按最久未活跃驱逐，防伪造源地址洪泛撑爆内存；`<=0` 不限。
- **TCP 连接默认值**：`TCPOption.MaxConns`（`default:"10000"`）与 `ConnIdleTimeout`（`default:"60s"`）新增默认值，防半开连接耗尽 fd；显式 `<=0` 仍表示不限。
- **HTTP Shutdown 兜底**：优雅关闭超时后强制 `server.Close()` 断开残留连接。
- **测试不启用配置监听**：`weaver.Test` 不再创建 viper fsnotify watcher（其 goroutine 无停止 API，反复装配会累积泄漏）；生产路径 `Run` 行为不变。

### 破坏性变更（v0.1.13）

`Listener[H]` 的 `Config() any` 更名为 `ServerConfig() any`，语义不变（返回 `HTTPOption` / `TCPOption` / `UDPOption` 快照）。
原因：原方法与 `WithConfig[T].Config()` 同名，两者同嵌入一个组件时 Go 方法提升产生歧义选择子，`comp.Config()` 无法编译。
更名后同嵌入时 `Config()` 归 `WithConfig`（业务配置）、`ServerConfig()` 归 `Listener`（服务端配置）。

影响：
- 仅内嵌 `Listener` 并调用 `Config()` 的用户需改名，编译期可发现
- 同时内嵌两者的用户此前根本无法调用 `Listener.Config()`（歧义），更名对其零破坏

## 代理注意事项（重要）

1. **绝不手改 `weaver_gen.go`**——它是生成文件，组件接口变更后重新运行 `weaver generate`。
2. **`internal/` 不可被外部导入**；外部使用方只能依赖根包与 `runtime/` 导出 API。
3. **`widget.go` 使用 `unsafe.Pointer` 向未导出字段注入依赖**——重构时保持注入路径不变，勿"顺手清理"。
4. `examples/` 下的所有示例必须保持可编译；`examples/hello/main_test.go` 依赖其中的 `run()` 函数。
5. 依赖管理通过 `go.mod` 直接编辑 + `go mod tidy`，无额外工具。
