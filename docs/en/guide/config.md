# Configuration

Weaver uses [Viper](https://github.com/spf13/viper) for configuration management and supports multiple formats:

- YAML
- TOML
- JSON
- Environment variables

## Injecting Component Configuration

Use the `weaver.WithConfig[T]` generic type together with a struct tag to inject configuration into components. The tags `conf`, `config` and `weaver` are all supported; `conf` is recommended:

```go
type options struct {
    Host string
    Port int
    Auth struct {
        Username string
        Password string
    }
}

type service struct {
    weaver.Implements[Service]
    weaver.WithConfig[options] `conf:"service"` // loaded from the "service" key
}

// Access the config
func (s *service) Init(ctx context.Context) error {
    cfg := s.Config()
    s.Logger(ctx).Info("Service config", "host", cfg.Host, "port", cfg.Port)
    return nil
}
```

The matching config file:

```yaml
service:
  host: 0.0.0.0
  port: 8080
  auth:
    username: admin
    password: secret
```

## System Configuration

The `weaver` key is reserved for framework settings, currently logging:

```yaml
weaver:
  logger:
    level: info
    type: json
    addsource: true
```

See [Logging](/en/guide/logger).

## Hot Reload

Weaver watches the config file via Viper's `WatchConfig`:

- When the file changes, the configuration of all registered components is reloaded automatically (`UnmarshalKey` is re-run) — **no process restart, no service interruption**.
- Consecutive file events within 100ms are **debounced** into a single reload (multiple editor saves trigger one injection pass); a panic in one component's injection callback is isolated and logged, without affecting other components.
- Whether a value "takes effect" depends on how it is used: fields read via `Config()` on every request/call apply immediately; fields read once at startup (e.g. the Listener's listen address) only pick up new values after a restart.

This means saving an updated `weaver.yaml` is enough — no process restart required (as long as the config file was passed via `-conf` or auto-discovered).

> Note: save in place (overwrite the file directly); atomic replacement via rename does not trigger a hot reload.

## Specifying the Config File

Pass it via flag or environment variable:

```bash
go run main.go -conf weaver.yaml
# or
SERVICE_CONFIG=weaver.yaml go run main.go
```

When not specified, Weaver auto-discovers the config file: it searches the working directory and then the executable's directory, matching file names `weaver` or `config` (`weaver` wins within the same directory), probing extensions in `yaml → yml → toml → json` order. The discovered file is loaded and an Info log records the path; if nothing is found, `WithConfig` injects nothing (an Info log is emitted and startup proceeds normally).

The file passed to `-conf` **may be missing or empty** (including an empty JSON file): Weaver logs an Info message and starts with an empty configuration — component config comes from `default` tags and environment variables. Because `WatchConfig` watches the containing directory, creating or writing the file later triggers a hot reload without a restart. A non-empty file with invalid content still fails startup with an error.
