#!/usr/bin/env bash
# ~/Desktop/suricata-lab/health.sh — one-shot state check
set +e
echo "=== Suricata config ==="
suricata -T -c ~/Desktop/suricata-lab/config/suricata.yaml 2>&1 | tail -1
echo "=== Filebeat ==="
systemctl is-active filebeat
echo "=== Kafka container ==="
docker ps --format '{{.Names}} {{.Status}}' | grep -E '^kafka '
echo "=== Kafka topic ==="
docker exec kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --list 2>/dev/null | grep suricata
echo "=== Last capture summary ==="
ls -t ~/Desktop/suricata-lab/logs/run-*.log 2>/dev/null | head -1 | xargs -r cat
echo "=== Last capture events ==="
LATEST=$(ls -t ~/Desktop/suricata-lab/logs/live/eve.json 2>/dev/null | head -1)
[ -n "$LATEST" ] && jq -r '.event_type' "$LATEST" | sort | uniq -c | sort -rn
