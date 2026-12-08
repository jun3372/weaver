# 项目结构与业务分层

本页把 Go 官方与社区推荐的开发规范转写为 weaver 项目可直接执行的约束。小型项目只需遵守[包组织](#包组织-go-官方规范)与[文件级组织](#文件级组织-同包拆分)；业务变复杂后再按[规模分级](#规模分级模型)引入分层。

## 包组织（Go 官方规范）

依据 [Organizing a Go module](https://go.dev/doc/modules/layout) 与 [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments)：

- **包按业务域划分**，一个业务域一个包（`user`、`order`、`payment`）；包名小写、简短、见名知义。
- **禁止"杂物包"**：`util` / `common` / `base` / `misc` / `helper` 这类按"技术属性"而不是业务语义划分的包，会让依赖关系迅速腐化。通用能力应归属到使用它的业务域，或沉淀为独立的职责明确的包。
- **业务代码放 `internal/`**：Go 编译器强制 `internal/` 下的包不能被外部 module 导入，从机制上防止业务实现被意外依赖。
- **`cmd/`（或根包 `main`）只放入口**：`main` 包只做组件声明与 `weaver.Run` / `weaver.RunComponent` 调用，不写任何业务逻辑。

## 规模分级模型

按项目规模选择结构，与仓库示例一一对应：

| 规模 | 结构 | 参考 |
|---|---|---|
| 小型 | 根包 `main` + 每业务域一个子包 | `examples/hello` |
| 中型 | `cmd/` + `internal/<业务域>/`，接口、实现、配置、测试同包 | `weaver init` 脚手架 |
| 大型 | DDD 四层：`internal/{domain,application,infrastructure,interfaces}` | `examples/ddd` |

不要一开始就套四层结构：单一业务域、个位数用例的项目，中型结构已经足够；当出现多个业务域、领域规则与持久化/交付细节开始互相纠缠时，再演进为四层。

## 分层依赖方向

大型项目采用 DDD 四层时，遵守 Clean Architecture 的依赖规则——**依赖只许指向内层**：

```
interfaces ──▶ application ──▶ domain ◀── infrastructure
```

| 层 | 目录 | 职责 | 允许依赖 |
|---|---|---|---|
| 领域层 | `internal/domain` | 实体、值对象、领域规则、仓储端口 | 仅标准库（纯 Go） |
| 应用层 | `internal/application` | 用例编排，通过 `weaver.Ref` 依赖领域端口 | domain |
| 基础设施层 | `internal/infrastructure/...` | 仓储实现、外部客户端、持久化模型与映射 | domain |
| 交付层 | `internal/interfaces/...` | Listener、路由、DTO、错误码/信封映射 | application、domain |

硬约束：

- **domain 零框架、零基础设施依赖**：不 import weaver、gorm、redis 等任何框架与客户端，可脱离框架直接单测。
- **禁止反向与跨层依赖**：domain 不得 import 其他三层；infrastructure 不得 import interfaces；任何两层之间不得形成循环依赖。
- **跨层协作只通过接口 + `weaver.Ref` 装配**，禁止跨层直接 `new` 具体实现（如 application 里 `persistence.NewUserRepository()`）。

## 文件级组织（同包拆分）

Agent 辅助开发的高频错误是**把同一板块的业务代码全部写进同一个文件**。这违反 Go 社区"一个文件聚焦一个职责"的惯例，必须拆分：

- **一个文件只承载一个职责**：一个组件实现一个文件、一个实体一个文件、一组端口一个文件。禁止把同一业务域的实体、服务、仓储、handler 堆进单个 `service.go` / `app.go` / `main.go`。
- **文件按职责命名**，小写蛇形，与文件内主类型同名。`examples/ddd` 的文件布局即范例：

```
internal/domain/                  internal/infrastructure/persistence/
├── user.go        # 实体        ├── model.go              # 持久化模型
├── order.go       # 实体        ├── mapper.go             # 领域↔持久化映射
├── email.go       # 值对象      ├── user_repository.go    # 仓储组件实现
├── money.go       # 值对象      └── order_repository.go
├── repository.go  # 仓储端口    internal/interfaces/http/
├── errors.go      # 领域错误    ├── component.go          # Listener 组件
└── domain_test.go              ├── dto.go                # 请求/响应 DTO
internal/application/           ├── handler.go            # 路由与公共处理
├── user_service.go             ├── user_handler.go
├── order_service.go            ├── order_handler.go
└── application_test.go         └── handler_test.go
```

- **量化红线（建议值）**：单文件超过约 300 行，或含 2 个以上互不相关的类型/组件时应当拆分；拆分优先按"职责与变化原因"，而不是机械地按行数切。
- 测试文件与实现同包同名：`xxx_test.go`。
- `weaver_gen.go` 由 `weaver generate` 独立产出，绝不手改，也不与手写代码混放。

## 接口放置约定

社区惯例"接口由消费方定义、accept interfaces / return structs"与 weaver 生成器"`weaver.Implements[T]` 与 `T` 必须同包"的约束需要合并考虑，推荐 `examples/ddd` 的写法：

- **领域层定义纯端口**（不依赖 weaver 的接口），如 `domain.UserRepository`；
- **基础设施层声明同包组件接口并内嵌端口**：

```go
// internal/infrastructure/persistence/user_repository.go
type UserRepository interface {
    domain.UserRepository
}
```

应用层为声明 `weaver.Ref` 需要 import 该组件接口，但业务方法只通过 `domain.UserRepository` 使用它——领域层保持零框架依赖，装配关系仍由框架托管。

## 反模式清单

- 同一板块业务代码堆在单个文件，不拆分
- 巨型 `main.go` / `app.go`，入口夹带业务逻辑
- 按技术分层命名的"大杂烩包"：`models/`、`services/`、`daos/`
- domain 层 import gorm / weaver / redis 等框架或客户端
- handler 里直接写业务规则、直接操作 SQL
- `util` / `common` 包不断膨胀，成为依赖黑洞

## 参考来源

- [Organizing a Go module](https://go.dev/doc/modules/layout)（Go 官方）
- [Effective Go](https://go.dev/doc/effective_go)（Go 官方）
- [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments)（Go 官方 wiki）
- [golang-standards/project-layout](https://github.com/golang-standards/project-layout)（社区共识，非官方标准）
- [uber-go/guide](https://github.com/uber-go/guide)（社区风格指南）
- 本仓库 [`examples/ddd`](https://github.com/jun3372/weaver/blob/main/examples/ddd/README.md)：上述约束的完整可运行实现
