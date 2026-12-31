# plexo: one release that hears, keeps, measures and warns

```mermaid
flowchart LR
  C["your chart<br/>plexo: values"] -->|declares| T[["contract<br/>&lt;service&gt;-plexo"]]
  P["your roles"] -->|publish| B[("bus<br/>NATS JetStream")]
  E["escuta taps"] -->|"escuta.>"| B
  B -->|declared subjects| V["carrier<br/>Vector"]
  V --> L[("logs<br/>VictoriaLogs")]
  V --> H[("history<br/>ClickHouse")]
  V --> M[("metrics<br/>VictoriaMetrics")]
  M --> R["rules<br/>vmalert"]
  R -->|"optional"| N["notifier"]
  T -. streams .-> B
  T -. subjects, fields .-> V
  T -. tables .-> H
  T -. rules .-> R
  B -.->|"last sequence = rows stored?"| R
```

A stream took 25 events and a log store was down for 5 of them. Without plexo, nobody
knows. With it, `PlexoEventsLostBeforeLogs` fires with the number, the carrier keeps the 5
on disk, and the rule clears when they arrive.

| | Chart | Off with | Bounded by |
|---|---|---|---|
| bus | `pleme-nats` | `global.plexo.bus.enabled` | stream `maxAge`, `maxBytes` |
| carrier | `pleme-carrier` | `global.plexo.carrier.enabled` | `carry.<name>.buffer.maxBytes` |
| logs | `pleme-victoria-logs` | `global.plexo.logs.enabled` | `retention`, `maxDisk`, `maxMemory` |
| metrics | `pleme-victoria-metrics` | `global.plexo.metrics.enabled` | `retention`, `series.hourly`, `maxMemory`; `maxDisk` warns |
| history | `pleme-clickhouse` | `global.plexo.history.enabled` | table `ttl`, `maxMemory`; `maxDisk` warns |
| rules | `pleme-vmalert` | `global.plexo.rules.enabled` | `interval`, `maxMemory` |
| taps | `pleme-escuta-tap` | `global.plexo.taps.enabled` | stream `ESCUTA` |
| roles | `pleme-roles` | `global.plexo.roles.enabled` | `resources` |

## Tie a chart in

```yaml
plexo:
  service: hello
  bus: {subjectRoot: hello}
  streams:
    HELLO: {}
  carry:
    events: {stream: HELLO}
```

Then name it in the stack: `global.plexo.ties: {hello: {}}`. Every event under `hello.>`
reaches the logs and the history, and both are checked against the stream. A chart gets
the same with one line of template, `{{ include "pleme-lib.plexo" . }}`; `pleme-roles` is that
line as a chart. A full tie: [`examples/plexo-tie.yaml`](../examples/plexo-tie.yaml).

| Write | To get |
|---|---|
| `streams`, `consumers` | JetStream objects, as in `pleme-lib.jetstream` (a stream defaults to 72h and 256MB) |
| `carry.<name>.{stream,subject,timeField,messageField}` | the subject in every store |
| `carry.<name>.logs.streamFields` | the fields that name a log stream |
| `carry.<name>.history.{table,columns,orderBy,ttl}` | a typed table |
| `carry.<name>.metrics.<metric>.{type,field,labels}` | a metric; ⚠️ an id as a label is refused |
| `carry.<name>.conserve.{window,lag,for,tolerance}` | the loss check |
| `tables`, `rules`, `scrape` | your own tables, rule groups and scrape jobs |
| `program`, `roles.<role>` | one pod, one container per role, one state volume, `NATS_URL` set |

⚠️ The stores keep the contract they read at start. Change `global.plexo.ties.<service>.revision` to
restart the parts that read it.

## Two runtimes

| | `oci` | `native` |
|---|---|---|
| program | container image | `closure`, a `/nix/store` path run as a host process |
| address | Service `<release>-<part>` | `127.0.0.1`, ports are host ports |
| state | volume claim | `<stateRoot>/<release>-<part>` |
| config | projected ConfigMaps | written by an init container that needs `global.plexo.tools` |

`global.plexo.tools` is one store path with `bash`, `coreutils`, `grep`, `jq` and `nats` in `bin`. Example:
[`examples/plexo.yaml`](../examples/plexo.yaml).

## What watches the watcher

| Rule | Fires when | Switch under `watch` |
|---|---|---|
| `PlexoPartDown` | a part does not answer its scrape | `componentDown` |
| `PlexoBusDown` | the bus has not answered the carrier | `busDown` |
| `PlexoTieMissing-<service>` | a listed contract is not loaded | `tieMissing` |
| `PlexoCarrierBehind`, `PlexoCarrierErrors` | events wait, or a component fails | `carrierBehind`, `carrierErrors` |
| `Plexo*NearLimit`, `PlexoFreeSpaceLow` | a store is near its size | `diskNearLimit` |
| `PlexoSeriesNearCeiling` | new series will be dropped soon | `seriesNearCeiling` |
| `PlexoEventsLostBeforeLogs`, `PlexoEventsLostBeforeHistory` | the stream moved more than the store did | `carry.<name>.conserve` |
| `PlexoHeartbeat` | always, for an outside check | `heartbeat` (off) |

## Ask it

| Surface | Default port | Query |
|---|---|---|
| NATS | 4222 | `nats --server nats://127.0.0.1:4222 sub 'show.>'` |
| LogsQL | 9428 | `GET /select/logsql/query?query=plexo.service:=watcher severity:=high` |
| MetricsQL | 8428 | `GET /api/v1/query?query=sum(show_alerts_total) by (severity)` |
| SQL | 8123 | `POST / SELECT severity, count() FROM plexo.watcher_alerts GROUP BY severity` |
| rules | 8880 | `GET /api/v1/alerts` |

Up: [README](../README.md). Across: [BLUE-SERVICES](BLUE-SERVICES.md). Templates:
`charts/pleme-lib/templates/_plexo.tpl`. Types: `schemas/src/plexo.rs`.
