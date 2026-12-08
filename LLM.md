# LLM.md — Weaver 框架智能体开发规范

面向 AI 编码智能体的 Weaver 框架使用规范。目标：让智能体在不读源码的情况下写出正确、可编译、符合惯例的 Weaver 应用。

- 框架版本基准：**v0.1.13**（Go 1.27，可用泛型方法 / `reflect.TypeFor` 等新语言特性）
- 组件库版本基准：`github.com/jun3372/weaver/components/*` v0.1.13（组件库按 module 独立发版，与框架版本对齐发布）

---

## 0. 强制开发流程（写代码前必读）

本规范是**约束**而非建议。用 Weaver 开发时，以下铁律必须逐条遵守；违反任何一条都视为实现错误，即使代码能编译运行。**不要凭通用 Go 习惯自由发挥**——Weaver 应用的正确形态只有一种：组件 + 注入 + 框架托管。

### 0.1 铁律

1. **一切业务功能必须组件化**：每个业务单元都是"接口 + 实现结构体 + `weaver.Implements[T]`"。`main` 包只允许放 app 组件与 `main()` 入口；禁止把业务逻辑写进 `main()`、普通包级函数或全局变量。
2. **组件协作一律 `weaver.Ref[T]` 注入**：禁止 `new` 其他组件、禁止全局单例、禁止在 `init()` 中手工装配依赖。
3. **网络服务一律 `weaver.Listener[H]`**：禁止 `http.ListenAndServe`、禁止裸 `net.Listen` 自行 Serve；监听、连接管理与优雅关闭由框架托管。
4. **配置一律 `weaver.WithConfig[T]` + `conf:` tag**：禁止在组件中用 `os.Getenv` 或全局变量传递业务配置。
5. **日志一律 `Logger(ctx)`**：基于 `slog`，自动携带 trace/span ID；禁止引入第三方日志库。
6. **新增组件或接口变更后必须重新 `weaver generate`**：绝不手改 `weaver_gen.go`。
7. **中间件一律优先官方组件**：涉及数据库/缓存/MQ/搜索/注册中心/对象存储/定时任务时，先查第 6 节组件表并 `Ref` 复用；禁止绕过组件库直接引入第三方客户端自行封装。

### 0.2 标准开发步骤

按顺序执行，不要跳步：

1. 把需求拆分为若干组件，确定每个组件的接口与职责；
2. **先查第 6 节官方组件表**：需求涉及的中间件能力命中表项的，直接 `Ref` 复用，不自研；
3. 定义组件接口与实现结构体，声明 `Ref` / `WithConfig` / `Listener` 字段；
4. 实现业务方法与生命周期钩子（`Init` / `Start` / `Shutdown` 均可选）；
5. 执行 `weaver generate <包路径>`；
6. `go build ./... && go vet ./... && go test ./...` 全过后交付。

### 0.3 反模式对照

以下 ❌ 写法是 Agent 最常见的自由发挥错误，✅ 为唯一正确形态。

**❌ 业务逻辑写在 main 里，手工 new 实现：**

```go
func main() {
    repo := &userRepo{}                      // 绕过 DI
    name, _ := repo.Find(ctx, 42)
    fmt.Println(name)
}
```

**✅ Main 组件 + Ref 注入：**

```go
type app struct {
    weaver.Implements[weaver.Main]
    users weaver.Ref[UserRepo]
}

func main() {
    weaver.Run(context.Background(), func(ctx context.Context, a *app) error {
        name, err := a.users.Get().Find(ctx, 42)
        a.Logger(ctx).Info("查询完成", "name", name, "err", err)
        return err
    })
}
```

**❌ 裸写 HTTP 服务：**

```go
http.HandleFunc("/ping", ping)
http.ListenAndServe(":8080", nil) // 无优雅关闭、无超时防护
```

**✅ Listener 托管：**

```go
type gateway struct {
    weaver.Implements[weaver.Main]
    api weaver.Listener[http.Handler] `conf:"http"`
}

func (g *gateway) Init(ctx context.Context) error {
    g.api.Mux().HandleFunc("/ping", ping)
    return nil
}
```

