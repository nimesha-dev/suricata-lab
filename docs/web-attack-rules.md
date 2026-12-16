# Custom Web-Attack Rule Integration

Two third-party web-attack rule sets are loaded alongside the ET Open
default ruleset. Neither `rules/suricata.rules` nor any other ET Open
file is modified.

## Sources

| Source | Repo | How it becomes a lab rule file |
|---|---|---|
| **Primary** | [HuntingYuk/detection-rules](https://github.com/HuntingYuk/detection-rules) | Built via `rules-huntingyuk/suricata/scripts/release` (Python; needs `idstools` in a venv) → `suricata/bundles/all.rules` bundle → copied to `rules/custom-web-huntingyuk.rules` |
| **Secondary** | [daffainfo/suricata-rules](https://github.com/daffainfo/suricata-rules) | Merged from its per-category `.rules` files → `rules/custom-web-daffainfo.rules` |

## rule-files block (`config/suricata.yaml`)

```yaml
rule-files:
  - custom-web-daffainfo.rules
  - custom-web-huntingyuk.rules
  - suricata.rules
  - local.rules
```

## SID collision check

**None.** Unique-SID intersections, all empty:

- `custom-web-huntingyuk.rules` ∩ `custom-web-daffainfo.rules` = 0
- `custom-web-huntingyuk.rules` ∩ `suricata.rules` (ET Open) = 0
- `custom-web-daffainfo.rules` ∩ `suricata.rules` (ET Open) = 0

## Test evidence (loopback capture, `/tmp/nids-test`)

All 7 injected URLs were captured as HTTP events:

1. `/`
2. `/?id=1' OR '1'='1` (SQLi)
3. `/?id=1 UNION SELECT 1,2,3--` (SQLi)
4. `/?q=<script>alert(1)</script>` (XSS)
5. `/../../../../etc/passwd` (path traversal)
6. `/?cmd=;cat /etc/passwd` (CMDi)
7. `/?tpl={{7*7}}` (SSTI)

17 alerts / 15 unique SIDs fired, mapped to source files:

| SID | Signature (short) | Source file |
|---|---|---|
| 22006002 | Cherokee XSS | `custom-web-daffainfo.rules` |
| 50100001, 50100004, 50100005, 50100014 | XSS script tag variants | `custom-web-daffainfo.rules` |
| 50200003 | Access to `/etc*` (×2) | `custom-web-daffainfo.rules` |
| 50300001, 50300002, 50300003, 50300007 | SQLi singlequote / UNION / SELECT | `custom-web-daffainfo.rules` |
| 50500009 | Read `/etc/passwd` (×2) | `custom-web-daffainfo.rules` |
| 50600001 | SSTI jinja/twig probe | `custom-web-daffainfo.rules` |
| 60000110 | Copyparty XSS | `custom-web-daffainfo.rules` |
| 9120001 | WEB CMDi shell-separator | `custom-web-huntingyuk.rules` |
| 9130001 | WEB Path Traversal to `/etc/passwd` | `custom-web-huntingyuk.rules` |

ET Open (`rules/suricata.rules`) and `rules/local.rules` fired none of
these payloads during the test.

## Dependencies / gotchas

- **`rules/datasets/badja3.lst` is required** (plus its `.README`).
  HuntingYuk rule `sid:9400002` loads it via
  `dataset:isset,badja3, ..., load datasets/badja3.lst`; Suricata
  resolves the path under `default-rule-path`. Tiny file — **kept
  tracked in git**; removing it breaks `suricata -T`.
- **known-cve bundle bug (non-fatal):** `scripts/release` passes
  `--meta asset_category=infra`, which this `rulectl` version rejects
  (`unrecognized arguments`). The script prints `! known-cve: ...` and
  continues; `all.rules` and the other bundles are unaffected.
- **Rule load takes ~20–23 s** (55,063 rules, MPM cache rebuild after
  rule changes). Consequences:
  - `sudo timeout N suricata ...` yields roughly **N−20 s** of actual
    capture — and a very short `N` can **exit before the engine starts**.
  - Use `N ≥ 45` for live tests, or pre-warm the cache by letting one
    run complete.
- **daffainfo merge gotcha:** `main.py -p` is the **output** path and
  input is the current directory (`os.walk(".")`). Running
  `--path=.` tries to write to `.` → `IsADirectoryError`. Always run
  it from inside `rules-daffainfo/` with only `-p <outfile>`.
- The two cloned repos (`rules-huntingyuk/`, `rules-daffainfo/`) and
  both generated `.rules` files are **gitignored** — regenerate them
  with the commands below instead of committing them.

## Regenerating the custom rule files

```bash
# --- HuntingYuk (primary) ---
git clone https://github.com/HuntingYuk/detection-rules.git rules-huntingyuk
python3 -m venv .venv
. .venv/bin/activate
pip install idstools
( cd rules-huntingyuk/suricata && ./scripts/release )
cp rules-huntingyuk/suricata/bundles/all.rules rules/custom-web-huntingyuk.rules
deactivate

# --- daffainfo (secondary) ---
git clone https://github.com/daffainfo/suricata-rules.git rules-daffainfo
( cd rules-daffainfo && python3 main.py -p ../rules/custom-web-daffainfo.rules )

# --- dataset (only if missing; keep tracked) ---
mkdir -p rules/datasets
cp rules-huntingyuk/suricata/rules/datasets/badja3.lst rules/datasets/
cp rules-huntingyuk/suricata/rules/datasets/badja3.lst.README rules/datasets/

# --- validate ---
sudo suricata -T -c config/suricata.yaml
```

## Live test after regeneration

```bash
sudo timeout 60 suricata -c config/suricata.yaml -i <iface> -l logs/live/ -k none
jq -r 'select(.event_type=="alert") | .alert.signature_id' logs/live/eve.json | sort | uniq -c
```
