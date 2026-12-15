# Setup

Installation steps for the Suricata NIDS lab on Ubuntu.

## 1. Install Suricata 8.0.8 (OISF PPA)

```bash
sudo apt-get update
sudo apt-get install -y software-properties-common
sudo add-apt-repository -y ppa:oisf/suricata-stable
sudo apt-get update
sudo apt-get install -y suricata
suricata -V   # expect: Suricata version 8.0.8 RELEASE
```

## 2. Install Filebeat

```bash
# Elastic APT key + repo (Elastic 8.x)
wget -qO - https://artifacts.elastic.co/GPG-KEY-elasticsearch | sudo gpg --dearmor -o /usr/share/keyrings/elastic-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/elastic-keyring.gpg] https://artifacts.elastic.co/packages/8.x/apt stable main" | sudo tee /etc/apt/sources.list.d/elastic-8.x.list
sudo apt-get update
sudo apt-get install -y filebeat
filebeat version   # expect: 8.15.0
```

Configure `/etc/filebeat/filebeat.yml`:

```yaml
filebeat.inputs:
  - type: log
    enabled: true
    paths:
      - /home/nimesha/Desktop/suricata-lab/logs/live/eve.json

output.kafka:
  hosts: ["localhost:29092"]
  topic: "suricata-logs"
  required_acks: 1
  compression: gzip
  max_message_bytes: 1000000
```

```bash
sudo filebeat test config -c /etc/filebeat/filebeat.yml
sudo systemctl enable --now filebeat
```

## 3. Kafka broker

### Option A — local Docker

```bash
docker run -d --name kafka -p 29092:29092 -p 9092:9092 apache/kafka:4.1.2
# Verify
docker exec kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --list
```

### Option B — remote Windows Kafka

Set `KAFKA_ADVERTISED_LISTENERS` to the machine's LAN IP (not `localhost`),
allow inbound TCP 9092 in the firewall, then from Ubuntu:

```bash
nc -zv <windows-ip> 9092
```

`nids-capture` shows `[+] Kafka reachable` only after this succeeds.

## 4. Fetch rules

```bash
cd ~/Desktop/suricata-lab
sudo suricata-update
# expect: ~53,745 enabled rules written to rules/suricata.rules
```

`rules/suricata.rules` is gitignored — always fetch after cloning.

## 5. Validate the config

```bash
sudo suricata -T -c config/suricata.yaml
# expect: Configuration provided was successfully loaded
```

## 6. Permissions (Filebeat can read eve.json)

```bash
LAB=~/Desktop/suricata-lab
for d in "$HOME" "$HOME/Desktop" "$LAB" "$LAB/logs" "$LAB/logs/live"; do
  sudo setfacl -m u:filebeat:r-x "$d"
done
sudo mkdir -p "$LAB/logs/live"
sudo chgrp filebeat "$LAB/logs/live"
sudo chmod 2775 "$LAB/logs/live"
sudo setfacl -d -m u:filebeat:r-x "$LAB/logs/live"
```

Install ACL tools if needed: `sudo apt-get install -y acl`.

## 7. Install command symlinks

```bash
cd ~/Desktop/suricata-lab
sudo ln -sf "$PWD/scripts/nids-capture.sh" /usr/local/bin/nids-capture
sudo ln -sf "$PWD/scripts/health.sh"     /usr/local/bin/nids-health
```

## 8. Verify

```bash
nids-health                 # config test, filebeat, kafka, last run summary
sudo suricata -T -c config/suricata.yaml
systemctl is-active filebeat
```

## Offline smoke test (no live capture)

```bash
sudo suricata -c config/suricata.yaml -r pcaps/loopback.pcap -l logs/ -k none
jq -r '.event_type' logs/eve.json | sort | uniq -c
```

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `Permission denied` reading `eve.json` | Re-run step 6 ACLs |
| Filebeat not shipping | `sudo filebeat test output -c /etc/filebeat/filebeat.yml` |
| Kafka unreachable in `nids-capture` | Check container/remote host + `nc -zv <host> 9092` |
| 0 rules after clone | Run `sudo suricata-update` |
| Config path errors after moving repo | Update absolute paths in `config/suricata.yaml` |