**❌ 自行引入第三方客户端连数据库：**

```go
import "gorm.io/gorm"

gdb, _ := gorm.Open(mysql.Open(dsn), &gorm.Config{}) // 绕过官方 db 组件
```

**✅ 复用官方组件（配置段 `db:` 控制连接与开关）：**

```go
import _ "github.com/jun3372/weaver/components/db" // 匿名导入注册组件

type userRepo struct {
    weaver.Implements[UserRepo]
    weaver.Ref[db.T]
}

func (u *userRepo) Find(ctx context.Context, id int64) (string, error) {
    gdb, err := u.Get().DB(ctx) // 未启用返回 ErrNotEnabled，可 errors.Is 降级
    ...
}
```

**❌ 同一业务域的实体、服务、仓储、handler 全堆在一个文件（Agent 高频错误）：**

```
internal/user/
└── user.go        # 800 行:实体+值对象+端口+用例+仓储+handler 全在里面
```

**✅ 一个文件一个职责，按职责命名（完整约束见[项目结构与业务分层](/guide/project-layout)）：**

```
internal/user/
├── user.go            # 实体
├── repository.go      # 端口
├── user_service.go    # 用例
├── user_repository.go # 仓储实现
└── user_test.go
```

## 1. Weaver 是什么

Weaver 是基于组件（component）的轻量级 Go 应用框架，核心能力：

1. **基于接口的组件 + 依赖注入**（`weaver.Ref[T]`）
2. **配置注入与热更新**（`weaver.WithConfig[T]` + `conf:` tag，基于 Viper）
3. **服务托管**（`weaver.Listener[H]`，HTTP / TCP / UDP 自动 Serve 与优雅关闭）
4. **生命周期钩子**（`Init` / `Start` / `Shutdown`）
5. **结构化日志**（`log/slog`，`Logger(ctx)` 自动附加 trace/span ID）
6. **OpenTelemetry trace 上下文透传**
7. **代码生成 CLI**（`weaver generate`）

## 2. 最小可运行应用

```go
package main

import (
	"context"

	"github.com/jun3372/weaver"
)

type app struct {
	weaver.Implements[weaver.Main]
}

func main() {
	if err := weaver.RunComponent(context.Background(), (*app)(nil)); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
```

**必须运行代码生成**（组件接口变更后同样必须）。先把 CLI 安装到本地，再用本地 `weaver` 执行：

```bash
go install github.com/jun3372/weaver/cmd/weaver@latest
weaver generate <包路径>
```

**不要用 `go run github.com/jun3372/weaver/cmd/weaver` 临时执行**：组件接口变更后统一走"先安装、后生成"的流程，避免组件 module 的 go.sum 被生成器依赖污染，也保证生成器版本与已发布版本一致。

生成结果写入该包的 `weaver_gen.go`（含 `//go:build !ignoreWeaverGen`）。没有它，运行时找不到组件注册信息，直接报错。**绝不手改 `weaver_gen.go`**。

## 3. 组件

### 3.1 定义与注入

组件 = 接口 + 实现结构体。实现结构体嵌入 `weaver.Implements[接口T]`，依赖其他组件用 `weaver.Ref[T]` 字段：

```go
type UserRepo interface {
	Find(ctx context.Context, id int64) (string, error)
}

type userRepo struct {
	weaver.Implements[UserRepo]
	weaver.Ref[db.T]    // 依赖官方 db 组件（接口类型 T 定义在组件包里）
	cache weaver.Ref[redis.T]
}

func (u *userRepo) Find(ctx context.Context, id int64) (string, error) {
	_ = u.Get() // 取被注入的实例（Get() 随字段提升）；具名字段用 u.cache.Get()
	...
}
```

要点：

- `Ref` 字段可以匿名（`u.Get()` 取值）或具名（`u.cache.Get()` 取值），`Get()` 方法随字段提升。
- `weaver.Main` 是特殊组件类型（`type Main any`），每个应用最多一个，作为进程入口。
- 组件间跨包引用即跨包 import 接口包，DI 由框架反射完成，无需手工构造。

