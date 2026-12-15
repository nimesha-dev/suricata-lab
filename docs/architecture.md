# Architecture

## Data flow

```text
┌─────────────────┐     ┌──────────────────────┐     ┌─────────────┐
│ Live interface  │     │ Suricata 8.0.8       │     │ Filebeat    │
│ (e.g. wlp3s0)   │────▶│ root, -i <iface>     │────▶│ tails       │
│                 │     │ -c config/suricata.yaml│    │ eve.json    │
└─────────────────┘     │ -l logs/live/        │     └──────┬──────┘
                        │ -k none              │            │
                        └──────────────────────┘            ▼
                              │                    ┌─────────────────┐
                              ▼                    │ Kafka broker    │
                        logs/live/eve.json         │ topic:          │
                        (JSON events)              │ suricata-logs   │
                                                   └─────────────────┘
```

1. **Capture** — `nids-capture.sh` launches Suricata with `sudo` on a selected
   interface for a chosen duration (`timeout $DUR suricata ... -i $IFACE`).
2. **Detection** — Suricata evaluates ET Open rules (fetched via
   `suricata-update`) plus `rules/local.rules` custom signatures.
3. **Logging** — Events are written as newline-delimited JSON to
   `logs/live/eve.json` (`root:filebeat`, mode `0640`).
4. **Shipping** — Filebeat tails `eve.json` and publishes to Kafka
   (`output.kafka`, topic `suricata-logs`).
5. **State** — Last interface/duration/Kafka target is saved in `.nids-state`
   for the next interactive run.

## Components

| Component | Role |
|-----------|------|
| Suricata 8.0.8 | NIDS engine — packet capture + signature detection |
| `config/suricata.yaml` | Lab config repointed at repo-local paths |
| ET Open ruleset | 53,745 enabled community rules (`rules/suricata.rules`, not committed) |
| `rules/local.rules` | Custom lab signatures (SIDs 1,000,001–1,000,003) |
| `rules/disable.conf` | Suppresses 4 decoder SIDs that fire as capture artifacts |
| Filebeat 8.x | Tails `eve.json`, ships to Kafka |
| Kafka | Message broker (`apache/kafka:4.1.2` Docker or remote Windows host) |
| `scripts/nids-capture.sh` | Interactive one-shot capture runner |
| `scripts/health.sh` | Non-interactive state snapshot |

## Design decisions

### Config repointing

`config/suricata.yaml` is a copy of the system config repointed at the lab:

- `default-log-dir` → `./logs/`
- `default-rule-path` → `./rules/`
- `classification-file` → `./config/classification.config`
- `reference-config-file` → `./config/reference.config`
- `threshold-file` → `./config/threshold.config` (empty = no thresholds)
- `sgh-mpm-caching-path` → `./cache/sgh`

Absolute paths mean the repo must live at `~/Desktop/suricata-lab/` (or paths
must be edited after moving).

### Rules strategy

- **ET Open** is fetched with `suricata-update` after clone — the 45 MB file is
  never committed (`.gitignore`: `rules/suricata.rules`).
- **Custom rules** live in `rules/local.rules` and are wired into `rule-files`.
- **`rules/disable.conf`** suppresses SIDs 2200074/75/77/78 — decoder events
  emitted by `tcpdump -i any` checksum offload. These are capture artifacts,
  not detections.

### Permission model

- Live capture runs as `sudo` → `eve.json` is `root:filebeat` `0640`.
- `setfacl -m u:filebeat:r-x` is applied along the path so Filebeat can
  traverse and read.
- After each run, ACLs are re-applied and `u:$USER:r` is granted on `eve.json`
  so the summary step and `nids-health` can read it.
- `logs/live/` is group-`filebeat`, setgid (`2775`), with default ACLs.

### What is not committed

| Path | Why |
|------|-----|
| `logs/` | Runtime output (`eve.json`, `fast.log`, run logs) |
| `cache/` | Hyperscan MPM cache — machine-specific, large |
| `.suricata-update/` | Rule manager state — fetched, not committed |
| `.nids-state` | Last-run state — local only |
| `*.pcap` / `*.pcapng` | Binary captures (small sanitized sample excepted) |
| `rules/suricata.rules` | 45 MB ET Open file — fetch with `suricata-update` |
| `*.log` | All log files |

## CI validation

`.github/workflows/validate.yml` runs `suricata -T` on every push:

1. Installs Suricata from the OISF stable PPA.
2. Rewrites absolute lab paths to `$GITHUB_WORKSPACE`.
3. Stubs `rules/suricata.rules` (CI does not download ET Open).
4. Runs `suricata -T -c config/suricata.yaml`.

A green run proves the committed config + `local.rules` are valid.
