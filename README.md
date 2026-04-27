# kong-dynatrace

A Kong Gateway plugin that forwards request metrics to **Dynatrace** via the [Metrics Ingest API v2](https://docs.dynatrace.com/docs/dynatrace-api/environment-api/metric-v2/post-ingest-metrics).

## Features

- Injects a **W3C `traceparent` header** into upstream requests for distributed tracing
- Sends the following metrics per request (as Dynatrace gauge/count lines):

| Metric | Type | Description |
|---|---|---|
| `kong.request.duration_ms` | gauge | Total request latency |
| `kong.upstream.latency_ms` | gauge | Upstream response time |
| `kong.upstream.connect_ms` | gauge | Upstream connect time |
| `kong.upstream.header_ms` | gauge | Time to first upstream byte |
| `kong.kong.latency_ms` | gauge | Kong processing overhead |
| `kong.request.count` | count | Request count (delta=1) |
| `kong.request.size_bytes` | gauge | Request body size |
| `kong.response.size_bytes` | gauge | Response body size |
| `kong.request.status_2xx` | count | 2xx response count |
| `kong.request.status_3xx` | count | 3xx response count |
| `kong.request.error_4xx` | count | 4xx error count |
| `kong.request.error_5xx` | count | 5xx error count |

Every metric line is enriched with dimensions: `service`, `route`, `status`, `method`, `consumer`, `node`, `protocol`.

## Requirements

- Kong Gateway **3.x** (tested with `kong/kong-gateway:3.13.0.2`)
- [`lua-resty-http`](https://github.com/ledgetech/lua-resty-http) (bundled in Kong)
- A Dynatrace environment with an **API token** that has the `metrics.ingest` scope

## Configuration

| Parameter | Type | Required | Default | Description |
|---|---|---|---|---|
| `dt_api_url` | string | yes | — | Dynatrace environment URL (e.g. `https://<env-id>.live.dynatrace.com`) |
| `dt_api_token` | string | yes | — | Dynatrace API token (`metrics.ingest` scope) |
| `send_metrics` | boolean | no | `true` | Enable/disable metric forwarding |
| `service_name` | string | no | `"kong"` | Fallback service name when Kong service name is unavailable |

`dt_api_token` is stored **encrypted** and is **referenceable** (supports Kong Vault references).

## Installation

### 1. Copy plugin files

Place the two plugin files where Kong can find them:

```
/usr/local/share/lua/5.1/kong/plugins/dynatrace/handler.lua
/usr/local/share/lua/5.1/kong/plugins/dynatrace/schema.lua
```

### 2. Enable the plugin in Kong configuration

```bash
KONG_PLUGINS=bundled,dynatrace
```

### 3. Enable via Admin API

```bash
curl -X POST http://localhost:8001/plugins \
  -d name=dynatrace \
  -d config.dt_api_url=https://<env-id>.live.dynatrace.com \
  -d config.dt_api_token=<your-api-token>
```

Or scope it to a specific service:

```bash
curl -X POST http://localhost:8001/services/<service-id>/plugins \
  -d name=dynatrace \
  -d config.dt_api_url=https://<env-id>.live.dynatrace.com \
  -d config.dt_api_token=<your-api-token>
```

## Docker Compose (Local Development)

The included `docker-compose.yml` spins up Kong Gateway (Enterprise) with PostgreSQL and mounts the plugin automatically.

### Prerequisites

- Docker & Docker Compose

### Start

```bash
docker compose up -d
```

| Service | URL |
|---|---|
| Kong Proxy | http://localhost:8000 |
| Kong Admin API | http://localhost:8001 |
| Kong Manager | http://localhost:8002 |

Default Manager credentials: `kong` / `handyshake`

### Stop

```bash
docker compose down
```

## How It Works

1. **`access` phase** — Generates a random `trace_id` (128-bit) and `span_id` (64-bit), stores timing context, and sets the `traceparent` header on the upstream request.
2. **`header_filter` phase** — Captures the HTTP response status code.
3. **`log` phase** — Builds Dynatrace Metrics Ingest v2 format lines and dispatches them via a non-blocking `ngx.timer.at(0, ...)` to avoid blocking the Nginx log phase.

## Security Notes

- `ssl_verify = true` is enforced on all outbound requests to Dynatrace.
- The API token field is marked `encrypted = true` — use Kong Vault for production deployments.

## License

MIT