### 3.2 生命周期钩子（全部可选）

| 钩子 | 签名 | 语义 |
|---|---|---|
| `Init` | `Init(ctx context.Context) error` | 同步初始化（建连、校验配置），任一失败则启动中止 |
| `Start` | `Start(ctx context.Context) error` | **异步**启动长驻逻辑；返回错误或 panic 都会中止进程,并作为 `Run` 的返回值上报(首个错误胜出) |
| `Shutdown` | `Shutdown(ctx context.Context) error` | 收到 SIGINT/SIGQUIT/SIGTERM 或 `Exit()` 后调用，做优雅清理 |

`Start` 中应监听 `ctx.Done()` 以响应优雅关闭;Start/serve 的失败会可靠上报为 `Run` 返回值,不再依赖 app 主动监听 ctx 才能暴露。组件可调用 `Exit()`（由 `Implements` 提供）主动触发优雅退出。

### 3.3 日志

```go
func (u *userRepo) Find(ctx context.Context, id int64) (string, error) {
	u.Logger(ctx).Info("查询用户", "id", id) // 自动携带 trace/span ID
	...
}
```

只用 `slog`；不要引入第三方日志库。日志键值对用 `msg, "key", value` 形式。

## 4. 配置

### 4.1 组件配置注入

```go
type option struct {
	AppName string `default:"demo"` // default tag 提供缺省值
	Port    int    `default:"8080"`
}

type app struct {
	weaver.Implements[weaver.Main]
	weaver.WithConfig[option] `conf:"app"` // conf: 指定配置段名
}
```

- tag 等价写法：`conf:` / `weaver:` / `config:`。
- 读取：`app.Config()` 返回配置**副本**，热更新期间并发安全。
- `default` tag 支持 string / bool / 整数 / float / `time.Duration` / 嵌套 struct；**不支持** slice / map / chan / func。

### 4.2 配置文件与优先级

**`-conf` 可省略**：未指定时自动在工作目录与可执行文件目录发现 `weaver.*` / `config.*`（yaml/yml/toml/json）；全部未命中也能正常启动（组件配置不注入，仅提示日志）。`-conf` 显式指定的文件**允许不存在或为空**（含空 JSON）：记 Info 日志按空配置启动，配置由 default tag 与环境变量提供；文件后续创建/写入时经 WatchConfig（监听所在目录）热更新生效。非空但非法的内容仍会报错拒绝启动。

**优先级：环境变量 > 配置文件 > default tag。**

环境变量命名：`{PREFIX}_{配置段}_{字段路径}`，默认前缀 `WEAVER`（`SERVICE_ENV_PREFIX` 可改）。例：`app.port` → `WEAVER_APP_PORT`；系统配置 `weaver.logger.level` → `WEAVER_LOGGER_LEVEL`（剥掉 weaver 顶层）。

### 4.3 服务组件配置（Listener）

`Listener[H]` 字段加 `conf:` tag 指定配置段，框架读取对应的 `HTTPOption` / `TCPOption` / `UDPOption`：

```yaml
http:
  Addr: ":8080"
  Prefix: "/api/v1"       # handler 挂载到 /api/v1/ 下
  ShutdownTimeout: 5s
  ReadTimeout: 30s
```

**v0.1.8 起语义变更**：Option 字段零值或负值均表示**关闭**该能力；要框架默认值就别写字段（由 `default` tag 填充）。

## 5. 服务组件（Listener）

服务组件 = 组件内嵌 `weaver.Listener[H]`，框架自动监听、Serve、优雅关闭，**无需自己写 Start**。

```go
type gateway struct {
	weaver.Implements[weaver.Main]
	api weaver.Listener[http.Handler] `conf:"http"`
}

func (g *gateway) Init(ctx context.Context) error {
	// HTTP handler 三种来源（优先级从高到低）：
	g.api.Handler(ginEngine) // 1. 外部框架引擎（gin/echo 等任意 http.Handler）
	g.api.Mux().HandleFunc("/ping", ping) // 2. 惰性创建的标准库 ServeMux
	return nil               // 3. 组件自身实现 ServeHTTP
}
```

