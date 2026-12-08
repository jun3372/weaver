# Project Layout & Layering

This page translates Go's official and community-recommended conventions into enforceable constraints for weaver projects. Small projects only need [Package Organization](#package-organization-go-official) and [File-Level Organization](#file-level-organization-splitting-within-a-package); introduce layering via the [tiered model](#tiered-layout-model) as the business grows.

## Package Organization (Go Official)

Based on [Organizing a Go module](https://go.dev/doc/modules/layout) and [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments):

- **Organize packages by business domain** — one package per domain (`user`, `order`, `payment`); package names are lowercase, short, and self-explanatory.
- **No "junk drawer" packages**: `util` / `common` / `base` / `misc` / `helper` are organized by technical attribute rather than business meaning and quickly corrupt the dependency graph. Shared capabilities belong to the domain that uses them, or to a dedicated, well-scoped package.
- **Put business code under `internal/`**: the Go compiler forbids importing `internal/` packages from outside the module — a mechanical guarantee against accidental coupling.
- **`cmd/` (or the root `main` package) contains only the entry point**: declare components and call `weaver.Run` / `weaver.RunComponent`; never write business logic there.

## Tiered Layout Model

Pick a structure that matches project size, each backed by a runnable example in this repo:

| Scale | Structure | Reference |
|---|---|---|
| Small | Root `main` package + one subpackage per business domain | `examples/hello` |
| Medium | `cmd/` + `internal/<domain>/` with interface, implementation, config and tests in one package | `weaver init` scaffold |
| Large | DDD four layers: `internal/{domain,application,infrastructure,interfaces}` | `examples/ddd` |

Don't start with four layers: for a single domain with a handful of use cases, the medium structure is enough. Evolve to layers when multiple domains appear and domain rules begin tangling with persistence/delivery details.

## Layered Dependency Direction

With the DDD four-layer layout, follow the Clean Architecture dependency rule — **dependencies only point inward**:

```
interfaces ──▶ application ──▶ domain ◀── infrastructure
```

| Layer | Directory | Responsibility | May Depend On |
|---|---|---|---|
| Domain | `internal/domain` | Entities, value objects, domain rules, repository ports | Standard library only (pure Go) |
| Application | `internal/application` | Use-case orchestration; depends on domain ports via `weaver.Ref` | domain |
| Infrastructure | `internal/infrastructure/...` | Repository implementations, external clients, persistence models & mappers | domain |
| Interfaces | `internal/interfaces/...` | Listeners, routing, DTOs, error-code/envelope mapping | application, domain |

Hard constraints:

- **The domain layer has zero framework/infrastructure dependencies**: no weaver, gorm, redis imports — unit-testable without the framework.
- **No reverse or cross-layer dependencies**: domain never imports the other three layers; infrastructure never imports interfaces; no circular dependencies between any two layers.
- **Cross-layer collaboration happens only through interfaces wired by `weaver.Ref`** — never `new` a concrete implementation across layers (e.g. `persistence.NewUserRepository()` inside application).

## File-Level Organization (Splitting Within a Package)

A frequent mistake in agent-assisted development is **dumping all business code of one module into a single file**. This violates the Go community's "one file, one focus" convention and must be split:

- **One file carries one responsibility**: one component implementation per file, one entity per file, one set of ports per file. Never pile a domain's entities, services, repositories and handlers into a single `service.go` / `app.go` / `main.go`.
- **Name files after their responsibility**, lowercase snake_case, matching the primary type inside. The `examples/ddd` layout is the reference:

```
internal/domain/                  internal/infrastructure/persistence/
├── user.go        # entity      ├── model.go              # persistence models
├── order.go       # entity      ├── mapper.go             # domain↔persistence mapping
├── email.go       # value object├── user_repository.go    # repository components
├── money.go       # value object└── order_repository.go
├── repository.go  # ports       internal/interfaces/http/
├── errors.go      # domain errs ├── component.go          # Listener component
└── domain_test.go              ├── dto.go                # request/response DTOs
internal/application/           ├── handler.go            # routing & shared handling
├── user_service.go             ├── user_handler.go
├── order_service.go            ├── order_handler.go
└── application_test.go         └── handler_test.go
```

- **Quantified red line (recommended)**: split a file when it exceeds roughly 300 lines or holds 2+ unrelated types/components; split by responsibility and reason-to-change, not mechanically by line count.
- Test files live in the same package with matching names: `xxx_test.go`.
- `weaver_gen.go` is produced solely by `weaver generate` — never hand-edit it or mix it with handwritten code.

## Where Interfaces Live

The community convention "interfaces are defined by the consumer; accept interfaces, return structs" must be reconciled with weaver's code-generator constraint that `weaver.Implements[T]` and `T` live in the same package. The recommended pattern (from `examples/ddd`):

- **The domain layer defines pure ports** (interfaces free of weaver), e.g. `domain.UserRepository`;
- **The infrastructure layer declares a same-package component interface embedding the port**:

```go
// internal/infrastructure/persistence/user_repository.go
type UserRepository interface {
    domain.UserRepository
}
```

The application layer imports the component interface to declare `weaver.Ref`, but business methods only use it through `domain.UserRepository` — the domain layer stays framework-free while wiring remains framework-managed.

## Anti-Patterns

- All business code of one module piled into a single file, never split
- Giant `main.go` / `app.go` with business logic in the entry point
- "Junk drawer" packages named by technical layer: `models/`, `services/`, `daos/`
- Domain layer importing gorm / weaver / redis or any framework/client
- Business rules or raw SQL inside HTTP handlers
- Ever-growing `util` / `common` packages becoming dependency black holes

## References

- [Organizing a Go module](https://go.dev/doc/modules/layout) (official)
- [Effective Go](https://go.dev/doc/effective_go) (official)
- [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments) (official wiki)
- [golang-standards/project-layout](https://github.com/golang-standards/project-layout) (community consensus, not an official standard)
- [uber-go/guide](https://github.com/uber-go/guide) (community style guide)
- [`examples/ddd`](https://github.com/jun3372/weaver/blob/main/examples/ddd/README.md) in this repo: a complete runnable implementation of these constraints
