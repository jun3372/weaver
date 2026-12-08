# Examples

Weaver ships several example projects in the repository's `examples` directory, ready to be used as starting points for new projects.

## hello — Hello World

The most basic example, demonstrating component definition, dependency injection and the full lifecycle:

- `main.go`: the main application, referencing the `User` and `Chat` components
- `user/`: the User component implementation
- `chat/`: the Chat component implementation
- `weaver.yaml` / `weaver.toml`: config files in both formats

```bash
cd examples/hello
go run . -conf weaver.yaml
```

## demo — Multi-Component Demo

A more complex example with multiple components, a sub-package component and configuration:

- `main.go`: the main application
- `wechat/`: a component in its own package, demonstrating cross-package references
- `etc/`: config files

```bash
cd examples/demo
go run . -conf etc/weaver.yaml
```

## http — HTTP/TCP/UDP Servers & Config Hot Reload

One process running three servers, demonstrating `weaver.Listener[H]` server components (HTTP/TCP/UDP) and config hot reload:

- `main.go`: main app referencing the three server components
- `server/`: HTTP server whose response changes live with config reloads
- `tcp/`: TCP echo server
- `udp/`: UDP echo server
- `etc/`: config file

```bash
cd examples/http
go run . -conf etc/weaver.yaml
curl localhost:8080                      # hello v1
printf 'ping\n' | nc localhost 8081      # TCP echo: ping
printf 'ping\n' | nc -u localhost 8082   # UDP echo: PING
# edit http.message in etc/weaver.yaml, no restart needed
curl localhost:8080                      # hello v2
```

See [Listener: HTTP / TCP / UDP Server Hosting](/en/guide/listener).

## ddd — Layered DDD Example

A standard `domain / application / infrastructure / interfaces` layout built on weaver components. It covers two bounded contexts (User and Order), GORM + SQLite persistence, domain ports bridged by same-package repository components, and a unified `{code,data,message}` response envelope:

- `internal/domain/`: entities, value objects and repository ports (pure Go)
- `internal/application/`: UserService / OrderService use-case components
- `internal/infrastructure/persistence/`: GORM models, domain mapping and repository components
- `internal/interfaces/http/`: HTTP Listener, routes, request DTOs and error-code mapping
- `etc/weaver.yaml`: HTTP and db (in-memory SQLite by default) configuration

For the dependency-direction and file-organization constraints behind this layering, see the guide [Project Layout & Layering](/en/guide/project-layout).

> This example is a **standalone Go module**: its `go.mod` uses replace directives pointing back to the local framework and db component. Build/test it inside `examples/ddd` (`go test ./...`).

```bash
cd examples/ddd
go run . -conf etc/weaver.yaml

curl -s -X POST localhost:8080/api/v1/users \
  -H 'Content-Type: application/json' \
  -d '{"name":"Zhang San","email":"zhangsan@example.com"}'
curl -s -X POST localhost:8080/api/v1/users/1/orders \
  -H 'Content-Type: application/json' \
  -d '{"items":[{"productName":"Keyboard","unitAmount":39900,"currency":"CNY","quantity":2}]}'
curl -s -X POST localhost:8080/api/v1/orders/1/pay
```

See [examples/ddd/README.md](https://github.com/jun3372/weaver/blob/main/examples/ddd/README.md).

## echo — Listener Examples for All Three Protocols

Four standalone runnable examples of `weaver.Listener[H]` — implement a handler on the component and it is served automatically, no `Start` needed:

- `echo/http`: HTTP Listener + `Mux()` multi-route
- `echo/tcp`: TCP Listener, demonstrating session broadcast with self-exclusion
- `echo/udp`: UDP Listener, demonstrating peer management and targeted send
- `echo/all`: three-protocol gateway in one process (HTTP :8080 / TCP :8081 / UDP :8082)

```bash
cd examples/echo/all
go run . -conf weaver.yaml
curl localhost:8080                      # http ok (tcp/udp also online)
printf 'ping\n' | nc localhost 8081      # TCP echo: ping
printf 'ping\n' | nc -u localhost 8082   # UDP echo: PING
curl localhost:8080/sessions             # current TCP session count
```

## protocol — Private Protocol Parsing

Demonstrates typical patterns for parsing private protocols inside TCP/UDP handlers: SOCKS5 method negotiation (TCP byte streams framed with `io.ReadFull` using a "fixed header + length field") and UDP binary frames (parsed directly with `encoding/binary` at datagram boundaries), with unit tests.

```bash
cd examples/protocol
go test ./...   # protocol parsing tests
go run . -conf weaver.yaml
```

See [Listener: HTTP / TCP / UDP Server Hosting](/en/guide/listener).

## template — Project Template

A minimal project template — the recommended starting point for new projects:

- `main.go`: main application skeleton
- `weaver.yaml` / `weaver.toml`: config file skeletons

For usage tutorials of the 17 middleware client components (redis, kafka, db, etc.), see [Components: Middleware Client Integrations](/en/guide/components).

## Further Reading

- [Getting Started](/en/guide/getting-started)
- [Core Concepts: Components & Dependency Injection](/en/guide/concepts)
- [Listener: HTTP / TCP / UDP Server Hosting](/en/guide/listener)