- `H` 可为 `http.Handler` / `weaver.TCPHandler`（`ServeTCP(ctx, net.Conn)`）/ `weaver.UDPPacketHandler`（`ServeUDP(ctx, UDPPacket) ([]byte, error)`）或聚合接口 `weaver.Handler`（自动探测实现了的协议）。
- 组件实现多个协议 handler 时，为每个协议声明**具名** Listener 并以具体接口作 `H`。
- **同一组件同一协议只能声明一个 Listener**。
- TCP 连接管理：`Sessions()` / `Send(id, data)` / `CloseConn(id)`；UDP：`Peers()` / `SendTo(addr, data)`。可选实现 `TCPOnConnect` / `TCPOnDisconnect` 等事件回调。
- `Addr()` 返回实际监听地址（端口为 0 时可用于拿随机端口）。

## 6. 优先使用官方组件（强制）

**决策规则（必须执行）**：需求涉及数据库 / 缓存 / 消息队列 / 搜索 / 注册与配置中心 / 对象存储 / 定时任务时，**先查下表**。命中表项即：匿名导入组件包 + `weaver.Ref[x.T]` 注入 + 在配置文件中启用对应配置段。**禁止**直接引入 gorm、go-redis、sarama、minio-go 等第三方客户端自行封装——这些封装已经以组件形式存在，重复自研属于实现错误。仅当表中确实没有对应能力时才允许自研，且自研组件同样必须遵守第 0 节组件规范。

**需求关键词 → 组件速查**：

| 需求关键词 | 使用组件 |
|---|---|
| MySQL / PostgreSQL / SQLite / ClickHouse / SQL 数据库 / GORM | `db` |
| MongoDB | `mongodb` |
| Redis 缓存 | `redis` |
| Memcached | `memcached` |
| Elasticsearch | `elasticsearch` |
| Meilisearch / 轻量搜索 | `meilisearch` |
| Kafka | `kafka` |
| RabbitMQ / AMQP | `rabbitmq` |
| NATS | `nats` |
| NSQ | `nsq` |
| MQTT / IoT 消息 | `mqtt` |
| Consul | `consul` |
| Etcd / 分布式锁 / 服务发现 | `etcd` |
| Nacos | `nacos` |
| ZooKeeper | `zookeeper` |
| S3 / MinIO / 对象存储 / 文件上传 | `s3` |
| cron / 定时任务 / 周期调度 | `gocron` |

`github.com/jun3372/weaver/components/*` 共 17 个独立 Go module，均为纯 Go 实现（`CGO_ENABLED=0` 可交叉编译）：

| 类别 | 组件 |
|---|---|
| 数据库 | `db`（GORM）、`mongodb` |
| 缓存 | `redis`、`memcached` |
| 搜索 | `elasticsearch`、`meilisearch` |
| 消息队列 | `kafka`、`rabbitmq`、`nats`、`nsq`、`mqtt` |
| 注册/配置中心 | `consul`、`etcd`、`nacos`、`zookeeper` |
| 对象存储 | `s3`（minio-go） |
| 任务调度 | `gocron` |

统一使用模式：

```go
import _ "github.com/jun3372/weaver/components/db" // 匿名导入完成组件注册

type userRepo struct {
	weaver.Implements[UserRepo]
	weaver.Ref[db.T]
}
```

配套配置（**必须显式 `Enabled: true`**，否则注入调用返回 `ErrNotEnabled`）：

```yaml
db:
  Enabled: true
  DSN: "user:pass@tcp(127.0.0.1:3306)/app?parseTime=true"
```

约定：

- **Enabled 开关**：配置默认 `Enabled: false`，未启用时注入调用返回 `ErrNotEnabled`，未就绪返回 `ErrNotReady`，可直接 `errors.Is` 判断降级。不用某组件就不要导入它（不引入其客户端依赖）。
- **配置段**：各组件读取同名配置段（`db:`、`redis:`、`kafka:`…），环境变量如 `WEAVER_DB_ENABLED`。
- **生命周期**：`Init` 建连、`Shutdown` 关闭客户端，对未启用组件安全。
- 组件 module 依赖 `github.com/jun3372/weaver` 的**已发布版本**（当前 v0.1.13）；修改组件时注意其 go.mod 不能指向未发布的版本。CI 用临时 `go.work`（不入库）对组件库与框架本体做联合编译验证；`examples/ddd` 例外，其 `replace` 指向本地路径——因 `components/db` 尚无独立发布版本，replace 是其唯一可用策略。

