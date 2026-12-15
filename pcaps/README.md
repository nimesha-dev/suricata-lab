# Test PCAPs

Packet captures are **not committed** to this repository (except the small,
sanitized `loopback.pcap` sample). PCAPs are binary, grow quickly, and often
contain sensitive traffic.

## Sample included

| File | Description |
|------|-------------|
| `loopback.pcap` | 62 KB loopback capture — used for offline rule/config validation |

## Generate your own

```bash
# Loopback sample (matches the included file)
sudo tcpdump -i lo -c 200 -w pcaps/loopback.pcap

# Live interface for N seconds
sudo tcpdump -i wlp3s0 -c 1000 -w pcaps/lab-sample.pcap

# From an existing capture session
sudo tcpdump -i any -G 60 -W 1 -w pcaps/minute-%Y%m%d-%H%M%S.pcap
```

## Run Suricata offline against a PCAP

```bash
sudo suricata \
  -c config/suricata.yaml \
  -r pcaps/loopback.pcap \
  -l logs/ \
  -k none
```

`-k none` disables checksum validation (required for many offloaded captures).

## Obtain public test PCAPs

- [Wireshark Sample Captures](https://wiki.wireshark.org/SampleCaptures)
- [Malware-Traffic-Analysis.net](https://www.malware-traffic-analysis.net/) (sanitized)
- [PCAPr (Community PCAP library)](https://pcapr.net/)

Place downloaded captures in this directory. They are ignored by `.gitignore`
(`*.pcap` / `*.pcapng`) unless explicitly force-added.
