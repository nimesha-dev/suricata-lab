# Suricata NIDS Lab

A self-contained Network Intrusion Detection System lab on Ubuntu, built around
Suricata 8.0.8. It captures live traffic, detects threats with signature-based
rules, and ships JSON alerts to Kafka through Filebeat.

## Architecture

```text
Live interface (e.g. wlp3s0)
  → Suricata (root) writes logs/live/eve.json
  → Filebeat tails eve.json
  → Kafka broker (localhost:29092 or remote)
```

## Features

- Live packet capture with Suricata 8.0.8
- ET Open ruleset (53,745 enabled rules) with checksum-artifact SIDs suppressed
- Custom local signatures in `rules/local.rules` (SIDs 1,000,001–1,000,003)
- Interactive one-shot runner (`nids-capture`) with interface/duration/Kafka selection
- Non-interactive health check (`nids-health`)
- JSON alert shipping through Filebeat → Kafka (topic: `suricata-logs`)
- CI validates the Suricata config on every push

## Requirements

- Ubuntu (tested on 26.04)
- Suricata 8.0.8 (OISF PPA)
- Filebeat 8.x
- Kafka broker (Docker or remote)
- `jq`, `setfacl`, `suricata-update`

## Quick start

```bash
# 1. Clone
git clone https://github.com/nimesha-dev/suricata-lab.git
cd suricata-lab

# 2. Install Suricata and Filebeat (see docs/setup.md)

# 3. Fetch rules
sudo suricata-update

# 4. Run a live capture
./scripts/nids-capture.sh

# 5. Check health
./scripts/health.sh
```

## Repository layout

| Path | Contents |
|------|----------|
| `config/suricata.yaml` | Lab Suricata configuration |
| `config/classification.config` | Classification metadata |
| `config/reference.config` | Reference URL metadata |
| `rules/local.rules` | Custom rules (ET Open is fetched separately) |
| `rules/disable.conf` | Suppresses 4 checksum-offload decoder SIDs |
| `scripts/nids-capture.sh` | Interactive capture runner |
| `scripts/health.sh` | Health snapshot |
| `docs/architecture.md` | Data flow and design decisions |
| `docs/setup.md` | Installation steps |
| `pcaps/` | Small test captures (large PCAPs are not committed) |
| `.github/workflows/validate.yml` | CI: `suricata -T` config validation |

## Offline validation

```bash
sudo suricata -c config/suricata.yaml -r pcaps/loopback.pcap -l logs/ -k none
jq -r '.event_type' logs/eve.json | sort | uniq -c
```

## Notes

- Live capture requires `sudo`; `eve.json` is written as `root:filebeat` and ACLs
  are applied so Filebeat can read it.
- The four disabled decoder SIDs (2200074/75/77/78) are capture checksum-offload
  artifacts, not detections.
- ET Open rules are not committed — run `sudo suricata-update` after cloning.
- `config/suricata.yaml` uses absolute lab paths (`~/Desktop/suricata-lab/...`).
  If you clone to a different location, update `default-log-dir`,
  `default-rule-path`, `classification-file`, `reference-config-file`,
  `threshold-file`, and `sgh-mpm-caching-path`.
- Local Docker Kafka: `apache/kafka:4.1.2` on port 29092. For a remote Windows
  Kafka, set `KAFKA_ADVERTISED_LISTENERS` to the LAN IP and verify
  `nc -zv <ip> 9092` before running `nids-capture`.

## License

MIT — see [LICENSE](LICENSE).