## 7. 常用命令

```bash
go install github.com/jun3372/weaver/cmd/weaver@latest  # 先安装 CLI（generate/init/make 均用本地 weaver，勿用 go run）
go build ./...          # 构建
go vet ./...            # 静态检查
go test ./...           # 测试（检测并发问题用 go test -race）
weaver generate <包路径>  # 代码生成：组件接口变更后必须重新生成
weaver init [dir]       # 项目脚手架
weaver make <pkg> <接口名>  # 为组件接口生成实现结构体
weaver version          # 版本信息
```

- 依赖管理直接编辑 `go.mod` + `go mod tidy`。
- 无 Makefile / CI，验证全靠上述 Go 命令，提交前 build/vet/test 必须全过。

## 8. 项目工程规范

### 8.1 项目布局

与 `weaver init` 脚手架保持一致（新项目优先直接用 `weaver init` 生成）：

```
myapp/
├── go.mod / go.sum
├── cmd/
│   └── main.go               # 仅 Main 组件 + main() 入口，不写业务逻辑
├── internal/                 # 业务组件（internal 阻止被外部 module 导入）
│   └── <业务域>/             # 一个业务域一个包：接口 + 实现 + 配置 + 测试同包
│       ├── user.go
│       ├── user_test.go
│       └── weaver_gen.go     # 生成文件，绝不手改
├── etc/
│   └── weaver.yaml           # 配置文件，配置段与各 conf tag 一一对应
└── deploy/                   # 部署描述（docker-compose / k8s，可选）
```

- **代码生成粒度**：`weaver generate <包路径>` 递归处理，每个含组件的包生成自己的 `weaver_gen.go`；新增包后对该包执行生成。
- 小型项目可简化为根包 `main` + 每业务域一个子包（参考 `examples/hello`）。
- 大型项目需分层时参考 `examples/ddd`：`internal/{domain,application,infrastructure,interfaces}`，接口放领域层、实现放基础设施层，仍全部由 `Ref` 装配。分层时必须遵守依赖方向硬约束（详见[项目结构与业务分层](/guide/project-layout)）：
  - 依赖只许指向内层：`interfaces → application → domain`、`infrastructure → domain`；**domain 零框架、零基础设施依赖**（不 import weaver / gorm / redis，可脱离框架单测）。
  - 禁止反向与跨层依赖：domain 不得 import 其他三层；infrastructure 不得 import interfaces；任意两层间禁止循环依赖。
  - 跨层协作只通过接口 + `Ref` 装配，禁止跨层直接 `new` 具体实现。

### 8.2 命名与代码组织

- 组件接口**导出**（`UserRepo`），实现结构体**不导出**（`userRepo`），两者同包；外部只依赖接口。
- 配置结构体命名 `option` 或 `Config`，`conf:"<配置段>"` 与配置文件中的段名保持一致。
- 包名小写、按业务域划分；禁止 `util` / `common` / `base` 这类杂物包。
- **文件级拆分（agent 高频错误，强制）**：一个文件只承载一个职责——一个组件实现、一个实体、一组端口各归其文件；**禁止把同一业务域的实体、服务、仓储、handler 堆进单个文件**（如巨型 `service.go` / `app.go` / `main.go`）。文件按职责小写蛇形命名并与主类型同名（`user.go` / `repository.go` / `user_service.go` / `user_repository.go` / `dto.go` / `handler.go`）；单文件超过约 300 行或含 2 个以上互不相关的类型时必须拆分。正例见 `examples/ddd` 各层文件布局，完整约束见[项目结构与业务分层](/guide/project-layout)。
- 组件方法首参数 `ctx context.Context`，末返回值 `error`；日志、配置读取、官方组件调用都传递该 `ctx`。

