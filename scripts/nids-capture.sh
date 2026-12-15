#!/usr/bin/env bash
# ~/Desktop/suricata-lab/nids-capture.sh
# One-shot interactive NIDS capture: interface + Kafka target + duration.
set -euo pipefail

LAB="$HOME/Desktop/suricata-lab"
CONF="$LAB/config/suricata.yaml"
FB="/etc/filebeat/filebeat.yml"
CAPDIR="$LAB/logs/live"
STATE="$LAB/.nids-state"

G='\033[0;32m'; Y='\033[1;33m'; R='\033[0;31m'; C='\033[0;36m'; N='\033[0m'
info(){ echo -e "${G}[+]${N} $*"; }
warn(){ echo -e "${Y}[!]${N} $*"; }
err(){  echo -e "${R}[-]${N} $*" >&2; }
hdr(){  echo -e "\n${C}── $* ──${N}"; }

LAST_IFACE=""; LAST_KAFKA=""; LAST_DUR=""
[ -f "$STATE" ] && source "$STATE"

[ -f "$CONF" ] && [ -f "$FB" ] || { err "missing config"; exit 1; }
command -v suricata >/dev/null && command -v filebeat >/dev/null || { err "suricata/filebeat missing"; exit 1; }

# 1) Interface
hdr "1) Interface"
mapfile -t IF < <(ip -br link | awk '$2=="UP"{print $1}' | grep -vE '^(br-|veth|docker|virbr)')
n=0; for i in "${IF[@]}"; do n=$((n+1)); echo "  $n) $i"; done
[ -n "$LAST_IFACE" ] && echo "  d) $LAST_IFACE (last)"
echo "  c) custom"
DEF_I=$([ -n "$LAST_IFACE" ] && echo d || echo 1)
read -rp "Select [$DEF_I]: " sel
sel="${sel:-$DEF_I}"
case "$sel" in
  d) IFACE="$LAST_IFACE" ;;
  c) read -rp "name: " IFACE ;;
  *) IFACE="${IF[$((sel-1))]}" ;;
esac
ip link show "$IFACE" >/dev/null 2>&1 || { err "iface $IFACE not found"; exit 1; }
info "$IFACE"

# 2) Duration
hdr "2) Duration"
read -rp "seconds [${LAST_DUR:-60}]: " DUR
DUR="${DUR:-${LAST_DUR:-60}}"
[[ "$DUR" =~ ^[0-9]+$ ]] || { err "must be integer"; exit 1; }
info "${DUR}s"

# 3) Kafka
hdr "3) Kafka target"
echo "  1) localhost:29092    (Kafka on this Ubuntu machine)"
echo "  2) remote Windows     (ask IP, default port 9092)"
echo "  3) custom host:port"
[ -n "$LAST_KAFKA" ] && echo "  d) $LAST_KAFKA (last)"
DEF_K=$([ -n "$LAST_KAFKA" ] && echo d || echo 1)
read -rp "Select [$DEF_K]: " k
k="${k:-$DEF_K}"
case "$k" in
  d) KAFKA="$LAST_KAFKA" ;;
  1) KAFKA="localhost:29092" ;;
  2) read -rp "Windows IP: " ip; read -rp "Port [9092]: " p; p="${p:-9092}"; KAFKA="${ip}:${p}" ;;
  3) read -rp "host:port: " KAFKA ;;
  *) err "invalid"; exit 1 ;;
esac
info "$KAFKA"

# 4) Filebeat
hdr "4) Filebeat"
CUR=$(sudo grep -m1 -E '^\s*hosts: \["[^"]+"\]' "$FB" | grep -oE '"[^"]+"' | tr -d '"' || true)
if [ "$CUR" != "$KAFKA" ]; then
  sudo sed -i -E "s|^(\s*)hosts: \[\".*\"\]|\1hosts: [\"$KAFKA\"]|" "$FB"
  info "$CUR -> $KAFKA"
else
  info "already $KAFKA"
fi
sudo filebeat test config -c "$FB" >/dev/null || { err "filebeat config invalid"; exit 1; }
if sudo filebeat test output -c "$FB" 2>&1 | grep -q 'dial up... OK'; then
  info "Kafka reachable"
else
  warn "Kafka unreachable — events will buffer"
fi
sudo systemctl restart filebeat; sleep 2
systemctl is-active --quiet filebeat || { err "filebeat failed"; sudo journalctl -u filebeat -n 15 --no-pager; exit 1; }
info "filebeat running"

# 5) Permissions
hdr "5) Permissions"
mkdir -p "$CAPDIR"
for d in "$HOME" "$HOME/Desktop" "$LAB" "$LAB/logs" "$CAPDIR"; do
  sudo setfacl -m u:filebeat:r-x "$d" 2>/dev/null || true
done
sudo chgrp filebeat "$CAPDIR" 2>/dev/null || true
sudo chmod 2775 "$CAPDIR"
sudo setfacl -d -m u:filebeat:r-x "$CAPDIR" 2>/dev/null || true
info "OK"

# 6) Capture
hdr "6) Capture ${DUR}s on $IFACE"
rm -f "$CAPDIR"/*.json "$CAPDIR"/*.log 2>/dev/null || true
RUNLOG="$LAB/logs/run-$(date +%Y%m%d-%H%M%S).log"
{ echo "iface=$IFACE"; echo "dur=$DUR"; echo "kafka=$KAFKA"; } | tee "$RUNLOG" >/dev/null
sudo timeout "$DUR" suricata -c "$CONF" -i "$IFACE" -l "$CAPDIR/" -k none \
  2>&1 | tee -a "$RUNLOG" \
  | grep -E 'Engine started|Signal|read .* packets|device:|Error' || true
sudo chgrp filebeat "$CAPDIR/eve.json" 2>/dev/null || true
sudo chmod 640 "$CAPDIR/eve.json" 2>/dev/null || true
sudo setfacl -m u:"$USER":r "$CAPDIR/eve.json" 2>/dev/null || true
info "log -> $RUNLOG"

# 7) Summary
hdr "7) Summary"
if [ -f "$CAPDIR/eve.json" ]; then
  echo "Event types:"
  jq -r '.event_type' "$CAPDIR/eve.json" | sort | uniq -c | sort -rn | sed 's/^/  /'
  echo; echo "Alerts:"
  jq -r 'select(.event_type=="alert") | .alert.signature' "$CAPDIR/eve.json" \
    | sort | uniq -c | sort -rn | head -5 | sed 's/^/  /'
else
  warn "no eve.json produced"
fi
echo; echo "Filebeat: $(systemctl is-active filebeat)"
echo "Kafka:    $KAFKA"

cat > "$STATE" <<EOF
LAST_IFACE="$IFACE"
LAST_KAFKA="$KAFKA"
LAST_DUR="$DUR"
EOF