### 8.3 依赖管理

- 直接编辑 `go.mod` 后 `go mod tidy`，不引入额外依赖工具。
- `github.com/jun3372/weaver` 与 `components/*` 组件库**版本对齐到同一发布版本**（当前 v0.1.13）。
- 第三方依赖只出现在真正需要它的组件包中；能用官方组件替代的客户端库不得出现在 `go.mod`。

### 8.4 配置工程

- `etc/weaver.yaml` 随仓库提交，作为开发环境基线；**密钥、DSN 等敏感值不入库**，用环境变量覆盖（如 `WEAVER_DB_DSN`）。
- 配置段命名与组件 `conf:` tag 对应；服务组件使用 `http:` / `tcp:` / `udp:` 段。
- 环境差异通过环境变量或独立配置文件（`-conf` 指定）表达，不在代码里写环境判断分支。

### 8.5 测试规范

- 测试文件与实现同包（`xxx_test.go`）；组件测试使用进程内测试辅助，不起真实进程：

```go
func TestUserRepo(t *testing.T) {
	app := weaver.Test(t,
		weaver.Override[Cache](fakeCache),                            // fake 替换依赖组件
		weaver.Conf("user", map[string]any{"Greeting": "hi"}),        // 注入配置段
	)
	repo := app.Get[UserRepo]() // 取组件，测试结束自动关闭
	...
}
```

- 并发相关改动（配置热更新、组件启动/关闭）必须 `go test -race`。
- 服务组件测试用 `Addr: "127.0.0.1:0"` 随机端口，经 `Addr()` 取实际地址。

### 8.6 提交规范

提交信息遵循 conventional commits：`feat:` / `fix:` / `refactor:` / `docs:` / `chore:`，一次提交只做一件事；提交前 `go build ./... && go vet ./... && go test ./...` 全过。

### 8.7 错误处理规范

- **哨兵错误集中定义在内层**：领域错误在 `domain` 包用 `errors.New` 一次定义（参考 `examples/ddd` 的 `domain/errors.go`），全链路用 `errors.Is` 判定；**交付层统一把哨兵错误映射为错误码 / HTTP 状态**，业务层与领域层不出现状态码。
- **错误上抛必须带上下文**：用 `errors.WithMessage(f)` 包装，保持错误链完整，不在中途吞掉或替换导致无法 `errors.Is` 判定。
- **禁止吞错**：不允许 `_ = err`、空 `if err != nil {}`；确实可忽略的错误必须注释说明理由。
- **禁止用 panic 表达业务错误**；panic 仅限不可恢复的装配期错误。错误库统一约定见第 9 节第 1 条。

### 8.8 并发与上下文规范

- **`ctx` 一路下传**：组件方法首参 `ctx` 必须传给下游调用（日志、存储、HTTP、官方组件）；禁止用 `context.Background()` / `context.TODO()` 顶替传入的 `ctx`（会丢失取消与 trace 信息）。
- **goroutine 必须挂生命周期**：组件内启动的 goroutine 必须能随 `ctx.Done()` / `Shutdown` 退出，禁止无主 goroutine 泄漏；长驻任务优先经 `Start` 钩子交给框架托管。
- **共享状态显式同步**：跨 goroutine 读写的字段用锁或原子操作保护；配置读取经 `Config()` 返回的副本（见第 9 节第 2 条）。
- 并发相关改动必须 `go test -race` 通过（见 8.5）。

### 8.9 注释与文档规范

- **导出符号必须有注释**，注释用中文、说明"为什么/契约"而非复述代码；组件接口的注释写明错误语义、幂等性与并发安全性。
- 注释与代码同步更新：改行为必须改注释，过期注释视为缺陷。
- **公共 API 或行为变更必须联动更新文档**：`README.md`、`docs/guide/`、本规范（LLM.md）三处同步；破坏性变更显式记录并标注版本。

## 9. 编码规范与常见坑

1. **错误处理**：统一用 `github.com/pkg/errors`（`errors.Errorf` / `errors.New`）并附上下文包装；`runtime/codegen` 注册表用标准库 + `%w`，遵循所在文件既有风格。
2. **配置字段是副本**：`Config()` 返回拷贝，长逻辑中应先取出再用，避免热更新导致半新半旧。
3. **不要绕过 DI**：不要在组件里 `new` 其他组件，一律 `Ref[T]`。
4. **组件接口约束**：接口变更后必须重新 `weaver generate`，否则运行时注册缺失。
5. **`-race` 测试**：并发相关改动（配置热更新、组件启动）必须跑 `go test -race`。
6. **端口 0 / 随机端口**：测试中用 `Addr()` 取实际地址。
7. **UDP/TCP Option 语义**：零值即关闭（v0.1.8+），需要默认值依赖 `default` tag 而非手写 0。
8. **测试位置**：根包 `widget_test.go` / `listener_test.go` 覆盖 panic 与热更新竞态；改 `examples/hello` 相关代码务必跑 `examples/hello/main_test.go`。

## 10. 目录结构与文档索引

```
weaver.go / listener.go / server.go / widget.go   框架核心（根包，public API）
cmd/weaver/                                        CLI（init / make / generate / version）
internal/{config,defaults,generate,reflection}     内部实现（外部不可导入）
runtime/{codegen,logger}                           可导出的运行时 API
components/                                        官方组件库（17 个独立 module）
examples/{hello,http,demo,template,protocol,ddd}       示例（必须保持可编译；ddd 为独立 module，验证须在其目录内执行）
docs/                                              VitePress 文档站源码
```

- 中文教程：`docs/guide/`（getting-started / concepts / config / listener / logger / lifecycle / generate / opentelemetry / components）
- 英文教程：`docs/en/guide/`
- 组件逐个用法：`components/<name>/README.md` 与 `docs/guide/components/*.md`
- 本仓库贡献规范：`AGENTS.md`

## 11. 交付前自检清单

提交代码前逐项核对，任何一项为"否"都必须先修正：

- [ ] 项目布局、命名、配置与测试组织符合第 8 节工程规范（入口只在 `cmd/`，业务组件在 `internal/<业务域>/`，敏感配置走环境变量）？
- [ ] 文件级拆分到位：一个文件一个职责，没有把同一业务域的实体/服务/仓储/handler 堆进单个文件，无超 300 行或含多个不相关类型的巨型文件（8.2）？
- [ ] 分层项目依赖方向正确：`interfaces → application → domain ← infrastructure`，domain 零框架依赖，无反向/跨层/循环依赖，跨层只经接口 + `Ref` 装配（8.1）？
- [ ] 所有业务逻辑都在组件中（接口 + 实现 + `Implements[T]`），`main` 包只有 app 组件与入口？
- [ ] 组件间依赖全部通过 `weaver.Ref[T]` 注入，没有 `new` 组件、全局单例或手工装配？
- [ ] 涉及数据库/缓存/MQ/搜索/注册中心/对象存储/定时任务的能力，已查第 6 节组件表并优先复用官方组件，而非自行引入第三方客户端？
- [ ] HTTP/TCP/UDP 服务全部由 `weaver.Listener[H]` 托管，没有 `http.ListenAndServe` 或裸 `net.Listen`？
- [ ] 配置全部经 `WithConfig[T]` + `conf:` tag 注入，官方组件配置段已显式 `Enabled: true`？
- [ ] 日志全部经 `Logger(ctx)` 输出？
- [ ] 错误处理符合 8.7：哨兵错误集中定义、上抛带上下文、`errors.Is` 可判定、交付层统一映射错误码，无吞错、无 panic 表达业务错误？
- [ ] 并发与上下文符合 8.8：`ctx` 一路下传未用 `context.Background()` 顶替，goroutine 均可随生命周期退出，共享状态有同步保护？
- [ ] 公共 API/行为变更已联动更新 README、`docs/guide/` 与 LLM.md（8.9）？
- [ ] 新增组件或接口变更后已执行 `weaver generate <包路径>`，且未手改 `weaver_gen.go`？
- [ ] `go build ./...`、`go vet ./...`、`go test ./...` 全部通过（并发相关改动加跑 `go test -race`）？
